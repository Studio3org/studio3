import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/event_detail_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/events/event_detail_widgets.dart';
import 'package:studio3/widgets/events/event_venue_map.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// `EvDetail`, the event page (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, section 17.1).
/// Nov 21, 2037 is a Saturday, like the board's date, and stays in the future.
StudioEvent _event({
  bool isHost = false,
  bool going = false,
  bool full = false,
  bool ended = false,
  bool cancelled = false,
  bool bare = false,
  String? reason,
  EventCancellation? cancellation,
}) => StudioEvent(
  id: 'ev1',
  title: 'Inside the Mind of an Artist',
  startsAt: ended ? DateTime(2020, 11, 21, 20) : DateTime(2037, 11, 21, 20),
  endsAt: ended ? DateTime(2020, 11, 21, 22) : DateTime(2037, 11, 21, 22),
  status: cancelled ? 'cancelled' : 'published',
  cancellationReason: reason,
  viewerCancellation: cancellation,
  category: 'gallery_walk',
  venueName: 'Dec on Dragon',
  address: '1414 Dragon St, Dallas, TX 75201',
  hostUsername: 'amara',
  hostName: 'Amara Osei',
  isHost: isHost,
  viewerIsGoing: going,
  isFull: full,
  rsvpCount: 12,
  description: bare
      ? null
      : 'An evening inside the studio with five Dallas painters. Walk the space, hear how the '
            'new work came together in a short artist talk, and see pieces that will not be '
            'online until next week. Doors open at eight; the talk starts at half past.',
  artists: bare
      ? const []
      : const [
          EventPerson(username: 'amara', name: 'Amara'),
          EventPerson(username: 'cedric', name: 'Cedric'),
          EventPerson(username: 'daisy', name: 'Daisy'),
        ],
  lineup: bare
      ? const []
      : const [
          EventLineupItem(id: 'l1', pieceId: 'p1', mode: 'sale', priceCents: 350000, title: 'Bodies in Color I'),
          EventLineupItem(id: 'l2', pieceId: 'p2', mode: 'sale', priceCents: 95000, title: 'Paper Planes III'),
          EventLineupItem(id: 'l3', pieceId: 'p3', mode: 'bid', priceCents: 130000, title: 'Night Garden'),
        ],
  faqs: bare
      ? const []
      : const [
          EventFaq(
            question: 'Where do I park?',
            answer: 'Street parking on Dragon St is free after 6 PM. There is also a paid lot on Hi Line Dr.',
          ),
          EventFaq(question: 'What do I wear?', answer: 'Whatever you like.'),
          EventFaq(question: 'Is there a waitlist?', answer: 'Not for this one.'),
        ],
);

Widget _app(StudioEvent event, {bool dark = false}) => MaterialApp(
  key: UniqueKey(),
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: EventDetailPage(event: event, debugDetail: event),
);

