import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:studio3/models/auction.dart';
import 'package:studio3/models/listing_details.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/series_summary.dart';
import 'package:studio3/screens/edit_piece_flow.dart';
import 'package:studio3/screens/post_create_page.dart';
import 'package:studio3/services/post_publish_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/create_flow/listing_details_form.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// Testing fix #17: Edit on a piece opens the posting flow, filled from the piece; "Save
/// changes" sends the edit (`PATCH /api/pieces/:id`).

late String _photo1;
late String _photo2;

const _images = [
  {'mediaUrl': 'https://cdn/a.jpg', 'mediaType': 'image', 'mediaAspectRatio': '3:4'},
  {'mediaUrl': 'https://cdn/b.jpg', 'mediaType': 'image', 'mediaAspectRatio': '3:4'},
];

PieceSummary _piece({
  bool forSale = false,
  int? priceCents,
  String status = 'live',
  String? listingType,
  int? startingBidCents,
  int? auctionDays,
  String? caption = 'Oil on linen',
  int? year = 2024,
  bool? signed = true,
}) => PieceSummary(
  id: 'p1',
  title: 'Portrait Dream',
  caption: caption,
  mediaUrl: 'https://cdn/a.jpg',
  images: [for (final (i, j) in _images.indexed) PieceImage.fromJson({...j, 'sortOrder': i})],
  isForSale: forSale,
  priceCents: priceCents,
  listingType: listingType,
  startingBidCents: startingBidCents,
  auctionDurationDays: auctionDays,
  status: status,
  dimensions: '24x36 in',
  yearCreated: year,
  signed: signed,
  medium: 'Painting',
  mediums: const ['Painting'],
  location: 'Dallas, TX, USA',
  series: const PieceSeriesInfo(id: 's1', name: 'Blue period'),
);

