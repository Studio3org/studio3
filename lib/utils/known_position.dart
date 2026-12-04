import 'package:geolocator/geolocator.dart';

/// Where the phone last was, only when location is already allowed: the Events tab's Home
/// ranks events near you higher (BACKEND_CHANGES B47, testing fix #21).
///
/// Never asks for permission (Explore's Nearby row does that, when someone opens it) and never
/// waits for a fix: the last known position or nothing, so the tab is never held up. Kept for
/// the session once found.
abstract final class KnownPosition {
  static ({double lat, double lng})? _found;

  static Future<({double lat, double lng})?> get() async {
    final found = _found;
    if (found != null) return found;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse && permission != LocationPermission.always) {
        return null;
      }
      final last = await Geolocator.getLastKnownPosition().timeout(const Duration(milliseconds: 800));
      if (last == null) return null;
      return _found = (lat: last.latitude, lng: last.longitude);
    } catch (_) {
      // No location service, no plugin (web, tests) or too slow: Home without a distance.
      return null;
    }
  }
}
