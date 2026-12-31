import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart'
    show PlatformButtonType, PlatformPayShippingContact, StripeException;

import '../../models/address.dart';
import '../../models/auction.dart';
import '../../models/collect_checkout.dart';
import '../../models/feed_preview_item.dart';
import '../../models/order.dart';
import '../../models/shipping_quote.dart';
import '../../services/address_service.dart';
import '../../services/api_exception.dart';
import '../../services/auth_session.dart';
import '../../services/bid_service.dart';
import '../../services/checkout_payment.dart';
import '../../services/order_service.dart';
import '../../utils/money_format.dart' show formatMoney, formatMoneyAmount;
import '../../utils/wallet_address.dart';
import '../../theme/studio_colors.dart';
import '../../theme/studio_metrics.dart';
import '../../theme/studio_type.dart';
import '../checkout_pay_button.dart';
import '../home_feed/home_feed_widgets.dart';
import '../studio/studio_button.dart';
import '../studio/studio_icon.dart';
import '../studio/studio_sheet.dart';
import 'collect_order_confirmation_sheet.dart';
import 'collect_payment_sheet.dart';
import 'collect_shipping_method_sheet.dart';
import 'collect_shipping_sheet.dart';
import 'wallet_total_sheet.dart';

/// Checkout (`BuyCheckoutEmpty` → `BuyCheckoutReady`), kept as a sheet.
///
/// **Apple Pay first** (`BuyCheckoutEmpty`, the 30 Dec board, after App Review couldn't find
/// Apple Pay): on a phone with a wallet, checkout opens on the piece, the order summary with
/// "–", and the wallet's own button, black, "Buy with", full width, always tappable: no
/// address or card first. The wallet's sheet collects the delivery address; while it's open
/// each address the buyer picks (city, state and ZIP only, until they pay) is priced from the
/// server's estimate (B60) and the sheet's totals follow. Once they pay, the full address is
/// saved, the real shipping quote taken and the order made; when its total is the figure the
/// sheet showed it's charged straight away, otherwise "Your total" shows the order's lines
/// first ([WalletTotalSheet]). An iPhone with no card in Wallet shows Apple's "Set up Apple
/// Pay" instead, never nothing; Google Pay on Android the same way (no set-up button there).
/// "Pay another way" (outlined) opens the rows below (`BuyCheckoutCard`), titled so, with
/// Back to the wallet.
///
/// **Pay another way** (and every phone without a wallet): piece summary, Shipping and
/// Payment rows, order summary with "–" until an address is set, "All sales are final. See
/// terms" above "Collect this piece".
///
/// For an auction winner ([auction]; `BidCheckout`): "[artist] · won at auction" and the
/// winning bid, a "Time left to pay" box when there is a deadline, Payment shows the card
/// they bid with, the summary starts with Winning bid, and "Pay and collect" confirms
/// shipping (`auction-checkout`) then pays the rest (shipping and tax; the winning bid was
/// charged when the auction closed).
///
/// Shipping is a live Convelio quote where the server has one on (FRONTEND_HANDOFF 8.3, shown
/// as shipping and insurance lines), the flat tiers otherwise; a piece collected at the event
/// ([deliveryMode] or the auction's `pickup`) only asks for a billing address and sends
/// `shippingMethod: pickup`.
class CollectPieceSheet extends StatefulWidget {
  const CollectPieceSheet({
    super.key,
    required this.item,
    this.initialShipping,
    @visibleForTesting this.initialPayment,
    this.auction,
    @visibleForTesting this.debugCard,
    this.onMessageArtist,
    this.deliveryMode,
  });

  final FeedPreviewItem item;

  /// Set when the viewer won this piece at auction.
  final AuctionSummary? auction;

  /// Tests only: the card the winner bid with, instead of loading it.
  final SavedCard? debugCard;

  /// Start with shipping already chosen: a quote that came back priced by hand
  /// (`shipping_quote_ready`), or tests (`BuyCheckoutReady`).
  final CollectShippingSelection? initialShipping;

