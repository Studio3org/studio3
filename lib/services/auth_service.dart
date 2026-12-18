import '../models/auth_user.dart';
import 'account_return.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'auth_session.dart';
import 'cache_service.dart';
import 'theme_service.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final _api = ApiClient.instance;
  final _session = AuthSession.instance;

  /// Sends a 6-digit code. [purpose] is `login` or `reset` for an existing account
  /// (BACKEND_CHANGES B30); none is the sign-up code.
  Future<void> generateOtp(String email, {String? purpose}) async {
    await _api.post('/api/auth/otp/generate', body: {'email': email.trim(), 'purpose': ?purpose});
  }

  Future<void> resendOtp(String email, {String? purpose}) async {
    await _api.post('/api/auth/otp/resend', body: {'email': email.trim(), 'purpose': ?purpose});
  }

  /// Whether [email] has an account (B30), so the first screen can send a new email to the
  /// code and profile steps and a known one to Welcome back. Null when the server can't say
  /// (one without the check, or it couldn't be reached): Welcome back then offers both.
  Future<bool?> emailExists(String email) async {
    try {
      final json = await _api.post('/api/auth/email/check', body: {'email': email.trim()});
      final data = json['data'];
      return data is Map<String, dynamic> ? data['exists'] as bool? : null;
    } on ApiException {
      return null;
    }
  }

  /// Signs in with an emailed login code (B30), as [login] does with a password.
  ///
  /// Throws [AccountPendingDeletion] when the account is waiting to be deleted.
  Future<AuthUser> loginWithCode(String email, String code) async {
    final json = await _signIn(
      () => _api.post('/api/auth/otp/verify', body: {'email': email.trim(), 'otp': code, 'purpose': 'login'}),
    );
    return _persistAuthResponse(json);
  }

  /// A sign-in call, with an account waiting to be deleted turned into [AccountPendingDeletion].
  Future<Map<String, dynamic>> _signIn(Future<Map<String, dynamic>> Function() call) async {
    try {
      return await call();
    } on ApiException catch (e) {
      final pending = AccountPendingDeletion.from(e);
      if (pending != null) throw pending;
      rethrow;
    }
  }

  /// Keep account: cancels the deletion and signs in (`POST /api/auth/restore-account`).
  Future<AuthUser> restoreAccount(String restoreToken) async {
    final json = await _api.post('/api/auth/restore-account', body: {'restoreToken': restoreToken});
    return _persistAuthResponse(json);
  }

  /// Spends an emailed reset code (B30) for the short-lived token [resetPassword] takes.
  Future<String> resetTokenFromCode(String email, String code) async {
    final json = await _api.post(
      '/api/auth/otp/verify',
      body: {'email': email.trim(), 'otp': code, 'purpose': 'reset'},
    );
    final data = json['data'];
    final token = data is Map<String, dynamic> ? data['resetToken'] as String? : null;
    if (token == null || token.isEmpty) throw ApiException('Could not verify the code');
    return token;
  }

  /// Check-only verification — does not create an account. The real,
  /// single-use check still happens server-side inside [register].
  Future<void> verifyOtp(String email, String otp) async {
    await _api.post(
      '/api/auth/otp/verify',
      body: {'email': email.trim(), 'otp': otp},
    );
  }

  Future<UsernameCheckResult> checkUsername(
    String username, {
    bool forCurrentUser = false,
  }) async {
    final query = <String, String>{'username': username.trim()};
    if (forCurrentUser) query['for_user_id'] = 'me';
    final json = await _api.get(
      '/api/auth/username/check',
      query: query,
      auth: forCurrentUser,
    );
    final data = json['data'] as Map<String, dynamic>? ?? json;
    return UsernameCheckResult.fromJson(data);
  }

  Future<AuthUser> register({
    required String username,
    required String name,
    required String email,
    required String password,
    required String otp,
    String? phone,
  }) async {
    final body = <String, dynamic>{
      'username': username.trim(),
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
      'otp': otp,
      // The sign-up form won't submit until the Terms of Use checkbox is
      // ticked, so reaching here always means the user agreed.
      'acceptedTerms': true,
    };
    final trimmedPhone = phone?.trim();
    if (trimmedPhone != null && trimmedPhone.isNotEmpty) {
      body['phone'] = trimmedPhone;
    }
    final json = await _api.post('/api/auth/register', body: body);
    return _persistAuthResponse(json);
  }

  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    final json = await _signIn(() => _api.post('/api/auth/login', body: {
          'username': identifier.trim(),
          'password': password,
        }));
    return _persistAuthResponse(json);
  }

  Future<void> forgetPassword(String email) async {
    await _api.post('/api/auth/forget-password', body: {'email': email.trim()});
  }

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    await _api.post('/api/auth/reset-password', body: {
      'token': token.trim(),
      'newPassword': newPassword,
    });
  }

  Future<void> logout() async {
    try {
      await _api.post('/api/auth/logout');
    } on ApiException {
      // Clear local session even if server logout fails.
    }
    await _session.clear();
  }

  /// Signs out every other device; this one stays signed in (B34). Returns the server's
  /// message ("Logged out of all other devices."). Throws [ApiException] when it fails.
  Future<String> logoutAllDevices() async {
    final json = await _api.post('/api/auth/logout-all', auth: true);
    final message = json['message'];
    return message is String && message.trim().isNotEmpty
        ? message
        : 'Logged out of all other devices.';
  }

  /// Deletes the account (Google Play / App Store account-deletion requirement; the public
  /// instructions live at https://studio-3.co/delete-account): hidden now, deleted for good
  /// after 30 days unless they log back in and keep it. With [deactivate], hidden until the
  /// next login instead. The server refuses (surfaced via [ApiException]) a wrong password,
  /// anything still in progress, or a second deactivation within a week; the session is only
  /// cleared once it succeeds.
  Future<void> deleteAccount(String password, {bool deactivate = false, String? reason}) async {
    await AccountReturn.instance.leave(delete: !deactivate, password: password, reason: reason);
    await _session.clear();
  }

  Future<AuthUser> _persistAuthResponse(Map<String, dynamic> json) async {
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final token = data['accessToken'] as String?;
    final userJson = data['user'] as Map<String, dynamic>?;
    if (token == null || userJson == null) {
      throw ApiException('Invalid auth response from server');
    }
    final user = AuthUser.fromJson(userJson);
    AccountReturn.instance.noteSignIn(data);
    // Anything cached while browsing as a guest (feeds without this
    // account's likes/saves/follows) must not be served to the new session.
    await CacheService.instance.clearAll();
    await _session.saveSession(token: token, authUser: user);
    if (userJson.containsKey('themePreference')) {
      await ThemeService.instance.applyServerValue(userJson['themePreference']);
    }
    return user;
  }
}
