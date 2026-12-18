import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/screens/event_detail_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/event_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/app_destination.dart';
import 'package:studio3/widgets/events/event_detail_widgets.dart';

/// Opening an event from its id alone (a notification, a link, chat, an old Saved entry):
/// the page opens at once and asks for the event once. It used to be fetched first with
/// nothing on screen, then again by the page, and a network error did nothing.
class _Server implements HttpClientAdapter {
  /// 'ok', '404' or 'offline'.
  String mode = 'ok';
  int detailCalls = 0;

  /// When set, the event's answer waits for it.
  Completer<void>? gate;

  static final _event = {
    'id': 'ev9',
    'title': 'Night Market',
    'status': 'published',
    'startsAt': '2037-11-21T19:00:00Z',
    'endsAt': '2037-11-21T23:00:00Z',
    'venueName': 'Hall 2',
    'description': 'Stalls from forty artists, all night.',
    'hostUsername': 'amara',
    'hostName': 'Amara Osei',
    'category': 'exhibition',
    'ticketTypes': <Object>[],
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (options.uri.path == '/api/events/ev9') {
      detailCalls++;
      await gate?.future;
      if (mode == 'offline') {
        throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
      }
      if (mode == '404') return _json({'success': false, 'message': 'Event not found.'}, 404);
      return _json({'success': true, 'data': _event}, 200);
    }
    return _json({'success': true, 'data': <String, Object>{}}, 200);
  }

  ResponseBody _json(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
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
  // Route transitions finish over a few frames.
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

/// A screen with a button that opens [destination], as a notification tap does.
Widget _launcher(AppDestination destination) => MaterialApp(
  theme: AppTheme.light,
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(onPressed: () => openDestination(context, destination), child: const Text('open')),
      ),
    ),
  ),
);

void main() {
  late _Server server;

  setUpAll(() {
    dotenv.loadFromString(envString: '', isOptional: true);
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('ev_open_by_id').path;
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

  const destination = AppDestination(AppDestinationType.event, 'ev9');

  testWidgets('a notification opens the page at once and loads the event once', (tester) async {
    server.gate = Completer<void>();
    await tester.pumpWidget(_launcher(destination));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The page is up before the answer, with the flyer's space and back.
    expect(find.byType(EventDetailPage), findsOneWidget);
    expect(find.byType(EventHeroPlaceholder), findsOneWidget);

    server.gate!.complete();
    await _settle(tester);
    expect(find.text('Night Market'), findsOneWidget);
    expect(find.text('Stalls from forty artists, all night.'), findsOneWidget);
    expect(server.detailCalls, 1);
  });

  testWidgets('a removed event says so on the page, with no Try again', (tester) async {
    server.mode = '404';
    await tester.pumpWidget(_launcher(destination));
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.text('This event is no longer available'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    // Back still works.
    await tester.tap(find.byTooltip('Back'));
    await _settle(tester);
    expect(find.byType(EventDetailPage), findsNothing);
  });

  testWidgets("offline: it says it didn't load, and Try again loads it", (tester) async {
    server.mode = 'offline';
    await tester.pumpWidget(_launcher(destination));
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.text("This event didn't load"), findsOneWidget);

    server.mode = 'ok';
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('Night Market'), findsOneWidget);
    expect(server.detailCalls, 2);
  });

  testWidgets('opened again later, the whole page paints at once from the last copy', (tester) async {
    await tester.pumpWidget(_launcher(destination));
    await tester.tap(find.text('open'));
    await _settle(tester);
    await tester.tap(find.bySemanticsLabel('Back'));
    await _settle(tester);

    debugResetEventOpenGuard();
    server.mode = 'offline'; // the fresh copy doesn't come this time
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Stalls from forty artists, all night.'), findsOneWidget);
    await _settle(tester);
    // A failed refresh over content on screen is not an error page.
    expect(find.text('Stalls from forty artists, all night.'), findsOneWidget);
    expect(find.text("This event didn't load"), findsNothing);
  });

  testWidgets('a double tap opens the page once', (tester) async {
    await tester.pumpWidget(_launcher(destination));
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('open'), warnIfMissed: false);
    await _settle(tester);
    expect(find.byType(EventDetailPage), findsOneWidget);
  });

  test("the last copy is only ever shown to the account it was fetched for", () async {
    final was = AuthSession.instance.user;
    addTearDown(() => AuthSession.instance.user = was);
    AuthSession.instance.user = const AuthUser(username: 'kai', name: 'Kai', email: 'kai@example.com');
    await EventService.instance.getById('ev9');
    expect(EventService.instance.peekDetail('ev9')?.title, 'Night Market');

    // Someone else signs in on this phone: whether they host it, are going, hold tickets
    // is theirs, not Kai's.
    AuthSession.instance.user = const AuthUser(username: 'sam', name: 'Sam', email: 'sam@example.com');
    expect(EventService.instance.peekDetail('ev9'), isNull);
    AuthSession.instance.user = null;
    expect(EventService.instance.peekDetail('ev9'), isNull);
  });
}
