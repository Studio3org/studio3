import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/chat_message.dart';
import 'api_client.dart';
import 'auth_session.dart';
import 'cache_service.dart';

class ConversationInboxPage {
  const ConversationInboxPage({required this.items, this.nextCursor});

  final List<ConversationSummary> items;
  final String? nextCursor;
}

class ChatService {
  ChatService._();
  static final ChatService instance = ChatService._();

  final _api = ApiClient.instance;

  static const inboxCacheKey = 'chat.inbox';
  static const requestsCacheKey = 'chat.requests';
  static String threadCacheKey(String id) => 'chat.thread.$id';

  /// The first page is kept on the phone ([peekInbox]): Messages opens on the last list it
  /// showed and refreshes over it, instead of a spinner every time.
  Future<ConversationInboxPage> getInbox({String? cursor, int? limit}) {
    return _getConversationPage(
      '/api/conversations',
      cursor: cursor,
      limit: limit,
      cacheAs: cursor == null || cursor.isEmpty ? inboxCacheKey : null,
    );
  }

  /// The last first page of [getInbox], if any.
  ConversationInboxPage? peekInbox() => _peekPage(inboxCacheKey);

  /// Pending message requests (recipient-side) — same shape/pagination as
  /// [getInbox], routed to a different endpoint.
  Future<ConversationInboxPage> listRequests({String? cursor, int? limit}) {
    return _getConversationPage(
      '/api/conversations/requests',
      cursor: cursor,
      limit: limit,
      cacheAs: cursor == null || cursor.isEmpty ? requestsCacheKey : null,
    );
  }

  /// The last first page of [listRequests], if any.
  ConversationInboxPage? peekRequests() => _peekPage(requestsCacheKey);

  ConversationInboxPage? _peekPage(String key) {
    try {
      return CacheService.instance.peekCache(key: key, parse: _pageOf);
    } catch (_) {
      return null; // a copy that no longer reads is only a missed head start
    }
  }

  // ---------------------------------------------------------------- preloading

  /// How often [warmUp] may run on its own (app start, back from the background).
  static const warmUpEvery = Duration(minutes: 1);

  /// How many recent chats [warmUp] keeps ready to open.
  static const warmThreads = 5;

  DateTime? _lastWarm;
  Future<void>? _warming;

  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Gets Messages ready before it is opened, like Instagram: the chat list, message
  /// requests and the most recent chats are fetched in the background into the copies
  /// Messages and a chat open on ([peekInbox], [peekRequests], [peekThread]). Then even
  /// the first open, on a new account too, shows at once instead of waiting on the server.
  ///
  /// A chat with unread messages is never fetched here: opening a chat marks it read and
  /// tells the other person it was seen, which must wait for the user to actually open it.
  /// A chat whose kept copy is already as new as its last message is skipped.
  ///
  /// Runs at most every [warmUpEvery] unless [force] (a new message arrived); never throws.
  Future<void> warmUp({bool force = false}) {
    if (!AuthSession.instance.isLoggedIn) return Future.value();
    final running = _warming;
    if (running != null) return running;
    final last = _lastWarm;
    if (!force && last != null && clock().difference(last) < warmUpEvery) return Future.value();
    _lastWarm = clock();
    return _warming = _warm().whenComplete(() => _warming = null);
  }

  Future<void> _warm() async {
    ConversationInboxPage? inbox;
    await Future.wait<void>([
      getInbox().then((page) => inbox = page, onError: (Object _) {}),
      listRequests().then((_) {}, onError: (Object _) {}),
    ]);
    final items = inbox?.items ?? const <ConversationSummary>[];
    final cache = CacheService.instance;
    for (final chat in items.where((c) => !c.unread).take(warmThreads)) {
      final saved = cache.savedAt(threadCacheKey(chat.id));
      if (saved != null && !saved.isBefore(chat.updatedAt)) continue;
      try {
        await getThread(chat.id);
      } catch (_) {
        // Offline or refused: that chat just loads when opened.
      }
    }
  }

  /// Signed out: the next account warms up from scratch.
  void resetWarmUp() {
    _lastWarm = null;
  }

  ConversationInboxPage _pageOf(Map<String, dynamic> json) {
    final data = _api.extractData(json);
    final items = _api
        .extractList(json)
        .map(ConversationSummary.fromJson)
        .toList(growable: false);
    final nextCursor =
        data is Map<String, dynamic> ? data['nextCursor'] as String? : null;
    return ConversationInboxPage(items: items, nextCursor: nextCursor);
  }

  /// "Search messages": your conversations whose other person's name or handle, or any
  /// message, contains [query] (BACKEND_CHANGES B10). Each comes with `matchPreview`.
  Future<ConversationInboxPage> searchConversations(String query, {String? cursor}) {
    return _getConversationPage(
      '/api/conversations/search',
      cursor: cursor,
      extra: {'q': query},
    );
  }

