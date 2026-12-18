import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/screens/event_detail_page.dart';
import 'package:studio3/screens/reels_page.dart' show routeObserver;
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/event_service.dart';
import 'package:studio3/theme/app_theme.dart';

/// While a piece on the bill is up for bids, the event page asks for the event every 12 s so
/// the bid stays current. It used to keep asking with another page on top and with the app in
/// the background; now it skips those ticks and asks once when the page is seen again.
class _Server implements HttpClientAdapter {
  int detailCalls = 0;

  /// When set, the event's answer waits for it.
  Completer<void>? gate;

  static final _event = {
    'id': 'ev7',
    'title': 'Auction Night',
    'status': 'published',
    'startsAt': '2037-11-21T19:00:00Z',
    'endsAt': '2037-11-21T23:00:00Z',
    'venueName': 'Hall 2',
    'hostUsername': 'amara',
    'hostName': 'Amara Osei',
    'category': 'exhibition',
    'ticketTypes': <Object>[],
    'lineup': [
      {
        'id': 'l1',
        'pieceId': 'p1',
        'mode': 'bid',
        'priceCents': 40000,
        'title': 'Untitled',
        'auction': {
          'auctionId': 'a1',
          'auctionStatus': 'live',
          'startingBidCents': 40000,
          'highestBidCents': 55000,
          'bidCount': 3,
          'isHighestBidder': false,
          'isWinner': false,
        },
      },
    ],
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (options.uri.path == '/api/events/ev7') {
      detailCalls++;
      await gate?.future;
      return _json({'success': true, 'data': _event});
    }
    return _json({'success': true, 'data': <String, Object>{}});
  }

  ResponseBody _json(Object body) => ResponseBody.fromString(
    jsonEncode(body),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

/// Lets [d] of fake time pass, a second at a time, so every tick and its answer land.
Future<void> _wait(WidgetTester tester, Duration d) async {
  for (var s = 0; s < d.inSeconds; s++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await _settle(tester);
}

final _navigator = GlobalKey<NavigatorState>();

Widget _app() => MaterialApp(
  theme: AppTheme.light,
  navigatorKey: _navigator,
  navigatorObservers: [routeObserver],
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EventDetailPage.byId('ev7'))),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(_app());
  await tester.tap(find.text('open'));
  await _settle(tester);
  expect(find.text('Auction Night'), findsWidgets);
}

void _setLifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

void main() {
  late _Server server;

  setUpAll(() {
    dotenv.loadFromString(envString: '', isOptional: true);
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('ev_detail_polling').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(390 * 3, 844 * 3);
    view.devicePixelRatio = 3;
    addTearDown(view.reset);
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    EventService.instance.debugClearDetails();
    debugResetEventOpenGuard();
  });

  testWidgets('on screen, a live auction is asked for again every 12 s', (tester) async {
    await _open(tester);
    expect(server.detailCalls, 1);
    await _wait(tester, const Duration(seconds: 13));
    expect(server.detailCalls, 2);
    await _wait(tester, const Duration(seconds: 12));
    expect(server.detailCalls, 3);
  });

  testWidgets('with another page on top it stops asking, and asks once on coming back', (tester) async {
    await _open(tester);
    _navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('a piece'))),
    );
    await _settle(tester);
    await _wait(tester, const Duration(seconds: 40));
    expect(server.detailCalls, 1);

    _navigator.currentState!.pop();
    await _settle(tester);
    // At once, not at the next tick.
    expect(server.detailCalls, 2);
  });

  testWidgets('in the background it stops asking, and asks once when the app is back', (tester) async {
    await _open(tester);
    _setLifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    await _wait(tester, const Duration(seconds: 40));
    expect(server.detailCalls, 1);

    _setLifecycle(tester, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await _settle(tester);
    expect(server.detailCalls, 2);
  });

  testWidgets('a slow answer does not stack a second request on the next tick', (tester) async {
    await _open(tester);
    server.gate = Completer<void>();
    await _wait(tester, const Duration(seconds: 37));
    // The tick at 12 s is still waiting; the ticks at 24 s and 36 s don't ask again.
    expect(server.detailCalls, 2);
    server.gate!.complete();
    await _settle(tester);
  });
}
