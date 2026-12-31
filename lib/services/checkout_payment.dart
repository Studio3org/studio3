import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

import '../models/collect_checkout.dart';
import 'stripe_setup.dart';

/// Pays a PaymentIntent the server created, with the method the buyer picked: Apple Pay's own
/// sheet, Google Pay's own sheet, or Stripe's card form. Every route goes through Stripe.
///
/// Security: the app only ever confirms the server's PaymentIntent with its client secret.
/// The amount is the server's (the wallet sheets show the PaymentIntent's own amount), card
/// details go straight to Stripe/Apple/Google, and the order only counts as paid once Stripe's
/// signed webhook reaches the server, which the callers then wait for.
class CheckoutPayment {
  CheckoutPayment._();

  static final CheckoutPayment instance = CheckoutPayment._();

  /// Tests only: replaces the Stripe calls.
  @visibleForTesting
  static PaymentDriver? debugDriver;

  /// Tests only: pretend to be this platform.
  @visibleForTesting
  static TargetPlatform? debugPlatform;

  PaymentDriver get _driver => debugDriver ?? const StripePaymentDriver();

  TargetPlatform get _platform => debugPlatform ?? defaultTargetPlatform;

  /// Payments can be taken in this build (a Stripe publishable key is set).
  bool get available => debugDriver != null || StripeSetup.ready;

  /// The methods this phone can pay with, the wallet first: Apple Pay on an iPhone that has
  /// it set up, Google Pay on an Android phone that has it, and always a card. Empty when a
  /// store build has no Stripe key (checkout then says payments aren't available); a debug
  /// build without one offers the card and uses the server's development confirm.
  Future<List<CollectPaymentMethod>> methods() async {
    if (!available) return kDebugMode ? const [CollectPaymentMethod.card] : const [];
    final wallet = switch (_platform) {
      TargetPlatform.iOS when debugDriver != null || StripeSetup.applePayConfigured =>
        CollectPaymentMethod.applePay,
      TargetPlatform.android when debugDriver != null || StripeSetup.googlePayConfigured =>
        CollectPaymentMethod.gpay,
      _ => null,
    };
    if (wallet != null) {
      try {
        if (await _driver.walletSupported(wallet)) {
          return [wallet, CollectPaymentMethod.card];
        }
      } catch (_) {
        // Couldn't ask: offer the card only.
      }
    }
    return const [CollectPaymentMethod.card];
  }

  /// Confirms the PaymentIntent [clientSecret] with [method]. Returns normally once Stripe
  /// accepted the payment; throws [StripeException] when the buyer closed the sheet
  /// ([isCanceled]) or the payment was declined.
  Future<void> pay({
    required String clientSecret,
    required CollectPaymentMethod method,
    required int amountCents,
  }) {
    switch (method) {
      case CollectPaymentMethod.applePay:
        return _driver.applePay(clientSecret: clientSecret, amountCents: amountCents);
      case CollectPaymentMethod.gpay:
        return _driver.googlePay(clientSecret: clientSecret);
      case CollectPaymentMethod.card:
        return _driver.card(clientSecret: clientSecret);
    }
  }

  /// Checkout's wallet-first button (`BuyCheckoutEmpty`): Apple Pay on an iPhone, Google Pay
  /// on Android. [WalletOffer.ready] is false on an iPhone with no card in Wallet: the button is
  /// then Apple's "Set up Apple Pay" (never hidden). Null when the build or phone has no wallet
  /// (an Android phone without Google Pay), so checkout opens on Pay another way.
  Future<WalletOffer?> walletOffer() async {
    if (!available) return null;
    final wallet = switch (_platform) {
      TargetPlatform.iOS when debugDriver != null || StripeSetup.applePayConfigured =>
        CollectPaymentMethod.applePay,
      TargetPlatform.android when debugDriver != null || StripeSetup.googlePayConfigured =>
        CollectPaymentMethod.gpay,
      _ => null,
    };
    if (wallet == null) return null;
    bool supported;
    try {
      supported = await _driver.walletSupported(wallet);
    } catch (_) {
      supported = false;
    }
    if (supported) return WalletOffer(wallet, ready: true);
    return wallet == CollectPaymentMethod.applePay ? const WalletOffer(CollectPaymentMethod.applePay, ready: false) : null;
  }

