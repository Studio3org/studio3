import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:studio3/models/collect_checkout.dart';
import 'package:studio3/services/checkout_payment.dart';

/// Stands in for Stripe in widget tests (`CheckoutPayment.debugDriver`): records what was
/// paid and how, and can act out a closed sheet or a declined payment.
class FakeStripe extends PaymentDriver {
  FakeStripe({this.walletAvailable = true});

  bool walletAvailable;

  /// What the next payment does: null pays, otherwise it's thrown.
  StripeException? nextError;

  final payments = <({CollectPaymentMethod method, String clientSecret, int? amountCents})>[];

  static StripeException canceled() => const StripeException(
    error: LocalizedErrorMessage(code: FailureCode.Canceled, localizedMessage: 'Canceled'),
  );

  static StripeException declined([String message = 'Your card was declined.']) => StripeException(
    error: LocalizedErrorMessage(code: FailureCode.Failed, localizedMessage: message),
  );

  Future<void> _record(CollectPaymentMethod method, String secret, int? cents) async {
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
    payments.add((method: method, clientSecret: secret, amountCents: cents));
  }

  @override
  Future<bool> walletSupported(CollectPaymentMethod wallet) async => walletAvailable;

  @override
  Future<void> applePay({required String clientSecret, required int amountCents}) =>
      _record(CollectPaymentMethod.applePay, clientSecret, amountCents);

  @override
  Future<void> googlePay({required String clientSecret}) =>
      _record(CollectPaymentMethod.gpay, clientSecret, null);

  @override
  Future<void> card({required String clientSecret}) =>
      _record(CollectPaymentMethod.card, clientSecret, null);
}