Finder _button(String label) =>
    find.byWidgetPredicate((w) => w is StudioButton && w.label == label);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final tmp = Directory.systemTemp.createTempSync('ev_detail').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  test('price lines and the When day', () {
    final e = _event();
    expect(e.lineup.map(eventPiecePriceLine).toList(), [r'$3,500', r'$950', r'Bid $1,300']);
    expect(eventPiecePriceLine(const EventLineupItem(id: 'x', pieceId: 'x', mode: 'featured')), isNull);
    expect(
      eventPiecePriceLine(
        const EventLineupItem(id: 'x', pieceId: 'x', mode: 'sale', priceCents: 100, pieceStatus: 'sold'),
      ),
      'Sold',
    );
    expect(eventDayLabel(e), 'Sat, Nov 21');
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    testWidgets('flyer, host, details, artists, pieces, location, FAQs, bar (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(_event(), dark: dark));
      await tester.pump();

      // The flyer: 390 × 470 with the four icons and the name 28/500.
      expect(tester.getSize(find.byType(EventHero)), const Size(390, 470));
      for (final label in ['Back', 'Save', 'Share', 'More']) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      final title = tester.widget<Text>(find.text('Inside the Mind of an Artist'));
      expect((title.style!.fontSize, title.style!.fontWeight), (28, StudioType.medium));
      expect(find.text('GALLERY WALK'), findsOneWidget);
      expect(find.text('Sat, Nov 21 · 8:00 – 10:00 PM'), findsOneWidget);

      // Hosted by with Follow.
      expect(find.textContaining('Hosted by', findRichText: true), findsOneWidget);
      expect(_button('Follow'), findsOneWidget);

      // Details cut at 4 lines with Show more.
      expect(find.text('Details'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Details')).style!.color, c.textSecondary);
      expect(find.text('Show more'), findsOneWidget);
      await tester.tap(find.text('Show more'));
      await tester.pump();
      expect(find.text('Show less'), findsOneWidget);

      // Artists and pieces.
      expect(find.text('Cedric'), findsOneWidget);
      expect(find.text(r'$3,500'), findsOneWidget);
      expect(find.text(r'Bid $1,300'), findsOneWidget);

      // Location: the venue and its address; no pin, so no map (testing fix #29).
      final location = find.byKey(const ValueKey('event-location'));
      expect(find.descendant(of: location, matching: find.text('Dec on Dragon')), findsOneWidget);
      expect(find.descendant(of: location, matching: find.text('1414 Dragon St, Dallas, TX 75201')), findsOneWidget);
      expect(find.byKey(const Key('event-venue-map')), findsNothing);

      // FAQs open and close.
      expect(find.textContaining('Street parking'), findsNothing);
      await tester.tap(find.text('Where do I park?'));
      await tester.pump();
      expect(find.textContaining('Street parking'), findsOneWidget);

      // The bar: Tickets with the price range (Free), When in Mono 14, Get tickets.
      expect(find.text('Tickets'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
      final when = tester.widget<Text>(find.text('Sat, Nov 21'));
      expect(when.style!.fontFamily, contains('Mono'));
      expect(when.style!.fontSize, 14);
      expect(tester.widget<StudioButton>(_button('Get tickets')).onPressed, isNotNull);
    });
  }

  testWidgets('the host sees Your event, the headcount and Manage event', (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event(isHost: true)));
    await tester.pump();
    expect(find.text('Your event'), findsOneWidget);
    expect(_button('Follow'), findsNothing);
    expect(find.text('Going'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(_button('Manage event'), findsOneWidget);
  });

  testWidgets("going: You're going opens Can't make it and Copy link", (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event(going: true)));
    await tester.pump();
    await tester.tap(_button("You're going"));
    await tester.pumpAndSettle();
    expect(find.text("Can't make it"), findsOneWidget);
    expect(find.text('Copy link'), findsOneWidget);
    expect(find.text('Manage event'), findsNothing);
  });

  testWidgets('full: the grey Sold out bar (EvSoldOut)', (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event(full: true)));
    await tester.pump();
    expect(find.byType(EventSoldOutBar), findsOneWidget);
    expect(_button('Get tickets'), findsNothing);
  });

  testWidgets('ended: no bar, a line says so', (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event(ended: true)));
    await tester.pump();
    expect(find.byType(StudioBottomBar), findsNothing);
    expect(find.text('This event has ended. The pieces shown here are still on Studio 3.'), findsOneWidget);
    expect(find.text('Work from the show'), findsOneWidget);
  });

  // `EvCancelled`: the guest's view of a cancelled event.
  group('cancelled', () {
    testWidgets('CANCELLED in red after the kicker, the date struck through, the red bar', (tester) async {
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(_event(cancelled: true)));
      await tester.pump();
      final kicker = tester.widget<Text>(find.byKey(const ValueKey('event-kicker')));
      expect(kicker.textSpan!.toPlainText(), endsWith(' · CANCELLED'));
      final schedule = tester.widget<Text>(find.byKey(const ValueKey('event-schedule')));
      expect(schedule.style?.decoration, TextDecoration.lineThrough);
      expect(find.byType(EventCancelledBar), findsOneWidget);
      expect(find.text('This event was cancelled'), findsOneWidget);
      expect(tester.widget<StudioButton>(_button('Browse events')).onPressed, isNotNull);
      // No reason from the host, no box; no ticket, no refund line.
      expect(find.byType(EventEndedNote), findsNothing);
      expect(find.textContaining('refund'), findsNothing);
      expect(_button('Event cancelled'), findsNothing);
    });

    testWidgets('a paid ticket: the refund on its way; the host\'s reason in the box', (tester) async {
      setBoardViewport(tester, height: 2340);
      final e = _event(
        cancelled: true,
        reason: 'The space flooded.',
        cancellation: const EventCancellation(refundCents: 7412, free: false),
      );
      await tester.pumpWidget(_app(e));
      await tester.pump();
      expect(find.text('Your \$74.12 refund is on its way. It can take 5 to 10 days.'), findsOneWidget);
      expect(find.text('From the host: The space flooded.'), findsOneWidget);
    });

    testWidgets('a free spot: the spot was cancelled; the server\'s stand-in reason is not shown', (tester) async {
      setBoardViewport(tester, height: 2340);
      final e = _event(
        cancelled: true,
        reason: 'Event cancelled',
        cancellation: const EventCancellation(refundCents: 0, free: true),
      );
      await tester.pumpWidget(_app(e));
      await tester.pump();
      expect(find.text('Your spot was cancelled.'), findsOneWidget);
      expect(find.byType(EventEndedNote), findsNothing);
    });
  });

  testWidgets('sections with nothing in them are left out', (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event(bare: true)));
    await tester.pump();
    for (final heading in ['Details', 'Featured artists', 'Pieces at this event', 'FAQs']) {
      expect(find.text(heading), findsNothing, reason: heading);
    }
    expect(find.text('Location'), findsOneWidget);
  });

  // Testing fix #8: the whole place, never cut with "…".
  test('the address under the venue leaves the name off its front', () {
    expect(addressAfterVenue('Dec on Dragon', 'Dec on Dragon, 1414 Dragon St, Dallas'), '1414 Dragon St, Dallas');
    expect(addressAfterVenue('Dec on Dragon', 'dec on dragon'), '');
    expect(addressAfterVenue('Dec on Dragon', '1414 Dragon St'), '1414 Dragon St');
    expect(addressAfterVenue('', ' 1414 Dragon St '), '1414 Dragon St');
    expect(addressAfterVenue('Dec on Dragon', null), '');
  });

  testWidgets('Location: a long venue and address show in full, wrapping', (tester) async {
    const venue = 'The Dallas Contemporary Annex Gallery and Sculpture Garden';
    const address = '161 Glass Street, Suite 200, Design District, Dallas, Texas 75207, United States';
    final e = _event(bare: true);
    final long = StudioEvent(
      id: e.id,
      title: e.title,
      startsAt: e.startsAt,
      endsAt: e.endsAt,
      status: e.status,
      venueName: venue,
      address: '$venue, $address',
    );
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(long));
    await tester.pump();
    final location = find.byKey(const ValueKey('event-location'));
    for (final text in [venue, address]) {
      final found = find.descendant(of: location, matching: find.text(text));
      expect(found, findsOneWidget, reason: text);
      final paragraph = tester.renderObject<RenderParagraph>(found);
      expect(paragraph.maxLines, isNull, reason: text);
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
      expect(paragraph.size.height, greaterThan(30), reason: '$text wraps onto a second line');
    }
  });

  // Testing fix #29: a live map of the venue when the event has a pin, the address under it.
  group('venue map', () {
    final bare = _event(bare: true);
    final pinned = StudioEvent(
      id: bare.id,
      title: bare.title,
      startsAt: bare.startsAt,
      endsAt: bare.endsAt,
      status: bare.status,
      venueName: bare.venueName,
      address: bare.address,
      latitude: 32.7831,
      longitude: -96.8067,
    );
    final map = find.byKey(const Key('event-venue-map'));
    late List<String> launched;

    setUp(() {
      VenueMapSupport.debugAvailable = true;
      EventVenueMap.debugMapBuilder = (context, lat, lng) =>
          ColoredBox(key: ValueKey('map at $lat,$lng'), color: const Color(0xFFD7E3DA));
      launched = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          if (call.method == 'launch') launched.add((call.arguments as Map)['url'] as String);
          return true;
        },
      );
    });

    tearDown(() {
      VenueMapSupport.debugAvailable = null;
      EventVenueMap.debugMapBuilder = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        null,
      );
    });

    for (final dark in [false, true]) {
      final c = dark ? StudioColors.dark : StudioColors.light;
      testWidgets('a pin: a 180 map at the pin, the Ink dot centred, the address under it '
          '(${dark ? 'dark' : 'light'})', (tester) async {
        setBoardViewport(tester, height: 2340);
        await tester.pumpWidget(_app(pinned, dark: dark));
        await tester.pump();

        expect(map, findsOneWidget);
        final card = tester.getRect(map);
        expect(card.height, 180);
        expect(card.width, 390 - 40);
        expect(find.byKey(const ValueKey('map at 32.7831,-96.8067')), findsOneWidget);
        final clip = tester.widget<ClipRRect>(find.descendant(of: map, matching: find.byType(ClipRRect)));
        expect(clip.borderRadius, BorderRadius.circular(14));

        final pin = find.byKey(const Key('event-venue-pin'));
        expect(tester.getCenter(pin).dx, closeTo(card.center.dx, 0.01));
        expect(tester.getCenter(pin).dy, closeTo(card.center.dy, 0.01));
        final dot = tester.widget<Container>(pin).decoration! as BoxDecoration;
        expect(dot.color, c.textPrimary);
        expect(dot.shape, BoxShape.circle);

        // The venue and its address follow the map.
        final location = find.byKey(const ValueKey('event-location'));
        expect(tester.getTopLeft(location).dy, greaterThan(card.bottom));
        expect(find.descendant(of: location, matching: find.text('Dec on Dragon')), findsOneWidget);
        expect(find.descendant(of: location, matching: find.text('1414 Dragon St, Dallas, TX 75201')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('it reads as a button to directions, and the map itself takes no touches', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(pinned));
      await tester.pump();
      expect(
        tester.getSemantics(map),
        matchesSemantics(
          label: 'Map of Dec on Dragon',
          hint: 'Opens directions',
          isButton: true,
          hasTapAction: true,
        ),
      );
      final ignoring = find.ancestor(
        of: find.byKey(const ValueKey('map at 32.7831,-96.8067')),
        matching: find.byType(IgnorePointer),
      );
      expect(tester.widgetList<IgnorePointer>(ignoring).any((w) => w.ignoring), isTrue);
      semantics.dispose();
    });

    testWidgets('a tap opens directions to the pin', (tester) async {
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(pinned));
      await tester.pump();
      await tester.tap(map);
      await tester.pump();
      expect(launched, hasLength(1));
      final uri = Uri.parse(launched.single);
      expect(uri.host, 'www.google.com');
      expect(uri.queryParameters['destination'], '32.7831,-96.8067');
    });

    testWidgets('no pin: the address alone', (tester) async {
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(_event(bare: true)));
      await tester.pump();
      expect(map, findsNothing);
      expect(find.text('1414 Dragon St, Dallas, TX 75201'), findsOneWidget);
    });

    testWidgets('a pin but no map on this phone (Android without a key): the address alone', (
      tester,
    ) async {
      VenueMapSupport.debugAvailable = false;
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(pinned));
      await tester.pump();
      expect(map, findsNothing);
      expect(find.text('Location'), findsOneWidget);
      expect(find.text('1414 Dragon St, Dallas, TX 75201'), findsOneWidget);
      expect(find.byType(ColoredBox).evaluate().where((e) => e.widget.key is ValueKey<String>), isEmpty);
    });

    testWidgets('a pin with no venue or address: Location with the map alone', (tester) async {
      final e = _event(bare: true);
      final onlyPin = StudioEvent(
        id: e.id,
        title: e.title,
        startsAt: e.startsAt,
        endsAt: e.endsAt,
        status: e.status,
        latitude: 32.7831,
        longitude: -96.8067,
      );
      final semantics = tester.ensureSemantics();
      setBoardViewport(tester, height: 2340);
      await tester.pumpWidget(_app(onlyPin));
      await tester.pump();
      expect(find.text('Location'), findsOneWidget);
      expect(map, findsOneWidget);
      expect(tester.getSemantics(map), matchesSemantics(
        label: 'Map of the venue',
        hint: 'Opens directions',
        isButton: true,
        hasTapAction: true,
      ));
      semantics.dispose();
    });
  });

  group('which phones draw the map', () {
    const channel = MethodChannel('studio3/maps');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(VenueMapSupport.debugReset);

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
      VenueMapSupport.debugReset();
    });

    test('iPhone: always (Apple Maps needs no key), without asking', () async {
      var asked = false;
      messenger.setMockMethodCallHandler(channel, (_) async => asked = true);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(await VenueMapSupport.available(), isTrue);
      expect(asked, isFalse);
    });

    test('Android: only with a key in the build, asked once', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'hasGoogleMapsKey');
        calls++;
        return false;
      });
      expect(await VenueMapSupport.available(), isFalse);
      expect(await VenueMapSupport.available(), isFalse);
      expect(calls, 1);

      VenueMapSupport.debugReset();
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      expect(await VenueMapSupport.available(), isTrue);
    });

    test('Android: no answer from the phone means no map', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      messenger.setMockMethodCallHandler(channel, (_) async => throw PlatformException(code: 'x'));
      expect(await VenueMapSupport.available(), isFalse);
    });

    test('elsewhere: no map', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(await VenueMapSupport.available(), isFalse);
    });
  });

  testWidgets('golden: EvDetail', (tester) async {
    setBoardViewport(tester, height: 2340);
    await tester.pumpWidget(_app(_event()));
    await tester.pump();
    await tester.tap(find.text('Where do I park?'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/EvDetail.png'));
    await checkAcceptance(tester);
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
}