  /// Opens the wallet's own sheet to pick a card and a delivery address, and returns the
  /// payment method Stripe made from it with the full address, or null if the buyer closed it.
  /// Nothing is charged here: checkout prices the order for that address, then [payWith].
  /// [lines] is the sheet's first summary (Apple Pay); [amountCents] what Google Pay shows.
  /// While the Apple Pay sheet is open, every address the buyer picks comes to the wallet
  /// button's `onShippingContactSelected` (in tests: [onShippingContact]), which answers with
  /// [updateWalletSheet].
  Future<WalletPaymentMethod?> walletPaymentMethod({
    required CollectPaymentMethod wallet,
    required List<WalletLine> lines,
    required int amountCents,
    FutureOr<void> Function(PlatformPayShippingContact contact)? onShippingContact,
  }) async {
    try {
      return await _driver.walletPaymentMethod(
        wallet: wallet,
        lines: lines,
        amountCents: amountCents,
        onShippingContact: onShippingContact,
      );
    } on StripeException catch (e) {
      if (isCanceled(e)) return null;
      rethrow;
    }
  }

  /// The Apple Pay sheet's new summary for the address just picked, or why it can't ship there.
  Future<void> updateWalletSheet(List<WalletLine> lines, {String? cannotShip}) =>
      _driver.updateWalletSheet(lines, cannotShip: cannotShip);

  /// Pays the server's PaymentIntent with the wallet's payment method.
  Future<void> payWith({required String clientSecret, required String paymentMethodId}) =>
      _driver.payWith(clientSecret: clientSecret, paymentMethodId: paymentMethodId);

  /// "Set up Apple Pay": Wallet's add-a-card screen.
  Future<void> openWalletSetup() => _driver.openWalletSetup();

  /// The buyer closed the sheet: nothing was charged.
  static bool isCanceled(StripeException e) => e.error.code == FailureCode.Canceled;

  /// A short message for a payment Stripe refused (declined card and the like).
  static String failureMessage(StripeException e) {
    final message = e.error.localizedMessage ?? e.error.message;
    if (message != null && message.trim().isNotEmpty) return message.trim();
    return "Your payment didn't go through. Please try again.";
  }
}

/// Checkout's wallet button: which wallet, and whether it can pay now or needs a card added.
class WalletOffer {
  const WalletOffer(this.method, {required this.ready});

  final CollectPaymentMethod method;
  final bool ready;
}

/// A line on the Apple Pay sheet: [pending] shows "Amount pending" for a figure only the
/// quote after payment can give (insurance, or shipping without an estimate).
class WalletLine {
  const WalletLine(this.label, this.cents, {this.pending = false});

  final String label;
  final int cents;
  final bool pending;
}

/// What the wallet's sheet gave back: Stripe's payment method and the delivery contact.
class WalletPaymentMethod {
  const WalletPaymentMethod({required this.id, this.contact});

  final String id;
  final PlatformPayShippingContact? contact;
}

/// The Stripe calls [CheckoutPayment] makes, so tests can stand in for them.
abstract class PaymentDriver {
  const PaymentDriver();

  Future<bool> walletSupported(CollectPaymentMethod wallet);
  Future<void> applePay({required String clientSecret, required int amountCents});
  Future<void> googlePay({required String clientSecret});
  Future<void> card({required String clientSecret});
  Future<WalletPaymentMethod> walletPaymentMethod({
    required CollectPaymentMethod wallet,
    required List<WalletLine> lines,
    required int amountCents,
    FutureOr<void> Function(PlatformPayShippingContact contact)? onShippingContact,
  });
  Future<void> updateWalletSheet(List<WalletLine> lines, {String? cannotShip});
  Future<void> payWith({required String clientSecret, required String paymentMethodId});
  Future<void> openWalletSetup();
}

/// The real thing: flutter_stripe.
class StripePaymentDriver extends PaymentDriver {
  const StripePaymentDriver();

  @override
  Future<bool> walletSupported(CollectPaymentMethod wallet) {
    if (wallet == CollectPaymentMethod.gpay) {
      return Stripe.instance.isPlatformPaySupported(
        googlePay: IsGooglePaySupportedParams(testEnv: StripeSetup.googlePayTestEnv),
      );
    }
    return Stripe.instance.isPlatformPaySupported();
  }

