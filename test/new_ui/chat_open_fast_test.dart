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
import 'package:studio3/screens/conversation_thread_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/chat_service.dart';
import 'package:studio3/services/chat_socket_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/feed_skeleton.dart';
import 'package:studio3/widgets/inbox/chats_body.dart';
import 'package:studio3/widgets/studio_loading.dart';

import 'golden_harness.dart';

/// Chats open on the copy the phone kept and refresh over it: Messages and a chat opened
/// before show at once, not a spinner every time. What arrives meanwhile isn't lost.

class _Connection implements ChatSocketConnection {
  @override
  bool connected = false;
  final _handlers = <String, List<void Function(dynamic)>>{};

  @override
  void on(String event, void Function(dynamic data) handler) => (_handlers[event] ??= []).add(handler);

  @override
  void emit(String event, dynamic data) {}

  @override
  void dispose() => connected = false;

  void fire(String event, dynamic data) {
    for (final h in List.of(_handlers[event] ?? const <void Function(dynamic)>[])) {
      h(data);
    }
  }
}

final _t0 = DateTime.utc(2026, 12, 14, 9);

Map<String, dynamic> _message(String id, String body, {int minutes = 0, String from = 'esi'}) => {
  'id': id,
  'body': body,
  'sender': {'username': from, 'name': from == 'esi' ? 'Esi Mensah' : 'Jordan Lee'},
  'createdAt': _t0.add(Duration(minutes: minutes)).toIso8601String(),
};

/// The API's answer for chat c1, newest message first.
Map<String, dynamic> _thread(List<Map<String, dynamic>> newestFirst) => {
  'success': true,
  'data': {
    'id': 'c1',
    'status': 'open',
    'otherParty': {'id': 'u-esi', 'username': 'esi', 'name': 'Esi Mensah'},
    'messages': {'items': newestFirst, 'nextCursor': null},
  },
};

Map<String, dynamic> _inbox(List<String> names) => {
  'success': true,
  'data': {
    'items': [
      for (final (i, name) in names.indexed)
        {
          'id': 'c$i',
          'otherParty': {'id': 'u$i', 'username': name.toLowerCase(), 'name': name},
          'preview': 'Hi from $name',
          'updatedAt': _t0.subtract(Duration(minutes: i)).toIso8601String(),
          'unread': false,
          'status': 'open',
        },
    ],
    'nextCursor': null,
  },
};

