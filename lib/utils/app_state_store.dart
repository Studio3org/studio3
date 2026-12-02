import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Where to come back to after the phone's Settings ends the app (see
/// [AppStateStore.noteReturnToPost]).
class PostReturn {
  const PostReturn({required this.postType, required this.navIndex});

  /// `piece` or `scene`, the `/post` route's argument.
  final String postType;

  /// The bottom-nav tab the person was on.
  final int navIndex;
}

/// Minimal "where was the user" snapshot: the selected bottom-nav tab index, and a note
/// to reopen posting after a trip to Settings.
class AppStateStore {
  AppStateStore._();
  static final AppStateStore instance = AppStateStore._();

  static const _navIndexKey = 'app_state.nav_index';
  static const _returnKey = 'app_state.return_to_post';

  /// A note older than this is from another visit, not a trip to Settings.
  static const returnWindow = Duration(minutes: 15);

  SharedPreferences? _prefs;
  int _lastNavIndex = 0;

  int get lastNavIndex => _lastNavIndex;

  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    _lastNavIndex = _prefs!.getInt(_navIndexKey) ?? 0;
  }

  Future<void> saveNavIndex(int index) async {
    _lastNavIndex = index;
    await _prefs?.setInt(_navIndexKey, index);
  }

  /// Testing fix #2 (2 Dec 2026): iPhone ends the app when photo access is changed in
  /// Settings, so it used to come back on Home. The picker's Settings link notes the post
  /// type and tab here first; the next launch reopens posting there
  /// ([takeReturnToPost]). Nothing was picked yet (access was refused), so the type is the
  /// whole draft.
  Future<void> noteReturnToPost(String postType, {DateTime? now}) async {
    await _prefs?.setString(
      _returnKey,
      jsonEncode({
        'type': postType,
        'tab': _lastNavIndex,
        'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      }),
    );
  }

  /// The note from [noteReturnToPost], once: it is cleared as it is read, and ignored when
  /// older than [returnWindow].
  PostReturn? takeReturnToPost({DateTime? now}) {
    final raw = _prefs?.getString(_returnKey);
    if (raw == null) return null;
    _prefs?.remove(_returnKey);
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final at = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
      final age = (now ?? DateTime.now()).difference(at);
      if (age.isNegative || age > returnWindow) return null;
      final type = json['type'] == 'scene' ? 'scene' : 'piece';
      return PostReturn(postType: type, navIndex: json['tab'] as int? ?? 0);
    } catch (_) {
      return null;
    }
  }
}