  @override
  Future<void> applePay({required String clientSecret, required int amountCents}) async {
    await Stripe.instance.confirmPlatformPayPaymentIntent(
      clientSecret: clientSecret,
      confirmParams: PlatformPayConfirmParams.applePay(
        applePay: ApplePayParams(
          merchantCountryCode: StripeSetup.merchantCountryCode,
          currencyCode: StripeSetup.currencyCode,
          // Apple requires the last line to name the business being paid.
          cartItems: [
            ApplePayCartSummaryItem.immediate(
              label: StripeSetup.merchantName,
              amount: _decimal(amountCents),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Future<void> googlePay({required String clientSecret}) async {
    await Stripe.instance.confirmPlatformPayPaymentIntent(
      clientSecret: clientSecret,
      confirmParams: PlatformPayConfirmParams.googlePay(
        googlePay: GooglePayParams(
          testEnv: StripeSetup.googlePayTestEnv,
          merchantName: StripeSetup.merchantName,
          merchantCountryCode: StripeSetup.merchantCountryCode,
          currencyCode: StripeSetup.currencyCode,
        ),
      ),
    );
  }

  @override
  Future<void> card({required String clientSecret}) async {
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: clientSecret,
        merchantDisplayName: StripeSetup.merchantName,
        returnURL: StripeSetup.returnUrl,
      ),
    );
    await Stripe.instance.presentPaymentSheet();
  }

  @override
  Future<WalletPaymentMethod> walletPaymentMethod({
    required CollectPaymentMethod wallet,
    required List<WalletLine> lines,
    required int amountCents,
    FutureOr<void> Function(PlatformPayShippingContact contact)? onShippingContact,
  }) async {
    // [onShippingContact] is for tests: on a phone the Apple Pay button delivers each address.
    final PlatformPayPaymentMethod result;
    if (wallet == CollectPaymentMethod.applePay) {
      result = await Stripe.instance.createPlatformPayPaymentMethod(
        params: PlatformPayPaymentMethodParams.applePay(
          applePayParams: ApplePayParams(
            merchantCountryCode: StripeSetup.merchantCountryCode,
            currencyCode: StripeSetup.currencyCode,
            cartItems: _items(lines),
            requiredShippingAddressFields: const [
              ApplePayContactFieldsType.postalAddress,
              ApplePayContactFieldsType.name,
              ApplePayContactFieldsType.phoneNumber,
              ApplePayContactFieldsType.emailAddress,
            ],
            shippingType: ApplePayShippingType.shipping,
          ),
        ),
      );
    } else {
      result = await Stripe.instance.createPlatformPayPaymentMethod(
        params: PlatformPayPaymentMethodParams.googlePay(
          googlePayParams: GooglePayParams(
            testEnv: StripeSetup.googlePayTestEnv,
            merchantName: StripeSetup.merchantName,
            merchantCountryCode: StripeSetup.merchantCountryCode,
            currencyCode: StripeSetup.currencyCode,
            isEmailRequired: true,
          ),
          googlePayPaymentMethodParams: GooglePayPaymentMethodParams(
            amount: amountCents,
            shippingAddressConfig: const GooglePayShippingAddressConfig(
              isRequired: true,
              isPhoneNumberRequired: true,
              allowedCountryCodes: ['US'],
            ),
          ),
        ),
      );
    }
    return WalletPaymentMethod(id: result.paymentMethod.id, contact: result.shippingContact);
  }

  @override
  Future<void> updateWalletSheet(List<WalletLine> lines, {String? cannotShip}) {
    return Stripe.instance.updatePlatformSheet(
      params: PlatformPaySheetUpdateParams.applePay(
        summaryItems: _items(lines),
        shippingMethods: const [],
        errors: cannotShip == null
            ? null
            : [ApplePaySheetError.unserviceableShippingAddress(message: cannotShip)],
      ),
    );
  }

  @override
  Future<void> payWith({required String clientSecret, required String paymentMethodId}) async {
    await Stripe.instance.confirmPayment(
      paymentIntentClientSecret: clientSecret,
      data: PaymentMethodParams.cardFromMethodId(
        paymentMethodData: PaymentMethodDataCardFromMethod(paymentMethodId: paymentMethodId),
      ),
    );
  }

  @override
  Future<void> openWalletSetup() => Stripe.instance.openApplePaySetup();

  /// The sheet's lines, then the total against "Studio 3" (Apple wants the business last).
  static List<ApplePayCartSummaryItem> _items(List<WalletLine> lines) {
    final total = lines.fold<int>(0, (sum, line) => sum + line.cents);
    final pending = lines.any((line) => line.pending);
    return [
      for (final line in lines)
        ApplePayCartSummaryItem.immediate(
          label: line.label,
          amount: _decimal(line.cents),
          isPending: line.pending,
        ),
      ApplePayCartSummaryItem.immediate(
        label: StripeSetup.merchantName,
        amount: _decimal(total),
        isPending: pending,
      ),
    ];
  }

  /// 410875 → "4108.75", the form Apple Pay's cart wants.
  static String _decimal(int cents) {
    final whole = cents ~/ 100;
    final part = (cents % 100).toString().padLeft(2, '0');
    return '$whole.$part';
  }
}
