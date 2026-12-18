import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/chat_service.dart';

/// Messages is ready before it is opened (18 Dec 2026): the list, requests and recent chats are
/// fetched in the background, so even a new account's first open shows at once. A chat with
/// unread messages is never fetched: opening one marks it read and tells the sender "seen".

// Relative to now: the cache stamps what it keeps with the real clock.
final _t0 = DateTime.now().toUtc().subtract(const Duration(hours: 1));

Map<String, dynamic> _chat(String id, {bool unread = false, int minutes = 0}) => {
  'id': id,
  'otherParty': {'id': 'u-$id', 'username': 'p$id', 'name': 'Person $id'},
  'preview': 'Hi',
  'updatedAt': _t0.add(Duration(minutes: minutes)).toIso8601String(),
  'unread': unread,
  'status': 'open',
};

class _Server implements HttpClientAdapter {
  List<Map<String, dynamic>> inbox = [];
  final requests = <String>[];

  Iterable<String> get threadFetches =>
      requests.where((r) => r.startsWith('GET /api/conversations/c'));

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add('${options.method} $path');
    Object data = {'items': <Object>[], 'nextCursor': null};
    if (path == '/api/conversations') {
      data = {'items': inbox, 'nextCursor': null};
    } else if (path.startsWith('/api/conversations/c')) {
      data = {
        'id': path.split('/').last,
        'status': 'open',
        'otherParty': {'id': 'u', 'username': 'p', 'name': 'P'},
        'messages': {'items': <Object>[], 'nextCursor': null},
      };
    }
    return ResponseBody.fromString(jsonEncode({'success': true, 'data': data}), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  var now = _t0.add(const Duration(hours: 1));

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await CacheService.instance.initInMemory();
  });

  setUp(() {
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.user = const AuthUser(username: 'jordanlee', name: 'Jordan Lee', email: 'j@example.test');
    AuthSession.instance.accessToken = 'token';
    now = _t0.add(const Duration(hours: 1));
    ChatService.instance.clock = () => now;
    ChatService.instance.resetWarmUp();
  });

  tearDown(() async {
    ChatService.instance.clock = DateTime.now;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    await CacheService.instance.clearAll();
  });

  test('a new account: the empty list and requests are kept, so Messages opens at once', () async {
    expect(ChatService.instance.peekInbox(), isNull);
    await ChatService.instance.warmUp();
    expect(ChatService.instance.peekInbox()?.items, isEmpty);
    expect(ChatService.instance.peekRequests()?.items, isEmpty);
    expect(server.threadFetches, isEmpty);
  });

  test('read chats are kept ready; a chat with unread messages is never fetched', () async {
    server.inbox = [_chat('c1', unread: true), _chat('c2'), _chat('c3')];
    await ChatService.instance.warmUp();
    expect(server.threadFetches, ['GET /api/conversations/c2', 'GET /api/conversations/c3']);
    expect(ChatService.instance.peekThread('c2'), isNotNull);
    expect(ChatService.instance.peekThread('c1'), isNull, reason: 'fetching it would mark it seen');
  });

  test('only the most recent five chats', () async {
    server.inbox = [for (var i = 0; i < 8; i++) _chat('c$i', minutes: -i)];
    await ChatService.instance.warmUp();
    expect(server.threadFetches, hasLength(ChatService.warmThreads));
  });

  test('a chat already kept since its last message is not fetched again', () async {
    server.inbox = [_chat('c1')];
    await ChatService.instance.warmUp();
    expect(server.threadFetches, hasLength(1));

    server.requests.clear();
    await ChatService.instance.warmUp(force: true);
    expect(server.threadFetches, isEmpty, reason: 'the kept copy is newer than its last message');

    // A newer message in that chat (read, e.g. sent from another device): fetched again.
    server.inbox = [_chat('c1', minutes: 24 * 60)];
    await ChatService.instance.warmUp(force: true);
    expect(server.threadFetches, ['GET /api/conversations/c1']);
  });

  test('at most once a minute on its own; a new message forces it', () async {
    await ChatService.instance.warmUp();
    server.requests.clear();

    now = now.add(const Duration(seconds: 30));
    await ChatService.instance.warmUp();
    expect(server.requests, isEmpty);

    await ChatService.instance.warmUp(force: true);
    expect(server.requests, contains('GET /api/conversations'));

    server.requests.clear();
    now = now.add(const Duration(minutes: 2));
    await ChatService.instance.warmUp();
    expect(server.requests, contains('GET /api/conversations'));
  });

  test('signed out: nothing is fetched', () async {
    AuthSession.instance.accessToken = null;
    await ChatService.instance.warmUp();
    expect(server.requests, isEmpty);
  });
}
