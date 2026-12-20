import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/main.dart' show MainShell;
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/screens/available_piece_detail_page.dart';
import 'package:studio3/screens/conversation_thread_page.dart';
import 'package:studio3/screens/event_detail_page.dart';
import 'package:studio3/screens/home_feed_page.dart';
import 'package:studio3/screens/reels_page.dart' show routeObserver;
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/piece_page_route.dart';
import 'package:studio3/screens/profile_page.dart';

import '../new_ui/golden_harness.dart';

/// Raw app screens for the store listings (graphics/README.md): the real shell and pages,
/// against a fake server, with original artwork drawn by tool/store_graphics/make_artwork.py.
/// Not part of the normal suite; run it on purpose:
///
///   STORE_SHOTS=1 flutter test --no-pub test/store_graphics/store_screens_test.dart
///
/// Writes PNGs into `build/store_graphics/raw/<device>/`, which
/// tool/store_graphics/compose.py turns into the listing images.

const _artDir = 'tool/store_graphics/art';
String _art(String name) => 'https://media.studio-3.co/store/$name.jpg';

/// Device screens to render: logical size and pixel ratio.
const _devices = {
  // top / bottom: the status bar and home bar the device keeps clear.
  'phone': (w: 393.0, h: 852.0, dpr: 3.0, top: 54.0, bottom: 34.0), // iPhone 16 / 15 Pro: 1179 × 2556
  'ipad': (w: 1032.0, h: 1376.0, dpr: 2.0, top: 24.0, bottom: 20.0), // iPad Pro 13": 2064 × 2752
  'tablet': (w: 800.0, h: 1280.0, dpr: 2.0, top: 28.0, bottom: 24.0), // Android 10" tablet: 1600 × 2560
};

// --- the people and the work ---------------------------------------------------------------

const _people = {
  'amara': ('Amara Osei', 'avatar_amara'),
  'kofi': ('Kofi Mensah', 'avatar_kofi'),
  'lena': ('Lena Park', 'avatar_ama'),
  'esi': ('Esi Owusu', 'avatar_esi'),
  'mateo': ('Mateo Ruiz', 'avatar_yaw'),
  'nana': ('Nana Adjei', 'avatar_nana'),
  'jordanlee': ('Jordan Lee', 'avatar_jordan'),
};

Map<String, dynamic> _person(String u) => {
  'username': u,
  'name': _people[u]!.$1,
  'profilePhotoUrl': _art(_people[u]!.$2),
};

/// id, title, art, artist, medium, price (dollars, null = not for sale), ratio, year, size.
const _works = [
  ('p1', 'Bodies in Color', 'bodies_in_color', 'amara', 'Oil', 3500, '3:4', 2025, '24 × 36 in'),
  ('p2', 'Harmattan', 'harmattan', 'kofi', 'Acrylic', 1800, '3:4', 2025, '30 × 40 in'),
  ('p3', 'Red Earth', 'red_earth', 'kofi', 'Oil', 2400, '4:3', 2024, '40 × 30 in'),
  ('p4', 'Salt Road', 'salt_road', 'esi', 'Ink on paper', 650, '4:5', 2025, '16 × 20 in'),
  ('p5', 'Tide Table', 'tide_table', 'lena', 'Acrylic on panel', 1200, '1:1', 2025, '24 × 24 in'),
  ('p6', 'Lagos After Rain', 'lagos_after_rain', 'mateo', 'Photography', 420, '3:4', 2024, '18 × 24 in'),
  ('p7', 'Indigo Study', 'indigo_study', 'nana', 'Gouache', 900, '4:5', 2025, '16 × 20 in'),
  ('p8', 'Morning Field', 'morning_field', 'amara', 'Oil', 2200, '3:4', 2025, '24 × 32 in'),
  ('p9', 'Kente Memory', 'kente_memory', 'nana', 'Acrylic', 1500, '1:1', 2025, '30 × 30 in'),
  ('p10', 'Blue Hour', 'blue_hour', 'lena', 'Oil', null, '3:4', 2024, '18 × 24 in'),
  ('p11', 'Small Fires', 'small_fires', 'esi', 'Mixed media', 780, '1:1', 2025, '20 × 20 in'),
  ('p12', 'Still Water', 'still_water', 'mateo', 'Photography', 380, '4:3', 2025, '24 × 18 in'),
  ('p13', 'Garden Wall', 'garden_wall', 'kofi', 'Acrylic', 1300, '3:4', 2025, '24 × 32 in'),
  ('p14', 'Night Market', 'night_market', 'esi', 'Ink and watercolour', 540, '1:1', 2024, '16 × 16 in'),
  ('p15', 'Copper Line', 'copper_line', 'amara', 'Oil', 2900, '4:5', 2025, '32 × 40 in'),
  ('p16', 'Weekend Studio', 'weekend_studio', 'lena', 'Acrylic', 1100, '3:4', 2025, '18 × 24 in'),
];

