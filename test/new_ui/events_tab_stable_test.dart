import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/event_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/event_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/events/event_tab_widgets.dart';

import 'golden_harness.dart';

/// The Events tab paints once and stays put (the user's report, 30 Nov 2026: "the previous
/// content loads and is removed in a blink"):
/// - the first paint uses today's kept copy of the narrowed view, so the Featured pick doesn't
///   change under the user when the server answers;
/// - a narrowed answer for another range is never shown against the range on screen (it hid
///   the new range's events until its own answer came).
Map<String, dynamic> _event(String id, String title, DateTime start, DateTime end) => {
  'id': id,
  'title': title,
  'startsAt': start.toIso8601String(),
  'endsAt': end.toIso8601String(),
  'status': 'published',
  'category': 'gallery_walk',
  'venueName': 'Dec on Dragon',
  'address': '1414 Dragon St, Dallas, TX 75201',
  'hostUsername': 'amara',
  'hostName': 'Amara Osei',
};

Map<String, dynamic> _envelope(Map<String, dynamic> data) => {'success': true, 'data': data};

/// Answers `GET /api/events/browse`: the whole tab without a range, the narrowed view with
/// one. The narrowed answer waits for [narrowed] to complete.
class _Server implements HttpClientAdapter {
  _Server(this.whole);

  final Map<String, dynamic> whole;
  Completer<Map<String, dynamic>> narrowed = Completer();
  final asked = <Uri>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    asked.add(options.uri);
    Object body;
    if (options.uri.path == '/api/events/browse') {
      body = options.uri.queryParameters.containsKey('from')
          ? _envelope(await narrowed.future)
          : _envelope(whole);
    } else {
      body = _envelope({'items': <Object>[], 'cities': <Object>[]});
    }
    return ResponseBody.fromString(jsonEncode(body), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// A few frames (the tab has ongoing animations, so pumpAndSettle would never return).
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final now = DateTime.now();
  // Running now, so "Today" holds them whatever the time of day.
  final openWalk = _event('e1', 'Open studio walk', now.subtract(const Duration(hours: 1)), now.add(const Duration(hours: 2)));
  final teamPick = _event('e2', 'Night of new painters', now.subtract(const Duration(minutes: 30)), now.add(const Duration(hours: 3)));

  late Directory tmp;

  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    tmp = Directory.systemTemp.createTempSync('events_tab');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    await CacheService.instance.init();
  });

  // Hive does real file work: it runs in runAsync inside widget tests (under their fake clock
  // it would never finish). Only the first two tests use the cache.
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Finder featuredTitle(String title) =>
      find.descendant(of: find.byType(FeaturedEventCard), matching: find.text(title));

  test("a kept narrowed view only counts on the day it was saved", () async {
    final key = EventService.browseViewKey('today', null);
    await CacheService.instance.write(key, _envelope({'featured': teamPick, 'today': [teamPick], 'upcoming': [], 'following': [], 'categories': []}));
    expect(EventService.instance.peekBrowseView(key)?.featured?.id, 'e2');
    expect(EventService.instance.peekBrowseView(key, now: DateTime.now().add(const Duration(days: 1))), isNull);
    expect(EventService.browseViewKey('week', 'Dallas'), isNot(key));
    await CacheService.instance.clearAll();
  });

  testWidgets("first paint shows today's kept view, so Featured doesn't swap when the server answers", (tester) async {
    setBoardViewport(tester, height: 1600);
    // What Home last cached for the whole tab (no Featured pick in it), and the narrowed view
    // as it was last seen today, with the team's pick.
    final whole = {'today': [openWalk, teamPick], 'upcoming': [], 'following': [], 'categories': []};
    await tester.runAsync(() async {
      await CacheService.instance.write('events.browse', _envelope(whole));
      await CacheService.instance.write(
        EventService.browseViewKey('home', null),
        _envelope({...whole, 'featured': teamPick}),
      );
    });
    final server = _Server(whole);
    ApiClient.instance.debugUseAdapter(server);

    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const EventPage()));
    expect(featuredTitle('Night of new painters'), findsOneWidget, reason: 'the team pick on the first frame');

    // Let the requests reach the server, then answer the narrowed one.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(featuredTitle('Night of new painters'), findsOneWidget, reason: 'no swap while waiting (step $i)');
    }
    await tester.runAsync(() async {
      server.narrowed.complete({...whole, 'featured': teamPick});
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    expect(featuredTitle('Night of new painters'), findsOneWidget, reason: 'still the same after the answer');
    expect(server.asked.where((u) => u.queryParameters.containsKey('from')), isNotEmpty, reason: 'it still checks with the server');
  });

  testWidgets("another range's narrowed answer is never shown: This week lists next week's event at once", (tester) async {
    setBoardViewport(tester, height: 2000);
    final nextWeek = now.add(const Duration(days: 3));
    final market = _event('e3', 'Print market', nextWeek, nextWeek.add(const Duration(hours: 4)));
    final narrowedAll = Completer<EventBrowse>();
    final narrowedToday = Completer<EventBrowse>();
    final narrowedWeek = Completer<EventBrowse>();
    final browse = EventBrowse.fromJson({'today': [openWalk], 'upcoming': [market], 'following': [], 'categories': []});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: EventPage(
          debugBrowse: browse,
          debugRefine: (from, to, city, q) {
            if (to == null) return narrowedAll.future;
            final days = to.difference(from).inDays;
            return days < 2 ? narrowedToday.future : narrowedWeek.future;
          },
        ),
      ),
    );
    // The tab opens on Home; go to Today, whose narrowed answer leaves out next week.
    await tester.tap(find.text('Today'));
    await tester.pump();
    narrowedToday.complete(EventBrowse.fromJson({'today': [openWalk], 'upcoming': [], 'following': [], 'categories': []}));
    await _frames(tester);
    expect(find.text('Print market'), findsNothing, reason: 'not today');

    await tester.tap(find.text('This week'));
    await tester.pump();
    expect(find.text('Print market'), findsWidgets, reason: "shown at once, not hidden by today's narrowed answer");

    narrowedWeek.complete(EventBrowse.fromJson({'today': [openWalk], 'upcoming': [market], 'following': [], 'categories': []}));
    await _frames(tester);
    expect(find.text('Print market'), findsWidgets);
  });
}
