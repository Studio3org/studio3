import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../config/app_link_config.dart';
import '../models/feed_preview_item.dart';
import '../widgets/piece_detail/detail_share.dart';
import '../widgets/studio/studio_toast.dart';

/// Every Share in the app opens the phone's own share screen (testing fix #20): the same
/// targets, Copy and AirDrop people already know, instead of the app's own sheet.
///
/// iPad shows that screen as a popover, which must point at something on screen: a zero or
/// missing rect throws there. It points at, in turn: an [origin] the caller passes; where the
/// finger last went down, if within the last few seconds (the Share button just tapped,
/// whichever widget drew it; [trackTaps] listens from `main`); else the widget whose context
/// is passed. Never a zero rect.
abstract final class SystemShare {
  static Offset? _lastTap;
  static DateTime? _lastTapAt;
  static bool _tracking = false;

  /// Listens to every pointer down, app-wide, without taking part in gestures.
  static void trackTaps() {
    if (_tracking) return;
    _tracking = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _lastTap = event.position;
      _lastTapAt = DateTime.now();
    }
  }

  @visibleForTesting
  static void debugReset() {
    _lastTap = null;
    _lastTapAt = null;
  }

  /// Where the finger last went down, if within the last few seconds; else null. For shares
  /// with no context to fall back on (QR images).
  static Rect? recentTap() {
    final tap = _lastTap;
    final at = _lastTapAt;
    if (tap == null || at == null || DateTime.now().difference(at) >= const Duration(seconds: 5)) {
      return null;
    }
    return Rect.fromCenter(center: tap, width: 2, height: 2);
  }

  static Rect originOf(BuildContext context) {
    final tap = recentTap();
    if (tap != null) return tap;
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize && !object.size.isEmpty && object.attached) {
      return object.localToGlobal(Offset.zero) & object.size;
    }
    final size = MediaQuery.maybeSizeOf(context) ?? const Size(2, 2);
    return Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
  }

  /// Shares [text] (its link last); a failure is a toast, never a crash.
  static Future<void> text(BuildContext context, String text, {Rect? origin}) async {
    try {
      await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: origin ?? originOf(context)));
    } catch (_) {
      if (context.mounted) showStudioToast(context, 'Could not open sharing', icon: null);
    }
  }

  /// A piece or a Scene, with its own link (the anchor as [text]).
  static Future<void> item(BuildContext context, FeedPreviewItem item, {Rect? origin}) =>
      text(context, buildPieceShareText(item), origin: origin);
}

/// An event: title · venue, when, then its share page (opens the app, or the event on the web).
String eventShareText(String title, String venue, String when, String id) => [
  [title, if (venue.trim().isNotEmpty) venue].join(' · '),
  if (when.trim().isNotEmpty) when,
  AppLinkConfig.eventUrl(id),
].join('\n');
