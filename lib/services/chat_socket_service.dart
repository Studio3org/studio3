import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../config/api_config.dart';
import '../models/chat_message.dart';
import 'api_client.dart';
import 'auth_session.dart';

/// The bits of a Socket.IO connection [ChatSocketService] uses, so tests can hand it a fake.
///
/// `on` must also deliver the connection's own `connect` (fired on every successful connect
/// and reconnect) and `connect_error` events, as `io.Socket` does.
abstract class ChatSocketConnection {
  bool get connected;
  void on(String event, void Function(dynamic data) handler);
  void emit(String event, dynamic data);
  void dispose();
}

/// Makes a connection to [url] authenticated with [token]. [currentToken] gives the token
/// to use for a later automatic reconnect of the same connection.
typedef ChatSocketConnectionFactory = ChatSocketConnection Function(
  String url,
  String token,
  String? Function() currentToken,
);

/// Real-time layer for chat: wraps a single Socket.IO connection authenticated
/// with the same JWT used for REST calls. REST (ChatService) remains the
/// source of truth for history/pagination; this only carries live deltas.
///
/// The server checks the token in the connection's query when it connects, and checks that
/// same token again on every room join, so a connection outlives its 15-minute access token
/// only uselessly. The service therefore reconnects whenever [AuthSession]'s token changes,
/// refreshes an expired token before reconnecting on app resume ([ensureConnected]), and
/// recovers from a `connect_error` with an old token by refreshing it once.
///
/// Listeners and joined rooms live here, not on the connection: every (re)connect re-binds
/// the listeners and joins the rooms again, so a screen that registered once keeps getting
/// events after a token renewal or network drop.
class ChatSocketService {
  ChatSocketService._();
  static final ChatSocketService instance = ChatSocketService._();

  ChatSocketConnection? _conn;
  String? _connToken;
  DateTime? _connStartedAt;
  final Set<String> _boundEvents = {};

  /// event → (owner key → raw handler). The owner key is the screen's own callback, so
  /// `off*(callback)` removes exactly that screen's listener.
  final Map<String, Map<Object, void Function(dynamic data)>> _listeners = {};

  /// Joined rooms with how many screens asked for each (two pages can share a room).
  final Map<String, int> _conversationRooms = {};
  final Map<String, int> _targetRooms = {};

  bool _sessionHooked = false;
  bool _tokenReconnectScheduled = false;
  Future<void>? _ensureFuture;
  DateTime? _lastRecoveryAt;

  /// Tests: a fake connection instead of a real Socket.IO one.
  @visibleForTesting
  ChatSocketConnectionFactory? debugConnectionFactory;

  /// Tests: stands in for [ApiClient.refreshToken].
  @visibleForTesting
  Future<void> Function()? debugRefreshToken;

  /// Tests: the clock used for token expiry and throttling.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// A token this close to expiry is refreshed before (re)connecting.
  static const _expiryMargin = Duration(seconds: 60);

  /// At most one token refresh per this long after a `connect_error`.
  static const _recoveryThrottle = Duration(seconds: 30);

  /// A connection younger than this is left to finish connecting by [ensureConnected].
  static const _connectGrace = Duration(seconds: 5);

  bool get isConnected => _conn?.connected ?? false;

  /// While connected the app tells the server it is still here, so the people it chats with
  /// see "Active now"; a connection that stops pinging lapses there after 75 s.
  static const presencePingEvery = Duration(seconds: 30);
  Timer? _presencePing;

  /// Called on every (re)connect, after the rooms are joined again: an open chat fetches
  /// what was sent while the connection was down (a network switch, the phone locked).
  final List<void Function()> _connectedHooks = [];

  void addConnectedHook(void Function() hook) {
    if (!_connectedHooks.contains(hook)) _connectedHooks.add(hook);
  }

  void removeConnectedHook(void Function() hook) => _connectedHooks.remove(hook);

