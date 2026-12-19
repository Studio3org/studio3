import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/api_exception.dart';
import 'package:studio3/utils/refused_text.dart';

/// The server refuses text with slurs or threats (App Store guideline 1.2) with code
/// `objectionable_text`; the app shows that message instead of its own "couldn't send".
void main() {
  const message = "This contains words that aren't allowed on Studio 3. Please change it and try again.";
  final refused = ApiException(message, statusCode: 400, data: {'code': 'objectionable_text', 'field': 'body'});

  test('a refusal for its words is recognised', () {
    expect(isRefusedText(refused), isTrue);
    expect(isRefusedText(ApiException('Comment body is required.', statusCode: 400)), isFalse);
    expect(isRefusedText(Exception('offline')), isFalse);
  });

  test("the server's message for a refusal, the screen's own otherwise", () {
    expect(sendFailureMessage(refused, "Couldn't send. Try again."), message);
    expect(sendFailureMessage(ApiException('down', statusCode: 500), "Couldn't send. Try again."), "Couldn't send. Try again.");
    expect(sendFailureMessage(Exception('offline'), 'Could not post comment'), 'Could not post comment');
  });
}
