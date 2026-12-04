import 'dart:async';

import '../models/auth_user.dart';
import '../models/piece_summary.dart';
import '../models/user_profile.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'auth_session.dart';
import 'cache_service.dart';
import 'connectivity_service.dart';
import 'theme_service.dart';

class UserService {
  UserService._();
  static final UserService instance = UserService._();

  final _api = ApiClient.instance;
  final _session = AuthSession.instance;

  Future<UserProfile> getMe() async {
    final json = await _api.get('/api/user/me', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final profile = UserProfile.fromJson(data);
    await _syncSessionFromProfile(profile, data);
    return profile;
  }

  /// Cache-first own-profile fetch — short TTL since profile fields can
  /// change from other devices/sessions.
  Future<UserProfile> getMeCached({
    bool forceRefresh = false,
    void Function(UserProfile fresh)? onBackgroundUpdate,
  }) {
    return CacheService.instance.fetchWithCache<UserProfile>(
      key: 'user.me',
      ttl: const Duration(minutes: 2),
      forceRefresh: forceRefresh,
      fetchRaw: () {
        if (!ConnectivityService.instance.isOnline) {
          throw const CacheMiss('user.me');
        }
        return _api.get('/api/user/me', auth: true);
      },
      parse: (json) {
        final data = _api.extractData(json) as Map<String, dynamic>;
        final profile = UserProfile.fromJson(data);
        unawaited(_syncSessionFromProfile(profile, data));
        return profile;
      },
      onBackgroundUpdate: onBackgroundUpdate,
    );
  }

  /// Records agreement to the current Terms of Use (EULA) for an account
  /// that signed up before the terms existed or before they last changed.
  Future<void> acceptTerms() async {
    final json = await _api.post('/api/user/me/accept-terms', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    await _session.updateUserFromJson(data);
  }

  /// Synchronous own-profile cache read, for seeding a screen's initial
  /// state in `initState` — settings and edit screens paint their real
  /// values on the first frame instead of a skeleton whenever the profile
  /// has already been fetched, and the cached fetch above then refreshes
  /// them silently.
  UserProfile? peekMeCached() {
    return CacheService.instance.peekCache<UserProfile>(
      key: 'user.me',
      parse: (json) =>
          UserProfile.fromJson(_api.extractData(json) as Map<String, dynamic>),
    );
  }

  Future<UserProfile> getPublicProfile(String username) async {
    final json = await _api.get(
      '/api/user/$username',
      auth: AuthSession.instance.isLoggedIn,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    return UserProfile.fromJson(data);
  }

  Future<UserProfile> updateMe({
    String? name,
    String? bio,
    String? location,
    String? pronouns,
    String? website,
    String? instagram,
    String? twitter,
    String? category,
    List<String>? tags,
    String? profilePhotoUrl,
    String? coverPhotoUrl,
    double? latitude,
    double? longitude,
    String? bannerAutoRule,
    String? messagePermission,
    String? profileVisibility,
    String? themePreference,
    String? phone,
    bool updateBannerTarget = false,
    String? bannerTargetType,
    String? bannerTargetId,
    List<String>? profileMediums,
    bool? collectionPrivate,
  }) async {
    if ((latitude == null) != (longitude == null)) {
      throw ApiException('latitude and longitude must be sent together');
    }
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (bio != null) body['bio'] = bio;
    if (location != null) body['location'] = location;
    if (pronouns != null) body['pronouns'] = pronouns;
    if (website != null) body['website'] = website;
    if (instagram != null) body['instagram'] = instagram;
    if (twitter != null) body['twitter'] = twitter;
    if (category != null) body['category'] = category;
    if (tags != null) body['tags'] = tags;
    if (profilePhotoUrl != null) body['profilePhotoUrl'] = profilePhotoUrl;
    if (coverPhotoUrl != null) body['coverPhotoUrl'] = coverPhotoUrl;
    if (latitude != null) body['latitude'] = latitude;
    if (longitude != null) body['longitude'] = longitude;
    if (bannerAutoRule != null) body['bannerAutoRule'] = bannerAutoRule;
    if (messagePermission != null) body['messagePermission'] = messagePermission;
    if (profileVisibility != null) body['profileVisibility'] = profileVisibility;
    if (themePreference != null) body['themePreference'] = themePreference;
    // An empty phone clears it (`SettingsAccount`).
    if (phone != null) body['phone'] = phone;
    // Under the username, up to 3 in order (B31); an empty list clears them.
    if (profileMediums != null) body['profileMediums'] = profileMediums;
    // Private Collection (B34).
    if (collectionPrivate != null) body['collectionPrivate'] = collectionPrivate;
    // Backend requires bannerTargetType/Id sent together (both null clears
    // the manual pin) — only include them when the caller explicitly wants
    // to change the pin, since plain nullable params can't tell "unset" from
    // "don't touch".
    if (updateBannerTarget) {
      body['bannerTargetType'] = bannerTargetType;
      body['bannerTargetId'] = bannerTargetId;
    }
    final json = await _api.patch('/api/user/me', body: body);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final profile = UserProfile.fromJson(data);
    await _syncSessionFromProfile(profile, data);
    await _keepAsMe(json, data);
    return profile;
  }

  /// The profile a save sent back becomes the cached `user.me`. It used to be dropped, so the
  /// profile page went on showing the old name, bio and photos until another
  /// `GET /api/user/me` came back; now it shows the change the moment Edit profile closes.
  /// The save's reply is the same profile as that GET, but without the Upcoming show card,
  /// which is kept from before.
  Future<void> _keepAsMe(Map<String, dynamic> json, Map<String, dynamic> data) async {
    final before = CacheService.instance.peekCache<Map<String, dynamic>>(
      key: 'user.me',
      parse: (raw) => _api.extractData(raw) as Map<String, dynamic>,
    );
    await CacheService.instance.write('user.me', {
      ...json,
      'data': {
        ...data,
        if (!data.containsKey('upcomingEvent') && before != null && before.containsKey('upcomingEvent'))
          'upcomingEvent': before['upcomingEvent'],
      },
    });
  }

  /// Authenticated password change — distinct from the unauthenticated
  /// email-token forgot/reset flow in `AuthService`. Revokes the caller's
  /// other active sessions on success (not the current one).
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final json = await _api.patch('/api/user/me/password', body: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
    // The backend revokes every session (including this one) and reissues
    // a fresh session/token pair for this request — pick it up so this
    // device stays logged in instead of getting logged out on its own
    // next API call.
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final token = data['accessToken'] as String?;
    final userJson = data['user'] as Map<String, dynamic>?;
    if (token != null && userJson != null) {
      await _session.saveSession(
        token: token,
        authUser: AuthUser.fromJson(userJson),
      );
    }
  }

  /// Step 1 of authenticated email change: sends an OTP to [newEmail].
  Future<void> requestEmailChange(String newEmail) async {
    await _api.post(
      '/api/user/me/email/request-change',
      body: {'newEmail': newEmail},
      auth: true,
    );
  }

  /// Step 2: verifies the OTP and swaps the account email.
  Future<String> confirmEmailChange({
    required String newEmail,
    required String otp,
  }) async {
    final json = await _api.post(
      '/api/user/me/email/confirm-change',
      body: {'newEmail': newEmail, 'otp': otp},
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    final email = data['email'] as String? ?? newEmail;
    final user = _session.user;
    if (user != null) {
      await _session.updateUser(user.copyWith(email: email));
    }
    await CacheService.instance.invalidate('user.me');
    return email;
  }

  /// Partial, deep-merged update of push/daily-digest notification settings.
  Future<NotificationPreferences> updateNotificationPreferences({
    Map<String, bool>? push,
    bool? dailyDigestEnabled,
    String? dailyDigestTime,
    String? savesAndFollowsMode,
  }) async {
    final body = <String, dynamic>{};
    if (push != null) body['push'] = push;
    if (savesAndFollowsMode != null) body['savesAndFollowsMode'] = savesAndFollowsMode;
    if (dailyDigestEnabled != null || dailyDigestTime != null) {
      body['dailyDigest'] = {
        if (dailyDigestEnabled != null) 'enabled': dailyDigestEnabled,
        if (dailyDigestTime != null) 'time': dailyDigestTime,
      };
    }
    final json = await _api.patch(
      '/api/user/me/notification-preferences',
      body: body,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    final prefsJson =
        data['notificationPreferences'] as Map<String, dynamic>? ?? data;
    await CacheService.instance.invalidate('user.me');
    return NotificationPreferences.fromJson(prefsJson);
  }

  Future<UserProfile> changeUsername(String username) async {
    final json = await _api.patch(
      '/api/user/me/username',
      body: {'username': username},
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    final profile = UserProfile.fromJson(data);
    await _syncSessionFromProfile(profile, data);
    await _keepAsMe(json, data);
    return profile;
  }

  /// The main role of several answers to "What brings you to Studio 3?" (decision #15):
  /// artist if picked, else collector, else enthusiast (also for no answer: Skip for now).
  static String mainRole(Iterable<String> roles) {
    for (final role in const ['artist', 'collector']) {
      if (roles.contains(role)) return role;
    }
    return 'enthusiast';
  }

  /// Saves every answer (testing fix #15): `roles` is the list, kept for ranking
  /// (BACKEND_CHANGES B44); `role` is the main one, which the profile and older servers use.
  /// An empty list is Skip for now.
  Future<void> setRoles(List<String> roles) async {
    final role = mainRole(roles);
    await _api.patch('/api/user/me/role', body: {'role': role, 'roles': roles});
    final user = _session.user;
    if (user != null) {
      await _session.updateUser(user.copyWith(role: role));
    }
  }

  Future<void> setOnboardingPhotos({
    String? profilePhotoUrl,
    String? coverPhotoUrl,
    bool skip = false,
  }) async {
    final body = skip
        ? <String, dynamic>{'skip': true}
        : <String, dynamic>{
            'profilePhotoUrl': ?profilePhotoUrl,
            'coverPhotoUrl': ?coverPhotoUrl,
          };
    final json = await _api.post('/api/user/me/onboarding/photos', body: body, auth: true);
    // The new profile, photos included, shows on the profile at once (as after Edit profile).
    final data = json['data'];
    if (data is Map<String, dynamic> && data['username'] != null) await _keepAsMe(json, data);
  }

  Future<void> completeOnboarding() async {
    try {
      await _api.post('/api/user/me/onboarding/complete', auth: true);
    } on ApiException catch (e) {
      // Testing fix #14 took the taste step out of sign up. A server without BACKEND_CHANGES
      // B43 still refuses to finish while no taste is saved: save an empty one (the feed
      // treats it as none) and finish. Only when refused, so a saved taste is never touched.
      if (e.statusCode != 400 || !e.message.toLowerCase().contains('preferences')) rethrow;
      await _api.patch('/api/user/me', body: {'mediums': <String>[]});
      await _api.post('/api/user/me/onboarding/complete', auth: true);
    }
    final user = _session.user;
    if (user != null) {
      await _session.updateUser(user.copyWith(onboardingComplete: true));
    }
  }

  Future<SellerStatus> getSellerStatus() async {
    final json = await _api.get('/api/user/me/seller', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    final status = SellerStatus.fromJson(data);
    await _session.setSellerEnabled(status.enabled);
    return status;
  }

  /// What the signed-in seller keeps on a sale of [priceCents] at their own rate.
  Future<CommissionQuote> getCommissionQuote(int priceCents) async {
    final json = await _api.get(
      '/api/user/me/commission-quote',
      query: {'priceCents': '$priceCents'},
      auth: true,
    );
    return CommissionQuote.fromJson(_api.extractData(json) as Map<String, dynamic>);
  }

  Future<SellerStatus> enableSeller({
    required String location,
    bool useProfileLocation = false,
  }) async {
    final json = await _api.post(
      '/api/user/me/seller/enable',
      body: {'location': location, 'useProfileLocation': useProfileLocation},
      auth: true,
    );
    final data = _api.extractData(json) as Map<String, dynamic>;
    final status = SellerStatus.fromJson(data);
    await _session.setSellerEnabled(true);
    return status;
  }

  /// Turns selling off. The server takes down fixed-price listings and auctions without bids
  /// (B34), so the profile's cached pieces are dropped. A `409` (an auction has bids, a sale is
  /// going through) comes back as an [ApiException] with the server's message.
  Future<void> disableSeller() async {
    await _api.post('/api/user/me/seller/disable', auth: true);
    await _session.setSellerEnabled(false);
    final username = _session.user?.username ?? '';
    if (username.isNotEmpty) {
      await CacheService.instance.invalidate('profile.pieces.$username');
      await CacheService.instance.invalidate('profile.forSale.$username');
    }
  }

  /// What keeps the account from being deleted right now (`GET /api/user/me/deletion-check`).
  Future<DeletionCheck> getDeletionCheck() async {
    final json = await _api.get('/api/user/me/deletion-check', auth: true);
    return DeletionCheck.fromJson(_api.extractData(json) as Map<String, dynamic>);
  }

  /// The account's own seller rates (`GET /api/user/me/seller-terms`).
  Future<SellerTerms> getSellerTerms() async {
    final json = await _api.get('/api/user/me/seller-terms', auth: true);
    return SellerTerms.fromJson(_api.extractData(json) as Map<String, dynamic>);
  }

  Future<SellerAnalytics> getSellerAnalytics() async {
    final json = await _api.get('/api/user/me/seller/analytics', auth: true);
    final data = _api.extractData(json) as Map<String, dynamic>;
    return SellerAnalytics.fromJson(data);
  }

  Future<List<PieceSummary>> getSavedPieces() async {
    try {
      final json = await _api.get('/api/user/me/saved/pieces', auth: true);
      return _api
          .extractList(json)
          .map(PieceSummary.fromJson)
          .toList();
    } catch (_) {
      final profile = await getMe();
      return profile.savedPieces;
    }
  }

  /// Cache-first saved pieces (Saved page) — cold-start instant paint.
  Future<List<PieceSummary>> getSavedPiecesCached({
    bool forceRefresh = false,
    void Function(List<PieceSummary> fresh)? onBackgroundUpdate,
  }) {
    const key = 'saved.pieces';
    return CacheService.instance.fetchWithCache<List<PieceSummary>>(
      key: key,
      ttl: const Duration(minutes: 3),
      forceRefresh: forceRefresh,
      fetchRaw: () {
        if (!ConnectivityService.instance.isOnline) {
          throw const CacheMiss(key);
        }
        return _api.get('/api/user/me/saved/pieces', auth: true);
      },
      parse: (json) => _api.extractList(json).map(PieceSummary.fromJson).toList(),
      onBackgroundUpdate: onBackgroundUpdate,
    );
  }

  List<PieceSummary>? peekSavedPiecesCached() {
    return CacheService.instance.peekCache<List<PieceSummary>>(
      key: 'saved.pieces',
      parse: (json) => _api.extractList(json).map(PieceSummary.fromJson).toList(),
    );
  }

  Future<void> _syncSessionFromProfile(
    UserProfile profile,
    Map<String, dynamic> data,
  ) async {
    final user = _session.user;
    if (user == null) return;
    await _session.updateUser(user.copyWith(
      username: profile.username,
      name: profile.name,
      email: profile.email ?? user.email,
      // Monotonic: once onboarding is complete locally, never let a
      // subsequent profile fetch un-set it — a backend read that lands
      // just after `onboarding/complete` returns can otherwise still
      // reflect the pre-completion state and bounce the user right back
      // to the onboarding flow.
      onboardingComplete: user.onboardingComplete || profile.onboardingComplete,
      role: profile.role,
      sellerEnabled: profile.sellerEnabled,
      profilePhotoUrl: profile.profilePhotoUrl,
      termsVersion: data['termsVersion'] as String?,
      currentTermsVersion: data['currentTermsVersion'] as String?,
    ));
    if (data.containsKey('themePreference')) {
      await ThemeService.instance.applyServerValue(data['themePreference']);
    }
    await _session.setSellerEnabled(profile.sellerEnabled);
  }
}
