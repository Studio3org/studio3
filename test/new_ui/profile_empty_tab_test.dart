import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shimmer/shimmer.dart';
import 'package:studio3/screens/profile/models/profile_series_data.dart';
import 'package:studio3/screens/profile/widgets/profile_empty_tab.dart';
import 'package:studio3/screens/profile/widgets/profile_tab_content.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/feed_skeleton.dart';
import 'package:studio3/widgets/loading/skeleton_primitives.dart';

import 'golden_harness.dart';

/// Empty profile tabs (the user's call, 23 Dec 2026): as on Instagram, an empty tab says so
/// with its icon instead of leaving a blank space. Your own Pieces and Scenes invite you to
/// post one; your Collection says what will appear; someone else's tabs say there's nothing
/// yet. And dark mode's skeletons stay dark instead of whitish.
void main() {
  setUpAll(loadStudioFonts);

  Future<List<Object?>> pump(
    WidgetTester tester,
    String tab, {
    bool own = true,
    bool loadedOnce = true,
    bool loading = false,
    List<ProfileSeriesData> series = const [],
  }) async {
    final posts = <Object?>[];
    setBoardViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      onGenerateRoute: (settings) {
        posts.add(settings.arguments);
        return MaterialPageRoute<void>(settings: settings, builder: (_) => const Scaffold(body: Text('Posting')));
      },
      home: Scaffold(
        body: CustomScrollView(
          slivers: [
            ProfileTabContent(
              currentTab: tab,
              seriesItems: series,
              isOwnProfile: own,
              loadedOnce: loadedOnce,
              loading: loading,
            ),
          ],
        ),
      ),
    ));
    await tester.pump();
    return posts;
  }

  testWidgets('your empty Pieces: an invitation, and the button starts a piece', (tester) async {
    final posts = await pump(tester, 'pieces');
    expect(find.text('Share your first piece'), findsOneWidget);
    expect(find.text('Post your work and its story. Pieces you post will appear here.'), findsOneWidget);
    await tester.tap(find.text('Post a piece'));
    await tester.pumpAndSettle();
    expect(posts, ['piece']);
  });

  testWidgets('your empty Scenes: the button starts a Scene', (tester) async {
    final posts = await pump(tester, 'scenes');
    expect(find.text('Share your first Scene'), findsOneWidget);
    await tester.tap(find.text('Post a Scene'));
    await tester.pumpAndSettle();
    expect(posts, ['scene']);
  });

  testWidgets('your empty Collection: says what will appear, no button', (tester) async {
    await pump(tester, 'collection');
    expect(find.text('Pieces you collect'), findsOneWidget);
    expect(find.text('When you collect a piece, it will appear here.'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.textContaining('Post a'), findsNothing);
  });

  testWidgets("someone else's empty tabs: nothing yet, never a button", (tester) async {
    for (final (tab, title) in [
      ('pieces', 'No pieces yet'),
      ('scenes', 'No Scenes yet'),
      ('collection', 'Nothing collected yet'),
    ]) {
      await pump(tester, tab, own: false);
      expect(find.text(title), findsOneWidget, reason: tab);
      expect(find.textContaining('Post a'), findsNothing, reason: tab);
    }
  });

  testWidgets('before the first load: the skeleton, never an empty message', (tester) async {
    await pump(tester, 'pieces', loadedOnce: false, loading: true);
    expect(find.byType(ProfileGridSkeleton), findsOneWidget);
    expect(find.byType(ProfileEmptyTab), findsNothing);
    await pump(tester, 'scenes', loadedOnce: false);
    expect(find.byType(ProfileEmptyTab), findsNothing);
  });

  testWidgets('reloading an empty tab keeps its empty state (no skeleton flash)', (tester) async {
    await pump(tester, 'scenes', loading: true);
    expect(find.byType(ProfileEmptyTab), findsOneWidget);
    expect(find.byType(ProfileGridSkeleton), findsNothing);
  });

  testWidgets('Pieces with a series but no pieces still shows the series, not the empty state', (tester) async {
    await pump(tester, 'pieces', series: [ProfileSeriesData(id: 's1', name: 'Night Walks', pieceCount: 3)]);
    expect(find.byType(ProfileEmptyTab), findsNothing);
    expect(find.text('Night Walks'), findsOneWidget);
  });

  testWidgets('dark mode: skeletons sit just above the page, not whitish', (tester) async {
    for (final (theme, base) in [
      (AppTheme.dark, SkeletonColors.darkBase),
      (AppTheme.light, null),
    ]) {
      // A new app for each theme: one app switching themes animates between them.
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(theme.brightness),
        theme: theme,
        home: const Scaffold(body: Column(children: [ProfileGridSkeleton(), SkeletonShimmer(child: SizedBox(height: 10))])),
      ));
      final shimmers = tester.widgetList<Shimmer>(find.byType(Shimmer)).toList();
      expect(shimmers, hasLength(2));
      for (final s in shimmers) {
        final colours = s.gradient.colors;
        if (base != null) {
          expect(colours.first, base, reason: 'dark base');
          expect(colours.toSet(), {SkeletonColors.darkBase, SkeletonColors.darkHighlight});
        } else {
          expect(colours.contains(SkeletonColors.darkBase), isFalse, reason: 'light mode unchanged');
        }
      }
    }
  });
}