  /// Opens the connection with the session's token. A no-op when a connection with that
  /// same token already exists (it reconnects by itself) unless [force] is set.
  void connect({bool force = false}) {
    _hookSession();
    final token = AuthSession.instance.accessToken;
    if (token == null || token.isEmpty) return;
    if (!force && _conn != null && _connToken == token) return;
    _conn?.dispose();
    _boundEvents.clear();
    _connToken = token;
    _connStartedAt = clock();
    final conn = (debugConnectionFactory ?? _ioConnection)(
      ApiConfig.baseUrl,
      token,
      () => AuthSession.instance.accessToken,
    );
    _conn = conn;
    conn.on('connect', (_) {
      if (!identical(_conn, conn)) return;
      _rejoinRooms();
      _presencePing?.cancel();
      _presencePing = Timer.periodic(presencePingEvery, (_) {
        if (identical(_conn, conn)) _emitIfConnected('presence:ping', const {});
      });
      for (final hook in List.of(_connectedHooks)) {
        hook();
      }
    });
    conn.on('connect_error', (_) {
      if (identical(_conn, conn)) unawaited(_recoverFromConnectError());
    });
    for (final event in _listeners.keys) {
      _bind(conn, event);
    }
  }

  /// App resumed / network back: make sure there is a live connection with a current
  /// token. Refreshes an expired (or nearly expired) token first. Concurrent calls share
  /// one run, so a burst of resume + reconnect hooks opens one socket, not several.
  Future<void> ensureConnected() {
    return _ensureFuture ??= _ensureConnected().whenComplete(() => _ensureFuture = null);
  }

  Future<void> _ensureConnected() async {
    if (!AuthSession.instance.isLoggedIn) return;
    final token = AuthSession.instance.accessToken!;
    if (_expiresSoon(token)) {
      try {
        await _refreshToken();
      } catch (_) {
        // Offline or the refresh failed: connect with what there is; the REST layer
        // handles a refused refresh (sign-out) on its own.
      }
    }
    if (!AuthSession.instance.isLoggedIn) return;
    final current = AuthSession.instance.accessToken!;
    final conn = _conn;
    if (conn != null && _connToken == current) {
      if (conn.connected) return;
      final started = _connStartedAt;
      if (started != null && clock().difference(started) < _connectGrace) return;
    }
    connect(force: true);
  }

  void disconnect() {
    _presencePing?.cancel();
    _presencePing = null;
    _connectedHooks.clear();
    _conn?.dispose();
    _conn = null;
    _connToken = null;
    _connStartedAt = null;
    _boundEvents.clear();
    _listeners.clear();
    _conversationRooms.clear();
    _targetRooms.clear();
  }

  // ---------------------------------------------------------------------------
  // Token renewal

  void _hookSession() {
    if (_sessionHooked) return;
    _sessionHooked = true;
    AuthSession.instance.addListener(_onSessionChanged);
  }

  /// A refreshed token: reconnect with it. Coalesced into one microtask, since a refresh
  /// notifies the session more than once (token, then user).
  void _onSessionChanged() {
    if (_conn == null || _tokenReconnectScheduled) return;
    _tokenReconnectScheduled = true;
    scheduleMicrotask(() {
      _tokenReconnectScheduled = false;
      final token = AuthSession.instance.accessToken;
      if (_conn == null || token == null || token.isEmpty) return;
      if (token != _connToken) connect(force: true);
    });
  }

  Future<void> _recoverFromConnectError() async {
    final now = clock();
    final last = _lastRecoveryAt;
    if (last != null && now.difference(last) < _recoveryThrottle) return;
    final token = AuthSession.instance.accessToken;
    if (token == null || token.isEmpty) return;
    if (token != _connToken) {
      _lastRecoveryAt = now;
      connect(force: true);
      return;
    }
    // Refused for an old token: refresh it; the session change reconnects. Any other
    // failure (server down) is left to the connection's own reconnect loop.
    if (!_expiresSoon(token)) return;
    _lastRecoveryAt = now;
    try {
      await _refreshToken();
    } catch (_) {}
  }

  Future<void> _refreshToken() => (debugRefreshToken ?? ApiClient.instance.refreshToken)();

  bool _expiresSoon(String token) {
    final exp = tokenExpiry(token);
    if (exp == null) return false;
    return exp.isBefore(clock().add(_expiryMargin));
  }

