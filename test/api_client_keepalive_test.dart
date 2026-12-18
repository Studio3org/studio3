import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/api_client.dart';

void main() {
  test('API connections stay open between taps, and close before nginx closes them', () {
    final client = ApiClient.createHttpClient();
    addTearDown(() => client.close(force: true));

    // Dart's default is 15 s: a tap after reading a post paid a new TCP + TLS handshake.
    expect(client.idleTimeout, const Duration(seconds: 60));
    // nginx's keepalive_timeout is 75 s; closing first means never sending on a dead socket.
    expect(ApiClient.idleTimeout, lessThan(const Duration(seconds: 75)));
  });
}
