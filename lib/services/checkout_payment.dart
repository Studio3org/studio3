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

  /// The buyer closed the sheet: nothing was charged.
  static bool isCanceled(StripeException e) => e.error.code == FailureCode.Canceled;

  /// A short message for a payment Stripe refused (declined card and the like).
  static String failureMessage(StripeException e) {
    final message = e.error.localizedMessage ?? e.error.message;
    if (message != null && message.trim().isNotEmpty) return message.trim();
    return "Your payment didn't go through. Please try again.";
  }
}

/// The Stripe calls [CheckoutPayment] makes, so tests can stand in for them.
abstract class PaymentDriver {
  const PaymentDriver();

  Future<bool> walletSupported(CollectPaymentMethod wallet);
  Future<void> applePay({required String clientSecret, required int amountCents});
  Future<void> googlePay({required String clientSecret});
  Future<void> card({required String clientSecret});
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

  /// 410875 → "4108.75", the form Apple Pay's cart wants.
  static String _decimal(int cents) {
    final whole = cents ~/ 100;
    final part = (cents % 100).toString().padLeft(2, '0');
    return '$whole.$part';
  }
}
