import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/utils/auth_validators.dart';

void main() {
  test('email: plus addresses and apostrophes are valid (Gmail aliases)', () {
    for (final ok in ['jordan@email.com', 'jordan+shop@gmail.com', "o'neil@mail.co.uk", 'a.b-c_d@x.io']) {
      expect(AuthValidators.email(ok), isNull, reason: ok);
    }
    for (final bad in ['', 'jordan', 'jordan@', '@email.com', 'jordan@email', 'jor dan@email.com']) {
      expect(AuthValidators.email(bad), isNotNull, reason: bad);
    }
  });
}
