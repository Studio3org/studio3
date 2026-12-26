import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
  });

  /// The studio button's label ("Confirm and pay $50.00").
  final String label;
  final CollectPaymentMethod? method;
  final VoidCallback? onPressed;
  final bool loading;

  /// "Buy with" (art) or "Book with" (tickets) on the wallet button.
  final PlatformButtonType walletType;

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
        label: method.label,
        height: StudioSize.buttonPrimaryTall,
        onPressed: onPressed,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return SizedBox(
        height: StudioSize.buttonPrimaryTall,
        width: double.infinity,
        child: _GooglePayNativeButton(
          type: walletType,
          // Google: dark button on light backgrounds, light button on dark ones.
          appearance: dark ? PlatformButtonStyle.white : PlatformButtonStyle.black,
          // Pill, as in all of Google's button samples.
          borderRadius: StudioSize.buttonPrimaryTall ~/ 2,
          onPressed: onPressed,
        ),
      );
    }
    return SizedBox(
      height: StudioSize.buttonPrimaryTall,
      width: double.infinity,
      child: PlatformPayButton(
        type: walletType,
        appearance: dark ? PlatformButtonStyle.white : PlatformButtonStyle.black,
        borderRadius: 12,
        constraints: const BoxConstraints.tightFor(height: StudioSize.buttonPrimaryTall),
        onPressed: onPressed,
      ),
    );
  }
}

/// Google's own PayButton (Stripe's native `flutter.stripe/google_pay_button` view), shown
/// with full hybrid composition. Stripe's `GooglePayButton` embeds it as a texture, and the
/// PayButton is built twice and fades in, so the texture could freeze mid-fade: a doubled,
/// smeared "Pay" that Google's review rejected under its brand guidelines. Drawn directly,
/// the button is always Google's current frame.
class _GooglePayNativeButton extends StatefulWidget {
  const _GooglePayNativeButton({
    required this.type,
    required this.appearance,
    required this.borderRadius,
    required this.onPressed,
  });

  static const _viewType = 'flutter.stripe/google_pay_button';

  final PlatformButtonType type;
  final PlatformButtonStyle appearance;
  final int borderRadius;
  final VoidCallback onPressed;

  @override
  State<_GooglePayNativeButton> createState() => _GooglePayNativeButtonState();
}

class _GooglePayNativeButtonState extends State<_GooglePayNativeButton> {
  MethodChannel? _channel;

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final params = <String, dynamic>{
      'buttonType': 'pay',
      'type': widget.type.id.toDouble(),
      'appearance': widget.appearance.id.toDouble(),
      'borderRadius': widget.borderRadius.toDouble(),
    };
    return PlatformViewLink(
      viewType: _GooglePayNativeButton._viewType,
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
      ),
      onCreatePlatformView: (p) {
        _channel = MethodChannel('${_GooglePayNativeButton._viewType}/${p.id}')
          ..setMethodCallHandler((call) async {
            if (call.method == 'onPressed') widget.onPressed();
          });
        return PlatformViewsService.initExpensiveAndroidView(
          id: p.id,
          viewType: _GooglePayNativeButton._viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: params,
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => p.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener(p.onPlatformViewCreated)
          ..create();
      },
    );
  }
}
