import 'package:flutter/foundation.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/collect_checkout.dart';
import 'package:studio3/services/checkout_payment.dart';
import 'package:studio3/services/stripe_setup.dart';

import '../new_ui/fake_stripe.dart';

/// Which methods a phone is offered, and that each one pays through its own Stripe route
/// (docs/PAYMENTS_PLAN_2026-12-23.md, Step 4).
void main() {
  final payments = CheckoutPayment.instance;

  tearDown(() {
    CheckoutPayment.debugDriver = null;
    CheckoutPayment.debugPlatform = null;
    StripeSetup.debugReady = false;
    StripeSetup.debugMerchantIdentifier = null;
    StripeSetup.debugGooglePay = false;
  });

  group('methods', () {
    test('iPhone with Apple Pay set up: Apple Pay first, then a card', () async {
      CheckoutPayment.debugDriver = FakeStripe();
      CheckoutPayment.debugPlatform = TargetPlatform.iOS;
      expect(await payments.methods(), [CollectPaymentMethod.applePay, CollectPaymentMethod.card]);
    });

    test('Android with Google Pay: Google Pay first, then a card; never Apple Pay', () async {
      CheckoutPayment.debugDriver = FakeStripe();
      CheckoutPayment.debugPlatform = TargetPlatform.android;
      expect(await payments.methods(), [CollectPaymentMethod.gpay, CollectPaymentMethod.card]);
    });

    test('a phone with no wallet set up: a card only', () async {
      CheckoutPayment.debugDriver = FakeStripe(walletAvailable: false);
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
        CheckoutPayment.debugPlatform = platform;
        expect(await payments.methods(), [CollectPaymentMethod.card]);
      }
    });

    test('asking the wallet fails: a card only, no crash', () async {
      CheckoutPayment.debugDriver = _ThrowingWallet();
      CheckoutPayment.debugPlatform = TargetPlatform.iOS;
      expect(await payments.methods(), [CollectPaymentMethod.card]);
    });

    test('a build without the merchant id or the Google Pay switch: a card only', () async {
      StripeSetup.debugReady = true;
      CheckoutPayment.debugPlatform = TargetPlatform.iOS;
      expect(await payments.methods(), [CollectPaymentMethod.card]);
      CheckoutPayment.debugPlatform = TargetPlatform.android;
      expect(await payments.methods(), [CollectPaymentMethod.card]);
    });

    test('no Stripe key: a debug build offers the card (server dev confirm)', () async {
      expect(payments.available, isFalse);
      expect(await payments.methods(), kDebugMode ? [CollectPaymentMethod.card] : isEmpty);
    });
  });

  group('pay', () {
    test('each method goes to its own route, Apple Pay with the server amount', () async {
      final fake = FakeStripe();
      CheckoutPayment.debugDriver = fake;
      await payments.pay(
        clientSecret: 's1',
        method: CollectPaymentMethod.applePay,
        amountCents: 410875,
      );
      await payments.pay(clientSecret: 's2', method: CollectPaymentMethod.gpay, amountCents: 1);
      await payments.pay(clientSecret: 's3', method: CollectPaymentMethod.card, amountCents: 1);
      expect(fake.payments.map((p) => p.method), [
        CollectPaymentMethod.applePay,
        CollectPaymentMethod.gpay,
        CollectPaymentMethod.card,
      ]);
      expect(fake.payments.map((p) => p.clientSecret), ['s1', 's2', 's3']);
      expect(fake.payments.first.amountCents, 410875);
    });

    test('a closed sheet is a cancel, a decline carries its message', () async {
      final fake = FakeStripe()..nextError = FakeStripe.canceled();
      CheckoutPayment.debugDriver = fake;
      try {
        await payments.pay(clientSecret: 's', method: CollectPaymentMethod.card, amountCents: 1);
        fail('should throw');
      } on StripeException catch (e) {
        expect(CheckoutPayment.isCanceled(e), isTrue);
      }
      fake.nextError = FakeStripe.declined();
      try {
        await payments.pay(clientSecret: 's', method: CollectPaymentMethod.card, amountCents: 1);
        fail('should throw');
      } on StripeException catch (e) {
        expect(CheckoutPayment.isCanceled(e), isFalse);
        expect(CheckoutPayment.failureMessage(e), 'Your card was declined.');
      }
      expect(fake.payments, isEmpty);
    });

    test('a decline without a message gets a plain one', () {
      const e = StripeException(error: LocalizedErrorMessage(code: FailureCode.Failed));
      expect(
        CheckoutPayment.failureMessage(e),
        "Your payment didn't go through. Please try again.",
      );
    });
  });
}

class _ThrowingWallet extends FakeStripe {
  @override
  Future<bool> walletSupported(CollectPaymentMethod wallet) => throw Exception('no channel');
}
