import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/feed_item.dart';
import 'package:studio3/models/series_summary.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/home_feed_page.dart';
import 'package:studio3/screens/reels_page.dart' show routeObserver;
import 'package:studio3/screens/series_view_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/feed_paging.dart';
import 'package:studio3/utils/scrolls_to_top_on_double_tap.dart';
import 'package:studio3/widgets/home_feed/feed_event_card.dart';
import 'package:studio3/widgets/feed_load_more_failed.dart';
import 'package:studio3/widgets/home_feed/home_feed_widgets.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// The home feed page end to end (`Main`, docs/new-ui/NEW_UI_EXECUTION_PLAN.md Phase 5): the
/// real `HomeFeedStore` and `FeedService` against a fake server — paging, the Available tab,
/// coming back from a piece, a failed first load, a Scene's shape, the series row.

Map<String, dynamic> _piece(String id, {String? state = 'available', bool forSale = true}) => {
  'type': 'piece',
  'id': id,
  'title': 'Piece $id',
  'mediaUrl': '',
  'isForSale': forSale,
  'status': state == 'collected' ? 'sold' : 'live',
  'listingState': ?state,
  'author': {'username': 'amara', 'name': 'Amara Osei'},
};

class _Fake implements HttpClientAdapter {
  /// cursor ('' for the first) → the page.
  final pages = <String, Map<String, dynamic>>{};
  final feedRequests = <String>[];
  var failFirst = 0;

  /// Next pages that answer 500, by cursor, so many times each.
  final failCursor = <String, int>{};

  /// Every request's path, and the feed's `include` asks.
  final paths = <String>[];
  final includes = <String?>[];

  /// `?available=1` pages by cursor (BACKEND_CHANGES B29). Null plays a server without the
  /// filter: it answers with [pages].
  Map<String, Map<String, dynamic>>? availablePages;

  /// The cursors Available asked with ('' for the first).
  final availableRequests = <String>[];

  /// What the Events tab returns.
  Map<String, dynamic>? browse;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.uri.path);
    if (options.uri.path == '/api/events/browse' && browse != null) {
      return _json({'success': true, 'data': browse}, 200);
    }
    if (options.uri.path.startsWith('/api/events/ev')) {
      return _json({'success': true, 'data': _event(options.uri.pathSegments.last, 'From the detail')}, 200);
    }
    if (options.uri.path == '/api/feed/for-you' && options.uri.queryParameters['available'] == '1') {
      final cursor = options.uri.queryParameters['cursor'] ?? '';
      availableRequests.add(cursor);
      final page = (availablePages ?? pages)[cursor] ?? {'items': [], 'nextCursor': null};
      return _json({'success': true, 'data': page}, 200);
    }
    if (options.uri.path == '/api/feed/for-you') {
      final cursor = options.uri.queryParameters['cursor'] ?? '';
      feedRequests.add(cursor);
      includes.add(options.uri.queryParameters['include']);
      if (cursor.isEmpty && failFirst > 0) {
        failFirst--;
        return _json({'success': false, 'message': 'down'}, 500);
      }
      if ((failCursor[cursor] ?? 0) > 0) {
        failCursor[cursor] = failCursor[cursor]! - 1;
        return _json({'success': false, 'message': 'down'}, 500);
      }
      return _json({'success': true, 'data': pages[cursor] ?? {'items': [], 'nextCursor': null}}, 200);
    }
    return _json({'success': false, 'message': 'no route'}, 404);
  }

  ResponseBody _json(Object json, int status) => ResponseBody.fromString(
    jsonEncode(json),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  @override
  void close({bool force = false}) {}
}

late _Fake _server;

/// An event card in two days at Dec on Dragon.
Map<String, dynamic> _event(String id, String title) {
  final starts = DateTime.now().toUtc().add(const Duration(days: 2));
  return {
    'id': id,
    'title': title,
    'status': 'published',
    'startsAt': starts.toIso8601String(),
    'endsAt': starts.add(const Duration(hours: 3)).toIso8601String(),
    'venueName': 'Dec on Dragon',
    'hostUsername': 'amara',
  };
}

