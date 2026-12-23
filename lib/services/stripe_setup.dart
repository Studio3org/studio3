import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

/// Stripe for every payment in the app: art orders, tickets, auction balances, and saving the
/// card a bidder bids with. Only the publishable key lives in the app (`STRIPE_PUBLISHABLE_KEY`
/// in `.env`); the server makes every PaymentIntent and SetupIntent and sets every amount.
///
/// The wallets go through Stripe too, and each has its own switch in `.env`:
/// - Apple Pay (iPhone): `STRIPE_MERCHANT_IDENTIFIER=merchant.co.studio-3`. The merchant id must
///   match the Apple Pay entitlement in `ios/Runner/Runner.entitlements` and the Apple Pay
///   certificate uploaded to Stripe.
/// - Google Pay (Android): `GOOGLE_PAY_ENABLED=true`, once Google has approved the app in the
///   Google Pay & Wallet Console. Debug builds use Google's test environment.
///
/// Setup steps: docs/PAYMENTS_PLAN_2026-12-23.md.
abstract final class StripeSetup {
  static bool _ready = false;
  static String? _merchantId;
  static bool _googlePay = false;

  /// Where Stripe returns to after a bank check (3-D Secure) or Link opens a browser:
  /// `studio3://stripe-redirect`. The app's link handling ignores it.
  static const urlScheme = 'studio3';
  static const returnUrl = '$urlScheme://stripe-redirect';

  /// The name on the Apple Pay and Google Pay sheets and Stripe's card form.
  static const merchantName = 'Studio 3';
  static const merchantCountryCode = 'US';
  static const currencyCode = 'USD';

  /// True once a publishable key was applied.
  static bool get ready => _ready;

  @visibleForTesting
  static set debugReady(bool value) => _ready = value;

  /// The Apple merchant id from `.env`, or null when Apple Pay is off.
  static String? get merchantIdentifier => _merchantId;

  @visibleForTesting
  static set debugMerchantIdentifier(String? value) => _merchantId = value;

  @visibleForTesting
  static set debugGooglePay(bool value) => _googlePay = value;

  /// Apple Pay is configured for this build (the device may still not support it).
  static bool get applePayConfigured => _ready && _merchantId != null;

  /// Google Pay is configured for this build (the device may still not support it).
  static bool get googlePayConfigured => _ready && _googlePay;

  /// Google's test environment outside release builds, production in store builds.
  static bool get googlePayTestEnv => !kReleaseMode;

  /// PaymentSheet's Apple Pay (saving a card to bid with, paying an auction balance).
  static PaymentSheetApplePay? get applePay => applePayConfigured
      ? const PaymentSheetApplePay(merchantCountryCode: merchantCountryCode)
      : null;

  /// PaymentSheet's Google Pay (saving a card to bid with, paying an auction balance).
  static PaymentSheetGooglePay? get googlePay => googlePayConfigured
      ? const PaymentSheetGooglePay(
          merchantCountryCode: merchantCountryCode,
          currencyCode: currencyCode,
          testEnv: !kReleaseMode,
        )
      : null;

  static Future<void> init() async {
    final key = dotenv.maybeGet('STRIPE_PUBLISHABLE_KEY')?.trim() ?? '';
    if (key.isEmpty) return;
    final merchant = dotenv.maybeGet('STRIPE_MERCHANT_IDENTIFIER')?.trim() ?? '';
    final googlePay = dotenv.maybeGet('GOOGLE_PAY_ENABLED')?.trim().toLowerCase() == 'true';
    try {
      Stripe.publishableKey = key;
      Stripe.urlScheme = urlScheme;
      if (merchant.isNotEmpty) {
        Stripe.merchantIdentifier = merchant;
        _merchantId = merchant;
      }
      _googlePay = googlePay;
      await Stripe.instance.applySettings();
      _ready = true;
    } catch (e) {
      debugPrint('Stripe unavailable: $e');
    }
  }
}
