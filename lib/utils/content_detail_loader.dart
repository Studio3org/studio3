import '../models/feed_item.dart';
import '../models/feed_preview_item.dart';
import '../services/cache_service.dart';
import '../services/engagement_store.dart';
import '../services/piece_service.dart';
import '../services/post_service.dart';
import '../services/auth_session.dart';

/// Loads enriched piece/scene detail for detail screens.
///
/// A piece comes back as soon as its (possibly cached) copy is there; what arrives later
/// reaches the page through `onUpdate`: the related Scenes (fetched alongside, not before),
/// and the fresh copy when the cached one was old enough to be fetched again in the
/// background. A copy fetched from the server also refreshes EngagementStore's like and
/// comment overrides ([EngagementStore.applyServer]), so the counts there aren't frozen.
abstract final class ContentDetailLoader {
  static FeedPreviewItem _withEngagement(FeedPreviewItem item) {
    return EngagementStore.instance.applyToPreview(item);
  }

  static Future<FeedPreviewItem> loadPiece(
    FeedPreviewItem seed, {
    void Function(FeedPreviewItem updated)? onUpdate,
  }) async {
    if (!seed.isApiBacked || seed.isScene) return _withEngagement(seed);
    final requestedAt = DateTime.now();
    // A piece with no cached copy is fetched now, so what comes back is fresh.
    final hadCache = CacheService.instance.hasCache('piece.${seed.id}');

    FeedPreviewItem? base;
    var baseFresh = false;
    List<RelatedScene>? related;
    var returned = false;

    FeedPreviewItem compose() {
      var item = base!;
      if (related != null) item = item.copyWith(relatedScenes: related);
      return baseFresh
          ? EngagementStore.instance.applyServer(item, requestedAt: requestedAt)
          : _withEngagement(item);
    }

    // Related Scenes are optional enrichment, fetched alongside the piece.
    final relatedDone = PieceService.instance.getRelatedPosts(seed.id).then(
      (posts) {
        related = FeedPreviewItem.relatedScenesFromPosts(posts);
        if (returned && base != null) onUpdate?.call(compose());
      },
      onError: (Object _) {},
    );

    try {
      final piece = await PieceService.instance.getByIdCached(
        seed.id,
        onBackgroundUpdate: (fresh) {
          base = FeedPreviewItem.fromPieceSummary(fresh);
          baseFresh = true;
          if (returned) onUpdate?.call(compose());
        },
      );
      if (!baseFresh) {
        base = FeedPreviewItem.fromPieceSummary(piece);
        baseFresh = !hadCache;
      }
      // Without a listener, wait for the related Scenes as before.
      if (onUpdate == null) await relatedDone;
      returned = true;
      return compose();
    } catch (_) {
      returned = true;
      return _withEngagement(seed);
    }
  }

  static Future<FeedPreviewItem> loadScene(FeedPreviewItem seed) async {
    if (!seed.isApiBacked || !seed.isScene) return _withEngagement(seed);
    try {
      final requestedAt = DateTime.now();
      final post = await PostService.instance.getById(
        seed.id,
        auth: AuthSession.instance.isLoggedIn,
      );
      // Always fetched from the server.
      return EngagementStore.instance.applyServer(
        FeedPreviewItem.fromFeedItem(FeedItem.post(post)),
        requestedAt: requestedAt,
      );
    } catch (_) {
      return _withEngagement(seed);
    }
  }

  static Future<FeedPreviewItem> load(
    FeedPreviewItem seed, {
    void Function(FeedPreviewItem updated)? onUpdate,
  }) {
    return seed.isScene ? loadScene(seed) : loadPiece(seed, onUpdate: onUpdate);
  }
}