Widget _home(HomeFeedStore store) => MaterialApp(
  theme: AppTheme.light,
  navigatorObservers: [routeObserver],
  home: HomePage(store: store),
);

Future<void> _settle(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

Iterable<String> _shownTitles(WidgetTester tester) => tester
    .widgetList<FeedPieceCard>(find.byType(FeedPieceCard, skipOffstage: false))
    .map((c) => c.item.title ?? '');

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
  });

  setUp(() {
    _server = _Fake();
    ApiClient.instance.debugUseAdapter(_server);
  });

  testWidgets('scrolling to the end asks for the next page with its cursor', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [for (var i = 1; i <= 3; i++) _piece('b$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    expect(_server.feedRequests, ['']);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.feedRequests, ['', 'c2']);
    expect(store.apiItems.map((i) => i.id), [for (var i = 1; i <= 6; i++) 'a$i', 'b1', 'b2', 'b3']);
    // The last page has no cursor: nothing more is asked for.
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.feedRequests, ['', 'c2']);
    store.dispose();
  });

  // Testing fix #5 (2 Dec 2026): scrolling never just stops.
  testWidgets('a failed next page shows Try again, never loops, and the next scroll asks again', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('b$i')],
      'nextCursor': 'c3',
    };
    _server.pages['c3'] = {
      'items': [for (var i = 1; i <= 3; i++) _piece('c$i')],
      'nextCursor': null,
    };
    _server.failCursor['c2'] = 1;
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.feedRequests, ['', 'c2']);
    expect(store.appendFailed, isTrue);
    await tester.dragUntilVisible(find.byType(FeedLoadMoreFailed), find.byType(ListView), const Offset(0, -300));
    expect(find.text("Couldn't load more"), findsOneWidget);
    expect(find.widgetWithText(StudioButton, 'Try again'), findsOneWidget);

    // Left alone, it doesn't ask again on its own.
    await _settle(tester, rounds: 10);
    expect(_server.feedRequests, ['', 'c2']);

    // The next scroll asks again, and paging goes on from there.
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.feedRequests.take(3), ['', 'c2', 'c2']);
    expect(store.appendFailed, isFalse);
    expect(find.byType(FeedLoadMoreFailed), findsNothing);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.feedRequests, ['', 'c2', 'c2', 'c3']);
    expect(store.apiItems, hasLength(15));
    store.dispose();
  });

  testWidgets('Try again under a failed page asks for it at once', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [_piece('b1')],
      'nextCursor': null,
    };
    _server.failCursor['c2'] = 1;
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    await tester.dragUntilVisible(find.byType(FeedLoadMoreFailed), find.byType(ListView), const Offset(0, -300));
    await tester.tap(find.widgetWithText(StudioButton, 'Try again'));
    await _settle(tester);
    expect(_server.feedRequests, ['', 'c2', 'c2']);
    expect(store.apiItems.last.id, 'b1');
    expect(find.byType(FeedLoadMoreFailed), findsNothing);
    store.dispose();
  });

  testWidgets('a fresh first page after scrolling (back online) keeps every loaded page', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('b$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(store.apiItems, hasLength(12));
    final offset = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

    // Page 1 now has a new post on top, and a1 has changed.
    _server.pages[''] = {
      'items': [_piece('new'), {..._piece('a1'), 'title': 'Piece a1, retitled'}, for (var i = 2; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    await tester.runAsync(() => store.loadFeed(refresh: true, keepPlace: true));
    await _settle(tester);
    expect(store.apiItems.map((i) => i.id), [
      'new',
      for (var i = 1; i <= 6; i++) 'a$i',
      for (var i = 1; i <= 6; i++) 'b$i',
    ]);
    expect(store.apiItems[1].title, 'Piece a1, retitled');
    expect(store.nextCursor, isNull, reason: 'not back to page 2, which is loaded already');
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels,
      greaterThanOrEqualTo(offset),
      reason: 'the list did not jump back',
    );

    // Pull-to-refresh at the top still starts over.
    await tester.runAsync(() => store.refresh());
    await _settle(tester);
    expect(store.apiItems, hasLength(7));
    expect(store.nextCursor, 'c2');
    store.dispose();
  });

  testWidgets("the next 6 posts' photos are fetched ahead, at the card's width, once each", (tester) async {
    setBoardViewport(tester);
    final asked = <ImageProvider>[];
    FeedImagePrefetch.precache = (provider, _) => asked.add(provider);
    addTearDown(() => FeedImagePrefetch.precache = (provider, context) => precacheImage(provider, context));
    _server.pages[''] = {
      'items': [
        for (var i = 1; i <= 12; i++) {..._piece('p$i'), 'mediaUrl': 'https://cdn.test/p$i.jpg'},
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    final urls = [for (final p in asked) ((p as ResizeImage).imageProvider as dynamic).url as String];
    expect(urls.toSet().length, urls.length, reason: 'each photo once');
    expect(urls, contains('https://cdn.test/p7.jpg'), reason: 'six past the first card');
    expect(urls, isNot(contains('https://cdn.test/p1.jpg')), reason: 'the first is on screen already');
    final width = (asked.first as ResizeImage).width;
    final dpr = tester.view.devicePixelRatio;
    expect(width, ((tester.view.physicalSize.width / dpr - 32) * dpr).round());
    store.dispose();
  });

  test('a fresh first page: new on top, loaded ones refreshed in place; Reels keeps its order', () {
    FeedItem item(String id, {String? title}) => FeedItem.fromJson({..._piece(id), 'title': ?title});
    final loaded = [item('a'), item('b'), item('c')];
    final fresh = [item('n'), item('a', title: 'A again'), item('b')];
    final merged = mergeFreshFirstPage(loaded, fresh);
    expect(merged.map((i) => i.id), ['n', 'a', 'b', 'c']);
    expect(merged[1].title, 'A again');
    final reels = mergeFreshFirstPage(loaded, fresh, newOnTop: false);
    expect(reels.map((i) => i.id), ['a', 'b', 'c']);
    expect(reels.first.title, 'A again');
  });

  testWidgets("the top bar slides away scrolling down and back scrolling up (the user's call)", (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    final header = find.byKey(const ValueKey('home-header'));
    final shown = tester.getSize(header).height;
    expect(shown, greaterThan(40));

    // Down: it folds away and the feed takes its room.
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = tester.getSize(header).height;
    expect(midway, inExclusiveRange(0, shown), reason: 'it animates');
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(header).height, 0);
    expect(tester.getTopLeft(find.byType(ListView)).dy, tester.getTopLeft(header).dy);

    // A thumb wobble up doesn't bring it back; a real scroll up does.
    await tester.drag(find.byType(ListView), const Offset(0, 28));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(header).height, 0);
    await tester.drag(find.byType(ListView), const Offset(0, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(header).height, inExclusiveRange(0, shown), reason: 'it slides down');
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getSize(header).height, shown);
    store.dispose();
  });

  testWidgets("the phone's back on Home: knows when it's at the top; going there refreshes the feed", (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    final home = tester.state(find.byType(HomePage)) as ScrollsToTopOnDoubleTap;
    expect(home.isScrolledToTop, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 400));
    expect(home.isScrolledToTop, isFalse);

    // What the first back does (`ShellBack`): the very top, the bar back, a fresh first page.
    final asked = _server.feedRequests.length;
    final header = find.byKey(const ValueKey('home-header'));
    home.scrollToTopAndRefresh();
    await tester.pump();
    // The bar slides down and never folds again on the way up.
    var last = tester.getSize(header).height;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      final now = tester.getSize(header).height;
      expect(now, greaterThanOrEqualTo(last), reason: 'the bar only comes down');
      last = now;
    }
    // At the top, the pull-to-refresh circle shows while the feed reloads, as a pull would.
    var spun = false;
    for (var i = 0; i < 10 && !spun; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      spun = find.byType(RefreshProgressIndicator).evaluate().isNotEmpty;
    }
    expect(spun, isTrue, reason: 'the refresh circle appears');
    await _settle(tester);
    expect(home.isScrolledToTop, isTrue);
    expect(_server.feedRequests.length, greaterThan(asked));
    expect(tester.getSize(header).height, greaterThan(40));
    store.dispose();
  });

  testWidgets('Available on a server without the filter: what can be collected now, loading pages until '
      'there is some', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [
        _piece('sold', state: 'collected'), // still isForSale on the server
        _piece('nfs', state: null, forSale: false),
        _piece('open'),
      ],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [
        {..._piece('bid', state: 'auction_live'), 'listingType': 'auction'},
        _piece('won', state: 'auction_ended'),
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    // All: three full-height pieces already fill the screen.
    expect(_server.feedRequests, ['']);

    // Available has one piece on page 1, too few to scroll, so it fetches the next page itself.
    await tester.tap(find.text('All'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Available').last);
    // Its first page, then the next one it asks for itself: two round trips.
    await _settle(tester);
    await _settle(tester);
    expect(_server.feedRequests, ['']);
    expect(_server.availableRequests, ['', 'c2']);
    expect(_shownTitles(tester).toList(), ['Piece open', 'Piece bid']);
    store.dispose();
  });

  testWidgets("Available (B29) asks the server's filter for its own pages and pages on with its cursor",
      (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [_piece('open'), _piece('sold', state: 'collected'), _piece('other')],
      'nextCursor': 'c2',
    };
    _server.availablePages = {
      '': {
        'items': [for (var i = 1; i <= 6; i++) _piece('v$i')],
        'nextCursor': 'v2',
      },
      'v2': {
        'items': [{..._piece('bid', state: 'auction_live'), 'listingType': 'auction'}],
        'nextCursor': null,
      },
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    expect(_server.availableRequests, isEmpty, reason: 'only once Available is opened');

    await tester.tap(find.text('All'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Available').last);
    await _settle(tester);
    expect(_server.availableRequests, ['']);
    expect(_shownTitles(tester).first, 'Piece v1');
    expect(store.availableItems.map((i) => i.id), [for (var i = 1; i <= 6; i++) 'v$i']);

    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(_server.availableRequests, ['', 'v2']);
    expect(store.availableItems.last.id, 'bid');
    // All's own pages are untouched.
    expect(_server.feedRequests, ['']);
    expect(store.apiItems.map((i) => i.id), ['open', 'sold', 'other']);
    store.dispose();
  });

  testWidgets('a series row from the feed (B29): each card shows its chip, and the photo count when '
      'there is more than one', (tester) async {
    setBoardViewport(tester, height: 2400);
    _server.pages[''] = {
      'items': [
        {
          ..._piece('p1'),
          'images': [
            {'mediaUrl': 'https://example.test/1.jpg'},
            {'mediaUrl': 'https://example.test/2.jpg'},
          ],
          'series': {
            'id': 'series-1',
            'name': 'Paper Planes',
            'pieceIds': ['p1', 'p2'],
            'previewPieces': [
              {'id': 'p1', 'title': 'Paper Planes I', 'listingState': 'available', 'imageCount': 3},
              {'id': 'p2', 'title': 'Paper Planes II', 'listingState': 'collected', 'imageCount': 1},
            ],
          },
        },
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);

    final row = find.byType(FeedSeriesRow);
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Paper Planes I')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('3')), findsOneWidget, reason: 'three photos');
    final chips = tester.widgetList<StudioStatusChip>(find.descendant(of: row, matching: find.byType(StudioStatusChip)));
    expect([for (final c in chips) (c.status, c.onImage)], [
      (StudioStatus.available, true),
      (StudioStatus.collected, true),
    ]);
    expect(find.bySemanticsLabel('Paper Planes I, Available, 3 photos'), findsOneWidget);
    // The piece itself swipes between its two photos: dots under it.
    expect(store.apiItems.single.imageUrls, hasLength(2));
    store.dispose();
  });

  testWidgets('coming back from a piece keeps the pages already scrolled through', (tester) async {
    setBoardViewport(tester);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': 'c2',
    };
    _server.pages['c2'] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('b$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    await tester.fling(find.byType(ListView), const Offset(0, -6000), 3000);
    await _settle(tester);
    expect(store.apiItems, hasLength(12));

    // Open something, then come back while far down the feed.
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('piece'))));
    await tester.pumpAndSettle();
    nav.pop();
    await _settle(tester);
    expect(store.apiItems, hasLength(12));
    expect(_server.feedRequests.where((c) => c.isEmpty), hasLength(1));

    // Back at the top, coming back refreshes.
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pump();
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('piece'))));
    await tester.pumpAndSettle();
    nav.pop();
    await _settle(tester);
    expect(_server.feedRequests.where((c) => c.isEmpty), hasLength(2));
    store.dispose();
  });

  testWidgets("a failed first load says so, with Try again", (tester) async {
    setBoardViewport(tester);
    _server.failFirst = 1;
    _server.pages[''] = {
      'items': [_piece('a1')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);
    expect(find.text("Couldn't load your feed"), findsOneWidget);
    expect(find.text('No feed items yet'), findsNothing);
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('Piece a1'), findsOneWidget);
    store.dispose();
  });

  testWidgets('a landscape Scene keeps its shape; a piece is 3:4', (tester) async {
    setBoardViewport(tester, height: 1600);
    final scene = FeedItem.fromJson(const {
      'type': 'post',
      'id': 's1',
      'mediaUrl': '',
      'mediaType': 'image',
      'mediaAspectRatio': '16:9',
      'caption': 'In the studio',
      'author': {'username': 'amara', 'name': 'Amara Osei'},
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListView(
            children: [
              FeedPieceCard(item: scene, onTap: () {}),
              FeedPieceCard(item: FeedItem.fromJson(_piece('p1')), onTap: () {}),
            ],
          ),
        ),
      ),
    );
    final ratios = tester.widgetList<AspectRatio>(find.byType(AspectRatio)).map((a) => a.aspectRatio).toList();
    expect(ratios, [173 / 130, 3 / 4]);
  });

  testWidgets('the series row opens the series, not the profile', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: FeedSeriesRow(
              artistName: 'Amara Osei',
              artistUsername: 'amara',
              series: PieceSeriesInfo(
                id: 'series-1',
                name: 'Paper Planes',
                pieceIds: const ['a', 'b', 'c'],
                previewPieces: const [SeriesPreviewPiece(id: 'a', title: 'Paper Planes I')],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('See all'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final page = tester.widget<SeriesViewPage>(find.byType(SeriesViewPage));
    expect((page.seriesId, page.initialName, page.initialPieceCount), ('series-1', 'Paper Planes', 3));
  });

  testWidgets("the feed's own event card (B27): asked for, after the third row, not a piece; "
      'the Events tab is not asked', (tester) async {
    setBoardViewport(tester, height: 4000);
    _server.pages[''] = {
      'items': [
        for (var i = 1; i <= 3; i++) _piece('a$i'),
        {'type': 'event', 'event': _event('ev9', 'Open Studio Night')},
        for (var i = 4; i <= 6; i++) _piece('a$i'),
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);

    expect(_server.includes.first, 'events');
    expect(store.apiItems.map((i) => i.id), [for (var i = 1; i <= 6; i++) 'a$i'], reason: 'the event is not a piece');
    expect(store.feedEvent?.id, 'ev9');
    final card = tester.widget<FeedEventCard>(find.byType(FeedEventCard));
    expect(card.event.id, 'ev9');
    // The detail fills in the lineup once the card is built; the Events tab is never asked.
    await _settle(tester);
    expect(_server.paths, contains('/api/events/ev9'));
    expect(_server.paths, isNot(contains('/api/events/browse')));
    // After the third piece.
    final third = tester.getTopLeft(find.byWidgetPredicate((w) => w is FeedPieceCard && w.item.id == 'a3'));
    final fourth = tester.getTopLeft(find.byWidgetPredicate((w) => w is FeedPieceCard && w.item.id == 'a4'));
    final event = tester.getTopLeft(find.byType(FeedEventCard));
    expect(event.dy, greaterThan(third.dy));
    expect(event.dy, lessThan(fourth.dy));
    // 52 between posts, the event card too (`NoteMain`).
    Rect box(String id) => tester.getRect(find.byWidgetPredicate((w) => w is FeedPieceCard && w.item.id == id));
    expect(box('a2').top - box('a1').bottom, 52);
    expect(tester.getRect(find.byType(FeedEventCard)).top - box('a3').bottom, 52);
    expect(box('a4').top - tester.getRect(find.byType(FeedEventCard)).bottom, 52);
    store.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  // Every event (28 Dec 2026), after the post the server put it after; never first.
  testWidgets('every event the feed sends, each after its post; one sent first goes after the first post',
      (tester) async {
    setBoardViewport(tester, height: 12000);
    _server.pages[''] = {
      'items': [
        {'type': 'event', 'event': _event('evA', 'Sent first')},
        for (var i = 1; i <= 5; i++) _piece('a$i'),
        {'type': 'event', 'event': _event('evB', 'After the fifth')},
        _piece('a6'),
        {'type': 'event', 'event': _event('evC', 'Left over')},
        {'type': 'event', 'event': _event('evD', 'Left over too')},
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);

    expect(store.feedEvents.map((e) => (e.afterItemId, e.event.id)), [
      ('a1', 'evA'), ('a5', 'evB'), ('a6', 'evC'), ('a6', 'evD'),
    ]);
    double post(String id) =>
        tester.getTopLeft(find.byWidgetPredicate((w) => w is FeedPieceCard && w.item.id == id)).dy;
    double event(String id) => tester.getTopLeft(find.byKey(ValueKey('feed-event-$id'))).dy;
    expect(find.byType(FeedEventCard), findsNWidgets(4));
    expect(post('a1'), lessThan(event('evA')), reason: 'the feed opens on a piece');
    expect(event('evA'), lessThan(post('a2')));
    expect(event('evB'), greaterThan(post('a5')));
    expect(event('evB'), lessThan(post('a6')));
    expect(event('evC'), greaterThan(post('a6')));
    expect(event('evD'), greaterThan(event('evC')));
    store.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("a series shelf never opens the feed: the first post's shelf comes after its card", (tester) async {
    setBoardViewport(tester, height: 8000);
    Map<String, dynamic> series(String id) => {
      'id': id,
      'name': 'Series $id',
      'pieceIds': ['x', 'y', 'z'],
      'previewPieces': [
        {'id': 'x', 'title': 'X'},
        {'id': 'y', 'title': 'Y'},
      ],
    };
    _server.pages[''] = {
      'items': [
        {..._piece('a1'), 'series': series('s1')},
        _piece('a2'),
        {..._piece('a3'), 'series': series('s2')},
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);

    double post(String id) =>
        tester.getTopLeft(find.byWidgetPredicate((w) => w is FeedPieceCard && w.item.id == id)).dy;
    double shelf(String id) =>
        tester.getTopLeft(find.byWidgetPredicate((w) => w is FeedSeriesRow && w.series.id == id)).dy;
    expect(post('a1'), lessThan(shelf('s1')));
    expect(shelf('s1'), lessThan(post('a2')));
    // Further down, a shelf sits above its post as before.
    expect(shelf('s2'), lessThan(post('a3')));
    expect(shelf('s2'), greaterThan(post('a2')));
    store.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  test('back from a piece: the first page again in the same order, brought up to date', () async {
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 3; i++) _piece('a$i')],
      'nextCursor': null,
      'refreshCursor': 'same-order',
    };
    _server.pages['same-order'] = {
      'items': [
        _piece('a3'),
        {..._piece('a1'), 'title': 'Renamed'},
        _piece('a2'),
      ],
      'nextCursor': null,
      'refreshCursor': 'same-order',
    };
    final store = HomeFeedStore();
    await store.loadFeed();
    expect(store.refreshCursor, 'same-order');
    await store.refreshInPlace();
    expect(_server.feedRequests.last, 'same-order');
    expect(store.apiItems.map((i) => i.id), ['a1', 'a2', 'a3'], reason: 'nothing moves');
    expect(store.apiItems.first.title, 'Renamed');
    store.dispose();
  });

  testWidgets('Home opened after the feed has loaded shows its event card at once', (tester) async {
    setBoardViewport(tester, height: 4000);
    _server.pages[''] = {
      'items': [
        for (var i = 1; i <= 3; i++) _piece('a$i'),
        {'type': 'event', 'event': _event('ev9', 'Open Studio Night')},
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore()..ensureInitialized();
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);
    expect(store.loading, isFalse);
    await tester.pumpWidget(_home(store));
    expect(tester.takeException(), isNull);
    await _settle(tester);
    expect(tester.widget<FeedEventCard>(find.byType(FeedEventCard)).event.id, 'ev9');
    expect(_server.paths, isNot(contains('/api/events/browse')));
    store.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('no event in the feed: no card, and the Events tab is not asked', (tester) async {
    setBoardViewport(tester, height: 4000);
    _server.pages[''] = {
      'items': [for (var i = 1; i <= 6; i++) _piece('a$i')],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(_home(store));
    await _settle(tester);

    expect(store.feedEvent, isNull);
    expect(find.byType(FeedEventCard), findsNothing);
    expect(_server.paths, isNot(contains('/api/events/browse')));
    store.dispose();
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('golden: Main', (tester) async {
    setBoardViewport(tester, height: 3000);
    Map<String, dynamic> piece(String id, String name, String? title, {String? state, int photos = 1, Map<String, dynamic>? series}) => {
      ..._piece(id, state: state, forSale: state != null),
      'title': title,
      'author': {'username': name.toLowerCase().split(' ').first, 'name': name},
      if (photos > 1) 'images': [for (var i = 0; i < photos; i++) {'mediaUrl': 'https://example.test/$id-$i.jpg'}],
      'series': ?series,
    };
    _server.pages[''] = {
      'items': [
        piece('p1', 'Amara Osei', 'Bodies in Color', state: 'available'),
        piece('p2', 'Cedric Okafor', 'Companion Bloom', photos: 4),
        piece(
          'p3',
          'Daisy Smith',
          null,
          photos: 4,
          series: {
            'id': 'series-1',
            'name': 'Paper Planes',
            'pieceIds': ['a', 'b', 'c', 'd', 'e'],
            'previewPieces': [
              {'id': 'a', 'title': 'Paper Planes I'},
              {'id': 'b', 'title': 'Paper Planes II'},
            ],
          },
        ),
        piece('p4', 'Cedric Okafor', '[Piece title]', state: 'available'),
      ],
      'nextCursor': null,
    };
    final store = HomeFeedStore();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        navigatorObservers: [routeObserver],
        home: HomePage(
          store: store,
          debugFeedEvent: StudioEvent(
            id: 'ev1',
            title: '[Event name]',
            startsAt: DateTime(2037, 10, 29, 20, 51),
            endsAt: DateTime(2037, 10, 29, 23, 51),
            venueName: 'Dec on Dragon',
            description: '[One line on what the night is]',
            artists: const [
              EventPerson(username: 'amara', name: 'Amara Osei'),
              EventPerson(username: 'cedric', name: 'Cedric Okafor'),
              EventPerson(username: 'daisy', name: 'Daisy Smith'),
              EventPerson(username: 'eli', name: 'Eli'),
              EventPerson(username: 'fay', name: 'Fay'),
              EventPerson(username: 'gus', name: 'Gus'),
            ],
          ),
        ),
      ),
    );
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/Main.png'));
    await checkAcceptance(tester);
    store.dispose();
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
}