  Future<ConversationInboxPage> _getConversationPage(
    String path, {
    String? cursor,
    int? limit,
    Map<String, String>? extra,
    String? cacheAs,
  }) async {
    final query = <String, String>{...?extra};
    if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
    if (limit != null) query['limit'] = limit.toString();

    final json = await _api.get(
      path,
      query: query.isEmpty ? null : query,
      auth: true,
    );
    final page = _pageOf(json);
    // Kept for next time; the list doesn't wait for the disk.
    if (cacheAs != null) unawaited(CacheService.instance.write(cacheAs, json));
    return page;
  }

  Future<void> acceptRequest(String id) async {
    await _api.post('/api/conversations/$id/accept', auth: true);
  }

  Future<void> declineRequest(String id) async {
    await _api.post('/api/conversations/$id/decline', auth: true);
  }

  Future<ConversationCreateResult> startConversation(
    String username,
    String message, {
    String? imageUrl,
    String? videoUrl,
    String? thumbnailUrl,
    String? pieceId,
  }) async {
    final json = await _api.post(
      '/api/conversations',
      body: {
        'username': username,
        'message': message,
        if (imageUrl != null) 'imageUrl': imageUrl,
        // A video message and its poster (BACKEND_CHANGES B11).
        'videoUrl': ?videoUrl,
        'thumbnailUrl': ?thumbnailUrl,
        // Started from a piece page: the chat remembers it (BACKEND_CHANGES B9).
        'pieceId': ?pieceId,
      },
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    return ConversationCreateResult.fromJson(data);
  }

  /// Mutes or unmutes [id] for the viewer only (`ConvMenu`): messages still arrive, no alerts,
  /// and it leaves the unread badge. Returns the state the server kept.
  Future<bool> setMuted(String id, bool muted) async {
    final json = await _api.patch('/api/conversations/$id/mute', body: {'muted': muted});
    final data = _api.extractData(json);
    return data is Map<String, dynamic> ? data['muted'] as bool? ?? muted : muted;
  }

  /// Opening a chat. Its latest copy is kept on the phone ([peekThread]) so it opens on that
  /// at once and refreshes over it. The cache is cleared at sign-out with the rest.
  Future<ChatThread> getThread(String id) async {
    final json = await _api.get('/api/conversations/$id', auth: true);
    final thread = _threadOf(json);
    unawaited(CacheService.instance.write(threadCacheKey(id), json));
    return thread;
  }

  /// The last copy of [getThread] for [id], if any. Read synchronously, for a first frame.
  ChatThread? peekThread(String id) {
    try {
      return CacheService.instance.peekCache(key: threadCacheKey(id), parse: _threadOf);
    } catch (_) {
      return null;
    }
  }

  ChatThread _threadOf(Map<String, dynamic> json) =>
      ChatThread.fromJson(_api.extractData(json) as Map<String, dynamic>);

  /// Existing open/pending thread with [username], or null if compose is needed.
  Future<ConversationSummary?> findConversationWith(String username) async {
    final trimmed = username.trim();
    if (trimmed.isEmpty) return null;
    final encoded = Uri.encodeComponent(trimmed);
    final json = await _api.get(
      '/api/conversations/with/$encoded',
      auth: true,
    );
    final data = _api.extractData(json);
    if (data is! Map<String, dynamic>) return null;
    final conversation = data['conversation'];
    if (conversation is! Map<String, dynamic>) return null;
    return ConversationSummary.fromJson(conversation);
  }

  Future<ChatMessage> sendMessage(
    String id, {
    String? body,
    String? imageUrl,
    String? videoUrl,
    String? thumbnailUrl,
  }) async {
    final json = await _api.post(
      '/api/conversations/$id/messages',
      body: {
        if (body != null) 'body': body,
        if (imageUrl != null) 'imageUrl': imageUrl,
        'videoUrl': ?videoUrl,
        'thumbnailUrl': ?thumbnailUrl,
      },
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    return ChatMessage.fromJson(data);
  }

  Future<void> markRead(String id) => _api.patch('/api/conversations/$id/read');

  /// Users matching `query` (username or name) for the "new message" composer.
  Future<List<MessageableUser>> searchUsers(String query) async {
    if (query.trim().isEmpty) return const [];
    final json = await _api.get(
      '/api/conversations/search-users',
      query: {'q': query.trim()},
      auth: true,
    );
    return _api
        .extractList(json)
        .map(MessageableUser.fromJson)
        .toList(growable: false);
  }

  /// Total unread open conversations — used for the nav / inbox badge.
  Future<int> unreadCount() async {
    final json = await _api.get('/api/conversations/unread-count', auth: true);
    final data = _api.extractData(json);
    if (data is Map<String, dynamic>) {
      return (data['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }
}