const _stories = {
  'p1': 'Started this one trying to paint skin as light rather than surface. The teal came first. '
      "I wasn't really planning it, but once it was there everything else had to answer to it.",
};

Map<String, dynamic> _piece(int i) {
  final w = _works[i];
  final forSale = w.$6 != null;
  return {
    'type': 'piece',
    'id': w.$1,
    'title': w.$2,
    'mediaUrl': _art(w.$3),
    'images': [_art(w.$3)],
    'mediaAspectRatio': w.$7,
    'medium': w.$5,
    'mediums': [w.$5],
    'yearCreated': w.$8,
    'dimensions': w.$9,
    'status': forSale ? 'live' : 'sold',
    'isForSale': forSale,
    'listingState': forSale ? 'available' : 'collected',
    'priceCents': forSale ? w.$6! * 100 : null,
    'likeCount': 40 + i * 17 % 90,
    'commentCount': 3 + i % 6,
    'caption': _stories[w.$1] ?? '',
    'location': 'Dallas, TX',
    'author': {..._person(w.$4), 'isFollowing': w.$4 == 'amara'},
  };
}

Map<String, dynamic> _pieceDetail(int i) => {
  ..._piece(i),
  'materials': ['Oil paint', 'Linen canvas', 'Palette knife'],
  'styleTags': ['Figurative', 'Portrait'],
  'framingMounting': 'Unframed',
  'handlingNotes': 'Ships in a custom crate',
  'signed': true,
  'series': {'id': 's1', 'name': 'Bodies in Color', 'pieceCount': 6},
};

DateTime get _showStart {
  final d = DateTime.now().add(const Duration(days: 6));
  return DateTime(d.year, d.month, d.day, 19);
}

Map<String, dynamic> _event(String id, String title, int days, String venue, String cover, {int price = 1500}) {
  final start = DateTime.now().add(Duration(days: days));
  final s = DateTime(start.year, start.month, start.day, 19);
  return {
    'id': id,
    'title': title,
    'startsAt': s.toIso8601String(),
    'endsAt': s.add(const Duration(hours: 3)).toIso8601String(),
    'status': 'published',
    'category': 'exhibition',
    'coverMediaUrl': _art(cover),
    'venueName': venue,
    'address': '1414 Dragon St, Dallas, TX 75207',
    'city': 'Dallas',
    'hostUsername': 'amara',
    'hostName': 'Amara Osei',
    'hostAvatarUrl': _art('avatar_amara'),
    'isFree': price == 0,
    'capacity': 120,
    'rsvpCount': 86,
    'spotsLeft': 34,
    'saveCount': 52,
    'ticketCount': 86,
  };
}

Map<String, dynamic> _eventDetail() => {
  ..._event('ev1', 'Open Studio Night', 6, 'The Annex Gallery', 'event_cover'),
  'startsAt': _showStart.toIso8601String(),
  'endsAt': _showStart.add(const Duration(hours: 3)).toIso8601String(),
  'description': 'Six Dallas artists open their studios for one night: new paintings, ink and '
      'photography, with the artists on hand to talk about the work. Every piece on the wall can be '
      'collected in the app.',
  'hostIsFollowing': true,
  'artists': [for (final u in ['amara', 'kofi', 'esi', 'lena', 'mateo', 'nana']) _person(u)],
  'ticketTypes': [
    {'id': 't1', 'name': 'General admission', 'priceCents': 1500, 'left': 34, 'onSale': true, 'includes': 'Entry and a drink'},
  ],
  'lineup': [
    for (final i in [0, 1, 4, 6])
      {
        'id': 'l$i',
        'pieceId': _works[i].$1,
        'mode': 'for_sale',
        'priceCents': _works[i].$6! * 100,
        'title': _works[i].$2,
        'mediaUrl': _art(_works[i].$3),
        'artistUsername': _works[i].$4,
        'artistName': _people[_works[i].$4]!.$1,
        'medium': _works[i].$5,
        'yearCreated': _works[i].$8,
      },
  ],
  'refundPolicy': 'until_24h',
  'ageLimit': 'all',
};

Map<String, dynamic> _message(String id, String from, String body, int minutesAgo) => {
  'id': id,
  'body': body,
  'sender': _person(from),
  'createdAt': DateTime.now().toUtc().subtract(Duration(minutes: minutesAgo)).toIso8601String(),
};

