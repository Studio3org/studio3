import 'package:apple_maps_flutter/apple_maps_flutter.dart' as apple;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as gmaps;

import '../studio/studio.dart';

/// Whether this phone can draw the venue map (testing fix #29, decision #29): Apple Maps on
/// iPhone (no key), Google Maps on Android once a key is in the build (`MAPS_API_KEY` in
/// `android/local.properties`, never committed). Anywhere else, or on Android without a key,
/// the event page shows the address alone rather than a blank map.
abstract final class VenueMapSupport {
  static const MethodChannel _channel = MethodChannel('studio3/maps');
  static Future<bool>? _android;

  /// Test hook: overrides the platform check.
  @visibleForTesting
  static bool? debugAvailable;

  /// Test hook: forgets the Android answer.
  @visibleForTesting
  static void debugReset() => _android = null;

  static Future<bool> available() {
    if (debugAvailable case final value?) return SynchronousFuture(value);
    if (kIsWeb) return SynchronousFuture(false);
    if (defaultTargetPlatform == TargetPlatform.iOS) return SynchronousFuture(true);
    if (defaultTargetPlatform != TargetPlatform.android) return SynchronousFuture(false);
    // The manifest's key is fixed for the life of the app: ask once.
    return _android ??= _channel
        .invokeMethod<bool>('hasGoogleMapsKey')
        .then((has) => has ?? false)
        .catchError((Object _) => false);
  }
}

/// The venue's live map on the event page (`EvDetail`, testing fix #29): 180 tall, radius 14,
/// centred on the pin with the board's Ink dot over the middle. It doesn't pan or zoom here
/// (it would fight the page's scroll); a tap opens directions in the phone's maps app.
/// Draws nothing where [VenueMapSupport] says no map, so the address stands alone.
class EventVenueMap extends StatefulWidget {
  const EventVenueMap({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.onTap,
    this.venue = '',
  });

  static const double height = 180;

  /// Street level: the block and the streets around it.
  static const double zoom = 15;

  final double latitude;
  final double longitude;
  final VoidCallback onTap;

  /// For the screen reader: "Map of Cedars Union. Opens directions."
  final String venue;

  /// Test hook: what draws the map in place of the platform view (which doesn't run in
  /// widget tests).
  @visibleForTesting
  static Widget Function(BuildContext context, double latitude, double longitude)? debugMapBuilder;

  @override
  State<EventVenueMap> createState() => _EventVenueMapState();
}

class _EventVenueMapState extends State<EventVenueMap> {
  late final Future<bool> _available = VenueMapSupport.available();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _available,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return _card(context);
      },
    );
  }

  Widget _card(BuildContext context) {
    final c = context.studio;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final venue = widget.venue.trim();
    final map = EventVenueMap.debugMapBuilder?.call(context, widget.latitude, widget.longitude) ??
        (defaultTargetPlatform == TargetPlatform.iOS
            ? _AppleVenueMap(latitude: widget.latitude, longitude: widget.longitude)
            : _GoogleVenueMap(latitude: widget.latitude, longitude: widget.longitude, dark: dark));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: venue.isEmpty ? 'Map of the venue' : 'Map of $venue',
        hint: 'Opens directions',
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('event-venue-map'),
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(StudioRadius.panel),
            child: SizedBox(
              height: EventVenueMap.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The ground while the tiles load.
                  ColoredBox(color: dark ? const Color(0xFF242422) : const Color(0xFFEDEBE6)),
                  // Touches stay with the page: the map only shows where.
                  IgnorePointer(child: map),
                  Center(
                    child: IgnorePointer(
                      child: Container(
                        key: const Key('event-venue-pin'),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: c.textPrimary,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.background, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Apple Maps (iPhone): no key, follows the phone's light or dark look by itself.
class _AppleVenueMap extends StatelessWidget {
  const _AppleVenueMap({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  @override
  Widget build(BuildContext context) {
    return apple.AppleMap(
      initialCameraPosition: apple.CameraPosition(
        target: apple.LatLng(latitude, longitude),
        zoom: EventVenueMap.zoom,
      ),
      compassEnabled: false,
      rotateGesturesEnabled: false,
      scrollGesturesEnabled: false,
      zoomGesturesEnabled: false,
      pitchGesturesEnabled: false,
      myLocationEnabled: false,
      myLocationButtonEnabled: false,
      insetsLayoutMarginsFromSafeArea: false,
    );
  }
}

/// Google Maps (Android) in lite mode: one still image of the map, cheap to draw in a list
/// and with nothing to pan. Built on the Android plugin alone (not `google_maps_flutter`), so
/// the iPhone app doesn't carry the Google Maps SDK it never uses.
class _GoogleVenueMap extends StatefulWidget {
  const _GoogleVenueMap({required this.latitude, required this.longitude, required this.dark});

  final double latitude;
  final double longitude;
  final bool dark;

  @override
  State<_GoogleVenueMap> createState() => _GoogleVenueMapState();
}

class _GoogleVenueMapState extends State<_GoogleVenueMap> {
  static int _nextId = 0;
  final int _id = _nextId++;

  @override
  void dispose() {
    gmaps.GoogleMapsFlutterPlatform.instance.dispose(mapId: _id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return gmaps.GoogleMapsFlutterPlatform.instance.buildViewWithConfiguration(
      _id,
      (id) => gmaps.GoogleMapsFlutterPlatform.instance.init(id),
      widgetConfiguration: gmaps.MapWidgetConfiguration(
        textDirection: Directionality.of(context),
        initialCameraPosition: gmaps.CameraPosition(
          target: gmaps.LatLng(widget.latitude, widget.longitude),
          zoom: EventVenueMap.zoom,
        ),
      ),
      mapConfiguration: gmaps.MapConfiguration(
        liteModeEnabled: true,
        mapToolbarEnabled: false,
        compassEnabled: false,
        zoomControlsEnabled: false,
        myLocationEnabled: false,
        myLocationButtonEnabled: false,
        rotateGesturesEnabled: false,
        scrollGesturesEnabled: false,
        tiltGesturesEnabled: false,
        zoomGesturesEnabled: false,
        indoorViewEnabled: false,
        trafficEnabled: false,
        buildingsEnabled: true,
        style: widget.dark ? _darkStyle : null,
      ),
    );
  }
}

/// A quiet dark map for the dark theme (Android; Apple Maps goes dark by itself).
const String _darkStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#242422"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#9A9A94"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#1A1A18"}]},
  {"featureType":"poi","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"visibility":"on"},{"color":"#26302A"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#34342F"}]},
  {"featureType":"road","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"transit","stylers":[{"visibility":"off"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#1C2226"}]}
]
''';
