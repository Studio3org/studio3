import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/models/chat_message.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/screens/conversation_thread_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/chat_socket_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/home_feed/home_feed_widgets.dart';
import 'package:studio3/widgets/inbox/chats_body.dart';

import 'golden_harness.dart';

/// Chat stays live like Instagram (18 Dec 2026): the Home messages button lights up as a
/// message arrives, an open chat catches up on what was sent while the connection was down,
/// and an accepted chat shows "Active now" / "Active 5m ago" with a green dot in Messages.

class _Connection implements ChatSocketConnection {
  @override
  bool connected = false;
  final _handlers = <String, List<void Function(dynamic)>>{};
  final emitted = <String>[];

  @override
  void on(String event, void Function(dynamic data) handler) => (_handlers[event] ??= []).add(handler);

  @override
  void emit(String event, dynamic data) => emitted.add(event);

  @override
  void dispose() => connected = false;

  void fire(String event, [dynamic data]) {
    for (final h in List.of(_handlers[event] ?? const <void Function(dynamic)>[])) {
      h(data);
    }
  }
}

final _t0 = DateTime.now().toUtc().subtract(const Duration(hours: 2));

Map<String, dynamic> _message(String id, String body, {int minutes = 0, String from = 'esi'}) => {
  'id': id,
  'body': body,
  'sender': {'username': from, 'name': from == 'esi' ? 'Esi Mensah' : 'Jordan Lee'},
  'createdAt': _t0.add(Duration(minutes: minutes)).toIso8601String(),
};

Map<String, dynamic> _thread(List<Map<String, dynamic>> newestFirst, {bool online = false, DateTime? lastActive}) => {
  'success': true,
  'data': {
    'id': 'c1',
    'status': 'open',
    'otherParty': {
      'id': 'u-esi',
      'username': 'esi',
      'name': 'Esi Mensah',
      'online': online,
      'lastActiveAt': lastActive?.toIso8601String(),
    },
    'messages': {'items': newestFirst, 'nextCursor': null},
  },
};

class _Server implements HttpClientAdapter {
  final answers = <String, Object>{};
  final requests = <String>[];

