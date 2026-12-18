import 'dart:convert';
import 'dart:io' show HttpClient;
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../config/api_config.dart';
import 'api_exception.dart';
import 'auth_session.dart';
import 'image_sizes.dart';

class ApiClient {
  ApiClient._();
  static final ApiClient instance = ApiClient._();

  Dio? _dio;
  CookieJar? _cookieJar;
  Future<void>? _initFuture;
  Future<void>? _refreshFuture;

  // All 5 bottom-nav tabs fire their first request concurrently (they're
  // mounted together in an IndexedStack), so initialization must be shared
  // across concurrent callers rather than guarded by a plain bool — a bool
  // guard lets a second caller return early while _dio is still null,
  // causing it to dereference a null Dio client.
  Future<void> _ensureInitialized() {
    if (_dio != null) return Future.value();
    return _initFuture ??= _initialize().catchError((Object e) {
      _initFuture = null; // let a later call retry instead of staying stuck
      throw e;
    });
  }

  Future<void> _initialize() async {
    final dir = await getApplicationDocumentsDirectory();
    _cookieJar = PersistCookieJar(
      storage: FileStorage('${dir.path}/.cookies/'),
    );
    _dio = Dio(BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      // The deployed backend (Render free tier) spins down after
      // inactivity and can take 30-60s to wake back up on the next
      // request — 30s was too tight and tripped on exactly that cold
      // start, especially on the first request of a session (e.g. sign-up
      // OTP generation).
      connectTimeout: const Duration(seconds: 60),
      receiveTimeout: const Duration(seconds: 60),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ));
    _dio!.httpClientAdapter = IOHttpClientAdapter(createHttpClient: createHttpClient);
    _dio!.interceptors.add(CookieManager(_cookieJar!));
    _dio!.interceptors.add(InterceptorsWrapper(
      onError: (error, handler) async {
        final status = error.response?.statusCode;
        final path = error.requestOptions.path;
        // A guest never had a session, so a 401 just means "this needs an
        // account" — attempting a refresh would fail and `clear()` would
        // then fire a pointless signed-out transition.
        if (status == 401 &&
            AuthSession.instance.isLoggedIn &&
            error.requestOptions.extra['retried'] != true &&
            !path.contains('/api/auth/refresh') &&
            !path.contains('/api/auth/login') &&
            !path.contains('/api/auth/register')) {
          try {
            await _refreshToken();
            final opts = error.requestOptions;
            opts.extra['retried'] = true;
            opts.headers['Authorization'] =
                'Bearer ${AuthSession.instance.accessToken}';
            final response = await _dio!.fetch(opts);
            return handler.resolve(response);
          } catch (e) {
            // Only a genuine 401 from the refresh call itself means the
            // refresh token was actually rejected — a network error,
            // timeout, or backend 5xx during refresh is a transient
            // hiccup, not a real logout, so the session is left intact
            // to retry later.
            final refreshRejected = e is ApiException && e.statusCode == 401;
            if (refreshRejected) {
              await AuthSession.instance.clear();
            }
            return handler.next(error);
          }
        }
        return handler.next(error);
      },
    ));
  }

  /// How long an unused connection stays open. A new HTTPS connection to the API costs
  /// two round trips (TCP, then TLS) before the request even starts, about 0.7 s from
  /// India on 18 Dec. Dart closes idle ones after 15 s, so a tap after reading a post
  /// for a while paid that again. 60 s keeps them warm and still closes before nginx's
  /// 75 s keepalive_timeout, so the app never sends on a socket the server already shut.
  static const idleTimeout = Duration(seconds: 60);

  @visibleForTesting
  static HttpClient createHttpClient() => HttpClient()..idleTimeout = idleTimeout;

  /// Sends every request through [adapter] instead of the network, for tests that run
  /// real service code against a fake server.
  @visibleForTesting
  void debugUseAdapter(HttpClientAdapter adapter) {
    _dio = Dio(BaseOptions(baseUrl: ApiConfig.baseUrl))..httpClientAdapter = adapter;
  }

  Future<Dio> get _client async {
    await _ensureInitialized();
    return _dio!;
  }

  Future<Map<String, String>> _authHeaders({bool auth = false}) async {
    final headers = <String, String>{};
    if (auth) {
      await _freshenToken();
      final token = AuthSession.instance.accessToken;
      if (token != null) headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  /// How long before its expiry a token is renewed before sending, so a request after a
  /// pause doesn't go out with a dead token, come back 401 and go again (one more round trip
  /// on every screen opened after 15 minutes away).
  static const _renewAhead = Duration(seconds: 30);

  /// The token whose age is being timed on this phone's clock, when it arrived and how long
  /// it lasts. The phone's own clock may be off from the server's; the elapsed time since a
  /// token arrived is right either way.
  String? _timedToken;
  DateTime? _timedSince;
  Duration? _timedLife;

  /// The phone's clock is ahead of the server's: a token fresh from a refresh already looked
  /// expired by its `exp`. Only the elapsed time is used from then on.
  bool _clockAhead = false;

  /// Renews the access token first when it is about to run out (or has). A failed renewal
  /// leaves the request to go as it is: its 401 retries the refresh, or signs out.
  Future<void> _freshenToken() async {
    // A refresh on its way: wait for its token rather than send the one it replaces.
    final pending = _refreshFuture;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {}
      return;
    }
    final session = AuthSession.instance;
    final token = session.accessToken;
    if (!session.isLoggedIn || token == null || !tokenNeedsRenewal(token)) return;
    try {
      await _refreshToken();
    } catch (e) {
      // Rejected outright: signed out, as the 401 path does. A network error leaves the
      // session be.
      if (e is ApiException && e.statusCode == 401) await session.clear();
      return;
    }
    final fresh = session.accessToken;
    if (fresh != null && fresh != token && _expiredByClock(fresh)) _clockAhead = true;
  }

  /// Whether [token] is within [_renewAhead] of running out: by the time since it arrived
  /// here, or by its `exp` when the phone's clock agrees with the server's.
  @visibleForTesting
  bool tokenNeedsRenewal(String token, {DateTime? now}) {
    final at = now ?? DateTime.now();
    if (token != _timedToken) {
      final claims = jwtTimes(token);
      _timedToken = token;
      _timedSince = at;
      _timedLife = claims?.expires.difference(claims.issued);
    }
    final life = _timedLife;
    if (life == null) return false; // not a JWT we can read: the 401 path covers it
    if (at.difference(_timedSince!) >= life - _renewAhead) return true;
    return !_clockAhead && _expiredByClock(token, now: at);
  }

  bool _expiredByClock(String token, {DateTime? now}) {
    final claims = jwtTimes(token);
    if (claims == null) return false;
    return !(now ?? DateTime.now()).toUtc().isBefore(claims.expires.subtract(_renewAhead));
  }

  /// A JWT's `iat` and `exp`, or null when [token] isn't one or lacks them.
  @visibleForTesting
  static ({DateTime issued, DateTime expires})? jwtTimes(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      if (claims is! Map) return null;
      final iat = claims['iat'];
      final exp = claims['exp'];
      if (iat is! num || exp is! num) return null;
      DateTime at(num s) => DateTime.fromMillisecondsSinceEpoch((s * 1000).round(), isUtc: true);
      return (issued: at(iat), expires: at(exp));
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  void debugResetTokenTiming() {
    _timedToken = null;
    _timedSince = null;
    _timedLife = null;
    _clockAhead = false;
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
    bool auth = false,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.get<Map<String, dynamic>>(
        path,
        queryParameters: query,
        options: Options(headers: await _authHeaders(auth: auth)),
      );
      return _parseResponse(response);
    } on DioException catch (e) {
      throw _toApiException(e);
    } catch (e) {
      debugPrint('API error (non-Dio, GET $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    bool auth = false,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.post<Map<String, dynamic>>(
        path,
        data: body,
        options: Options(headers: await _authHeaders(auth: auth)),
      );
      return _parseResponse(response);
    } on DioException catch (e) {
      throw _toApiException(e);
    } catch (e) {
      debugPrint('API error (non-Dio, POST $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.patch<Map<String, dynamic>>(
        path,
        data: body,
        options: Options(headers: await _authHeaders(auth: auth)),
      );
      return _parseResponse(response);
    } on DioException catch (e) {
      throw _toApiException(e);
    } catch (e) {
      debugPrint('API error (non-Dio, PATCH $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  /// Replace a resource wholesale, as opposed to [patch]'s partial update.
  ///
  /// Used where a partial update cannot express the intent — replacing an event's artist
  /// list, for instance, where sending only additions would make removing somebody
  /// impossible.
  Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.put<Map<String, dynamic>>(
        path,
        data: body,
        options: Options(headers: await _authHeaders(auth: auth)),
      );
      return _parseResponse(response);
    } on DioException catch (e) {
      throw _toApiException(e);
    } catch (e) {
      debugPrint('API error (non-Dio, PUT $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.delete<Map<String, dynamic>>(
        path,
        data: body,
        options: Options(headers: await _authHeaders(auth: auth)),
      );
      return _parseResponse(response);
    } on DioException catch (e) {
      throw _toApiException(e);
    } catch (e) {
      debugPrint('API error (non-Dio, DELETE $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  /// A GET whose success body is raw bytes (an Apple Wallet pass, B25). Same auth header and
  /// token refresh as [get]; an error body is still JSON, so it is decoded here to surface the
  /// server's `message` like every other call.
  Future<Uint8List> getBytes(
    String path, {
    Map<String, String>? query,
    bool auth = true,
  }) async {
    try {
      final dio = await _client;
      final response = await dio.get<List<int>>(
        path,
        queryParameters: query,
        options: Options(
          headers: {...await _authHeaders(auth: auth), 'Accept': '*/*'},
          responseType: ResponseType.bytes,
        ),
      );
      final data = response.data ?? const <int>[];
      return data is Uint8List ? data : Uint8List.fromList(data);
    } on DioException catch (e) {
      throw _toApiException(_withJsonErrorBody(e));
    } catch (e) {
      debugPrint('API error (non-Dio, GET bytes $path): $e');
      throw ApiException(
        "Can't reach the server. Check your connection and try again.",
      );
    }
  }

  /// [getBytes]'s error responses arrive as bytes; decode them to the JSON map
  /// [_toApiException] reads, when they are JSON.
  DioException _withJsonErrorBody(DioException e) {
    final response = e.response;
    final raw = response?.data;
    if (response == null || raw is! List<int>) return e;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map<String, dynamic>) return e;
      return e.copyWith(
        response: Response<dynamic>(
          requestOptions: response.requestOptions,
          data: decoded,
          statusCode: response.statusCode,
          statusMessage: response.statusMessage,
          headers: response.headers,
        ),
      );
    } catch (_) {
      return e;
    }
  }

  Future<void> uploadToPresignedUrl({
    required String presignedPutUrl,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final uploadDio = Dio();
    try {
      await uploadDio.put<void>(
        presignedPutUrl,
        data: bytes,
        options: Options(
          headers: {'Content-Type': contentType},
          contentType: contentType,
        ),
      );
    } on DioException catch (e) {
      throw _toApiException(e);
    }
  }

  // Concurrent 401s (e.g. presign + create firing close together) must all
  // await the SAME refresh — a bool guard lets the second caller return
  // early without a new token and retry with the still-stale one, which
  // then fails permanently since a retried request isn't retried again.
  //
  // Must reset via `then(onError:)`/`catchError`, NOT `whenComplete` —
  // whenComplete doesn't count as "handling" the error for Dart's zone-level
  // unhandled-exception tracking, so a rejected shared future gets reported
  // as unhandled independently of whether callers actually await it (this
  // crashed the app: every 401 fired at startup threw as an unhandled
  // exception even though the interceptor's try/catch does await it).
  Future<void> _refreshToken() {
    return _refreshFuture ??= _performRefresh().then(
      (value) {
        _refreshFuture = null;
        return value;
      },
      onError: (Object error, StackTrace stackTrace) {
        _refreshFuture = null;
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  Future<void> _performRefresh() async {
    final startedWith = AuthSession.instance.accessToken;
    final json = await post('/api/auth/refresh');
    // Signed out (or into another account) while it was out: its token is not for this
    // session. Putting it back would leave someone signed in with no user. The live
    // connection refreshes on every return to the app, so this is no longer rare.
    if (AuthSession.instance.accessToken != startedWith) return;
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final token = data['accessToken'] as String?;
    final userJson = data['user'] as Map<String, dynamic>?;
    if (token != null) {
      await AuthSession.instance.updateToken(token);
      if (userJson != null) {
        await AuthSession.instance.updateUserFromJson(userJson);
      }
    }
  }

  Future<void> refreshToken() => _refreshToken();

  Map<String, dynamic> _parseResponse(Response<Map<String, dynamic>> response) {
    final data = response.data;
    // The small copies of the photos in it (B40), for grids to draw from.
    ImageSizes.instance.absorb(data?['imageSizes']);
    return data ?? {'success': true};
  }

  /// Always plain, non-technical copy — nothing here should ever read like a
  /// stack trace or a Dio/HTTP internals dump (status codes, exception class
  /// names, "RequestOptions.validateStatus", the API's own base URL, etc.).
  /// The one exception is a message the *backend* sent, which is assumed to
  /// already be written for a user. Anything Dio generated on its own gets
  /// mapped to friendly copy here instead, with the real detail only going
  /// to the debug log for developers.
  ApiException _toApiException(DioException e) {
    final response = e.response;
    final statusCode = response?.statusCode;
    // A real HTTP response (any status code) means the server received and
    // processed the request — a definitive answer, even if it's an error.
    // No response at all (a connection error, a timeout, or anything else
    // that falls through unmapped below) means we genuinely don't know
    // whether the write went through — see ApiException.ambiguous.
    final ambiguous = statusCode == null;

    if (response?.data is Map<String, dynamic>) {
      final json = response!.data as Map<String, dynamic>;
      final serverMessage = json['message'] as String? ?? json['error'] as String?;
      if (serverMessage != null && serverMessage.trim().isNotEmpty) {
        final data = json['data'];
        return ApiException(
          serverMessage,
          statusCode: statusCode,
          ambiguous: ambiguous,
          data: data is Map<String, dynamic> ? data : null,
        );
      }
    }

    if (statusCode == 429) {
      return ApiException(
        "You're doing that a little too fast — please wait a moment and try again.",
        statusCode: statusCode,
        ambiguous: ambiguous,
      );
    }
    if (statusCode == 401 || statusCode == 403) {
      return ApiException(
        "You don't have permission to do that.",
        statusCode: statusCode,
        ambiguous: ambiguous,
      );
    }
    if (statusCode == 404) {
      return ApiException(
        "We couldn't find that — it may have been removed.",
        statusCode: statusCode,
        ambiguous: ambiguous,
      );
    }
    if (statusCode != null && statusCode >= 500) {
      return ApiException(
        "Something went wrong on our end. Please try again in a moment.",
        statusCode: statusCode,
        ambiguous: ambiguous,
      );
    }
    if (e.type == DioExceptionType.connectionError) {
      return ApiException(
        "Can't reach the server. Check your connection and try again.",
        ambiguous: ambiguous,
      );
    }
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      return ApiException(
        'Server is taking longer than usual to respond — it may be waking '
        'up from inactivity. Please try again in a moment.',
        ambiguous: ambiguous,
      );
    }

    debugPrint('API error (unmapped): ${e.type} ${e.message}');
    return ApiException(
      'Something went wrong. Please try again.',
      statusCode: statusCode,
      ambiguous: ambiguous,
    );
  }

  dynamic extractData(Map<String, dynamic> json) {
    return json['data'] ?? json;
  }

  List<Map<String, dynamic>> extractList(Map<String, dynamic> json) {
    final data = extractData(json);
    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    if (data is Map<String, dynamic>) {
      for (final key in [
        'items',
        'pieces',
        'posts',
        'feed',
        'results',
        'orders',
        'sales',
        'addresses',
        'methods',
      ]) {
        final list = data[key];
        if (list is List) {
          return list.whereType<Map<String, dynamic>>().toList();
        }
      }
    }
    return const [];
  }
}
