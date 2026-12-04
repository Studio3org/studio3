import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/series_summary.dart';
import 'package:studio3/screens/profile/models/profile_series_data.dart';
import 'package:studio3/screens/profile/new_series_page.dart';
import 'package:studio3/screens/profile/profile_all_series_page.dart';
import 'package:studio3/screens/profile/widgets/profile_seller_pieces.dart';
import 'package:studio3/screens/profile/widgets/profile_series_grid.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// Testing fix #19: series are made from the profile, not Settings.

Widget _app(Widget home) => MaterialApp(theme: AppTheme.light, home: home);

Widget _pieces({List<ProfileSeriesData> series = const [], VoidCallback? onNewSeries, VoidCallback? onSeeAll}) => _app(
  Scaffold(
    body: CustomScrollView(
      slivers: [
        ProfileSellerPieces(
          pieces: const [PieceSummary(id: 'a', title: 'Bodies in Color I')],
          series: series,
          onNewSeries: onNewSeries,
          onSeeAllSeries: onSeeAll ?? () {},
        ),
      ],
    ),
  ),
);

final _series = [
  ProfileSeriesData(id: 's1', name: 'Bodies in Color', pieceCount: 8, previewUrls: const []),
  ProfileSeriesData(id: 's2', name: 'Strolls in the Park', pieceCount: 6, previewUrls: const []),
];

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
  });

  group('the Series shelf', () {
    testWidgets('own profile, no series: the heading with + New series, nothing under it', (tester) async {
      setBoardViewport(tester);
      var tapped = 0;
      await tester.pumpWidget(_pieces(onNewSeries: () => tapped++));
      await tester.pump();
      expect(find.text('Series'), findsOneWidget);
      expect(find.text('+ New series'), findsOneWidget);
      expect(find.text('See all'), findsNothing);
      expect(find.byType(ProfileSeriesCard), findsNothing);
      // On the right of the heading, a full 44 target.
      expect(
        tester.getCenter(find.text('+ New series')).dx,
        greaterThan(tester.getCenter(find.text('Series')).dx),
      );
      expect(tester.getSize(find.byKey(const Key('profile-series-new'))).height, greaterThanOrEqualTo(44));
      await tester.tap(find.byKey(const Key('profile-series-new')));
      expect(tapped, 1);
    });

    testWidgets('own profile with series: See all, and the series in a row that scrolls sideways', (tester) async {
      setBoardViewport(tester);
      var seeAll = 0;
      await tester.pumpWidget(_pieces(series: _series, onNewSeries: () {}, onSeeAll: () => seeAll++));
      await tester.pump();
      expect(find.text('See all'), findsOneWidget);
      expect(find.text('+ New series'), findsNothing);
      expect(find.byType(ProfileSeriesCard), findsNWidgets(2));
      final row = tester.widget<ListView>(
        find.ancestor(of: find.byType(ProfileSeriesCard).first, matching: find.byType(ListView)),
      );
      expect(row.scrollDirection, Axis.horizontal);
      await tester.tap(find.byKey(const Key('profile-series-see-all')));
      expect(seeAll, 1);
    });

    testWidgets('visitors: nothing without a series; never + New series', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(_pieces());
      await tester.pump();
      expect(find.text('Series'), findsNothing);
      expect(find.text('+ New series'), findsNothing);

      await tester.pumpWidget(_pieces(series: _series));
      await tester.pump();
      expect(find.text('Series'), findsOneWidget);
      expect(find.byType(ProfileSeriesCard), findsNWidgets(2));
      expect(find.text('+ New series'), findsNothing);
    });

    testWidgets('a long name at text scale 1.4 does not overflow', (tester) async {
      setBoardViewport(tester, width: 375, height: 667);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(375, 667), textScaler: TextScaler.linear(1.4)),
          child: _pieces(onNewSeries: () {}),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ProfileSeriesShelf), findsOneWidget);
    });
  });

  group('See all', () {
    testWidgets('your own: + New series at the top, then the grid, which takes the new one', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(
        _app(
          ProfileAllSeriesPage(
            series: [_series.first],
            onSeriesTap: (_) {},
            onNewSeries: () async => _series,
          ),
        ),
      );
      await tester.pump();
      final add = find.byKey(const Key('all-series-new'));
      expect(find.text('New series'), findsOneWidget);
      expect(tester.getTopLeft(add).dy, lessThan(tester.getTopLeft(find.byType(ProfileSeriesCard).first).dy));
      expect(find.byType(ProfileSeriesCard), findsOneWidget);
      await tester.tap(add);
      await tester.pump();
      expect(find.byType(ProfileSeriesCard), findsNWidgets(2));
    });

    testWidgets("someone else's: the grid only", (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(_app(ProfileAllSeriesPage(series: _series, onSeriesTap: (_) {})));
      await tester.pump();
      expect(find.byKey(const Key('all-series-new')), findsNothing);
      expect(find.byType(ProfileSeriesCard), findsNWidgets(2));
    });
  });

  testWidgets('New series: pick pieces, name it, and it is made with them in the order picked', (tester) async {
    setBoardViewport(tester, height: 1200);
    final calls = <(String, String?, List<String>?)>[];
    SeriesSummary? made;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                made = await Navigator.of(context).push<SeriesSummary>(
                  MaterialPageRoute(
                    builder: (_) => NewSeriesPage(
                      pieces: const [
                        PieceSummary(id: 'a', title: 'Bodies in Color I'),
                        PieceSummary(id: 'b', title: 'Bodies in Color II'),
                        PieceSummary(id: 'c', title: 'Quiet study', series: PieceSeriesInfo(id: 's1', name: 'Strolls')),
                      ],
                      create: ({required name, description, pieceIds}) async {
                        calls.add((name, description, pieceIds));
                        return SeriesSummary(id: 's9', name: name, pieceCount: pieceIds?.length ?? 0);
                      },
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    StudioButton next() => tester.widget<StudioButton>(find.byType(StudioButton));
    expect(next().onPressed, isNull);
    // A piece already in a series says so (B45: it moves into the new one).
    expect(find.text('In Strolls'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('new-series-piece-b')));
    await tester.tap(find.byKey(const ValueKey('new-series-piece-c')));
    await tester.tap(find.byKey(const ValueKey('new-series-piece-a')));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(next().label, 'Next · 3');

    await tester.tap(find.byType(StudioButton));
    await tester.pumpAndSettle();
    expect(
      find.text('The 3 pieces you picked will be in it. One moves from the series it is in now.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField).first, 'Bodies in Color');
    await tester.pump();
    await tester.tap(find.text('Create series'));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single.$1, 'Bodies in Color');
    expect(calls.single.$3, ['b', 'c', 'a']);
    expect(made?.id, 's9');
    expect(find.byType(NewSeriesPage), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
