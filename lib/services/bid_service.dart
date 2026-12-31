import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auction.dart';
import '../models/collect_checkout.dart';
import '../models/order.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'cache_service.dart';
import 'stripe_setup.dart';

/// A card saved on the Stripe customer (`GET /api/payments/payment-methods`).
class SavedCard {
  const SavedCard({required this.id, required this.brand, required this.last4});

  final String id;
  final String brand;
  final String last4;

  /// "Visa ending 4242".
  String get label {
    final b = brand.isEmpty ? 'Card' : '${brand[0].toUpperCase()}${brand.substring(1)}';
    return '$b ending $last4';
  }

  factory SavedCard.fromJson(Map<String, dynamic> json) => SavedCard(
    id: json['id'] as String? ?? '',
    brand: json['brand'] as String? ?? '',
    last4: json['last4'] as String? ?? '',
  );
}

/// The auction-checkout order and what is still owed on it (the hammer price was already
/// charged when the auction closed).
class AuctionOrder {
  const AuctionOrder({required this.order, required this.balanceDueCents});

  final Order order;
  final int balanceDueCents;
}

/// Bidding (Flow 7) against the server's auction endpoints, plus the card Stripe saves for
/// it. Every call needs a signed-in, onboarded account.
class BidService {
  BidService._();
  static final BidService instance = BidService._();

  final _api = ApiClient.instance;

  /// Saved cards, newest first as the server lists them; empty when none.
  Future<List<SavedCard>> cards() async {
    final json = await _api.get('/api/payments/payment-methods', auth: true);
    final data = _api.extractData(json);
    final list = data is Map<String, dynamic> ? data['paymentMethods'] : null;
    return list is List
        ? list.whereType<Map<String, dynamic>>().map(SavedCard.fromJson).toList()
        : const [];
  }