  /// The `exp` of a JWT, or null when [token] isn't one.
  static DateTime? tokenExpiry(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final exp = payload is Map ? payload['exp'] : null;
      if (exp is num) {
        return DateTime.fromMillisecondsSinceEpoch((exp * 1000).toInt(), isUtc: true);
      }
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // Listener and room registry

  void _bind(ChatSocketConnection conn, String event) {
    if (!_boundEvents.add(event)) return;
    conn.on(event, (data) {
      if (!identical(_conn, conn)) return;
      final handlers = _listeners[event];
      if (handlers == null || handlers.isEmpty) return;
      for (final handler in List.of(handlers.values)) {
        handler(data);
      }
    });
  }

  void _addListener(String event, Object owner, void Function(dynamic data) handler) {
    (_listeners[event] ??= {})[owner] = handler;
    final conn = _conn;
    if (conn != null) _bind(conn, event);
  }

  /// Removes [owner]'s listener, or every listener for [event] when [owner] is null.
  void _removeListener(String event, [Object? owner]) {
    if (owner == null) {
      _listeners[event]?.clear();
    } else {
      _listeners[event]?.remove(owner);
    }
  }

  void _rejoinRooms() {
    final conn = _conn;
    if (conn == null) return;
    for (final id in _conversationRooms.keys) {
      conn.emit('conversation:join', {'conversationId': id});
    }
    for (final key in _targetRooms.keys) {
      final i = key.indexOf('|');
      conn.emit('target:join', {'targetType': key.substring(0, i), 'targetId': key.substring(i + 1)});
    }
  }

  /// Emits now when connected; otherwise the next `connect` joins every registered room.
  void _emitIfConnected(String event, Map<String, dynamic> data) {
    final conn = _conn;
    if (conn != null && conn.connected) conn.emit(event, data);
  }

  @visibleForTesting
  Set<String> get debugJoinedConversations => _conversationRooms.keys.toSet();

  @visibleForTesting
  Set<String> get debugJoinedTargets => _targetRooms.keys.toSet();

  @visibleForTesting
  int debugListenerCount(String event) => _listeners[event]?.length ?? 0;

  // ---------------------------------------------------------------------------
  // Rooms

  void joinConversation(String conversationId) {
    final n = _conversationRooms[conversationId] ?? 0;
    _conversationRooms[conversationId] = n + 1;
    if (n == 0) _emitIfConnected('conversation:join', {'conversationId': conversationId});
  }

  void leaveConversation(String conversationId) {
    final n = _conversationRooms[conversationId];
    if (n == null) return;
    if (n > 1) {
      _conversationRooms[conversationId] = n - 1;
      return;
    }
    _conversationRooms.remove(conversationId);
    _emitIfConnected('conversation:leave', {'conversationId': conversationId});
  }

  void joinTarget({required String targetType, required String targetId}) {
    final key = '$targetType|$targetId';
    final n = _targetRooms[key] ?? 0;
    _targetRooms[key] = n + 1;
    if (n == 0) _emitIfConnected('target:join', {'targetType': targetType, 'targetId': targetId});
  }

  void leaveTarget({required String targetType, required String targetId}) {
    final key = '$targetType|$targetId';
    final n = _targetRooms[key];
    if (n == null) return;
    if (n > 1) {
      _targetRooms[key] = n - 1;
      return;
    }
    _targetRooms.remove(key);
    _emitIfConnected('target:leave', {'targetType': targetType, 'targetId': targetId});
  }

  // Writes stay on REST ([ChatService.sendMessage]); socket is receive-only
  // for launch. Do not emit message:send from the client.

  void startTyping(String conversationId) =>
      _emitIfConnected('typing:start', {'conversationId': conversationId});

  void stopTyping(String conversationId) =>
      _emitIfConnected('typing:stop', {'conversationId': conversationId});

  // ---------------------------------------------------------------------------
  // Events. Every registration is additive and keyed by the callback, so several screens
  // (a thread, the inbox list, the home inbox dot) can listen to the same event; each
  // screen's dispose passes its own callback to the matching off*() so only it is removed.
  // Calling off*() with no callback removes every listener for that event.

  void onNewMessage(void Function(String conversationId, ChatMessage message) callback) {
    _addListener('message:new', callback, (data) {
      final json = Map<String, dynamic>.from(data as Map);
      final conversationId = json['conversationId'] as String? ?? '';
      callback(conversationId, ChatMessage.fromJson(json));
    });
  }

  /// The raw `message:new` payload, for lists that need more than the message.
  void onNewMessageJson(void Function(Map<String, dynamic> json) callback) {
    _addListener('message:new', callback, (data) => callback(Map<String, dynamic>.from(data as Map)));
  }

  void offNewMessage([Object? callback]) => _removeListener('message:new', callback);

  void onMessageError(void Function(String message, {String? code}) callback) {
    _addListener('message:error', callback, (data) {
      final json = data is Map
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{'message': data?.toString() ?? 'Message error'};
      callback(
        json['message'] as String? ?? 'Message error',
        code: json['code'] as String?,
      );
    });
  }

  void offMessageError([Object? callback]) => _removeListener('message:error', callback);

  void onTypingStart(void Function(String conversationId, String userId) callback) {
    _addListener('typing:start', callback, (data) {
      final json = Map<String, dynamic>.from(data as Map);
      callback(json['conversationId'] as String? ?? '', json['userId'] as String? ?? '');
    });
  }

  void offTypingStart([Object? callback]) => _removeListener('typing:start', callback);

  void onTypingStop(void Function(String conversationId, String userId) callback) {
    _addListener('typing:stop', callback, (data) {
      final json = Map<String, dynamic>.from(data as Map);
      callback(json['conversationId'] as String? ?? '', json['userId'] as String? ?? '');
    });
  }

  void offTypingStop([Object? callback]) => _removeListener('typing:stop', callback);

  /// Someone you have an accepted chat with opened or left the app (the server sends it to
  /// no one else). [lastActiveAt] is when they were last active, for "Active 5m ago".
  void onPresenceUpdate(void Function(String userId, bool online, DateTime? lastActiveAt) callback) {
    _addListener('presence:update', callback, (data) {
      final json = Map<String, dynamic>.from(data as Map);
      callback(
        json['userId'] as String? ?? '',
        json['online'] as bool? ?? false,
        DateTime.tryParse(json['lastActiveAt'] as String? ?? ''),
      );
    });
  }

  void offPresenceUpdate([Object? callback]) => _removeListener('presence:update', callback);

  void onConversationRead(
    void Function(String conversationId, String readerId, DateTime readAt)
        callback,
  ) {
    _addListener('conversation:read', callback, (data) {
      final json = Map<String, dynamic>.from(data as Map);
      final readAt = DateTime.tryParse(json['readAt'] as String? ?? '') ??
          DateTime.now();
      callback(
        json['conversationId'] as String? ?? '',
        json['readerId'] as String? ?? '',
        readAt,
      );
    });
  }

  void offConversationRead([Object? callback]) => _removeListener('conversation:read', callback);

  /// Additive — home badge and Notifications tab can both listen.
  void onNotificationNew(void Function(Map<String, dynamic> json) callback) {
    _addListener('notification:new', callback, (data) => callback(Map<String, dynamic>.from(data as Map)));
  }

  void offNotificationNew([void Function(Map<String, dynamic> json)? callback]) =>
      _removeListener('notification:new', callback);

  void onCommentNew(void Function(Map<String, dynamic> json) callback) {
    _addListener('comment:new', callback, (data) => callback(Map<String, dynamic>.from(data as Map)));
  }

  void offCommentNew([Object? callback]) => _removeListener('comment:new', callback);
}

/// The real connection: Socket.IO over websocket, token in the handshake query.
ChatSocketConnection _ioConnection(String url, String token, String? Function() currentToken) =>
    _IoChatSocketConnection(url, token, currentToken);

class _IoChatSocketConnection implements ChatSocketConnection {
  _IoChatSocketConnection(String url, String token, String? Function() currentToken)
      : _socket = io.io(
          url,
          io.OptionBuilder()
              .setTransports(['websocket'])
              .setQuery({'token': token})
              // A Manager of its own: the library otherwise reuses a cached one for the
              // same host, whose handshake query still holds the old token.
              .enableForceNew()
              .enableAutoConnect()
              .enableReconnection()
              .build(),
        ) {
    // The Manager re-reads its options on every automatic reconnect: give it the newest
    // token so a reconnect after a network drop isn't refused for an expired one.
    _socket.io.on('reconnect_attempt', (_) {
      final current = currentToken();
      if (current != null && current.isNotEmpty) {
        _socket.io.options?['query'] = {'token': current};
      }
    });
  }

  final io.Socket _socket;

  @override
  bool get connected => _socket.connected;

  @override
  void on(String event, void Function(dynamic data) handler) => _socket.on(event, handler);

  @override
  void emit(String event, dynamic data) => _socket.emit(event, data);

  @override
  void dispose() => _socket.dispose();
}