  /// Tests only: start with payment already chosen.
  final CollectPaymentMethod? initialPayment;

  /// "Message the artist" when a quote is refused for what the artist hasn't added.
  final VoidCallback? onMessageArtist;

  /// The lineup's delivery mode when known; `pickup` is collected at the event (D6).
  final String? deliveryMode;

  static Future<void> show(
    BuildContext context, {
    required FeedPreviewItem item,
    AuctionSummary? auction,
    CollectShippingSelection? initialShipping,
    VoidCallback? onMessageArtist,
    String? deliveryMode,
  }) {
    return showStudioSheet<void>(
      context: context,
      useRootNavigator: auction != null,
      builder: (context) => CollectPieceSheet(
        item: item,
        auction: auction,
        initialShipping: initialShipping,
        onMessageArtist: onMessageArtist,
        deliveryMode: deliveryMode,
      ),
    );
  }

  @override
  State<CollectPieceSheet> createState() => _CollectPieceSheetState();
}

class _CollectPieceSheetState extends State<CollectPieceSheet> {
  late CollectShippingSelection? _shipping = widget.initialShipping;
  late CollectPaymentMethod? _payment = widget.initialPayment;
  /// What this phone can pay with (Apple Pay or Google Pay first when it has them, then a
  /// card); null while it's being asked. Empty when the build can't take payments.
  List<CollectPaymentMethod>? _methods;
  bool _collecting = false;
  late SavedCard? _card = widget.debugCard;

  /// The wallet-first button (`BuyCheckoutEmpty`), once this phone said it has a wallet.
  WalletOffer? _wallet;

  /// Checkout 1 (the wallet first) is showing; false on Pay another way.
  late bool _walletStage = _walletEligible;

  /// Still asking the phone whether it has a wallet.
  late bool _walletChecking = _walletEligible;

  /// On Pay another way, reached from the wallet: Back returns to it.
  bool _cameFromWallet = false;

  bool _walletBusy = false;

  /// What's happening after the wallet sheet closed ("Getting your shipping price…").
  String? _walletStatus;

  /// The last estimate the Apple Pay sheet showed (B60), to tell whether the order's total is
  /// the figure the buyer saw.
  CheckoutEstimate? _sheetEstimate;

  FeedPreviewItem get item => widget.item;
  AuctionSummary? get _auction => widget.auction;

  /// A fixed-price piece that ships, nothing chosen yet, in a build that takes payments.
  bool get _walletEligible =>
      widget.auction == null &&
      widget.initialShipping == null &&
      widget.initialPayment == null &&
      widget.deliveryMode != 'pickup' &&
      CheckoutPayment.instance.available;

  @override
  void initState() {
    super.initState();
    if (_auction == null) _loadMethods();
    if (_walletEligible) _loadWallet();
    if (_auction != null && _card == null) {
      BidService.instance.cards().then((cards) {
        if (mounted && cards.isNotEmpty) setState(() => _card = cards.first);
      }, onError: (Object _) {});
    }
  }

  String get _imageUrl {
    final url = item.heroImageUrl;
    if (url != null && url.isNotEmpty) return url;
    return feedPreviewImageUrl(item);
  }

  /// Order summary amounts always show cents, as the board ("$3,500.00").
  static String _cents(int cents) {
    final amount = formatMoneyAmount(cents);
    return '\$${amount.contains('.') ? amount : '$amount.00'}';
  }

  int get _artworkCents =>
      _auction?.winningBidCents ?? _auction?.currentCents ?? item.priceCents ?? 0;
  int get _shippingCents => _shipping?.shippingCents ?? 0;

  /// Collected in the room at the event: no shipping, the address is for billing and tax.
  bool get _pickup => (_auction?.deliveryMode ?? widget.deliveryMode) == 'pickup';
  int get _taxCents => (_artworkCents * 0.0825).round();
  int get _totalCents => _artworkCents + _shippingCents + _taxCents;

