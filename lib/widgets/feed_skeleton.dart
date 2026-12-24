import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/home_feed_tokens.dart';
import '../theme/studio_colors.dart';
import '../theme/studio_metrics.dart';
import 'loading/skeleton_primitives.dart';

/// Wraps a skeleton's placeholder blocks in an animated shimmer sweep —
/// shared by every skeleton below so first-load placeholders read as
/// "loading" rather than a static gray blob.
///
/// [highlightColor] must be visibly lighter than [baseColor] — the sweep
/// reads as a bright highlight crossing the placeholder shape, not a dimmer
/// version of the same faint tint (which just fades toward the page
/// background and stops looking like a shimmer at all).
///
/// The colours given are the light-mode ones; in dark mode every skeleton uses the
/// [SkeletonColors] dark pair instead.
Widget _shimmer(
  BuildContext context,
  Widget child, {
  required Color baseColor,
  required Color highlightColor,
}) {
  return Shimmer.fromColors(
    baseColor: SkeletonColors.base(context, baseColor),
    highlightColor: SkeletonColors.highlight(context, highlightColor),
    period: const Duration(milliseconds: 1400),
    child: child,
  );
}

/// Two-column placeholder grid for feed first paint.
class FeedGridSkeleton extends StatelessWidget {
  const FeedGridSkeleton({
    super.key,
    this.crossAxisCount = 2,
    this.itemCount = 6,
    this.padding,
    this.aspectRatio = 0.75,
    this.color,
  });

  final int crossAxisCount;
  final int itemCount;
  final EdgeInsetsGeometry? padding;
  final double aspectRatio;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fill = color ?? HomeFeedTokens.skeletonBase;
    final highlight =
        color == null ? HomeFeedTokens.skeletonHighlight : Colors.white;

    return _shimmer(
      context,
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding ??
            const EdgeInsets.symmetric(horizontal: HomeFeedTokens.sideMargin),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: aspectRatio,
        ),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          return DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(HomeFeedTokens.cardRadius),
            ),
          );
        },
      ),
      baseColor: fill,
      highlightColor: highlight,
    );
  }
}

/// Single-column placeholder list matching the real "For You" feed card —
/// dynamic-aspect image plus a bottom-left avatar/name overlay — instead of
/// the fixed-aspect two-column [FeedGridSkeleton] shape the feed doesn't
/// actually use.
class FeedListSkeleton extends StatelessWidget {
  const FeedListSkeleton({super.key, this.itemCount = 4});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final fill = c.surface;
    final lineFill = c.line;

    Widget line(double width, double height) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: lineFill, borderRadius: BorderRadius.circular(4)),
      );
    }

    Widget card() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 3 / 4,
            child: ColoredBox(color: fill),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: lineFill, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(96, 12),
                    const SizedBox(height: 6),
                    line(72, 10),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    final list = ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: StudioSpace.feedGap),
      itemBuilder: (_, _) => card(),
    );
    if (MediaQuery.disableAnimationsOf(context)) return list;
    return _shimmer(context, list, baseColor: fill, highlightColor: c.card);
  }
}

/// Two columns of 3:4 cards while Explore's first page is loading.
class ExploreFeedSkeleton extends StatelessWidget {
  const ExploreFeedSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final fill = c.surface;

    Widget tile() {
      return AspectRatio(
        aspectRatio: 3 / 4,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(StudioRadius.card),
          ),
        ),
      );
    }

    Widget column() {
      return Expanded(
        child: Column(
          children: [
            tile(),
            const SizedBox(height: StudioSpace.feedGap),
            tile(),
          ],
        ),
      );
    }

    final grid = Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpace.marginFeed,
        36,
        StudioSpace.marginFeed,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          column(),
          const SizedBox(width: StudioSpace.s12),
          column(),
        ],
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return grid;
    return _shimmer(context, grid, baseColor: fill, highlightColor: c.card);
  }
}

