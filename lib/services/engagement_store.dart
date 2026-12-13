import 'package:flutter/foundation.dart';

import '../models/feed_preview_item.dart';
import 'saved_content_store.dart';

/// In-memory overrides for like/save so optimistic UI is not clobbered by
/// stale piece/post caches (the "heart disappears then comes back" bug).
///
/// Like and comment overrides remember when they were written. A copy fetched from the
/// server by a request that started after that ([acceptServer]/[applyServer]) is newer than
/// the override, so its values replace it: someone else's likes and comments show up instead
/// of the count freezing at whatever this phone last set. Stale caches (feeds, the cached
/// piece) never go through [acceptServer], so they can't undo a like just made. While a
/// like request of this phone's is in flight ([beginWrite]/[endWrite]) the override is kept.
class EngagementStore extends ChangeNotifier {
  EngagementStore._();
  static final EngagementStore instance = EngagementStore._();

  final Map<String, bool> _liked = {};
  final Map<String, bool> _saved = {};
  final Map<String, int> _likeCounts = {};
  final Map<String, int> _commentCounts = {};

  /// When each id's like/comment override was last written.
  final Map<String, DateTime> _writtenAt = {};

  /// Ids with a like request of this phone's still in flight.
  final Map<String, int> _inFlight = {};

  /// Tests: the clock overrides are stamped with.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  bool? likedOverride(String id) => _liked[id];

  bool? savedOverride(String id) => _saved[id];

  int? likeCountOverride(String id) => _likeCounts[id];

  int? commentCountOverride(String id) => _commentCounts[id];

  bool resolveLiked(String id, bool fallback) => _liked[id] ?? fallback;

  bool resolveSaved(String id, bool fallback) => _saved[id] ?? fallback;

  int resolveLikeCount(String id, int fallback) => _likeCounts[id] ?? fallback;

  int resolveCommentCount(String id, int fallback) => _commentCounts[id] ?? fallback;

  void _stamp(String id) => _writtenAt[id] = clock();

  void setLiked(String id, bool value, {int? likeCount}) {
    _stamp(id);
    var changed = false;
    if (_liked[id] != value) {
      _liked[id] = value;
      changed = true;
    }
    if (likeCount != null && _likeCounts[id] != likeCount) {
      _likeCounts[id] = likeCount;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void setLikeCount(String id, int value) {
    _stamp(id);
    if (_likeCounts[id] == value) return;
    _likeCounts[id] = value;
    notifyListeners();
  }

  /// The comment count after a comment was posted, deleted or arrived live.
  void setCommentCount(String id, int value) {
    _stamp(id);
    if (_commentCounts[id] == value) return;
    _commentCounts[id] = value;
    notifyListeners();
  }

  void setSaved(String id, bool value) {
    if (_saved[id] == value) return;
    _saved[id] = value;
    notifyListeners();
  }

  /// A like/unlike request for [id] has started; [acceptServer] leaves its override alone
  /// until the matching [endWrite].
  void beginWrite(String id) => _inFlight[id] = (_inFlight[id] ?? 0) + 1;

  void endWrite(String id) {
    final n = _inFlight[id] ?? 0;
    if (n <= 1) {
      _inFlight.remove(id);
    } else {
      _inFlight[id] = n - 1;
    }
  }

  /// A copy of [id] the server sent for a request started at [requestedAt]. Any like or
  /// comment override written before then is replaced by these values (only where an
  /// override exists: with none, nothing is frozen). Null values leave that field alone.
  /// Returns whether anything changed.
  bool acceptServer(
    String id, {
    required DateTime requestedAt,
    bool? liked,
    int? likeCount,
    int? commentCount,
  }) {
    final written = _writtenAt[id];
    if (written == null || written.isAfter(requestedAt) || _inFlight.containsKey(id)) {
      return false;
    }
    var changed = false;
    if (liked != null && _liked.containsKey(id) && _liked[id] != liked) {
      _liked[id] = liked;
      changed = true;
    }
    if (likeCount != null && _likeCounts.containsKey(id) && _likeCounts[id] != likeCount) {
      _likeCounts[id] = likeCount;
      changed = true;
    }
    if (commentCount != null &&
        _commentCounts.containsKey(id) &&
        _commentCounts[id] != commentCount) {
      _commentCounts[id] = commentCount;
      changed = true;
    }
    _writtenAt[id] = requestedAt;
    if (changed) notifyListeners();
    return changed;
  }

  /// [item] as fetched fresh from the server (request started at [requestedAt]): its
  /// like/comment values replace older overrides, then the overrides are merged as usual.
  FeedPreviewItem applyServer(FeedPreviewItem item, {required DateTime requestedAt}) {
    acceptServer(
      item.id,
      requestedAt: requestedAt,
      liked: item.isLiked,
      likeCount: item.likeCount,
      commentCount: item.commentCount,
    );
    return applyToPreview(item);
  }

  /// Merge local overrides (and SavedContentStore) onto a freshly loaded item.
  FeedPreviewItem applyToPreview(FeedPreviewItem item) {
    final savedLocal = SavedContentStore.instance.isSaved(item.id);
    return item.copyWith(
      isLiked: resolveLiked(item.id, item.isLiked),
      isSaved: resolveSaved(item.id, item.isSaved || savedLocal),
      likeCount: resolveLikeCount(item.id, item.likeCount),
      commentCount: resolveCommentCount(item.id, item.commentCount),
    );
  }

  void clear() {
    _writtenAt.clear();
    _inFlight.clear();
    if (_liked.isEmpty && _saved.isEmpty && _likeCounts.isEmpty && _commentCounts.isEmpty) {
      return;
    }
    _liked.clear();
    _saved.clear();
    _likeCounts.clear();
    _commentCounts.clear();
    notifyListeners();
  }
}