  Future<void> _openShipping() async {
    final address = await CollectShippingSheet.show(
      context,
      initial: _shipping?.address,
      title: _pickup ? 'Billing address' : 'Delivery address',
    );
    if (!mounted || address == null) return;
    if (_pickup) {
      setState(() => _shipping = CollectShippingSelection(address: address, pickup: true));
      return;
    }

    final selection = await CollectShippingMethodSheet.show(
      context,
      pieceId: item.id,
      address: address,
      initialMethodId: _shipping?.method?.id,
      initialQuote: _shipping?.quote,
      onMessageArtist: widget.onMessageArtist,
    );
    if (!mounted || selection == null) return;
    setState(() => _shipping = selection);
  }

  Future<void> _loadMethods() async {
    final methods = await CheckoutPayment.instance.methods();
    if (!mounted) return;
    setState(() {
      _methods = methods;
      // Keep a choice this phone supports; otherwise start on the wallet (or the card).
      if (methods.isNotEmpty && (_payment == null || !methods.contains(_payment))) {
        _payment = methods.first;
      }
    });
  }

  /// No Stripe key in a store build: say so on the Payment row rather than at the last step.
  bool get _paymentsUnavailable => _methods != null && _methods!.isEmpty && !kDebugMode;

  Future<void> _openPayment() async {
    final methods = _methods;
    if (methods == null || methods.isEmpty) return;
    // Pay another way (`BuyCheckoutCard`): the card, entered in Stripe's form when paying.
    if (_cameFromWallet) {
      setState(() => _payment = CollectPaymentMethod.card);
      return;
    }
    final result = await CollectPaymentSheet.show(context, initial: _payment, methods: methods);
    if (!mounted || result == null) return;
    setState(() => _payment = result);
  }

  Future<void> _loadWallet() async {
    final offer = await CheckoutPayment.instance.walletOffer();
    if (!mounted) return;
    setState(() {
      _wallet = offer;
      _walletChecking = false;
      // No wallet on this phone: straight to Pay another way.
      if (offer == null) _walletStage = false;
    });
  }

  /// "Set up Apple Pay": Wallet's add-a-card screen, then ask again.
  Future<void> _setUpWallet() async {
    try {
      await CheckoutPayment.instance.openWalletSetup();
    } catch (_) {
      // Wallet couldn't open: the button stays.
    }
    if (mounted) await _loadWallet();
  }

  void _payAnotherWay() {
    setState(() {
      _walletStage = false;
      _cameFromWallet = true;
      if (_payment != null && _payment!.isWallet) _payment = null;
    });
  }

  void _backToWallet() => setState(() {
    _walletStage = true;
    _cameFromWallet = false;
  });

  /// The wallet sheet's lines: the artwork, then shipping, insurance and tax as the estimate
  /// for the picked address gives them ("Amount pending" until it does, and always for
  /// insurance, which only the quote prices).
  List<WalletLine> _sheetLines(CheckoutEstimate? estimate) => [
    WalletLine('Artwork', _artworkCents),
    WalletLine('Shipping', estimate?.shippingCents ?? 0, pending: estimate?.shippingCents == null),
    if (estimate != null && estimate.insurance) const WalletLine('Insurance', 0, pending: true),
    WalletLine('Sales tax', estimate?.taxCents ?? 0, pending: estimate == null),
  ];

  /// An address picked in the Apple Pay sheet: price it and update the sheet, or say it can't
  /// ship there. Never throws: the sheet must always get an answer.
  Future<void> _onSheetContact(PlatformPayShippingContact contact) async {
    final payments = CheckoutPayment.instance;
    final postal = contact.postalAddress;
    final country = (postal.isoCountryCode ?? 'US').trim().toUpperCase();
    try {
      if (country.isNotEmpty && country != 'US') {
        _sheetEstimate = null;
        await payments.updateWalletSheet(_sheetLines(null), cannotShip: 'Shipping is US only for now.');
        return;
      }
      final estimate = await OrderService.instance.getCheckoutEstimate(
        item.id,
        zip: postal.postalCode,
        state: usStateCode(postal.state),
        city: postal.city,
      );
      _sheetEstimate = estimate;
      await payments.updateWalletSheet(_sheetLines(estimate));
    } on ApiException catch (e) {
      _sheetEstimate = null;
      try {
        await payments.updateWalletSheet(
          _sheetLines(null),
          cannotShip: e.statusCode == 400 ? e.message : null,
        );
      } catch (_) {}
    } catch (_) {
      _sheetEstimate = null;
      try {
        await payments.updateWalletSheet(_sheetLines(null));
      } catch (_) {}
    }
  }