/// Profile tab grid placeholders.
class ProfileGridSkeleton extends StatelessWidget {
  const ProfileGridSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final fill = HomeFeedTokens.skeletonBase;

    Widget tile(double height) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
        ),
      );
    }

    return _shimmer(
      context,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                tile(180),
                const SizedBox(height: 8),
                tile(120),
                const SizedBox(height: 8),
                tile(200),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              children: [
                tile(140),
                const SizedBox(height: 8),
                tile(220),
                const SizedBox(height: 8),
                tile(130),
              ],
            ),
          ),
        ],
      ),
      baseColor: fill,
      highlightColor: HomeFeedTokens.skeletonHighlight,
    );
  }
}

/// Full-bleed placeholder for Reels' first paint, before the first video is
/// ready — shown in place of a bare spinner over black.
class ReelSkeleton extends StatelessWidget {
  const ReelSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    const fill = Color(0x14FFFFFF);
    const highlight = Color(0x33FFFFFF);
    return _shimmer(
      context,
      const DecoratedBox(decoration: BoxDecoration(color: fill)),
      baseColor: fill,
      highlightColor: highlight,
    );
  }
}

/// Placeholder rows for card-list screens (Notifications / Requests / Chats)
/// — a leading avatar circle plus two text-bar "lines", matching the
/// [GlassCard] row shape those lists render once loaded.
class ListRowSkeleton extends StatelessWidget {
  const ListRowSkeleton({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    const fill = HomeFeedTokens.skeletonBase;
    final overlayFill = Colors.white.withValues(alpha: 0.75);

    Widget row() {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(HomeFeedTokens.cardRadius),
        ),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: overlayFill, shape: BoxShape.circle),
              child: const SizedBox(width: 40, height: 40),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 140,
                    height: 12,
                    decoration: BoxDecoration(
                      color: overlayFill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 90,
                    height: 10,
                    decoration: BoxDecoration(
                      color: overlayFill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return _shimmer(
      context,
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (var i = 0; i < itemCount; i++) ...[
              row(),
              if (i != itemCount - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
      baseColor: fill,
      highlightColor: HomeFeedTokens.skeletonHighlight,
    );
  }
}

/// Placeholder rows for card-list screens (Notifications / Requests / Chats),
/// styled to match [SettingsListSkeleton]'s flat look — a leading avatar
/// circle plus two text-bar "lines" sitting directly on the page background,
/// with no solid card block behind each row (unlike [ListRowSkeleton], which
/// mimics the real [GlassCard] row's opaque background).
class FlatListRowSkeleton extends StatelessWidget {
  const FlatListRowSkeleton({super.key, this.itemCount = 6});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    const fill = HomeFeedTokens.skeletonBase;

    Widget row() {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(color: fill, shape: BoxShape.circle),
              child: const SizedBox(width: 44, height: 44),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 140,
                    height: 12,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 90,
                    height: 10,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return _shimmer(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [for (var i = 0; i < itemCount; i++) row()],
        ),
      ),
      baseColor: fill,
      highlightColor: HomeFeedTokens.skeletonHighlight,
    );
  }
}

/// Placeholder for Settings' first load: a short bar for each Mono section label, then
/// [SettingsTile]-shaped rows (a text bar, 14 above and below, a Line under), so the page
/// reads as "loading settings" instead of a full-screen logo overlay. Theme colours.
class SettingsListSkeleton extends StatelessWidget {
  const SettingsListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final line = context.studio.line;
    Widget section(int rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 22, bottom: 8),
          child: SkeletonBox(width: 64, height: 10, radius: 3),
        ),
        for (var i = 0; i < rows; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 18),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: line))),
            child: SkeletonBox(width: 120.0 + (i * 37) % 80, height: 14, radius: 4),
          ),
      ],
    );
    // Taller than a small phone's body (13 rows): it scrolls nowhere and is clipped instead
    // of overflowing (store check, 18 Dec 2026).
    return SkeletonShimmer(
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [section(2), section(4), section(4), section(3)],
        ),
      ),
    );
  }
}