class _Server implements HttpClientAdapter {
  final gates = <String, Completer<void>>{};
  final answers = <String, Object>{};
  final failing = <String>{};
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final key = '${options.method} ${options.uri.path}';
    requests.add(key);
    await gates[key]?.future;
    var status = 200;
    Object json = answers[key] ?? {'success': true, 'data': {'items': <Object>[], 'nextCursor': null}};
    if (key == 'POST /api/conversations/c1/messages') {
      json = {'success': true, 'data': _message('m-sent', (options.data as Map)['body'] as String, minutes: 30, from: 'jordanlee')};
    }
    if (failing.contains(key)) {
      status = 500;
      json = {'success': false, 'message': 'down'};
    }
    return ResponseBody.fromString(jsonEncode(json), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

final _files = Directory.systemTemp.createTempSync('studio3_chat_open_fast');

void main() {
  late _Server server;
  late _Connection socket;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => _files.path,
    );
    // In memory: a disk write the chat starts under the test's fake clock never finishes, and
    // the next cache call (tearDown's clearAll) then waits on it forever.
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
    ChatSocketService.instance.debugConnectionFactory = (url, token, currentToken) => socket = _Connection();
    ChatSocketService.instance.connect();
    socket
      ..connected = true
      ..fire('connect', null);
  });

  tearDown(() async {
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
    await tester.pump();
  }

  group('a chat', () {
    testWidgets('opened for the first time waits on the server, then is kept', (tester) async {
      final gate = server.gates['GET /api/conversations/c1'] = Completer<void>();
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Is it still available?')]);
      await openChat(tester);
      expect(find.byType(StudioLoadingBody), findsOneWidget);

      gate.complete();
      await settle(tester);
      expect(find.byType(StudioLoadingBody), findsNothing);
      expect(find.text('Is it still available?'), findsOneWidget);
      expect(ChatService.instance.peekThread('c1')?.messages.map((m) => m.id), ['m1']);
    });

    testWidgets('opened before shows its kept copy at once, then the server\'s over it', (tester) async {
      await CacheService.instance.write(
        ChatService.threadCacheKey('c1'),
        _thread([_message('m1', 'Is it still available?')]),
      );
      final gate = server.gates['GET /api/conversations/c1'] = Completer<void>();
      server.answers['GET /api/conversations/c1'] = _thread([
        _message('m2', 'Yes, it is', minutes: 5, from: 'jordanlee'),
        _message('m1', 'Is it still available?'),
      ]);
      await openChat(tester);

      expect(find.byType(StudioLoadingBody), findsNothing, reason: 'no spinner over a kept copy');
      expect(find.text('Is it still available?'), findsOneWidget);
      // The refresh leaves after a few async steps of the client: let them run (the gate still
      // holds the answer, so the kept copy is what's on screen).
      await settle(tester);
      expect(find.text('Is it still available?'), findsOneWidget);
      expect(find.text('Yes, it is'), findsNothing);
      expect(server.requests, contains('GET /api/conversations/c1'), reason: 'still refreshed (and marked read)');

      gate.complete();
      await settle(tester);
      expect(find.text('Is it still available?'), findsOneWidget);
      expect(find.text('Yes, it is'), findsOneWidget);
    });

    testWidgets('what is sent or arrives while the refresh is out stays after it', (tester) async {
      await CacheService.instance.write(
        ChatService.threadCacheKey('c1'),
        _thread([_message('m1', 'Is it still available?')]),
      );
      final refresh = server.gates['GET /api/conversations/c1'] = Completer<void>();
      final send = server.gates['POST /api/conversations/c1/messages'] = Completer<void>();
      // The server read the thread before either of the messages below.
      server.answers['GET /api/conversations/c1'] = _thread([_message('m1', 'Is it still available?')]);
      await openChat(tester);

      await tester.enterText(find.byType(TextField), 'Yes, it is');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pump();
      socket.fire('message:new', {..._message('m3', 'Great, I will take it', minutes: 31), 'conversationId': 'c1'});
      await tester.pump();

      refresh.complete();
      await settle(tester);
      expect(find.text('Is it still available?'), findsOneWidget);
      expect(find.text('Yes, it is'), findsOneWidget, reason: 'the bubble still sending stays');
      expect(find.text('Great, I will take it'), findsOneWidget, reason: 'the socket message stays');

      send.complete();
      await settle(tester);
      expect(find.text('Yes, it is'), findsOneWidget);
    });
  });

  group('Messages', () {
    Future<void> openInbox(WidgetTester tester) async {
      setBoardViewport(tester, height: 900);
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light, home: const Scaffold(body: ChatsBody())),
      );
      await tester.pump();
    }

    testWidgets('opens on the kept list and refreshes over it', (tester) async {
      await CacheService.instance.write(ChatService.inboxCacheKey, _inbox(['Esi Mensah', 'Kofi Boateng']));
      final gate = server.gates['GET /api/conversations'] = Completer<void>();
      server.answers['GET /api/conversations'] = _inbox(['Ama Owusu', 'Esi Mensah', 'Kofi Boateng']);
      await openInbox(tester);

      expect(find.byType(FlatListRowSkeleton), findsNothing);
      expect(find.text('Esi Mensah'), findsOneWidget);
      expect(find.text('Ama Owusu'), findsNothing);

      gate.complete();
      await settle(tester);
      expect(find.text('Ama Owusu'), findsOneWidget);
      expect(ChatService.instance.peekInbox()?.items, hasLength(3), reason: 'the new list is kept');
    });

    testWidgets('a failed refresh keeps the list up', (tester) async {
      await CacheService.instance.write(ChatService.inboxCacheKey, _inbox(['Esi Mensah']));
      server.failing.add('GET /api/conversations');
      await openInbox(tester);
      await settle(tester);
      expect(find.text('Esi Mensah'), findsOneWidget);
    });
  });
}