  /// `BidVerify`: saves a card with Stripe's PaymentSheet on a SetupIntent (the bank checks
  /// it; nothing is charged or held), with Apple Pay and Google Pay when configured. Returns
  /// the saved card, or null when they closed the sheet.
  Future<SavedCard?> saveCard() async {
    if (!StripeSetup.ready) {
      throw ApiException('Card payments are not set up in this build yet.');
    }
    final json = await _api.post('/api/payments/setup-intent', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final secret = data['clientSecret'] as String?;
    if (secret == null || secret.isEmpty) throw ApiException('Could not start saving the card.');
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        setupIntentClientSecret: secret,
        customerId: data['customerId'] as String?,
        customerEphemeralKeySecret: data['ephemeralKeySecret'] as String?,
        merchantDisplayName: StripeSetup.merchantName,
        returnURL: StripeSetup.returnUrl,
        applePay: StripeSetup.applePay,
        googlePay: StripeSetup.googlePay,
      ),
    );
    try {
      await Stripe.instance.presentPaymentSheet();
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) return null;
      rethrow;
    }
    // The SetupIntent names the card just saved; the list adds its brand and last four.
    final intent = await Stripe.instance.retrieveSetupIntent(secret);
    final id = intent.paymentMethodId;
    if (id.isEmpty) throw ApiException("The card couldn't be saved. Try again.");
    try {
      final saved = await cards();
      final match = saved.where((c) => c.id == id).firstOrNull;
      if (match != null) return match;
    } catch (_) {}
    return SavedCard(id: id, brand: '', last4: '');
  }

  /// `BidVerify`'s wallet button: saves the card the buyer picks in Apple Pay or Google Pay on a
  /// SetupIntent (nothing is charged; the sheet shows no amount due), for the auction to charge
  /// if they win. Returns the saved card, or null when they closed the sheet.
  Future<SavedCard?> saveWalletCard(CollectPaymentMethod wallet) async {
    if (!StripeSetup.ready) {
      throw ApiException('Card payments are not set up in this build yet.');
    }
    final json = await _api.post('/api/payments/setup-intent', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final secret = data['clientSecret'] as String?;
    if (secret == null || secret.isEmpty) throw ApiException('Could not start saving the card.');
    final SetupIntent intent;
    try {
      intent = await Stripe.instance.confirmPlatformPaySetupIntent(
        clientSecret: secret,
        confirmParams: wallet == CollectPaymentMethod.applePay
            ? PlatformPayConfirmParams.applePay(
                applePay: ApplePayParams(
                  merchantCountryCode: StripeSetup.merchantCountryCode,
                  currencyCode: StripeSetup.currencyCode,
                  // Nothing is due now: the card is charged only if they win.
                  cartItems: const [
                    ApplePayCartSummaryItem.immediate(
                      label: '${StripeSetup.merchantName}, charged only if you win',
                      amount: '0.00',
                      isPending: true,
                    ),
                  ],
                ),
              )
            : PlatformPayConfirmParams.googlePay(
                googlePay: GooglePayParams(
                  testEnv: StripeSetup.googlePayTestEnv,
                  merchantName: StripeSetup.merchantName,
                  merchantCountryCode: StripeSetup.merchantCountryCode,
                  currencyCode: StripeSetup.currencyCode,
                  amount: 0,
                  label: 'Charged only if you win',
                ),
              ),
      );
    } on StripeException catch (e) {
      if (e.error.code == FailureCode.Canceled) return null;
      rethrow;
    }
    final id = intent.paymentMethodId;
    if (id.isEmpty) throw ApiException("The card couldn't be saved. Try again.");
    try {
      final saved = await cards();
      final match = saved.where((c) => c.id == id).firstOrNull;
      if (match != null) return match;
    } catch (_) {}
    return SavedCard(id: id, brand: '', last4: '');
  }

  /// Places a bid of [amountCents]. The server rejects one that is now too low (409) and
  /// says what the minimum is; the returned summary is the auction after the bid.
  Future<AuctionSummary> placeBid(
    String pieceId, {
    required int amountCents,
    required String paymentMethodId,
    String? addressId,
  }) async {
    final json = await _api.post(
      '/api/pieces/$pieceId/bids',
      // The Ship to address (FRONTEND_HANDOFF 7a.1), used to deliver without a checkout (7b).
      body: {'amountCents': amountCents, 'paymentMethodId': paymentMethodId, 'addressId': ?addressId},
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    await BidStore.instance.recordBid(pieceId, amountCents);
    await CacheService.instance.invalidate('piece.$pieceId');
    return AuctionSummary.maybeFrom(data) ??
        (throw ApiException('The bid went through but the auction could not be read.'));
  }

  /// `BidPaymentFailed`: re-authorises and charges the winning bid on [paymentMethodId].
  Future<AuctionSummary?> retryPayment(String pieceId, {required String paymentMethodId}) async {
    final json = await _api.post(
      '/api/pieces/$pieceId/auction/retry-payment',
      body: {'paymentMethodId': paymentMethodId},
      auth: true,
    );
    final data = _api.extractData(json);
    await CacheService.instance.invalidate('piece.$pieceId');
    return data is Map<String, dynamic> ? AuctionSummary.maybeFrom(data) : null;
  }

  /// `SecondChance` Accept and pay (FRONTEND_HANDOFF 7a.4): charges their saved card, or
  /// [paymentMethodId]. 402 when declined (the offer stays open), 404 no offer, 409 expired.
  Future<AuctionSummary?> acceptOffer(String pieceId, {String? paymentMethodId}) async {
    final json = await _api.post(
      '/api/pieces/$pieceId/auction/offer/accept',
      body: {'paymentMethodId': ?paymentMethodId},
      auth: true,
    );
    final data = _api.extractData(json);
    await CacheService.instance.invalidate('piece.$pieceId');
    return data is Map<String, dynamic> ? AuctionSummary.maybeFrom(data) : null;
  }

  /// No thanks: the offer passes to the next bidder.
  Future<void> declineOffer(String pieceId) async {
    await _api.post('/api/pieces/$pieceId/auction/offer/decline', auth: true);
    await CacheService.instance.invalidate('piece.$pieceId');
  }

  /// `BidCheckout`: the winner's shipping. The hammer price is already paid; what is left
  /// (shipping and tax) is [AuctionOrder.balanceDueCents]. With Convelio on, [quoteId] carries
  /// the shipping; [shippingMethod] is only the flat-tier fallback or `pickup` (8.3).
  Future<AuctionOrder> auctionCheckout(
    String pieceId, {
    required String addressId,
    String? shippingMethod,
    String? quoteId,
  }) async {
    final json = await _api.post(
      '/api/pieces/$pieceId/auction-checkout',
      body: {'addressId': addressId, 'quoteId': ?quoteId, 'shippingMethod': ?shippingMethod},
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    await CacheService.instance.invalidate('orders.mine');
    final order = Order.fromJson(data);
    final due = (data['balanceDueCents'] as num?)?.toInt() ?? order.totalCents;
    return AuctionOrder(order: order, balanceDueCents: due);
  }

  /// Pays what is still owed on [orderId] with Stripe's payment sheet. Debug builds
  /// without Stripe use the server's dev confirm, as the fixed-price checkout does.
  Future<void> payBalance(String orderId) async {
    if (!StripeSetup.ready) {
      if (kDebugMode) {
        await _api.post('/api/orders/$orderId/confirm', auth: true);
        return;
      }
      throw ApiException('Card payments are not set up in this build yet.');
    }
    final json = await _api.post('/api/orders/$orderId/create-payment-intent', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final secret = data['clientSecret'] as String?;
    if (secret == null) throw ApiException('Could not start the payment.');
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: secret,
        merchantDisplayName: StripeSetup.merchantName,
        returnURL: StripeSetup.returnUrl,
        applePay: StripeSetup.applePay,
        googlePay: StripeSetup.googlePay,
      ),
    );
    await Stripe.instance.presentPaymentSheet();
    await CacheService.instance.invalidate('orders.mine');
  }
}

/// What this phone remembers about the viewer's own bids. The server now sends the viewer's
/// own bid (`myTopBidCents`, `myBidStatus`; BACKEND_CHANGES B18), which comes first; this is the
/// fallback when it doesn't (signed out, offline from the cache, an older server).
class BidStore {
  BidStore._();
  static final BidStore instance = BidStore._();

  static const _bidsKey = 'bids.mine';
  static const _zipKey = 'bids.zip';

  Map<String, int>? _bids;
  String? _zip;

  @visibleForTesting
  void debugSet({Map<String, int> bids = const {}, String? zip}) {
    _bids = Map.of(bids);
    _zip = zip;
  }

  Future<void> _load() async {
    if (_bids != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_bidsKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      _bids = decoded is Map
          ? {for (final e in decoded.entries) '${e.key}': (e.value as num).toInt()}
          : {};
      _zip = prefs.getString(_zipKey);
    } catch (_) {
      _bids = {};
    }
  }

  /// The viewer's highest bid on [pieceId], if they have bid on it from this phone.
  Future<int?> topBid(String pieceId) async {
    await _load();
    return _bids![pieceId];
  }

  int? topBidNow(String pieceId) => _bids?[pieceId];

  Future<void> recordBid(String pieceId, int amountCents) async {
    await _load();
    final current = _bids![pieceId];
    if (current != null && current >= amountCents) return;
    _bids![pieceId] = amountCents;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_bidsKey, jsonEncode(_bids));
    } catch (_) {}
  }

  /// The ZIP from `BidVerify`, for the shipping estimate.
  Future<String?> zip() async {
    await _load();
    return _zip;
  }

  Future<void> saveZip(String zip) async {
    await _load();
    _zip = zip;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_zipKey, zip);
    } catch (_) {}
  }
}
