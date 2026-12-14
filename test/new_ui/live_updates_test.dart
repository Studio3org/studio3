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
import 'package:studio3/models/chat_message.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/conversation_thread_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/chat_socket_service.dart';
import 'package:studio3/services/engagement_store.dart';
import 'package:studio3/services/saved_content_store.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/content_detail_loader.dart';
import 'package:studio3/widgets/piece_detail/piece_comment_sheet.dart';

import 'golden_harness.dart';

/// Live updates and staleness: the socket keeps its token current and keeps every screen's
/// listeners and rooms across reconnects; a comment or message of mine shows once; chat
/// sends don't wait on each other; like counts take a newer server copy; Saved follows the
/// server without undoing a tap made meanwhile.

/// A Socket.IO connection that does nothing on its own: the test connects it and fires events.
class _FakeConnection implements ChatSocketConnection {
  _FakeConnection(this.token);

  final String token;
  @override
  bool connected = false;
  bool disposed = false;
  final _handlers = <String, List<void Function(dynamic)>>{};
  final emitted = <(String, dynamic)>[];

  @override
  void on(String event, void Function(dynamic data) handler) => (_handlers[event] ??= []).add(handler);

  @override
  void emit(String event, dynamic data) => emitted.add((event, data));

  @override
  void dispose() {
    disposed = true;
    connected = false;
  }

  void fire(String event, [dynamic data]) {
    for (final h in List.of(_handlers[event] ?? const <void Function(dynamic)>[])) {
      h(data);
    }
  }

  void connectNow() {
    connected = true;
    fire('connect');
  }

  Iterable<dynamic> joins(String event) => emitted.where((e) => e.$1 == event).map((e) => e.$2);
}

