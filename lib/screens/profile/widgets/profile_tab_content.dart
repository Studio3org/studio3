import 'package:flutter/material.dart';

import '../../../models/piece_summary.dart';
import '../../../models/post_summary.dart';
import '../../../widgets/feed_skeleton.dart';
import 'profile_collection_grid.dart';
import 'profile_masonry_grid.dart';
import 'profile_seller_pieces.dart';
import '../models/profile_series_data.dart';

/// What sits under the profile's tabs (`HandoffProfiles`): Pieces (the Series shelf, All with
/// a count, the Available filter when something is for sale, the 3:4 grid), Scenes (all of
/// them, newest first as the server sends them; no filters, testing fix #26), or Collection
/// (what they've bought). The same for everyone; an empty tab shows nothing.
class ProfileTabContent extends StatelessWidget {
  const ProfileTabContent({
    super.key,
    required this.currentTab,
    required this.seriesItems,
    this.pieces = const [],
    this.scenes = const [],
    this.collection = const [],
    this.onUnhideCollectionPiece,
    this.loading = false,
    this.isOwnProfile = false,
    this.onDeletePiece,
    this.onDeleteScene,
    this.onPublishPiece,
    this.onPublishScene,
    this.onSeeAllSeries,
    this.onSeriesTap,
    this.onNewSeries,
  });

  /// `pieces`, `scenes` or `collection`.
  final String currentTab;
  final List<ProfileSeriesData> seriesItems;
  final List<PieceSummary> pieces;
  final List<PostSummary> scenes;

  /// The pieces they've bought (BACKEND_CHANGES B37).
  final List<PieceSummary> collection;

  /// On their own Collection only: brings back a piece they hid (B32).
  final void Function(PieceSummary piece)? onUnhideCollectionPiece;
  final bool loading;
  final bool isOwnProfile;
  final void Function(PieceSummary piece)? onDeletePiece;
  final void Function(PostSummary post)? onDeleteScene;
  final void Function(PieceSummary piece)? onPublishPiece;
  final void Function(PostSummary post)? onPublishScene;
  final VoidCallback? onSeeAllSeries;
  final void Function(ProfileSeriesData series)? onSeriesTap;

  /// Your own profile: + New series (testing fix #19).
  final VoidCallback? onNewSeries;

  /// A sliver — must be placed directly in a `CustomScrollView.slivers` list
  /// (or a `SliverPadding`'s `sliver:`), not wrapped in `SliverToBoxAdapter`.
  @override
  Widget build(BuildContext context) {
    final empty = switch (currentTab) {
      'pieces' => pieces.isEmpty,
      'scenes' => scenes.isEmpty,
      _ => collection.isEmpty,
    };
    if (loading && empty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: ProfileGridSkeleton(),
        ),
      );
    }

    if (currentTab == 'pieces') {
      return ProfileSellerPieces(
        pieces: pieces,
        series: seriesItems,
        showOwnerActions: isOwnProfile,
        onPieceTap: (piece) => openProfilePiece(context, piece),
        onDeletePiece: onDeletePiece,
        onPublishPiece: onPublishPiece,
        onSeeAllSeries: onSeeAllSeries,
        onSeriesTap: onSeriesTap,
        onNewSeries: onNewSeries,
      );
    }

    if (currentTab == 'scenes') {
      if (scenes.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
      return ProfileContentGrid.fromPosts(
        scenes,
        onPostTap: (post) => openProfileScene(context, scenes, post),
        onDeletePost: onDeleteScene,
        onPublishPost: onPublishScene,
        showOwnerActions: isOwnProfile,
      );
    }

    return ProfileCollectionGrid(
      pieces: collection,
      onPieceTap: (piece) => openProfilePiece(context, piece),
      onUnhide: onUnhideCollectionPiece,
    );
  }
}
