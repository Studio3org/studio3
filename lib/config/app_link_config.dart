import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'api_config.dart';

/// Shareable-link URLs.
///
/// PLACEHOLDER: `webBaseUrl` defaults to `https://studio-3.co`, which is not
/// yet a real, publicly-hosted domain. Android App Links / iOS Universal
/// Links will not verify until `.env`'s `NEXT_PUBLIC_APP_URL` (and the
/// well-known files in `app/public/.well-known/`, the Android intent-filter
/// host, and the iOS associated-domains entitlement) are all updated to
/// match the real production domain.
///
/// The actual link people share/copy/paste (`pieceUrl`/`seriesUrl`) points at
/// the backend's `/share/...` pages instead of straight at `webBaseUrl` — the
/// backend is a real deployed server today (unlike the web app, which is a
/// client-rendered SPA), so it can serve real Open Graph tags for link
/// previews in WhatsApp/iMessage/Slack/etc., then redirect an actual visitor
/// on to the pretty `webBaseUrl` page. See `src/modules/share` in the backend.
abstract final class AppLinkConfig {
  static const String _placeholderWebUrl = 'https://studio-3.co';
  static const String _deployedApiUrl = 'https://api.studio-3.co';

  static String get webBaseUrl {
    final fromEnv = dotenv.env['NEXT_PUBLIC_APP_URL'];
    if (fromEnv == null || fromEnv.isEmpty) return _placeholderWebUrl;
    // A local dev value (e.g. http://localhost:3000) isn't reachable from
    // another device tapping a shared link, so fall back to the placeholder
    // production domain rather than sharing a dead link.
    final uri = Uri.tryParse(fromEnv);
    if (uri == null || uri.host == 'localhost' || uri.host == '127.0.0.1') {
      return _placeholderWebUrl;
    }
    return fromEnv;
  }

  /// The backend origin to build share links against — same "don't share a
  /// dead local URL" guard as [webBaseUrl].
  static String get shareBaseUrl {
    final base = ApiConfig.baseUrl;
    final uri = Uri.tryParse(base);
    final host = uri?.host ?? '';
    if (uri == null || host == 'localhost' || host == '127.0.0.1' || host == '10.0.2.2') {
      return _deployedApiUrl;
    }
    return base;
  }

  // These links are built against the API origin (api.studio-3.co), which is why it is
  // also listed as its own host in ios/Runner/Runner.entitlements and the Android intent
  // filters, alongside studio-3.co — Apple and Android only honour a Universal/App Link on
  // a domain the app is associated with, and api.studio-3.co is a different host from
  // studio-3.co even though it shares the same registrable domain. The backend serves
  // /.well-known/apple-app-site-association and /.well-known/assetlinks.json itself
  // (src/modules/share/well_known_routes.py), so this is option 2 from the note this
  // replaced: the API origin is in the associated domains, and it answers for itself.
  static String pieceUrl(String id) => '$shareBaseUrl/share/piece/$id';

  /// A Scene's share page (BACKEND_CHANGES B33).
  static String postUrl(String id) => '$shareBaseUrl/share/post/$id';

  static String seriesUrl(String id) => '$shareBaseUrl/share/series/$id';

  static String eventUrl(String id) => '$shareBaseUrl/share/event/$id';

  /// A profile's share page (BACKEND_CHANGES B46): link previews and open-in-app, as for a
  /// piece. It used to point straight at the website, which isn't hosted yet.
  static String profileUrl(String username) =>
      '$shareBaseUrl/share/profile/${Uri.encodeComponent(username.toLowerCase())}';
}
