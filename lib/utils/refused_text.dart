import '../services/api_exception.dart';

/// The server's code when it refuses text for slurs or threats (App Store guideline 1.2;
/// backend `src/shared/moderation/text_filter.py`).
const kRefusedTextCode = 'objectionable_text';

/// Whether [error] is the server refusing what was typed for its words. The text stays where it
/// was typed so it can be changed.
bool isRefusedText(Object error) => error is ApiException && error.data?['code'] == kRefusedTextCode;

/// What to tell the person when a send or save fails: the server's own message when it refused
/// the words ("This contains words that aren't allowed on Studio 3…"), otherwise [fallback].
String sendFailureMessage(Object error, String fallback) =>
    isRefusedText(error) ? (error as ApiException).message : fallback;
