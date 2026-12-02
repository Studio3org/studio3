// Testing fix #3 (2 Dec 2026): a piece posted with several photos shows them all. Upload and
// server were fine; the piece page paged through the photos only when the piece had no cover
// URL, and every piece has one, so only the first photo ever showed.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/screens/piece_detail_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/home_feed/home_feed_widgets.dart';
import 'package:studio3/widgets/piece_detail/detail_hero_image.dart';

const _cover = 'https://cdn.test/p1/cover.jpg';
const _side = 'https://cdn.test/p1/side.jpg';
const _detail = 'https://cdn.test/p1/detail.jpg';

FeedPreviewItem _piece({List<String> gallery = const [_cover, _side, _detail]}) => FeedPreviewItem(
      id: 'p1',
      imageSeeds: const [1],
      title: 'Bodies in Color',
      medium: 'Oil',
      year: 2025,
      dimensions: '24 × 36 in',
      story: 'Skin as light.',
      handle: '@amarasart',
      isAvailable: false,
      aspectRatio: FeedAspectRatio.portrait3x4,
      authorName: 'Amara Osei',
      heroImageUrl: _cover,
      galleryImageUrls: gallery,
    );

Future<void> _pumpHero(WidgetTester tester, FeedPreviewItem item) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(width: 390, height: 520, child: DetailHeroImage(key: const ValueKey('hero'), item: item)),
      ),
    ),
  ));
  await tester.pump();
}

/// The photo on screen (the PageView keeps only nearby pages built).
String _onScreen(WidgetTester tester) {
  final hero = tester.getRect(find.byType(DetailHeroImage));
  return tester
      .widgetList<FeedPicsumImage>(find.byType(FeedPicsumImage))
      .firstWhere((image) => hero.contains(tester.getCenter(find.byWidget(image))))
      .url;
}

Future<void> _swipeLeft(WidgetTester tester) async {
  await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
  // Not pumpAndSettle: the image's loading spinner never settles in a test.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() {
    dotenv.loadFromString(envString: '', isOptional: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
  });

  testWidgets('3 photos: "1 of 3", and a swipe shows each in the order posted', (tester) async {
    await _pumpHero(tester, _piece());
    expect(find.bySemanticsLabel('Photo 1 of 3'), findsOneWidget);
    expect(_onScreen(tester), _cover, reason: 'the cover first');

    await _swipeLeft(tester);
    expect(find.bySemanticsLabel('Photo 2 of 3'), findsOneWidget);
    expect(_onScreen(tester), _side);

    await _swipeLeft(tester);
    expect(find.bySemanticsLabel('Photo 3 of 3'), findsOneWidget);
    expect(_onScreen(tester), _detail);
  });

  testWidgets('one photo: no paging and no dots', (tester) async {
    await _pumpHero(tester, _piece(gallery: const [_cover]));
    expect(find.byType(PageView), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Photo \d of')), findsNothing);
    expect(_onScreen(tester), _cover);
  });

  testWidgets('the full piece arrives after the first paint: its photos page in', (tester) async {
    // The feed's copy has only the cover; the page's fetch brings all three.
    await _pumpHero(tester, _piece(gallery: const []));
    expect(find.byType(PageView), findsNothing);
    expect(_onScreen(tester), _cover);

    await _pumpHero(tester, _piece());
    expect(find.bySemanticsLabel('Photo 1 of 3'), findsOneWidget);
    expect(_onScreen(tester), _cover, reason: 'stays on the cover it was showing');
    await _swipeLeft(tester);
    expect(_onScreen(tester), _side);
  });

  testWidgets('the piece page itself pages through all 3', (tester) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: PieceDetailPage(item: _piece())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.bySemanticsLabel('Photo 1 of 3'), findsOneWidget);
  });
}
