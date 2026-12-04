import 'package:flutter/material.dart';

import '../../theme/studio_colors.dart';
import '../../theme/studio_type.dart';

/// Testing fix #11: on iPhone a number pad has no return key, and a multi-line field's
/// return adds a line, so nothing closes the keyboard. While a field inside [child] has focus
/// on iPhone, a bar with "Done" sits on top of the keyboard; Done only closes the keyboard.
/// Android keyboards have their own key for it (and the system back), so it shows only on iOS.
class StudioKeyboardDone extends StatefulWidget {
  const StudioKeyboardDone({super.key, required this.child, this.enabled = true});

  final Widget child;

  /// Off for fields whose keyboard has a Done key of its own.
  final bool enabled;

  /// The bar's height: fields keep this much more room under them when they scroll into view.
  static const double barHeight = 44;

  /// Whether a field with [keyboardType] and [maxLines] has no key that closes the keyboard.
  static bool needed({TextInputType? keyboardType, int? maxLines = 1}) {
    final index = keyboardType?.index;
    return index == TextInputType.number.index ||
        index == TextInputType.phone.index ||
        keyboardType == TextInputType.multiline ||
        maxLines != 1;
  }

  @override
  State<StudioKeyboardDone> createState() => _StudioKeyboardDoneState();
}

class _StudioKeyboardDoneState extends State<StudioKeyboardDone> {
  OverlayEntry? _bar;

  bool get _wanted => widget.enabled && Theme.of(context).platform == TargetPlatform.iOS;

  void _focusChanged(bool focused) {
    if (focused && _wanted) {
      _show();
    } else {
      _hide();
    }
  }

  void _show() {
    if (_bar != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _bar = OverlayEntry(builder: (context) => const _DoneBar());
    overlay.insert(_bar!);
  }

  void _hide() {
    _bar?.remove();
    _bar?.dispose();
    _bar = null;
  }

  @override
  void didUpdateWidget(StudioKeyboardDone old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) _hide();
  }

  @override
  void dispose() {
    _hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Not a stop of its own: it only hears when the field inside gains or loses focus.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _focusChanged,
      child: widget.child,
    );
  }
}

class _DoneBar extends StatelessWidget {
  const _DoneBar();

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard <= 0) return const SizedBox.shrink();
    final c = context.studio;
    return Positioned(
      left: 0,
      right: 0,
      bottom: keyboard,
      // Taps on the bar never reach the page under it.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            key: const ValueKey('keyboard-done-bar'),
            height: StudioKeyboardDone.barHeight,
            decoration: BoxDecoration(
              color: c.surface,
              border: Border(top: BorderSide(color: c.line)),
            ),
            alignment: Alignment.centerRight,
            child: Semantics(
              button: true,
              label: 'Done',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      'Done',
                      style: StudioType.sans(16, weight: StudioType.medium, color: c.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
