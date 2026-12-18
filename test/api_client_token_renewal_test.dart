import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/api_client.dart';

/// A token is renewed just before it runs out, so the first request after a pause doesn't go
/// out with a dead one and come back 401 (or, before the server's fix, as a guest's answer).
String _jwt(DateTime issued, Duration life) {
  String part(Object json) => base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final iat = issued.millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': 'u1', 'iat': iat, 'exp': iat + life.inSeconds})}.sig';
}

void main() {
  final api = ApiClient.instance;
  setUp(api.debugResetTokenTiming);

  test('reads iat and exp; anything else is not a token it can time', () {
    final issued = DateTime.utc(2026, 12, 19, 10);
    final times = ApiClient.jwtTimes(_jwt(issued, const Duration(minutes: 15)))!;
    expect(times.issued, issued);
    expect(times.expires, issued.add(const Duration(minutes: 15)));
    expect(ApiClient.jwtTimes('not-a-jwt'), isNull);
    expect(ApiClient.jwtTimes('a.b.c'), isNull);
    expect(api.tokenNeedsRenewal('opaque-token'), isFalse);
  });

  test('a fresh token goes as it is; one within 30 s of its end is renewed first', () {
    final now = DateTime.now().toUtc();
    final token = _jwt(now, const Duration(minutes: 15));
    expect(api.tokenNeedsRenewal(token, now: now), isFalse);
    expect(api.tokenNeedsRenewal(token, now: now.add(const Duration(minutes: 14))), isFalse);
    expect(api.tokenNeedsRenewal(token, now: now.add(const Duration(minutes: 14, seconds: 31))), isTrue);
  });

  test('a token kept from last time that has already run out is renewed at once', () {
    final now = DateTime.now().toUtc();
    final old = _jwt(now.subtract(const Duration(hours: 2)), const Duration(minutes: 15));
    expect(api.tokenNeedsRenewal(old, now: now), isTrue);
  });

  test("a phone clock behind the server's still renews on time, by the time since it came", () {
    final serverNow = DateTime.now().toUtc();
    final phoneNow = serverNow.subtract(const Duration(hours: 1));
    final token = _jwt(serverNow, const Duration(minutes: 15));
    expect(api.tokenNeedsRenewal(token, now: phoneNow), isFalse);
    expect(api.tokenNeedsRenewal(token, now: phoneNow.add(const Duration(minutes: 15))), isTrue);
  });
}