  /// How the wallet order ships to [address]: the live quote (regular speed, curbside, the
  /// server's insurance default, as the board's defaults), or the cheapest flat tier on a
  /// server without Convelio. Null when Convelio is pricing it by hand: nothing to charge yet,
  /// and the buyer is told the quote is on its way.
  Future<CollectShippingSelection?> _shipWalletOrder(Address address) async {
    final options = await OrderService.instance.getShippingQuote(item.id);
    if (options.live) {
      final quote = await OrderService.instance
          .createShippingQuote(
            item.id,
            addressId: address.id,
            speed: 'regular_speed',
            deliveryType: 'curbside',
            insurance: options.insuranceDefault,
          )
          .timeout(const Duration(seconds: 45));
      if (quote.pending) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "Shipping for this piece is priced by hand. We'll notify you within a day, "
                'then you can finish here. Nothing was charged.',
              ),
            ),
          );
        }
        return null;
      }
      return CollectShippingSelection(address: address, quote: quote);
    }
    if (options.methods.isEmpty) throw ApiException("Shipping isn't available for this piece right now.");
    final cheapest = options.methods.reduce((a, b) => a.cents <= b.cents ? a : b);
    return CollectShippingSelection(address: address, method: CollectShippingMethod.fromQuote(cheapest));
  }

  /// `BuyCheckoutEmpty`: the wallet's sheet (card and delivery address), then the order for
  /// that address, "Your total" when it isn't the figure the sheet showed, the charge with the
  /// wallet's card, and the confirmation once Stripe's webhook marks it paid.
  Future<void> _buyWithWallet() async {
    final offer = _wallet;
    if (offer == null || !offer.ready || _walletBusy) return;
    final payments = CheckoutPayment.instance;
    setState(() {
      _walletBusy = true;
      _walletStatus = null;
    });
    _sheetEstimate = null;
    String? orderId;
    var paid = false;
    try {
      final method = await payments.walletPaymentMethod(
        wallet: offer.method,
        lines: _sheetLines(null),
        amountCents: _artworkCents,
        onShippingContact: _onSheetContact,
      );
      if (method == null) {
        if (mounted) setState(() => _walletBusy = false);
        return;
      }
      final contact = method.contact;
      if (contact == null) {
        throw ApiException("${offer.method.label} didn't share a delivery address. Try again, or pay another way.");
      }
      if (mounted) setState(() => _walletStatus = 'Getting your shipping price…');
      final address = await AddressService.instance.createAddress(
        walletContactAddress(contact, fallbackName: AuthSession.instance.user?.name),
      );
      final shipping = await _shipWalletOrder(address);
      if (shipping == null) {
        if (mounted) setState(() => _walletBusy = false);
        return;
      }
      if (mounted) setState(() => _shipping = shipping);
      final fields = shipping.orderFields;
      final order = await OrderService.instance.collect(
        item.id,
        addressId: address.id,
        quoteId: fields['quoteId'] as String?,
        shippingMethod: fields['shippingMethod'] as String?,
      );
      orderId = order.id;
      final intent = await OrderService.instance.createPaymentIntent(order.id);
      final shown = _sheetEstimate;
      final asShown = offer.method == CollectPaymentMethod.applePay &&
          shown != null &&
          shown.exact &&
          intent.amountCents <= shown.totalCents;
      if (!asShown) {
        if (!mounted) return;
        setState(() => _walletStatus = null);
        final pay = await WalletTotalSheet.show(context, order: order, wallet: offer.method, address: address);
        if (!pay) {
          _release(order.id);
          if (mounted) setState(() => _walletBusy = false);
          return;
        }
      }
      if (mounted) setState(() => _walletStatus = 'Paying…');
      await payments.payWith(clientSecret: intent.clientSecret, paymentMethodId: method.id);
      paid = true;
      // Stripe accepted the payment; the order turns paid when its webhook lands.
      await OrderService.instance.waitForPayment(order.id);
      final done = await OrderService.instance.getOrder(order.id);
      if (!mounted) return;
      Navigator.pop(context);
      await CollectOrderConfirmationSheet.show(context, order: done, item: item);
    } on StripeException catch (e) {
      if (orderId != null && !paid) _release(orderId);
      if (!mounted) return;
      setState(() {
        _walletBusy = false;
        _walletStatus = null;
      });
      if (CheckoutPayment.isCanceled(e)) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(CheckoutPayment.failureMessage(e))));
    } on ApiException catch (e) {
      if (orderId != null && !paid) _release(orderId);
      if (!mounted) return;
      setState(() {
        _walletBusy = false;
        _walletStatus = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (orderId != null && !paid) _release(orderId);
      if (!mounted) return;
      setState(() {
        _walletBusy = false;
        _walletStatus = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not complete checkout. Please try again.')),
      );
    }
  }

  /// An unpaid wallet order the buyer walked away from: free the piece for others now rather
  /// than at the 15-minute sweep. Best effort.
  void _release(String orderId) {
    unawaited(
      OrderService.instance.updateOrderStatus(orderId, 'cancelled').then<void>((_) {}, onError: (Object _) {}),
    );
  }

  /// Closed the sheet: nothing was charged, they can try again. Declined: say why.
  void _paymentStopped(StripeException e) {
    if (!mounted) return;
    setState(() => _collecting = false);
    if (CheckoutPayment.isCanceled(e)) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(CheckoutPayment.failureMessage(e))));
  }

  /// `BidCheckout`: confirm shipping, pay the rest, then the collect confirmation.
  Future<void> _onPayAndCollect() async {
    final shipping = _shipping;
    if (shipping == null || _collecting) return;
    setState(() => _collecting = true);
    try {
      final fields = shipping.orderFields;
      final result = await BidService.instance.auctionCheckout(
        item.id,
        addressId: shipping.address.id,
        quoteId: fields['quoteId'] as String?,
        shippingMethod: fields['shippingMethod'] as String?,
      );
      if (result.balanceDueCents > 0) await BidService.instance.payBalance(result.order.id);
      final order = await OrderService.instance.getOrder(result.order.id);
      if (!mounted) return;
      Navigator.pop(context);
      await CollectOrderConfirmationSheet.show(context, order: order, item: item);
    } on StripeException catch (e) {
      _paymentStopped(e);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _collecting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _collecting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not finish checkout. Please try again.')),
      );
    }
  }

  /// Fixed price: the server prices and reserves the piece (`collect`), makes the
  /// PaymentIntent, the buyer pays it with the method they chose (Apple Pay, Google Pay or a
  /// card, all through Stripe), and the app waits for Stripe's webhook to mark the order paid
  /// before showing the confirmation. The app never marks anything paid itself.
  Future<void> _onCollect() async {
    final shipping = _shipping;
    if (shipping == null || _collecting) return;
    final payments = CheckoutPayment.instance;
    setState(() => _collecting = true);
    try {
      if (!payments.available && !kDebugMode) {
        throw ApiException("Payments aren't available in this version of the app.");
      }
      final fields = shipping.orderFields;
      final order = await OrderService.instance.collect(
        item.id,
        addressId: shipping.address.id,
        quoteId: fields['quoteId'] as String?,
        shippingMethod: fields['shippingMethod'] as String?,
      );

      final Order done;
      if (!payments.available) {
        // Debug build without a Stripe key: the server's development confirm (a server with
        // Stripe only reports the status; it never marks the order paid from here).
        done = await OrderService.instance.confirm(order.id);
      } else {
        final intent = await OrderService.instance.createPaymentIntent(order.id);
        await payments.pay(
          clientSecret: intent.clientSecret,
          method: _payment ?? CollectPaymentMethod.card,
          amountCents: intent.amountCents,
        );
        // Stripe accepted the payment; the order turns paid when its webhook lands.
        await OrderService.instance.waitForPayment(order.id);
        done = await OrderService.instance.getOrder(order.id);
      }
      if (!mounted) return;
      Navigator.pop(context);
      await CollectOrderConfirmationSheet.show(context, order: done, item: item);
    } on StripeException catch (e) {
      _paymentStopped(e);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _collecting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _collecting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not complete checkout. Please try again.')),
      );
    }
  }

  /// `BuyCheckoutEmpty`: the piece, the order summary, the wallet's own button and Pay
  /// another way.
  Widget _buildWalletStage(BuildContext context) {
    final mq = MediaQuery.of(context);
    final safeBottom = mq.viewPadding.bottom;
    final c = context.studio;
    final wallet = _wallet;
    final shipping = _shipping;
    return SizedBox(
      height: mq.size.height * StudioSize.sheetMaxHeightFactor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          const Center(child: StudioSheetGrabber()),
          _Header(title: 'Checkout', onClose: () => Navigator.pop(context)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              children: [
                _PieceSummary(
                  imageUrl: _imageUrl,
                  title: item.title,
                  artistName: item.displayName,
                  priceDisplay: item.priceCents == null ? null : formatMoney(item.priceCents!),
                ),
                const SizedBox(height: 18),
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
                  child: const SizedBox(width: double.infinity, height: 18),
                ),
                _OrderSummary(
                  artwork: _cents(_artworkCents),
                  shipping: shipping == null ? null : _cents(shipping.quote?.shippingCents ?? _shippingCents),
                  insurance: shipping?.insuranceCents == null ? null : _cents(shipping!.insuranceCents!),
                  tax: shipping == null ? null : _cents(_taxCents),
                  total: shipping == null ? null : _cents(_totalCents),
                  emptyNote: 'Shipping and tax are added once you choose an address.',
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              safeBottom > 0 ? safeBottom : StudioSize.noInsetBottomPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SalesFinalLine(),
                if (_walletStatus != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _walletStatus!,
                    key: const Key('wallet-status'),
                    textAlign: TextAlign.center,
                    style: StudioType.caption12(color: c.textSecondary),
                  ),
                ],
                const SizedBox(height: 12),
                CheckoutPayButton(
                  label: 'Collect this piece',
                  method: wallet?.method,
                  walletType: wallet == null || wallet.ready ? PlatformButtonType.buy : PlatformButtonType.setUp,
                  loading: _walletChecking || _walletBusy,
                  onPressed: wallet == null ? null : (wallet.ready ? _buyWithWallet : _setUpWallet),
                  onShippingContactSelected: _onSheetContact,
                ),
                const SizedBox(height: 10),
                StudioButton(
                  label: 'Pay another way',
                  variant: StudioButtonVariant.outline,
                  height: StudioSize.buttonPrimaryTall,
                  onPressed: _walletBusy ? null : _payAnotherWay,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_walletStage) return _buildWalletStage(context);
    final c = context.studio;
    final mq = MediaQuery.of(context);
    final safeBottom = mq.viewPadding.bottom;
    final shipping = _shipping;
    final address = shipping?.address;
    final place = address == null
        ? ''
        : [address.city, address.state].where((part) => part.trim().isNotEmpty).join(', ');

    return SizedBox(
      // As tall as a sheet may be (`HandoffSizes`: ≤ 90 %), so the button stays pinned.
      height: mq.size.height * StudioSize.sheetMaxHeightFactor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          const Center(child: StudioSheetGrabber()),
          _Header(
            title: _cameFromWallet ? 'Pay another way' : 'Checkout',
            onClose: () => Navigator.pop(context),
            onBack: _cameFromWallet ? _backToWallet : null,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              children: [
                _PieceSummary(
                  imageUrl: _imageUrl,
                  title: item.title,
                  artistName: _auction == null
                      ? item.displayName
                      : '${item.displayName} · won at auction',
                  priceDisplay: _auction != null
                      ? formatMoney(_artworkCents)
                      : item.priceCents == null
                      ? null
                      : formatMoney(item.priceCents!),
                ),
                if (_auction?.winnerDeadlineAt != null) ...[
                  const SizedBox(height: 18),
                  _TimeLeftBox(deadline: _auction!.winnerDeadlineAt!),
                ],
                const SizedBox(height: 18),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Column(
                    children: [
                      CheckoutNavRow(
                        label: 'Shipping',
                        value: shipping == null
                            ? null
                            : [
                                shipping.title,
                                place,
                              ].where((part) => part.trim().isNotEmpty).join(' · '),
                        placeholder: 'Add a delivery address',
                        onTap: _openShipping,
                      ),
                      CheckoutNavRow(
                        label: 'Payment',
                        value: _auction != null
                            ? _card?.label
                            : (_paymentsUnavailable ? null : _payment?.label),
                        placeholder: _paymentsUnavailable
                            ? "Payments aren't available in this version"
                            : (_cameFromWallet ? 'Add a card' : 'Add a payment method'),
                        onTap: _auction != null || _paymentsUnavailable ? null : _openPayment,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _OrderSummary(
                  artworkLabel: _auction != null ? 'Winning bid' : 'Artwork',
                  artwork: _cents(_artworkCents),
                  shipping: shipping == null
                      ? null
                      : _cents(shipping.quote?.shippingCents ?? _shippingCents),
                  insurance: shipping?.insuranceCents == null ? null : _cents(shipping!.insuranceCents!),
                  tax: shipping == null ? null : _cents(_taxCents),
                  total: shipping == null ? null : _cents(_totalCents),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              safeBottom > 0 ? safeBottom : StudioSize.noInsetBottomPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _SalesFinalLine(),
                const SizedBox(height: 8 + 4),
                if (_auction != null)
                  StudioButton(
                    label: 'Pay and collect',
                    height: StudioSize.buttonPrimaryTall,
                    loading: _collecting,
                    onPressed: shipping == null ? null : _onPayAndCollect,
                  )
                else
                  // Apple Pay or Google Pay chosen: the wallet's own button.
                  CheckoutPayButton(
                    label: 'Collect this piece',
                    method: _payment,
                    loading: _collecting,
                    onPressed: shipping == null || _paymentsUnavailable ? null : _onCollect,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Close (22 px, 44 target) on the left, "Checkout" 16/500 centred (`BuyCheckoutEmpty`); on
/// Pay another way reached from the wallet (`BuyCheckoutCard`), Back instead of Close.
class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onClose, this.onBack});

  final String title;
  final VoidCallback onClose;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Semantics(
              button: true,
              label: onBack != null ? 'Back' : 'Close',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: onBack ?? onClose,
                behavior: HitTestBehavior.opaque,
                child: SizedBox.square(
                  dimension: 44,
                  child: Center(
                    child: StudioIcon(
                      onBack != null ? StudioIcons.back : StudioIcons.close,
                      size: 24,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: StudioType.sans(16, weight: StudioType.medium, color: c.textPrimary),
              ),
            ),
            const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }
}

/// 64 × 85 thumbnail (radius 8), 14 gap, then title 16/500, artist 13 Graphite and price
/// 14, 3 apart.
class _PieceSummary extends StatelessWidget {
  const _PieceSummary({
    required this.imageUrl,
    required this.title,
    required this.artistName,
    required this.priceDisplay,
  });

  final String imageUrl;
  final String title;
  final String artistName;
  final String? priceDisplay;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(StudioRadius.small),
          child: SizedBox(width: 64, height: 85, child: FeedPicsumImage(url: imageUrl)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: StudioType.sans(16, weight: StudioType.medium, color: c.textPrimary),
              ),
              const SizedBox(height: 3),
              Text(artistName, style: StudioType.label13(color: c.textSecondary)),
              if (priceDisplay != null) ...[
                const SizedBox(height: 3),
                Text(priceDisplay!, style: StudioType.body14(color: c.textPrimary)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A checkout row (Shipping, Payment; `EvCheckout` Tickets, Sent to): label 13 Graphite over the value 15 (placeholder #A3A3A3 until
/// set), 16 px chevron, 18 above and below, 1 px Line under.
class CheckoutNavRow extends StatelessWidget {
  const CheckoutNavRow({
    super.key,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.onTap,
  });

  final String label;
  final String? value;
  final String placeholder;

  /// Null: shown only (the winner's card), no chevron.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final set = value != null && value!.isNotEmpty;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: StudioType.label13(color: c.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      set ? value! : placeholder,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: StudioType.sans(15, color: set ? c.textPrimary : c.textPlaceholder),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 12),
                StudioIcon(StudioIcons.chevronRight, size: 18, color: c.textTertiary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// "Order summary" 15/500, then Artwork, Shipping and Sales tax (14, label Graphite, 6 above
/// and below), a 1 px Line and Total 15/500. Until an address is set, Shipping, Sales tax and
/// Total show "–" in Mono with the line about shipping and tax under them. No buyer fee ever
/// (`HandoffPipeline`: buyers pay the price plus sales tax). Insurance shows on its own line
/// only when a Convelio quote carries it (FRONTEND_HANDOFF 8.3).
class _OrderSummary extends StatelessWidget {
  const _OrderSummary({
    this.artworkLabel = 'Artwork',
    required this.artwork,
    required this.shipping,
    this.insurance,
    required this.tax,
    required this.total,
    this.emptyNote = 'Shipping and tax are added once you enter an address.',
  });

  final String emptyNote;
  final String artworkLabel;
  final String artwork;
  final String? shipping;
  final String? insurance;
  final String? tax;
  final String? total;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    Widget line(String label, String? value, {bool strong = false}) {
      final style = strong
          ? StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary)
          : StudioType.body14(color: c.textPrimary);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(label, style: strong ? style : StudioType.body14(color: c.textSecondary)),
            const Spacer(),
            Text(
              value ?? '–',
              style: value == null
                  ? StudioType.mono(
                      strong ? 15 : 14,
                      weight: style.fontWeight!,
                      color: c.textPrimary,
                    )
                  : style,
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Order summary',
          style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        line(artworkLabel, artwork),
        line('Shipping', shipping),
        if (insurance != null) line('Insurance', insurance),
        line('Sales tax', tax),
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: line('Total', total, strong: true),
        ),
        if (shipping == null) ...[
          const SizedBox(height: 8),
          Text(emptyNote, style: StudioType.caption12(color: c.textSecondary)),
        ],
      ],
    );
  }
}

/// "All sales are final. See terms" (12 / 1.5, Graphite, the link in Ink), opening the
/// existing Terms page.
class _SalesFinalLine extends StatefulWidget {
  const _SalesFinalLine();

  @override
  State<_SalesFinalLine> createState() => _SalesFinalLineState();
}

class _SalesFinalLineState extends State<_SalesFinalLine> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = () => Navigator.of(context).pushNamed('/terms');

  @override
  void dispose() {
    _terms.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final style = StudioType.caption12(height: 1.5, color: c.textSecondary);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          const TextSpan(text: 'All sales are final. '),
          TextSpan(
            text: 'See terms',
            recognizer: _terms,
            style: style.copyWith(
              color: c.textPrimary,
              decoration: TextDecoration.underline,
              decorationColor: c.textPrimary,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

/// `BidCheckout`: Surface box, radius 12, 14 16 padding: "Time left to pay" 14 and the
/// Mono countdown.
class _TimeLeftBox extends StatelessWidget {
  const _TimeLeftBox({required this.deadline});

  final DateTime deadline;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(StudioRadius.button),
      ),
      child: Row(
        children: [
          Text('Time left to pay', style: StudioType.body14(color: c.textPrimary)),
          const Spacer(),
          Text(
            auctionCountdown(deadline, DateTime.now()),
            style: StudioType.mono(14, color: c.textPrimary),
          ),
        ],
      ),
    );
  }
}
