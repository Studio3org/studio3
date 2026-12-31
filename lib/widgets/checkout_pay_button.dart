import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

import '../models/collect_checkout.dart';
import '../theme/studio_metrics.dart';
import 'studio/studio_button.dart';

/// The checkout's pay button. With Apple Pay or Google Pay chosen it is the wallet's own
/// button (Stripe's `PlatformPayButton`, drawn natively), as Apple's and Google's brand rules
/// require for starting a wallet payment; otherwise, and while paying, the studio button.
class CheckoutPayButton extends StatelessWidget {
  const CheckoutPayButton({
    super.key,
    required this.label,
    required this.method,
    required this.onPressed,
    this.loading = false,
    this.walletType = PlatformButtonType.buy,
    this.onShippingContactSelected,
  });

  /// The studio button's label ("Confirm and pay $50.00").
  final String label;
  final CollectPaymentMethod? method;
  final VoidCallback? onPressed;
  final bool loading;

  /// "Buy with" (art) or "Book with" (tickets) on the wallet button; `setUp` for "Set up
  /// Apple Pay" on an iPhone with no card in Wallet.
  final PlatformButtonType walletType;

  /// Apple Pay only: each delivery address the buyer picks in the sheet (city, state and ZIP
  /// until they pay), answered with `CheckoutPayment.updateWalletSheet`.
  final OnDidSetShippingContact? onShippingContactSelected;

  /// Tests only: draws the wallet button (the native one can't render in a widget test).
  @visibleForTesting
  static Widget Function(CollectPaymentMethod method, VoidCallback onPressed)? debugWalletBuilder;

  static bool get _inWidgetTest {
    if (kIsWeb) return false;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final method = this.method;
    final onPressed = this.onPressed;
    if (method == null || !method.isWallet || onPressed == null || loading) {
      return StudioButton(
        label: label,
        height: StudioSize.buttonPrimaryTall,
        loading: loading,
        onPressed: onPressed,
      );
    }
    final builder = debugWalletBuilder;
    if (builder != null) return builder(method, onPressed);
    if (_inWidgetTest) {
      return StudioButton(
        label: walletType == PlatformButtonType.setUp ? 'Set up ${method.label}' : method.label,
        height: StudioSize.buttonPrimaryTall,
        onPressed: onPressed,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      height: StudioSize.buttonPrimaryTall,
      width: double.infinity,
      child: PlatformPayButton(
        type: walletType,
        appearance: dark ? PlatformButtonStyle.white : PlatformButtonStyle.black,
        borderRadius: 12,
        constraints: const BoxConstraints.tightFor(height: StudioSize.buttonPrimaryTall),
        onPressed: onPressed,
        onShippingContactSelected: onShippingContactSelected,
      ),
    );
  }
}
