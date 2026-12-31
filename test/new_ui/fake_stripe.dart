import 'dart:async';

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

  // Wallet first (`BuyCheckoutEmpty`).

  /// The addresses the buyer picks in the Apple Pay sheet, in order (each sent redacted, as
  /// Apple does), then the one paid with in full. Null: they close the sheet.
  List<PlatformPayShippingContact> sheetAddresses = const [];
  PlatformPayShippingContact? paidContact;

  /// What the sheets showed: the first summary, then every update.
  final sheetSummaries = <List<WalletLine>>[];
  final sheetErrors = <String?>[];
  final walletOpened = <({CollectPaymentMethod wallet, int amountCents})>[];
  final paidWith = <({String clientSecret, String paymentMethodId})>[];
  int setupOpened = 0;

  @override
  Future<WalletPaymentMethod> walletPaymentMethod({
    required CollectPaymentMethod wallet,
    required List<WalletLine> lines,
    required int amountCents,
    FutureOr<void> Function(PlatformPayShippingContact contact)? onShippingContact,
  }) async {
    walletOpened.add((wallet: wallet, amountCents: amountCents));
    sheetSummaries.add(lines);
    for (final contact in sheetAddresses) {
      await onShippingContact?.call(contact);
    }
    final contact = paidContact;
    if (contact == null) throw canceled();
    return WalletPaymentMethod(id: 'pm_wallet', contact: contact);
  }

  @override
  Future<void> updateWalletSheet(List<WalletLine> lines, {String? cannotShip}) async {
    sheetSummaries.add(lines);
    sheetErrors.add(cannotShip);
  }

  @override
  Future<void> payWith({required String clientSecret, required String paymentMethodId}) async {
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
    paidWith.add((clientSecret: clientSecret, paymentMethodId: paymentMethodId));
  }

  @override
  Future<void> openWalletSetup() async => setupOpened++;

  /// An Apple Pay contact: [street] only in the full one, as Apple redacts before payment.
  static PlatformPayShippingContact contact({
    String? street = '4521 Lovers Ln',
    String city = 'Dallas',
    String state = 'TX',
    String zip = '75225',
    String country = 'US',
    String? given = 'Jordan',
    String? family = 'Lee',
    String? phone = '(214) 555-0100',
    String? email = 'jordan@email.com',
  }) => PlatformPayShippingContact(
    name: ApplePayContactName(givenName: given, familyName: family),
    postalAddress: ApplePayPostalAddress(
      street: street,
      city: city,
      state: state,
      postalCode: zip,
      isoCountryCode: country,
    ),
    phoneNumber: phone,
    emailAddress: email,
  );
}
