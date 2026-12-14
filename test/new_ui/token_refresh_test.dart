import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';

/// The refresh's answer waits on [gate].
class _Server implements HttpClientAdapter {
  final gate = Completer<void>();
  var refreshes = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    if (options.uri.path == '/api/auth/refresh') {
      refreshes++;
      await gate.future;
      return ResponseBody.fromString(
        jsonEncode({
          'success': true,
          'data': {'accessToken': 'fresh'},
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('{"success":true,"data":{}}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// A token refresh that comes back after the session changed (merge review, 14 Dec: the live
/// connection now refreshes on every return to the app, so signing out during one is common).
void main() {
  setUpAll(() => dotenv.loadFromString(envString: '', isOptional: true));

  late String? wasToken;
  setUp(() => wasToken = AuthSession.instance.accessToken);
  tearDown(() => AuthSession.instance.accessToken = wasToken);

  test('signed out while it was out: the new token is dropped', () async {
    final server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.accessToken = 'expired';
    final refresh = ApiClient.instance.refreshToken();
    await Future<void>.delayed(Duration.zero);
    AuthSession.instance.accessToken = null; // sign out
    server.gate.complete();
    await refresh;
    expect(AuthSession.instance.accessToken, isNull);
    expect(AuthSession.instance.isLoggedIn, isFalse);
  });

  test('nothing changed meanwhile: the new token is kept', () async {
    final server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.accessToken = 'expired';
    final refresh = ApiClient.instance.refreshToken();
    server.gate.complete();
    await refresh;
    expect(server.refreshes, 1);
    expect(AuthSession.instance.accessToken, 'fresh');
  });
}
