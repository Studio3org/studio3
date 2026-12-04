import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/config/app_link_config.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/series_summary.dart';
import 'package:studio3/screens/list_piece_flow.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/series_share.dart';
import 'package:studio3/utils/system_share.dart';
import 'package:studio3/widgets/piece_detail/detail_share.dart';

import 'golden_harness.dart';

/// Testing fix #20: every Share opens the phone's own share screen with the item's link, and
/// on iPad points it at the button tapped.

const _channel = MethodChannel('dev.fluttercommunity.plus/share');
final _shared = <Map<Object?, Object?>>[];
bool _fail = false;

const _piece = FeedPreviewItem(
  id: 'p1',
  imageSeeds: [1],
  title: 'Bodies in Color',
  medium: 'Oil',
  year: 2025,
  dimensions: '',
  story: 'Oil on linen.',
  handle: '@amarasart',
  isAvailable: true,
  aspectRatio: FeedAspectRatio.portrait3x4,
  authorName: 'Amara Osei',
);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
  });

  setUp(() {
    _shared.clear();
    _fail = false;
    SystemShare.debugReset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      if (_fail) throw PlatformException(code: 'unavailable');
      _shared.add(call.arguments as Map<Object?, Object?>);
      return 'dev.fluttercommunity.plus/share/success';
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  group('the link each kind shares', () {
    test('a piece: its title and artist, its story, then its own page', () {
      expect(
        buildPieceShareText(_piece),
        'Bodies in Color by Amara Osei on Studio 3\n\nOil on linen.\n\n${AppLinkConfig.pieceUrl('p1')}',
      );
      expect(AppLinkConfig.pieceUrl('p1'), endsWith('/share/piece/p1'));
    });

    test("a Scene: its own page, not a piece link built from the Scene's id", () {
      final scene = _piece.copyWith(id: 's1', medium: 'Scene', story: '');
      final text = buildPieceShareText(scene);
      expect(text, startsWith('A Scene by Amara Osei on Studio 3'));
      expect(text, endsWith('/share/post/s1'));
      expect(text, isNot(contains('/share/piece/')));
    });

    test('a series, an event and a profile', () {
      expect(
        buildSeriesShareText(const SeriesSummary(id: 's9', name: 'Night Studies', pieceCount: 3, authorName: 'Amara Osei')),
        'Night Studies by Amara Osei on Studio 3\n\n${AppLinkConfig.seriesUrl('s9')}',
      );
      expect(
        eventShareText("Collector's Preview", 'Gallery 9', 'Fri 12 Dec · 7:00 PM CST', 'e1'),
        "Collector's Preview · Gallery 9\nFri 12 Dec · 7:00 PM CST\n${AppLinkConfig.eventUrl('e1')}",
      );
      expect(eventShareText('Open studio', '', '', 'e2'), 'Open studio\n${AppLinkConfig.eventUrl('e2')}');
      // The backend's profile page (B46), lower case as usernames are stored.
      expect(AppLinkConfig.profileUrl('SarahSunnyArt'), endsWith('/share/profile/sarahsunnyart'));
    });
  });

  group('the phone share screen', () {
    Widget button(void Function(BuildContext context) onTap) => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Align(
          alignment: const Alignment(0.6, -0.4),
          child: Builder(
            builder: (context) => TextButton(onPressed: () => onTap(context), child: const Text('Share')),
          ),
        ),
      ),
    );

    testWidgets('opens with the text and points at the button tapped (iPad)', (tester) async {
      setBoardViewport(tester);
      SystemShare.trackTaps();
      await tester.pumpWidget(button((context) => SystemShare.item(context, _piece)));
      final at = tester.getCenter(find.text('Share'));
      await tester.tapAt(at);
      await tester.pump();

      expect(_shared, hasLength(1));
      final args = _shared.single;
      expect(args['text'], buildPieceShareText(_piece));
      final origin = Rect.fromLTWH(
        args['originX']! as double,
        args['originY']! as double,
        args['originWidth']! as double,
        args['originHeight']! as double,
      );
      expect(origin.isEmpty, isFalse);
      expect(origin.contains(at), isTrue);
    });

    testWidgets('with no tap to go by, it points at the widget, never a zero rect', (tester) async {
      setBoardViewport(tester);
      late BuildContext ctx;
      await tester.pumpWidget(
        button((context) {}),
      );
      ctx = tester.element(find.text('Share'));
      await SystemShare.text(ctx, 'Look');
      await tester.pump();
      final args = _shared.single;
      expect(args['originWidth']! as double, greaterThan(0));
      expect(args['originHeight']! as double, greaterThan(0));
    });

    testWidgets('a failure is a toast, not a crash', (tester) async {
      setBoardViewport(tester);
      _fail = true;
      await tester.pumpWidget(button((context) => SystemShare.text(context, 'Look')));
      await tester.tap(find.text('Share'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Could not open sharing'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('"is listed": Share your piece opens the phone share screen with its link', (tester) async {
      setBoardViewport(tester, height: 1200);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: ListDonePage(
            piece: PieceSummary(id: 'p7', title: 'Strolls in the Park', isForSale: true, priceCents: 90000),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Share your piece'));
      await tester.pump();
      expect(find.text('WhatsApp'), findsNothing); // no app sheet any more
      expect(_shared.single['text'] as String, endsWith('/share/piece/p7'));
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
