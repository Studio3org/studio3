import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:studio3/models/event_order.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/event_ticket_page.dart';
import 'package:studio3/screens/my_events_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// `EvTicket`, the ticket (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, section 17.1).
/// 8 PM in Dallas (2 AM UTC the next day), as the server sends it (B50).
StudioEvent _at({String? age = '21', String title = 'Inside the Mind of an Artist'}) => StudioEvent(
  id: 'ev1',
  title: title,
  startsAt: DateTime.utc(2037, 11, 22, 2),
  endsAt: DateTime.utc(2037, 11, 22, 4),
  timezoneName: 'America/Chicago',
  timezoneAbbr: 'CST',
  startsUtcOffset: -360,
  endsUtcOffset: -360,
  venueName: 'Dec on Dragon',
  address: '1414 Dragon St, Dallas, TX 75201',
  ticketCount: 2,
  ageLimit: age,
);

final _event = _at();

Finder _field(String key) => find.byKey(ValueKey(key));

String _value(WidgetTester tester, String key) =>
    tester.widgetList<Text>(find.descendant(of: _field(key), matching: find.byType(Text))).last.data!;

const _tickets = [
  EventTicket(id: 't1', code: 'S3-T-8KQ2-a1b2c3', typeName: 'General Admission', number: 'S3-T-8KQ2'),
  EventTicket(id: 't2', code: 'S3-T-4MZ7-d4e5f6', typeName: 'VIP', number: 'S3-T-4MZ7'),
];