PostDraft _draft({
  String title = 'Portrait Dream',
  String description = 'Oil on linen',
  bool forSale = false,
  double? priceUsd,
  AuctionTerms? auction,
  int? year = 2024,
  bool? signed = true,
  double? packageLength,
}) => PostDraft(
  postType: 'piece',
  imagePaths: const ['a'],
  title: title,
  description: description,
  mediumIds: const ['Painting'],
  isForSale: forSale,
  auction: auction,
  listingDetails: ListingDetails(
    priceUsd: priceUsd,
    width: 24,
    height: 36,
    yearCreated: year,
    signed: signed,
    weight: forSale ? 10 : null,
    packageLength: packageLength,
  ),
);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final dir = Directory.systemTemp.createTempSync('edit_piece');
    String write(String name, img.ColorRgb8 color) {
      final photo = img.Image(width: 300, height: 400)..clear(color);
      return (File('${dir.path}/$name.png')..writeAsBytesSync(img.encodePng(photo))).path;
    }

    _photo1 = write('a', img.ColorRgb8(0x6F, 0xA3, 0xB0));
    _photo2 = write('b', img.ColorRgb8(0xB0, 0x6F, 0x6F));
  });

  group('the PATCH body', () {
    final images = [Map<String, dynamic>.from(_images.first)];

    test('a title fix sends the fields and photos, never the status or unchanged sale terms', () {
      final body = PostPublishService.editBody(
        _piece(forSale: true, priceCents: 360000),
        _draft(title: 'Portrait Dream II', forSale: true, priceUsd: 3600, packageLength: 30),
        images,
      );
      expect(body['title'], 'Portrait Dream II');
      expect(body['images'], images);
      expect(body['mediaUrl'], 'https://cdn/a.jpg');
      expect(body, isNot(contains('status')));
      for (final k in ['isForSale', 'listingType', 'priceCents', 'auctionDurationDays', 'reserveCents']) {
        expect(body, isNot(contains(k)), reason: k);
      }
      // The courier's fields still go with a listed piece (FRONTEND_HANDOFF 8.1).
      expect(body['weightKg'], closeTo(4.536, 0.001));
      expect(body['packageLengthCm'], closeTo(76.2, 0.001));
    });

    test('a new price sends the sale terms; taking it off sale sends only isForSale false', () {
      final repriced = PostPublishService.editBody(
        _piece(forSale: true, priceCents: 360000),
        _draft(forSale: true, priceUsd: 4000),
        images,
      );
      expect(repriced['isForSale'], isTrue);
      expect(repriced['priceCents'], 400000);

      final off = PostPublishService.editBody(_piece(forSale: true, priceCents: 360000), _draft(), images);
      expect(off['isForSale'], isFalse);
      expect(off, isNot(contains('priceCents')));
    });

    test('an auction keeps its terms', () {
      final body = PostPublishService.editBody(
        _piece(forSale: true, priceCents: 50000, listingType: 'auction', startingBidCents: 50000, auctionDays: 7),
        _draft(forSale: true, auction: const AuctionTerms(startingBidCents: 50000, durationDays: 7)),
        images,
      );
      for (final k in ['isForSale', 'listingType', 'priceCents', 'auctionDurationDays']) {
        expect(body, isNot(contains(k)), reason: k);
      }
    });

    test('a field emptied in the flow is cleared on the piece', () {
      final body = PostPublishService.editBody(
        _piece(),
        _draft(description: '', year: null, signed: null),
        images,
      );
      expect(body['caption'], '');
      expect(body, containsPair('yearCreated', null));
      expect(body, containsPair('signed', null));
    });
  });

  test('saved dimensions fill the size fields', () {
    final inches = PieceDetailsStepState.parseDimensions('24x36x1.5 in')!;
    expect(inches.sides, [24.0, 36.0, 1.5]);
    expect(inches.unit, 'in');
    final cm = PieceDetailsStepState.parseDimensions('60 × 90 cm')!;
    expect(cm.sides, [60.0, 90.0]);
    expect(cm.unit, 'cm');
    expect(PieceDetailsStepState.parseDimensions(''), isNull);
  });

  group('the flow', () {
    late List<(PieceSummary, PostDraft)> saves;
    late List<String> fetched;
    bool? result;

    Widget app(PieceSummary piece) => MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => EditPieceFlow(
                      piece: piece,
                      fetchImage: (url) async {
                        fetched.add(url);
                        return url.endsWith('a.jpg') ? _photo1 : _photo2;
                      },
                      publisher: PostPublisher(
                        saveDraft: (_) => throw UnimplementedError(),
                        goLive: (id) async => piece,
                        postScene: (_) => throw UnimplementedError(),
                        saveEdits: (p, d) async {
                          saves.add((p, d));
                          return p;
                        },
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );

    setUp(() {
      saves = [];
      fetched = [];
      result = null;
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('edit the title and photos; Save changes saves them and closes', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(app(_piece()));
      await tester.tap(find.text('Edit'));
      await settle(tester);

      // Its photos, on the cover step, each removable.
      expect(fetched, ['https://cdn/a.jpg', 'https://cdn/b.jpg']);
      expect(find.text('Edit photos'), findsOneWidget);
      expect(find.byKey(const ValueKey('cover-remove-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cover-remove-1')));
      await settle(tester);
      // The last photo can't go.
      expect(find.byKey(const ValueKey('cover-remove-0')), findsNothing);
      await tester.tap(find.text('Next'));
      await settle(tester);

      // Availability: as the piece is, and no auction from Edit.
      expect(find.text('How do you want to share it?'), findsOneWidget);
      expect(tester.widget<StudioSelectRow>(find.widgetWithText(StudioSelectRow, 'Not for sale')).selected, isTrue);
      expect(find.widgetWithText(StudioSelectRow, 'Auction'), findsNothing);
      await tester.tap(find.widgetWithText(StudioButton, 'Continue'));
      await settle(tester);

      // Details: filled from the piece.
      final title = find.widgetWithText(TextField, 'Portrait Dream');
      expect(title, findsOneWidget);
      expect(find.widgetWithText(TextField, 'Oil on linen'), findsOneWidget);
      expect(find.widgetWithText(TextField, '24'), findsOneWidget);
      expect(find.widgetWithText(TextField, '36'), findsOneWidget);
      expect(find.widgetWithText(TextField, '2024'), findsOneWidget);
      await tester.enterText(title, 'Portrait Dream II');
      await tester.pump();
      final next = find.widgetWithText(StudioButton, 'Continue').hitTestable();
      await tester.ensureVisible(next.last);
      await tester.tap(next.last);
      await settle(tester);

      // Review: "Save changes" for a live piece.
      expect(find.widgetWithText(StudioButton, 'Publish'), findsNothing);
      final save = find.widgetWithText(StudioButton, 'Save changes');
      expect(save, findsOneWidget);
      await tester.tap(save);
      await settle(tester);

      expect(saves, hasLength(1));
      final (piece, draft) = saves.single;
      expect(piece.id, 'p1');
      expect(draft.title, 'Portrait Dream II');
      expect(draft.imagePaths, [_photo1]);
      expect(draft.isForSale, isFalse);
      expect(draft.selectedSeriesId, 's1');
      expect(draft.mediumIds, ['Painting']);
      expect(draft.location, 'Dallas, TX, USA');
      expect(draft.listingDetails?.dimensionsString, '24x36 in');
      expect(result, isTrue);
      expect(find.byType(EditPieceFlow), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a draft ends on Publish', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(app(_piece(status: 'draft')));
      await tester.tap(find.text('Edit'));
      await settle(tester);
      await tester.tap(find.text('Next'));
      await settle(tester);
      await tester.tap(find.widgetWithText(StudioButton, 'Continue'));
      await settle(tester);
      final next = find.widgetWithText(StudioButton, 'Continue').hitTestable();
      await tester.ensureVisible(next.last);
      await tester.tap(next.last);
      await settle(tester);
      expect(find.widgetWithText(StudioButton, 'Save changes'), findsNothing);
      expect(find.widgetWithText(StudioButton, 'Publish'), findsOneWidget);
    });

    testWidgets('closing the photos asks before dropping the changes', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(app(_piece()));
      await tester.tap(find.text('Edit'));
      await settle(tester);
      await tester.tap(find.bySemanticsLabel('Back'));
      await settle(tester);
      expect(find.text('Discard your changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await settle(tester);
      expect(result, isFalse);
      expect(saves, isEmpty);
    });
  });
}