class _Server implements HttpClientAdapter {
  final unknown = <String>{};

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<List<int>>? s, Future<void>? c) async {
    final path = o.uri.path;
    Object? data = {'items': <Object>[], 'nextCursor': null};
    final all = [for (var i = 0; i < _works.length; i++) _piece(i)];
    switch ('${o.method} $path') {
      case 'GET /api/user/me':
        data = {
          ..._person('jordanlee'),
          'email': 'jordan@example.com',
          'bio': 'Collecting work from artists I meet.',
          'profileVisibility': 'public',
          'followersCount': 48,
          'followingCount': 112,
          'onboardingComplete': true,
          'role': 'collector',
        };
      case 'GET /api/feed/for-you':
        data = {'items': [for (final i in [0, 5, 4, 1, 6, 2, 8, 3]) all[i]], 'nextCursor': null};
      case 'GET /api/feed/explore':
        data = {
          'items': [for (final i in [1, 4, 0, 5, 8, 3, 6, 10, 2, 7, 12, 13, 9, 11, 14, 15]) all[i]],
          'nextCursor': null,
          'upcomingShows': [_event('ev1', 'Open Studio Night', 6, 'The Annex Gallery', 'event_cover')],
        };
      case 'GET /api/events/browse':
        data = {
          'today': <Object>[],
          'following': [_event('ev1', 'Open Studio Night', 6, 'The Annex Gallery', 'event_cover')],
          'upcoming': [
            _event('ev2', 'New Ink: Works on Paper', 9, 'Paper Room', 'salt_road', price: 0),
            _event('ev3', 'Colour Fields', 13, 'Hall Street Studios', 'harmattan', price: 2000),
            _event('ev4', 'After Dark Photo Walk', 16, 'Deep Ellum', 'lagos_after_rain', price: 0),
          ],
          'categories': <Object>[],
        };
      case 'GET /api/events/ev1':
        data = _eventDetail();
      case 'GET /api/events/ev1/ticket-types':
        data = {'ticketTypes': _eventDetail()['ticketTypes']};
      case 'GET /api/pieces/p1':
        data = _pieceDetail(0);
      case 'GET /api/user/amara':
        data = {
          ..._person('amara'),
          'bio': 'Painter. Skin, light and colour. Studio in the Design District, Dallas.',
          'location': 'Dallas, TX',
          'profileVisibility': 'public',
          'followersCount': 2480,
          'followingCount': 312,
          'piecesCount': 24,
          'isFollowing': true,
          'isSeller': true,
          'sellerEnabled': true,
          'role': 'artist',
          'coverPhotoUrl': _art('red_earth'),
          'collectedCount': 31,
          'savesCount': 640,
          'profileMediums': ['Oil', 'Painting'],
          'upcomingEvent': _event('ev1', 'Open Studio Night', 6, 'The Annex Gallery', 'event_cover'),
        };
      case 'GET /api/users/amara/series':
        data = [
          {
            'id': 's1',
            'name': 'Bodies in Color',
            'pieceCount': 6,
            'previewPieces': [
              for (final n in ['bodies_in_color', 'copper_line', 'small_fires']) {'id': n, 'mediaUrl': _art(n)},
            ],
          },
          {
            'id': 's2',
            'name': 'Fields',
            'pieceCount': 4,
            'previewPieces': [
              for (final n in ['morning_field', 'harmattan', 'red_earth']) {'id': n, 'mediaUrl': _art(n)},
            ],
          },
        ];
      case 'GET /api/users/amara/pieces':
        data = [
          for (final i in [0, 7, 14, 15, 1, 4, 6, 8, 3, 10]) {..._piece(i), 'author': _person('amara')},
        ];
      case 'GET /api/conversations/c1':
        data = {
          'id': 'c1',
          'status': 'open',
          'otherParty': {'id': 'u-amara', ..._person('amara')},
          'piece': {'id': 'p1', 'title': 'Bodies in Color', 'imageUrl': _art('bodies_in_color'), 'priceCents': 350000, 'artistUsername': 'amara'},
          'messages': [
            _message('m5', 'jordanlee', 'Perfect, see you there!', 35),
            _message('m4', 'amara', "Of course. It'll be on the wall at Open Studio Night on Saturday. Come by and I'll walk you through it.", 37),
            _message('m3', 'jordanlee', 'Could I see it in person before I collect it?', 41),
            _message('m2', 'amara', "Hi Jordan, thank you! It is. Oil on linen, 24 × 36 in, and it's unframed.", 58),
            _message('m1', 'jordanlee', 'Hi Amara! Is Bodies in Color still available? I keep coming back to the teal.', 64),
          ],
        };
      case 'GET /api/notifications/unread-count':
      case 'GET /api/conversations/unread-count':
        data = {'count': 0};
      case 'GET /api/users/follow-requests':
        data = <Object>[];
      default:
        unknown.add('${o.method} $path');
    }
    return ResponseBody.fromString(jsonEncode({'success': true, 'data': data}), 200,
        headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

// --- capture -------------------------------------------------------------------------------

final _boundary = GlobalKey();

Future<void> _settle(WidgetTester tester, {int rounds = 14}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(milliseconds: 600));
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _shoot(WidgetTester tester, String device, String name, double dpr) async {
  await tester.runAsync(() async {
    final boundary = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(pixelRatio: dpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/store_graphics/raw/$device/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  final run = Platform.environment['STORE_SHOTS'] == '1';

  setUpAll(() async {
    if (!run) return;
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final tmp = Directory.systemTemp.createTempSync('store_shots').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  for (final entry in _devices.entries) {
    final device = entry.key;
    final size = entry.value;
    testWidgets('store screens: $device', skip: !run, (tester) async {
      SharedPreferences.setMockInitialValues({});
      final server = _Server();
      ApiClient.instance.debugUseAdapter(server);
      AuthSession.instance.user = const AuthUser(username: 'jordanlee', name: 'Jordan Lee', email: 'jordan@example.com');
      AuthSession.instance.accessToken = 'token';

      // Every picture goes into the app's image cache under its URL, so the screens show it
      // without a network.
      await tester.runAsync(() async {
        for (final f in Directory(_artDir).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg'))) {
          final name = f.uri.pathSegments.last.replaceAll('.jpg', '');
          await DefaultCacheManager().putFile(_art(name), f.readAsBytesSync(), fileExtension: 'jpg');
        }
      });

      tester.view.devicePixelRatio = size.dpr;
      tester.view.physicalSize = Size(size.w * size.dpr, size.h * size.dpr);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(RepaintBoundary(
        key: _boundary,
        child: MaterialApp(
          navigatorKey: navKey,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          navigatorObservers: [routeObserver],
          builder: (context, child) => MediaQuery(
            // A phone's status bar and home bar, so the pages lay out as they do on a device.
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(top: size.top, bottom: size.bottom),
              viewPadding: EdgeInsets.only(top: size.top, bottom: size.bottom),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const MainShell(),
        ),
      ));
      await _settle(tester);
      expect(find.byType(HomePage), findsOneWidget);
      await _shoot(tester, device, '01_home', size.dpr);


      // A piece, for sale.
      navKey.currentState!.push(PiecePageRoute(
        page: AvailablePieceDetailPage(item: FeedPreviewItem.fromPieceSummary(PieceSummary.fromJson(_pieceDetail(0)))),
      ));
      await _settle(tester);
      // The one-time "Double tap to like" hint fades after 1.8 s.
      await tester.pump(const Duration(seconds: 3));
      await _settle(tester, rounds: 3);
      await _shoot(tester, device, '02_piece', size.dpr);
      navKey.currentState!.pop();
      await _settle(tester, rounds: 4);

      // Explore.
      await tester.tap(find.bySemanticsLabel(RegExp('^Explore')).first, warnIfMissed: false);
      await _settle(tester);
      await _shoot(tester, device, '03_explore', size.dpr);

      // An event.
      navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const EventDetailPage.byId('ev1')));
      await _settle(tester);
      await _shoot(tester, device, '04_event', size.dpr);
      navKey.currentState!.pop();
      await _settle(tester, rounds: 4);

      // An artist's profile.
      navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const ProfilePage(username: 'amara')));
      await _settle(tester);
      // Up far enough to show the series and the first pieces under the header.
      await tester.drag(find.byType(ProfilePage), const Offset(0, -120), warnIfMissed: false);
      await _settle(tester);
      await _shoot(tester, device, '05_profile', size.dpr);
      navKey.currentState!.pop();
      await _settle(tester, rounds: 4);

      // A conversation with the artist.
      navKey.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => ConversationThreadPage(
          conversationId: 'c1',
          otherPartyId: 'u-amara',
          otherPartyUsername: 'amara',
          otherPartyName: 'Amara Osei',
          otherPartyAvatarUrl: _art('avatar_amara'),
        ),
      ));
      await _settle(tester);
      await _shoot(tester, device, '06_chat', size.dpr);

      // ignore: avoid_print
      print('[$device] unanswered: ${server.unknown.join(', ')}');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
    });
  }
}