Widget _app(Widget home, {bool dark = false}) => MaterialApp(
  key: UniqueKey(),
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: home,
);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final tmp = Directory.systemTemp.createTempSync('ev_ticket').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  test('a ticket from the server', () {
    final t = EventTicket.fromJson({
      'id': 't1',
      'code': 'abc',
      'ticketTypeName': 'VIP',
      'scannedAt': '2037-11-21T20:05:00Z',
    });
    expect((t.typeName, t.label, t.scannedAt != null), ('VIP', 'abc', true));
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    testWidgets('one per screen, swipe between them, bars, Directions (${dark ? 'dark' : 'light'})', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(_app(EventTicketPage(event: _event, tickets: _tickets), dark: dark));
      await tester.pump();

      expect(find.text('Ticket'), findsOneWidget);
      // Testing fix #30, the boarding pass: logo; DATE and STARTS with the zone (no doors).
      expect(find.byKey(const ValueKey('ticket-logo')), findsOneWidget);
      expect(find.bySemanticsLabel('Studio 3'), findsOneWidget);
      expect(_value(tester, 'ticket-date'), 'Sat, Nov 21');
      expect(_value(tester, 'ticket-starts'), '8:00 PM CST');
      expect(find.text('STARTS'), findsOneWidget);
      expect(find.text('DOORS'), findsNothing);
      // The venue in Mono capitals over the name 26/500.
      final venue = tester.widget<Text>(find.byKey(const ValueKey('ticket-venue')));
      expect(venue.data, 'DEC ON DRAGON, DALLAS');
      expect((venue.style!.fontSize, venue.style!.letterSpacing), (10, 0.8));
      expect(venue.style!.fontFamily, contains('Mono'));
      final name = tester.widget<Text>(find.text('Inside the Mind of an Artist'));
      expect((name.style!.fontSize, name.style!.fontWeight, name.style!.letterSpacing), (26, StudioType.medium, -0.6));
      expect(tester.getTopLeft(find.text('Inside the Mind of an Artist')).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('ticket-venue'))).dy));
      // TICKET, AGE, ADMIT.
      expect(_value(tester, 'ticket-type'), 'General Admission');
      expect(_value(tester, 'ticket-age'), '21+');
      expect(_value(tester, 'ticket-admit'), '1 of 2');
      // The QR (150) in a bordered panel; the number, with Bring your ID for 21+.
      expect(tester.getSize(find.byType(QrImageView)), const Size(150, 150));
      final panel = tester.widget<Container>(find.byKey(const ValueKey('ticket-qr-panel')));
      expect((panel.decoration! as BoxDecoration).borderRadius, BorderRadius.circular(14));
      expect(find.text('S3-T-8KQ2 · Bring your ID'), findsOneWidget);
      // White card, Ink text, in both themes.
      expect(name.style!.color, StudioColors.ink);
      expect(find.text('Swipe for your other ticket. Turn your brightness up at the door.'), findsOneWidget);
      double bar(int i) => tester
          .getSize(find.descendant(of: find.byType(Row), matching: find.byType(AnimatedContainer)).at(i))
          .width;
      expect((bar(0), bar(1)), (18, 6));

      await tester.drag(find.byType(PageView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(_value(tester, 'ticket-admit'), '2 of 2');
      expect(_value(tester, 'ticket-type'), 'VIP');
      expect(find.text('S3-T-4MZ7 · Bring your ID'), findsOneWidget);
      expect((bar(0), bar(1)), (6, 18));

      final directions = find.byWidgetPredicate((w) => w is StudioButton && w.label == 'Directions');
      expect(tester.widget<StudioButton>(directions).variant, StudioButtonVariant.outline);
      expect(c.background, isNotNull);
    });
  }

  testWidgets('one ticket: no bars; a scanned ticket says so', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _app(
        EventTicketPage(
          event: _event,
          tickets: [
            EventTicket(id: 't', code: 'x', typeName: 'General Admission', scannedAt: DateTime(2037, 11, 21, 20, 5)),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(AnimatedContainer), findsNothing);
    expect(find.text('Turn your brightness up at the door.'), findsOneWidget);
    expect(find.text('x · Bring your ID · Scanned in'), findsOneWidget);
    expect(_value(tester, 'ticket-admit'), '1 of 1');
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Ticket QR code, scanned in'), findsOneWidget);
  });

  group('boarding pass (testing fix #30)', () {
    const one = [EventTicket(id: 't1', code: 'c', typeName: 'General Admission', number: 'S3-T-8KQ2')];

    for (final dark in [false, true]) {
      final c = dark ? StudioColors.dark : StudioColors.light;
      testWidgets('the tear line: dashed, with notches in the page ground at both edges (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        setBoardViewport(tester);
        await tester.pumpWidget(_app(EventTicketPage(event: _event, tickets: one), dark: dark));
        await tester.pump();
        final card = tester.getRect(find.byKey(const ValueKey('ticket-holo-edge')));
        final left = find.byKey(const ValueKey('ticket-notch-left'));
        final right = find.byKey(const ValueKey('ticket-notch-right'));
        for (final notch in [left, right]) {
          expect(tester.getSize(notch), const Size(20, 20));
          final d = tester.widget<Container>(notch).decoration! as BoxDecoration;
          expect((d.color, d.shape), (c.background, BoxShape.circle));
        }
        // Half in, half out: 11 past each edge, as the canvas.
        expect(tester.getRect(left).left, closeTo(card.left - 11, 0.01));
        expect(tester.getRect(right).right, closeTo(card.right + 11, 0.01));
        // Under the name, above the fields.
        final notchY = tester.getCenter(left).dy;
        expect(notchY, greaterThan(tester.getBottomLeft(find.text('Inside the Mind of an Artist')).dy));
        expect(notchY, lessThan(tester.getTopLeft(_field('ticket-type')).dy));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('AGE: 18+ without the ID line; All ages; none from an older server', (tester) async {
      setBoardViewport(tester);
      for (final (age, shown) in [('18', '18+'), ('all', 'All ages'), (null, null)]) {
        await tester.pumpWidget(_app(EventTicketPage(event: _at(age: age), tickets: one)));
        await tester.pump();
        if (shown == null) {
          expect(_field('ticket-age'), findsNothing, reason: '$age');
        } else {
          expect(_value(tester, 'ticket-age'), shown, reason: '$age');
        }
        expect(find.text('S3-T-8KQ2'), findsOneWidget, reason: 'no Bring your ID for $age');
      }
      expect(EventTicketCard.ageLabel('21'), '21+');
      expect(EventTicketCard.ageLabel(''), isNull);
    });

    testWidgets('a long name wraps and the pager grows to fit; 375 at 1.4 does not overflow', (tester) async {
      setBoardViewport(tester, width: 375);
      final long = _at(title: 'An Evening of Large Paintings, Small Sculptures and Very Long Titles');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: child!,
          ),
          home: EventTicketPage(event: long, tickets: _tickets),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final pager = tester.getSize(find.byType(PageView)).height;
      final card = tester.getSize(find.byKey(const ValueKey('ticket-holo-edge'))).height;
      expect(pager, closeTo(card, 0.01), reason: 'the whole card shows, nothing cut');
      // The measuring copy is never on screen: one of everything.
      expect(find.byType(EventTicketCard), findsOneWidget);
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('the edge drifts slowly, and holds still with reduced motion', (tester) async {
      TicketHoloEdge.debugAnimate = true;
      addTearDown(() => TicketHoloEdge.debugAnimate = false);
      setBoardViewport(tester);
      Matrix4 drift() {
        final box = tester.widget<Container>(find.byKey(const ValueKey('ticket-holo-edge')));
        final g = (box.decoration! as BoxDecoration).gradient! as LinearGradient;
        expect(g.tileMode, TileMode.repeated);
        return g.transform!.transform(const Rect.fromLTWH(0, 0, 342, 500))!;
      }

      await tester.pumpWidget(_app(EventTicketPage(event: _event, tickets: one)));
      await tester.pump();
      final at0 = drift();
      await tester.pump(const Duration(seconds: 2));
      final at2 = drift();
      expect(at2, isNot(equals(at0)));
      // A quarter of the way round at 2 of 8 s.
      expect(at2.getTranslation().x, closeTo(-342 * 2 * 0.25, 0.5));
      await tester.pump(const Duration(seconds: 6)); // a full turn: back where it began
      expect(drift().getTranslation().x, closeTo(at0.getTranslation().x, 0.5));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: EventTicketPage(event: _event, tickets: one),
        ),
      );
      await tester.pump();
      final still = drift();
      await tester.pump(const Duration(seconds: 3));
      expect(drift(), equals(still));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group("the event's own clock (B50)", () {
    test('times read where the event is, with its zone, wherever the phone is', () {
      expect(_event.localStart, DateTime(2037, 11, 21, 20));
      expect(_event.localEnd, DateTime(2037, 11, 21, 22));
      expect(_event.zoneLabel, 'CST');
      expect(_event.scheduleLine, 'Sat, Nov 21 · 8:00 – 10:00 PM CST');
      expect(_event.whenLabel, 'Sat · 8PM CST');
    });

    test('from the server and back', () {
      final e = StudioEvent.fromJson({
        'id': 'e', 'title': 't', 'startsAt': '2037-07-11T01:00:00+00:00', 'endsAt': '2037-07-11T03:30:00+00:00',
        'timezone': 'America/Chicago', 'timezoneAbbr': 'CDT', 'startsAtUtcOffset': -300, 'endsAtUtcOffset': -300,
      });
      expect((e.localStart, e.zoneLabel), (DateTime(2037, 7, 10, 20), 'CDT'));
      final again = StudioEvent.fromJson(e.toJson());
      expect((again.timezoneAbbr, again.startsUtcOffset, again.endsUtcOffset), ('CDT', -300, -300));
    });

    test('a run across the clock change ends on its own offset', () {
      final e = StudioEvent(
        id: 'e', title: 't',
        startsAt: DateTime.utc(2037, 10, 30, 15), endsAt: DateTime.utc(2037, 11, 10, 23),
        timezoneName: 'America/Chicago', timezoneAbbr: 'CDT', startsUtcOffset: -300, endsUtcOffset: -360,
      );
      expect((e.localStart.hour, e.localEnd.hour), (10, 17));
    });

    test('an older server: the phone\'s clock, and no zone for an IANA name', () {
      final e = StudioEvent(
        id: 'e', title: 't', startsAt: DateTime.utc(2037, 1, 1, 2), endsAt: DateTime.utc(2037, 1, 1, 4),
        timezoneName: 'America/Chicago',
      );
      expect(e.localStart, DateTime.utc(2037, 1, 1, 2).toLocal());
      expect(e.zoneLabel, '');
      // An abbreviation without offsets fits the phone's clock only when the phone gave it.
      final mixed = StudioEvent(
        id: 'e', title: 't', startsAt: DateTime.utc(2037, 1, 1, 2), endsAt: DateTime.utc(2037, 1, 1, 4),
        timezoneName: 'America/Chicago', timezoneAbbr: 'CST',
      );
      expect(mixed.zoneLabel, '');
      final phone = StudioEvent(
        id: 'e', title: 't', startsAt: DateTime.utc(2037, 1, 1, 2), endsAt: DateTime.utc(2037, 1, 1, 4),
        timezoneName: 'CST', timezoneAbbr: 'CST',
      );
      expect(phone.zoneLabel, 'CST');
    });
  });

  testWidgets('Your events: with tickets, the count and Show tickets open the ticket', (tester) async {
    setBoardViewport(tester, height: 1500);
    await tester.pumpWidget(
      _app(MyEventsPage(debugGoing: [_event], debugSaved: const [], debugNow: DateTime(2037, 11, 18, 10))),
    );
    await tester.pump();
    expect(find.text('Dec on Dragon, Dallas · 2 tickets'), findsOneWidget);
    await tester.tap(find.text('Show tickets'));
    // The page loads the tickets from the server (a spinner meanwhile), so no settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(EventTicketPage), findsOneWidget);
  });

  // The boarding pass (testing fix #30) in both themes: the card stays white, the notches take
  // the page's ground.
  for (final dark in [false, true]) {
    final name = dark ? 'EvTicketDark' : 'EvTicket';
    testWidgets('golden: $name', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(_app(EventTicketPage(event: _event, tickets: _tickets), dark: dark));
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
      await checkAcceptance(tester);
    }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
  }
}