String _jwt(DateTime exp) {
  String part(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'sub': 'u1', 'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

final _connections = <_FakeConnection>[];

void _useFakeSockets() {
  _connections.clear();
  final socket = ChatSocketService.instance;
  socket.debugConnectionFactory = (url, token, currentToken) {
    final c = _FakeConnection(token);
    _connections.add(c);
    return c;
  };
}

Future<void> _microtasks() => Future<void>.delayed(Duration.zero);

/// The server for the widget tests. Comment and message posts wait on [gates] in order.
class _Server implements HttpClientAdapter {
  final requests = <({String method, String path, Object? body})>[];
  final gates = <Completer<void>>[];
  var failMessages = <String>{};

  /// New chats: the lookup for an existing one and the start wait on these when set; the
  /// lookup finds [existing] (null: none).
  Completer<void>? lookupGate;
  Completer<void>? startGate;
  String? existing;
  var nextId = 100;

  Iterable<({String method, String path, Object? body})> to(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, body: options.data));
    Object json = {'success': true, 'data': {}};
    var status = 200;
    switch ('${options.method} $path') {
      case 'GET /api/pieces/p1':
        json = {'success': true, 'data': _piece(likes: 20, liked: true)};
      case 'GET /api/pieces/p1/related-posts':
        json = {'success': true, 'data': <Object>[]};
      case 'GET /api/posts/s1/comments':
        json = {'success': true, 'data': {'items': <Object>[], 'nextCursor': null}};
      case 'POST /api/posts/s1/comments':
        if (gates.isNotEmpty) await gates.removeAt(0).future;
        json = {
          'success': true,
          'data': {
            'id': 'cm1',
            'body': (options.data as Map)['body'],
            'author': {'username': 'jordanlee', 'name': 'Jordan Lee'},
          },
        };
      case 'GET /api/conversations/with/esi':
        await lookupGate?.future;
        json = {
          'success': true,
          'data': {
            'conversation': existing == null ? null : {'id': existing, 'status': 'open', 'otherParty': {'id': 'u-esi', 'username': 'esi'}},
          },
        };
      case 'POST /api/conversations':
        await startGate?.future;
        json = {'success': true, 'data': {'id': 'c1', 'status': 'open'}};
      case 'GET /api/conversations/c1':
        json = {
          'success': true,
          'data': {'id': 'c1', 'status': 'open', 'otherParty': {'id': 'u-esi', 'username': 'esi'}, 'messages': <Object>[]},
        };
      case 'POST /api/conversations/c1/messages':
        final body = (options.data as Map)['body'] as String;
        final gate = gates.isNotEmpty ? gates.removeAt(0) : null;
        await gate?.future;
        if (failMessages.contains(body)) {
          status = 500;
          json = {'success': false, 'message': 'down'};
        } else {
          json = {
            'success': true,
            'data': {
              'id': 'm${nextId++}',
              'body': body,
              'sender': {'username': 'jordanlee', 'name': 'Jordan Lee'},
              'createdAt': DateTime.now().toUtc().toIso8601String(),
            },
          };
        }
    }
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _piece({required int likes, required bool liked}) => {
  'id': 'p1',
  'title': 'Bodies in Color',
  'status': 'live',
  'isForSale': false,
  'mediaUrl': '',
  'likeCount': likes,
  'isLiked': liked,
  'author': {'username': 'amara', 'name': 'Amara Osei'},
};

final _files = Directory.systemTemp.createTempSync('studio3_live_updates');

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => _files.path,
    );
    await CacheService.instance.init();
  });

  setUp(() {
    _useFakeSockets();
    AuthSession.instance.user = const AuthUser(
      username: 'jordanlee',
      name: 'Jordan Lee',
      email: 'jordan@email.com',
      onboardingComplete: true,
    );
  });

  tearDown(() async {
    final socket = ChatSocketService.instance;
    socket.disconnect();
    socket.debugConnectionFactory = null;
    socket.debugRefreshToken = null;
    socket.clock = DateTime.now;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    EngagementStore.instance.clear();
    EngagementStore.instance.clock = DateTime.now;
    await SavedContentStore.instance.clearLocal();
    SavedContentStore.instance.clock = DateTime.now;
  });

  group('socket', () {
    test('a new token reconnects; listeners and rooms carry over; the old socket is let go', () async {
      final socket = ChatSocketService.instance;
      final t1 = _jwt(DateTime.now().add(const Duration(minutes: 15)));
      final t2 = _jwt(DateTime.now().add(const Duration(minutes: 30)));
      AuthSession.instance.accessToken = t1;
      socket.connect();
      socket.connect(); // same token: no second socket
      expect(_connections, hasLength(1));
      _connections[0].connectNow();

      final got = <String>[];
      void onMessage(String conversationId, ChatMessage m) => got.add('${m.id}@$conversationId');
      final inbox = <String>[];
      void onInbox(String conversationId, ChatMessage m) => inbox.add(m.id);
      socket.onNewMessage(onMessage);
      socket.onNewMessage(onInbox);
      socket.joinConversation('c1');
      socket.joinTarget(targetType: 'piece', targetId: 'p1');
      expect(_connections[0].joins('conversation:join'), [
        {'conversationId': 'c1'},
      ]);
      expect(_connections[0].joins('target:join'), [
        {'targetType': 'piece', 'targetId': 'p1'},
      ]);

      // The REST layer refreshed the token: the socket follows with it.
      await AuthSession.instance.updateToken(t2);
      await _microtasks();
      expect(_connections, hasLength(2));
      expect(_connections[0].disposed, isTrue);
      expect(_connections[1].token, t2);

      // On connect the rooms are joined again, and the listeners hear the new socket only.
      _connections[1].connectNow();
      expect(_connections[1].joins('conversation:join'), [
        {'conversationId': 'c1'},
      ]);
      expect(_connections[1].joins('target:join'), [
        {'targetType': 'piece', 'targetId': 'p1'},
      ]);
      _connections[0].fire('message:new', {'id': 'old', 'conversationId': 'c1'});
      _connections[1].fire('message:new', {'id': 'm1', 'conversationId': 'c1'});
      expect(got, ['m1@c1']);
      expect(inbox, ['m1']);

      // A dropped connection that comes back joins again too.
      _connections[1].connected = false;
      _connections[1].connectNow();
      expect(_connections[1].joins('conversation:join'), hasLength(2));

      // Each screen removes only its own listener; a left room isn't joined again.
      socket.offNewMessage(onMessage);
      _connections[1].fire('message:new', {'id': 'm2', 'conversationId': 'c1'});
      expect(got, ['m1@c1']);
      expect(inbox, ['m1', 'm2']);
      socket.leaveConversation('c1');
      expect(_connections[1].joins('conversation:leave'), [
        {'conversationId': 'c1'},
      ]);
      expect(socket.debugJoinedConversations, isEmpty);
      expect(socket.debugJoinedTargets, {'piece|p1'});
    });

    test('back from the background with an expired token: refreshed once, one new socket', () async {
      final socket = ChatSocketService.instance;
      final expired = _jwt(DateTime.now().subtract(const Duration(minutes: 1)));
      final fresh = _jwt(DateTime.now().add(const Duration(minutes: 15)));
      AuthSession.instance.accessToken = expired;
      socket.connect();
      expect(_connections, hasLength(1));
      var refreshes = 0;
      socket.debugRefreshToken = () async {
        refreshes++;
        await AuthSession.instance.updateToken(fresh);
      };

      // Resume and the network coming back at the same moment: one refresh, one socket.
      await Future.wait([socket.ensureConnected(), socket.ensureConnected()]);
      await _microtasks();
      expect(refreshes, 1);
      expect(_connections, hasLength(2));
      expect(_connections.last.token, fresh);

      // Connected with a good token: nothing more to do.
      _connections.last.connectNow();
      await socket.ensureConnected();
      expect(_connections, hasLength(2));
      expect(refreshes, 1);
    });

    test('refused for an old token: refreshed (at most once in 30 s) and reconnected', () async {
      final socket = ChatSocketService.instance;
      var now = DateTime.now();
      socket.clock = () => now;
      final expired = _jwt(now.subtract(const Duration(seconds: 5)));
      AuthSession.instance.accessToken = expired;
      var refreshes = 0;
      socket.debugRefreshToken = () async => refreshes++; // the refresh itself fails to change it
      socket.connect();
      _connections[0].fire('connect_error', 'unauthorized');
      await _microtasks();
      _connections[0].fire('connect_error', 'unauthorized');
      await _microtasks();
      expect(refreshes, 1);

      now = now.add(const Duration(seconds: 31));
      final fresh = _jwt(now.add(const Duration(minutes: 15)));
      socket.debugRefreshToken = () async {
        refreshes++;
        await AuthSession.instance.updateToken(fresh);
      };
      _connections[0].fire('connect_error', 'unauthorized');
      await _microtasks();
      await _microtasks();
      expect(refreshes, 2);
      expect(_connections.last.token, fresh);
    });
  });

  group('EngagementStore', () {
    test('a server copy fetched after the like replaces its count; an older one does not', () {
      final store = EngagementStore.instance;
      var now = DateTime(2026, 12, 11, 12);
      store.clock = () => now;
      store.setLiked('p1', true, likeCount: 13);

      // Fetched before the like (a stale request): the like stands.
      store.acceptServer('p1', requestedAt: now.subtract(const Duration(seconds: 1)), liked: false, likeCount: 12);
      expect(store.resolveLiked('p1', false), isTrue);
      expect(store.resolveLikeCount('p1', 0), 13);

      // Fetched later: others liked it too.
      now = now.add(const Duration(seconds: 10));
      store.acceptServer('p1', requestedAt: now, liked: true, likeCount: 20);
      expect(store.resolveLikeCount('p1', 0), 20);

      // While this phone's own like request is out, nothing replaces the optimistic value.
      now = now.add(const Duration(seconds: 10));
      store.setLiked('p1', false, likeCount: 19);
      store.beginWrite('p1');
      now = now.add(const Duration(seconds: 1));
      store.acceptServer('p1', requestedAt: now, liked: true, likeCount: 20);
      expect(store.resolveLiked('p1', true), isFalse);
      store.endWrite('p1');
      now = now.add(const Duration(seconds: 1));
      store.acceptServer('p1', requestedAt: now, liked: false, likeCount: 25);
      expect(store.resolveLikeCount('p1', 0), 25);

      // Comment counts work the same way.
      store.setCommentCount('s1', 4);
      now = now.add(const Duration(seconds: 1));
      store.acceptServer('s1', requestedAt: now, commentCount: 6);
      expect(store.resolveCommentCount('s1', 0), 6);

      // Nothing set here: nothing to replace, the server value shows as it is.
      store.acceptServer('p9', requestedAt: now, likeCount: 3);
      expect(store.likeCountOverride('p9'), isNull);
    });
  });

  test('piece detail: a cached copy shows first; the fresh copy replaces it and its like count', () async {
    final server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.accessToken = 'token';
    final store = EngagementStore.instance;
    // Liked on this phone a minute ago; the piece was cached (12 likes) five minutes ago.
    store.clock = () => DateTime.now().subtract(const Duration(minutes: 1));
    store.setLiked('p1', true, likeCount: 13);
    await CacheService.instance.writeRaw(
      'piece.p1',
      jsonEncode({
        'savedAt': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
        'data': {'success': true, 'data': _piece(likes: 12, liked: false)},
      }),
    );
    final seed = FeedPreviewItem.fromPieceSummary(PieceSummary.fromJson(_piece(likes: 12, liked: false)));
    final updates = <FeedPreviewItem>[];
    final first = await ContentDetailLoader.loadPiece(seed, onUpdate: updates.add);
    // At once, from the cache, with this phone's like over it.
    expect(first.likeCount, 13);
    expect(first.isLiked, isTrue);
    for (var i = 0; i < 5 && updates.where((u) => u.likeCount == 20).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    // Then the server's copy (others liked it too) wins over the older override.
    expect(updates.last.likeCount, 20);
    expect(store.resolveLikeCount('p1', 0), 20);
    expect(server.to('GET', '/api/pieces/p1/related-posts'), hasLength(1));
    await CacheService.instance.invalidate('piece.p1');
  });

  group('Saved', () {
    StudioEvent event(String id, {bool saved = true}) => StudioEvent.fromJson({
      'id': id,
      'title': 'Event $id',
      'startsAt': '2026-12-20T18:00:00Z',
      'endsAt': '2026-12-20T21:00:00Z',
      'saved': saved,
    });

    test('a full server list drops what was unsaved elsewhere, but never undoes a tap made meanwhile', () {
      AuthSession.instance.accessToken = 'token';
      final store = SavedContentStore.instance;
      var now = DateTime(2026, 12, 11, 12);
      store.clock = () => now;
      // Saved earlier (long before the request).
      store.saveEvent(event('e1'));
      store.saveEvent(event('e2'));
      store.saveEvent(event('e3'));
      now = now.add(const Duration(minutes: 5));
      final requestedAt = now;

      // While the list is on its way: e3 unsaved and e4 saved on this phone.
      now = now.add(const Duration(seconds: 2));
      store.unsave('e3');
      store.saveEvent(event('e4'));

      // The list, asked for before those taps: e1 and e3 (e2 was unsaved on another device).
      store.applyServerSaved(
        kinds: const {SavedContentKind.event},
        requestedAt: requestedAt,
        events: [event('e1'), event('e3')],
      );
      expect(store.isSaved('e1'), isTrue);
      expect(store.isSaved('e2'), isFalse, reason: 'gone from the server: pruned');
      expect(store.isSaved('e3'), isFalse, reason: 'unsaved here after the request started');
      expect(store.isSaved('e4'), isTrue, reason: 'saved here after the request started');

      // A kept copy (not a full answer) only adds.
      store.applyServerSaved(
        kinds: const {SavedContentKind.event},
        requestedAt: DateTime.fromMillisecondsSinceEpoch(0),
        events: [event('e5')],
        prune: false,
      );
      expect(store.isSaved('e4'), isTrue);
      expect(store.isSaved('e5'), isTrue);
    });

    test("an event's saved flag from the server seeds Saved; an optimistic toggle rolls back on failure", () async {
      AuthSession.instance.accessToken = 'token';
      final store = SavedContentStore.instance;
      var now = DateTime(2026, 12, 11, 12);
      store.clock = () => now;
      store.absorbServerEvents([event('e1'), event('e2', saved: false)], requestedAt: now);
      expect(store.isSaved('e1'), isTrue, reason: 'saved on another device');
      expect(store.isSaved('e2'), isFalse);

      // Unsave: off at once; the server refuses, so it comes back. A second tap meanwhile does nothing.
      final gate = Completer<void>();
      var sends = 0;
      final first = store.toggleEventOptimistic(event('e1'), send: (saved) async {
        sends++;
        await gate.future;
        throw Exception('down');
      });
      expect(store.isSaved('e1'), isFalse);
      expect(await store.toggleEventOptimistic(event('e1'), send: (_) async => sends++), isFalse);
      gate.complete();
      await expectLater(first, throwsException);
      expect(sends, 1);
      expect(store.isSaved('e1'), isTrue);

      // Signed out, every flag is false: ignored.
      AuthSession.instance.accessToken = null;
      now = now.add(const Duration(minutes: 5));
      store.absorbServerEvents([event('e1', saved: false)], requestedAt: now);
      expect(store.isSaved('e1'), isTrue);
    });
  });

  group('widgets', () {
    late _Server server;
    setUp(() {
      server = _Server();
      ApiClient.instance.debugUseAdapter(server);
      AuthSession.instance.accessToken = _jwt(DateTime.now().add(const Duration(minutes: 15)));
      ChatSocketService.instance.connect();
      _connections.single.connectNow();
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('my comment comes back over the socket before the post returns: it shows once, counted once', (
      tester,
    ) async {
      setBoardViewport(tester, height: 900);
      final counts = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: PieceCommentSheet(
              contentId: 's1',
              isScene: true,
              scrollController: ScrollController(),
              commentCount: 3,
              onCountChanged: counts.add,
            ),
          ),
        ),
      );
      await settle(tester);
      expect(_connections.single.joins('target:join'), [
        {'targetType': 'post', 'targetId': 's1'},
      ]);

      final gate = Completer<void>();
      server.gates.add(gate);
      await tester.enterText(find.byType(TextField), 'Nice work');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send'));
      await settle(tester);
      expect(find.text('Nice work'), findsOneWidget);
      expect(counts, [4], reason: 'counted as it shows');

      // The server's broadcast to the room reaches me first.
      _connections.single.fire('comment:new', {
        'id': 'cm1',
        'body': 'Nice work',
        'targetType': 'post',
        'targetId': 's1',
        'author': {'username': 'jordanlee', 'name': 'Jordan Lee'},
      });
      await tester.pump();
      expect(find.text('Nice work'), findsOneWidget);

      gate.complete();
      await settle(tester);
      expect(server.to('POST', '/api/posts/s1/comments'), hasLength(1));
      expect(find.text('Nice work'), findsOneWidget);
      expect(counts, [4]);

      // Someone else's comment arrives live: shown and counted, here and for the Reels overlay.
      _connections.single.fire('comment:new', {
        'id': 'cm2',
        'body': 'Lovely',
        'targetType': 'post',
        'targetId': 's1',
        'author': {'username': 'esi', 'name': 'Esi Owusu'},
      });
      await tester.pump();
      expect(find.text('Lovely'), findsOneWidget);
      expect(counts, [4, 5]);
      expect(EngagementStore.instance.resolveCommentCount('s1', 0), 5);
      await tester.pumpWidget(const SizedBox());
      expect(ChatSocketService.instance.debugListenerCount('comment:new'), 0);
      expect(ChatSocketService.instance.debugJoinedTargets, isEmpty);
    });

    testWidgets('chat: a second message goes while the first is still sending; in order; each fails alone', (
      tester,
    ) async {
      setBoardViewport(tester, height: 900);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const ConversationThreadPage(
            conversationId: 'c1',
            otherPartyUsername: 'esi',
            otherPartyName: 'Esi Owusu',
            otherPartyAvatarUrl: null,
          ),
        ),
      );
      await settle(tester);
      expect(ChatSocketService.instance.debugJoinedConversations, {'c1'});

      final first = Completer<void>();
      final second = Completer<void>();
      final third = Completer<void>();
      server.gates.addAll([first, second, third]);
      server.failMessages = {'Second'};
      final field = find.byType(TextField);
      for (final text in ['First', 'Second', 'Third']) {
        await tester.enterText(field, text);
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Send'));
        await tester.pump();
      }
      // All three show at once, in order, while only the first request is out.
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('Third'), findsOneWidget);
      expect(tester.getTopLeft(find.text('First')).dy, lessThan(tester.getTopLeft(find.text('Second')).dy));
      expect(tester.getTopLeft(find.text('Second')).dy, lessThan(tester.getTopLeft(find.text('Third')).dy));
      await settle(tester);
      expect(server.to('POST', '/api/conversations/c1/messages').map((r) => (r.body as Map)['body']), ['First']);

      // The first comes back over the socket before its send returns: one bubble.
      _connections.single.fire('message:new', {
        'id': 'm100', // the id its send will return
        'conversationId': 'c1',
        'body': 'First',
        'sender': {'username': 'jordanlee'},
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
      await tester.pump();
      expect(find.text('First'), findsOneWidget);

      first.complete();
      await settle(tester);
      second.complete();
      await settle(tester);
      third.complete();
      await settle(tester);
      expect(
        server.to('POST', '/api/conversations/c1/messages').map((r) => (r.body as Map)['body']),
        ['First', 'Second', 'Third'],
      );
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Third'), findsOneWidget);
      // The failed one leaves the thread; its text is back in the composer.
      expect(find.descendant(of: find.byType(ListView), matching: find.text('Second')), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, 'Second');
      expect(find.text("Couldn't send. Try again."), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(const SizedBox());
      expect(ChatSocketService.instance.debugListenerCount('message:new'), 0);
      expect(ChatSocketService.instance.debugJoinedConversations, isEmpty);
    });

    Widget newChat() => MaterialApp(
          theme: AppTheme.light,
          home: const ConversationThreadPage(
            conversationId: null,
            otherPartyUsername: 'esi',
            otherPartyName: 'Esi Owusu',
            otherPartyAvatarUrl: null,
          ),
        );

    // Merge review, 14 Dec: rooms are counted, and the page joined twice but left once, so
    // the room was rejoined on every reconnect after the chat closed.
    testWidgets('a new chat started while the lookup is still out joins its room once and leaves it', (tester) async {
      setBoardViewport(tester, height: 900);
      server.lookupGate = Completer<void>();
      server.existing = 'c1';
      await tester.pumpWidget(newChat());
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send'));
      await settle(tester);
      expect(server.to('POST', '/api/conversations'), hasLength(1));
      expect(ChatSocketService.instance.debugJoinedConversations, {'c1'});
      // The lookup comes back with the same chat.
      server.lookupGate!.complete();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
      expect(ChatSocketService.instance.debugJoinedConversations, isEmpty);
      expect(ChatSocketService.instance.debugListenerCount('message:new'), 0);
    });

    // Merge review, 14 Dec: a message written while the first was starting the chat, with the
    // page then closed, started a second chat.
    testWidgets('a message queued behind the one starting the chat goes to that chat, page open or not', (tester) async {
      setBoardViewport(tester, height: 900);
      server.startGate = Completer<void>();
      await tester.pumpWidget(newChat());
      await settle(tester);
      final field = find.byType(TextField);
      for (final text in ['First', 'Second']) {
        await tester.enterText(field, text);
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Send'));
        await tester.pump();
      }
      await tester.pumpWidget(const SizedBox());
      server.startGate!.complete();
      await settle(tester);
      expect(server.to('POST', '/api/conversations'), hasLength(1));
      expect(server.to('POST', '/api/conversations/c1/messages').map((r) => (r.body as Map)['body']), ['Second']);
    });
  });
}