  int count(String key) => requests.where((r) => r == key).length;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final key = '${options.method} ${options.uri.path}';
    requests.add(key);
    final json = answers[key] ?? {'success': true, 'data': {'items': <Object>[], 'nextCursor': null, 'count': 0}};
    return ResponseBody.fromString(jsonEncode(json), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late _Connection socket;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
    await CacheService.instance.initInMemory();
  });

  setUp(() {
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.user = const AuthUser(
      username: 'jordanlee',
      name: 'Jordan Lee',
      email: 'jordan@email.com',
      onboardingComplete: true,
    );
    AuthSession.instance.accessToken = 'token';
    ConversationThreadPage.catchUpGap = Duration.zero;
    ChatSocketService.instance.debugConnectionFactory = (url, token, currentToken) => socket = _Connection();
    ChatSocketService.instance.connect();
    socket
      ..connected = true
      ..fire('connect');
  });

  tearDown(() async {
    ConversationThreadPage.catchUpGap = const Duration(seconds: 3);
    ChatSocketService.instance.disconnect();
    ChatSocketService.instance.debugConnectionFactory = null;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    await CacheService.instance.clearAll();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> openChat(WidgetTester tester) async {
    setBoardViewport(tester, height: 900);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const ConversationThreadPage(
          conversationId: 'c1',
          otherPartyId: 'u-esi',
          otherPartyUsername: 'esi',
          otherPartyName: 'Esi Mensah',
          otherPartyAvatarUrl: null,
        ),
      ),
    );
    await settle(tester);
  }

  group('"Active" label', () {
    final now = DateTime.utc(2026, 12, 18, 12);
    String? label(bool online, Duration? ago) =>
        activeStatusLabel(online: online, lastActiveAt: ago == null ? null : now.subtract(ago), now: now);

    test('reads like Instagram', () {
      expect(label(true, null), 'Active now');
      expect(label(false, const Duration(seconds: 20)), 'Active just now');
      expect(label(false, const Duration(minutes: 5)), 'Active 5m ago');
      expect(label(false, const Duration(hours: 3, minutes: 10)), 'Active 3h ago');
      expect(label(false, const Duration(days: 2)), isNull);
      expect(label(false, null), isNull);
    });
  });

  group('an open chat', () {
    testWidgets('shows "Active now", then "Active 5m ago" when they leave, live', (tester) async {
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Hi')], online: true);
      await openChat(tester);
      expect(find.text('Active now'), findsOneWidget);

      socket.fire('presence:update', {
        'userId': 'someone-else',
        'online': false,
        'lastActiveAt': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pump();
      expect(find.text('Active now'), findsOneWidget, reason: 'another person going offline changes nothing');

      socket.fire('presence:update', {
        'userId': 'u-esi',
        'online': false,
        'lastActiveAt': DateTime.now().toUtc().subtract(const Duration(minutes: 5)).toIso8601String(),
      });
      await tester.pump();
      expect(find.text('Active 5m ago'), findsOneWidget);

      socket.fire('presence:update', {'userId': 'u-esi', 'online': true, 'lastActiveAt': null});
      await tester.pump();
      expect(find.text('Active now'), findsOneWidget);
    });

    testWidgets('never active (or a request): the handle shows instead', (tester) async {
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Hi')]);
      await openChat(tester);
      expect(find.textContaining('Active'), findsNothing);
      expect(find.text('@esi'), findsOneWidget);
    });

    testWidgets('catches up on what was sent while the connection was down, on reconnect and on resume', (
      tester,
    ) async {
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Is it still available?')]);
      await openChat(tester);
      expect(server.count('GET /api/conversations/c1'), 1);

      // Sent while the phone switched networks: no live event ever came for it.
      server.answers['GET /api/conversations/c1'] = _thread([
        _message('m2', 'Hello? Still there?', minutes: 3),
        _message('m1', 'Is it still available?'),
      ]);
      socket.fire('connect');
      await settle(tester);
      expect(find.text('Hello? Still there?'), findsOneWidget);
      expect(server.count('GET /api/conversations/c1'), 2);

      server.answers['GET /api/conversations/c1'] = _thread([
        _message('m3', 'I can pick it up Friday', minutes: 6),
        _message('m2', 'Hello? Still there?', minutes: 3),
        _message('m1', 'Is it still available?'),
      ]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.text('I can pick it up Friday'), findsOneWidget);
      ChatSocketService.instance.disconnect(); // the reconnect above started a ping timer on the test clock
      expect(find.text('Hello? Still there?'), findsOneWidget);
    });

    testWidgets('a chat behind another screen is not fetched (that would mark it read)', (tester) async {
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Hi')]);
      await openChat(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Profile'))));
      await settle(tester);

      socket.fire('connect');
      await settle(tester);
      expect(server.count('GET /api/conversations/c1'), 1);
      await tester.pumpWidget(const SizedBox());
      ChatSocketService.instance.disconnect();
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('Messages', () {
    final activeDot = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Active now');
    Map<String, dynamic> inbox({required bool online}) => {
      'success': true,
      'data': {
        'items': [
          {
            'id': 'c1',
            'otherParty': {'id': 'u-esi', 'username': 'esi', 'name': 'Esi Mensah', 'online': online},
            'preview': 'Hi',
            'updatedAt': _t0.toIso8601String(),
            'unread': false,
            'status': 'open',
          },
        ],
        'nextCursor': null,
      },
    };

    testWidgets('a green dot for who is active, following them live', (tester) async {
      server.answers['GET /api/conversations'] = inbox(online: true);
      setBoardViewport(tester, height: 900);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const Scaffold(body: ChatsBody())));
      await settle(tester);
      expect(activeDot, findsOneWidget);

      socket.fire('presence:update', {'userId': 'u-esi', 'online': false, 'lastActiveAt': null});
      await tester.pump();
      expect(activeDot, findsNothing);

      socket.fire('presence:update', {'userId': 'u-esi', 'online': true, 'lastActiveAt': null});
      await tester.pump();
      expect(activeDot, findsOneWidget);
    });
  });

  group('the connection', () {
    testWidgets('pings every 30 s while connected, so the other person sees "Active now"', (tester) async {
      // A fresh connection made inside the test, so its timer runs on the test's clock.
      ChatSocketService.instance.connect(force: true);
      socket
        ..connected = true
        ..fire('connect');
      expect(socket.emitted.where((e) => e == 'presence:ping'), isEmpty);

      await tester.pump(const Duration(seconds: 31));
      expect(socket.emitted.where((e) => e == 'presence:ping'), hasLength(1));
      await tester.pump(const Duration(seconds: 30));
      expect(socket.emitted.where((e) => e == 'presence:ping'), hasLength(2));

      ChatSocketService.instance.disconnect();
      await tester.pump(const Duration(seconds: 60));
      expect(socket.emitted.where((e) => e == 'presence:ping'), hasLength(2), reason: 'stops when signed out');
    });
  });

  group('Home', () {
    Widget header() => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: FeedHomeHeader(filter: FeedAvailabilityFilter.all, onFilterChanged: (_) {}),
      ),
    );

    testWidgets("the messages button lights up as someone's message arrives, not for my own", (tester) async {
      setBoardViewport(tester, height: 900);
      await tester.pumpWidget(header());
      await settle(tester);
      expect(find.byType(FeedUnreadDot), findsNothing);

      socket.fire('message:new', {..._message('m9', 'Mine', from: 'jordanlee'), 'conversationId': 'c1'});
      await tester.pump();
      expect(find.byType(FeedUnreadDot), findsNothing, reason: 'my own message, from another device');

      socket.fire('message:new', {..._message('m10', 'Hi there'), 'conversationId': 'c1'});
      await tester.pump();
      expect(find.byType(FeedUnreadDot), findsOneWidget);
      // The real count follows (2 s later); the fake server says 0 here, so let it settle.
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
    });
  });
}
