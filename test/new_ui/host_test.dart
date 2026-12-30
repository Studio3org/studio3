import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/event_check_in.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/host/host_cancel_page.dart';
import 'package:studio3/screens/host/host_event_page.dart';
import 'package:studio3/screens/host/host_guest_list_page.dart';
import 'package:studio3/screens/host/host_live_page.dart';
import 'package:studio3/screens/host/host_manage_page.dart';
import 'package:studio3/screens/host/host_tag_pieces_page.dart';
import 'package:studio3/screens/host/host_ticket_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/qr_image_share.dart';
import 'package:studio3/widgets/create_flow/event_lineup_models.dart';
import 'package:studio3/widgets/host/host_date_sheet.dart';
import 'package:studio3/widgets/host/host_widgets.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// Hosting, Flow 10 (`HostDetails` … `HostCancel`; docs/new-ui/NEW_UI_EXECUTION_PLAN.md 17.2).
final _now = DateTime(2037, 11, 10, 10);

StudioEvent _event({
  String status = 'draft',
  int? capacity = 120,
  int going = 62,
  bool full = false,
  List<EventLineupItem>? lineup,
}) => StudioEvent(
  id: 'ev1',
  title: 'Inside the Mind of an Artist',
  startsAt: DateTime(2037, 11, 21, 20),
  endsAt: DateTime(2037, 11, 21, 22),
  status: status,
  category: 'gallery_walk',
  coverMediaUrl: 'https://example.com/flyer.jpg',
  timezoneName: 'CST',
  venueName: 'Dec on Dragon',
  address: '1414 Dragon St, Dallas, TX 75201',
  description: 'An evening inside the studio with five Dallas painters.',
  capacity: capacity,
  rsvpCount: going,
  isFull: full,
  saveCount: 48,
  isHost: true,
  cohosts: const [EventPerson(username: 'sarah', name: 'Sarah Osmei')],
  artists: const [EventPerson(username: 'maria', name: 'Maria Bruno')],
  lineup: lineup ??
      const [
        EventLineupItem(
          id: 'l1',
          pieceId: 'p1',
          mode: 'sale',
          priceCents: 350000,
          deliveryMode: 'pickup',
          title: 'Bodies in Color',
          artistName: 'Amara Osei',
          yearCreated: 2025,
          medium: 'Oil on canvas',
          dimensions: '24x36 in',
        ),
        EventLineupItem(
          id: 'l2',
          pieceId: 'p2',
          mode: 'featured',
          deliveryMode: 'pickup',
          title: 'Quiet Hours',
          artistUsername: 'maria',
          artistName: 'Maria Bruno',
        ),
      ],
);

Widget _app(Widget home, {bool dark = false}) => MaterialApp(
  key: UniqueKey(),
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: home,
);

Finder _button(String label) => find.byWidgetPredicate((w) => w is StudioButton && w.label == label);

/// A page with one button that runs [open].
Widget _opener(Future<Object?> Function(BuildContext context) open, {void Function(Object?)? onResult}) => _app(
  Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () async => onResult?.call(await open(context)),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final tmp = Directory.systemTemp.createTempSync('host').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  test('date lines', () {
    final sel = HostDateSelection(
      multiDay: false,
      startDate: DateTime(2037, 11, 21),
      start: const TimeOfDay(hour: 20, minute: 0),
      end: const TimeOfDay(hour: 22, minute: 0),
      zone: 'CST',
    );
    expect(sel.rowLabel, 'Sat, Nov 21 · 8:00 PM CST');
    expect(sel.rangeLabel, 'Sat, Nov 21 · 8:00 – 10:00 PM CST');
    expect(sel.endsAt, DateTime(2037, 11, 21, 22));
    // An end before the start runs past midnight.
    final late = HostDateSelection(
      multiDay: false,
      startDate: DateTime(2037, 11, 21),
      start: const TimeOfDay(hour: 22, minute: 0),
      end: const TimeOfDay(hour: 1, minute: 0),
    );
    expect(late.endsAt, DateTime(2037, 11, 22, 1));
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    final theme = dark ? 'dark' : 'light';

    testWidgets('Details: tabs, flyer, fields, rows; Save and continue when filled ($theme)', (tester) async {
      setBoardViewport(tester, height: 960);
      await tester.pumpWidget(_app(HostEventPage(editing: _event(), debugNow: _now), dark: dark));
      await tester.pump();
      for (final tab in kHostSteps) {
        expect(find.descendant(of: find.byType(HostStepTabs), matching: find.text(tab)), findsOneWidget);
      }
      final details = tester.widget<Text>(find.descendant(of: find.byType(HostStepTabs), matching: find.text('Details')));
      expect((details.style!.fontWeight, details.style!.color), (StudioType.medium, c.textPrimary));
      expect(tester.getSize(find.byType(HostFlyerBox)).height, 176 + 18 + 6);
      expect(find.text('Inside the Mind of an Artist'), findsOneWidget);
      for (final row in ['Location', 'Date and time', 'Category', 'Event art', 'Delivery']) {
        expect(find.text(row), findsOneWidget, reason: row);
      }
      expect(find.text('Dec on Dragon'), findsOneWidget);
      final date = tester.widget<Text>(find.text('Sat, Nov 21 · 8:00 PM CST'));
      expect(date.style!.fontFamily, contains('Mono'));
      expect(find.text('Gallery walk'), findsOneWidget);
      expect(find.text('Selling'), findsOneWidget);
      expect(find.text('Pickup at the event'), findsOneWidget);
      // Age limit and Public (B22 / B28): All ages and public by default.
      expect(find.text('Age limit'), findsOneWidget);
      expect(find.text('All ages'), findsOneWidget);
      expect(find.text('Public'), findsOneWidget);
      expect(find.text('Shows in Events, search and profiles'), findsOneWidget);
      expect(tester.widget<StudioButton>(_button('Save and continue')).onPressed, isNotNull);
    });
  }

  testWidgets('a new event waits for title, cover, place, date and category', (tester) async {
    setBoardViewport(tester, height: 960);
    await tester.pumpWidget(_app(HostEventPage(debugNow: _now)));
    await tester.pump();
    expect(find.text('Add a cover'), findsOneWidget);
    expect(find.text('Delivery'), findsNothing); // No art by default
    expect(tester.widget<StudioButton>(_button('Save and continue')).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'Studio Night');
    await tester.pump();
    expect(tester.widget<StudioButton>(_button('Save and continue')).onPressed, isNull);
  });

  testWidgets('Event art sheet: four modes, delivery only when selling or auctioning', (tester) async {
    setBoardViewport(tester, height: 960);
    await tester.pumpWidget(_app(HostEventPage(debugNow: _now)));
    await tester.pump();
    await tester.tap(find.text('Event art'));
    await tester.pumpAndSettle();
    for (final m in ['No art', 'Showing only', 'Selling', 'Auction']) {
      expect(find.text(m), findsWidgets, reason: m);
    }
    expect(find.text('DELIVERY FOR SOLD PIECES'), findsNothing);
    await tester.tap(find.text('Auction'));
    await tester.pump();
    expect(find.text('DELIVERY FOR SOLD PIECES'), findsOneWidget);
    expect(find.text('Bidding ends 30 minutes before the event ends, or earlier if you pick a time in Details.'), findsOneWidget);
    await tester.tap(_button('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Auction'), findsOneWidget);
    expect(find.text('Delivery'), findsOneWidget);
  });

  testWidgets('Tickets: Free (RSVP); the type card and its limit', (tester) async {
    setBoardViewport(tester, height: 900);
    await tester.pumpWidget(_app(HostEventPage(editing: _event(capacity: null), debugNow: _now, debugStep: 1)));
    await tester.pump();
    expect(find.text('IS THIS A PAID EVENT?'), findsOneWidget);
    expect(find.text('Sell ticket types. Some can be free.'), findsOneWidget);
    expect(find.text('+ Add ticket type'), findsNothing);
    expect(find.text('General Admission'), findsOneWidget);
    expect(find.text('Free · no limit'), findsOneWidget);
    // Testing fix #7: the line shows the chosen limit; 1 (a plain RSVP) is "One per person".
    expect(find.text('One per person'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(HostTicketPage), findsOneWidget);
    await tester.tap(find.byType(StudioSwitch));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, '50');
    await tester.pump();
    await tester.tap(_button('Save ticket type'));
    await tester.pumpAndSettle();
    expect(find.text('Free · 50 available'), findsOneWidget);
  });

  testWidgets('Lineup: people, piece cards with chips, price line, link and QR code', (tester) async {
    setBoardViewport(tester, height: 1060);
    await tester.pumpWidget(_app(HostEventPage(editing: _event(), debugNow: _now, debugStep: 2)));
    await tester.pump();
    expect(find.text('CO-HOSTS'), findsOneWidget);
    expect(find.text('Sarah'), findsOneWidget);
    expect(find.text('Maria'), findsOneWidget);
    expect(find.byType(HostAddTile), findsNWidgets(2));
    expect(find.text('Selling · Pickup at the event (set in Details)'), findsOneWidget);
    expect(find.text('Bodies in Color'), findsOneWidget);
    final forSale = find.byWidgetPredicate((w) => w is StudioChip && w.label == 'For sale');
    // Anyone's piece can be put on sale; someone else's waits for its artist (Phase 5.2).
    expect(forSale, findsNWidgets(2));
    expect(tester.widget<StudioChip>(forSale.first).selected, isTrue);
    expect(tester.widget<StudioChip>(forSale.last).selected, isFalse);
    expect(find.text(r'$3,500'), findsOneWidget);
    expect(find.text('Not for sale'), findsWidgets);
    expect(find.textContaining('can sell this piece'), findsNothing);
    await tester.tap(find.text('Link and QR code').first);
    await tester.pumpAndSettle();
    expect(find.text('Copy link'), findsOneWidget);
    expect(_button('Download QR code'), findsOneWidget);
    expect(_button('Download all 2 QR codes'), findsOneWidget);
  });

  // Testing fix #31: both buttons save the printable label (`HostQRLabel`), with the saved
  // event's piece facts (B51) and its name, never the price.
  testWidgets('Download QR code and Download all save labels with the facts, not the price', (tester) async {
    final shared = <List<QrLabel>>[];
    QrImageShare.debugOnShare = shared.add;
    addTearDown(() => QrImageShare.debugOnShare = null);
    setBoardViewport(tester, height: 1060);
    await tester.pumpWidget(_app(HostEventPage(editing: _event(), debugNow: _now, debugStep: 2)));
    await tester.pump();
    await tester.tap(find.text('Link and QR code').first);
    await tester.pumpAndSettle();
    await tester.tap(_button('Download QR code'));
    await tester.pump();
    final one = shared.single.single;
    expect(one.url, endsWith('/p1'));
    expect(one.printed, [
      'studio 3',
      'EVENT',
      'Inside the Mind of an Artist',
      'AMARA OSEI',
      'Bodies in Color',
      'YEAR',
      '2025',
      'MEDIUM',
      'Oil on canvas',
      'SIZE',
      '24 × 36 in',
    ]);
    expect(one.printed.join(' '), isNot(contains(r'$')));

    await tester.tap(_button('Download all 2 QR codes'));
    await tester.pumpAndSettle();
    expect(shared, hasLength(2));
    expect(shared.last.map((l) => l.printedTitle), ['Bodies in Color', 'Quiet Hours']);
    expect(shared.last.last.printed, ['studio 3', 'EVENT', 'Inside the Mind of an Artist', 'MARIA BRUNO', 'Quiet Hours']);
  });

  testWidgets('Review: three cards, Edit jumps back, Publish event', (tester) async {
    setBoardViewport(tester, height: 900);
    await tester.pumpWidget(_app(HostEventPage(editing: _event(), debugNow: _now, debugStep: 3)));
    await tester.pump();
    expect(find.text('Event art: Selling · Pickup at the event'), findsOneWidget);
    expect(find.text('Sat, Nov 21 · 8:00 – 10:00 PM CST'), findsOneWidget);
    expect(find.text('General Admission · Free · 120 available'), findsOneWidget);
    expect(find.text('Co-host: Sarah Osmei'), findsOneWidget);
    expect(find.text('2 pieces: Bodies in Color (for sale), Quiet Hours (not for sale)'), findsOneWidget);
    expect(_button('Publish event'), findsOneWidget);
    await tester.tap(find.text('Edit').at(1));
    await tester.pumpAndSettle();
    expect(find.text('IS THIS A PAID EVENT?'), findsOneWidget);
  });

  testWidgets('a published event saves changes; its date moves with Reschedule (4.4)', (tester) async {
    setBoardViewport(tester, height: 960);
    await tester.pumpWidget(_app(HostEventPage(editing: _event(status: 'published'), debugNow: _now)));
    await tester.pump();
    expect(find.text('A published event moves with Reschedule, which tells everyone with a ticket.'), findsOneWidget);
    expect(tester.widget<HostNavRow>(find.widgetWithText(HostNavRow, 'Date and time')).enabled, isTrue);
  });

  testWidgets('date sheet: pick a day; multi-day needs an end', (tester) async {
    setBoardViewport(tester, height: 900);
    Object? result;
    await tester.pumpWidget(
      _opener((context) => HostDateSheet.show(context, now: _now), onResult: (r) => result = r),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('November 2037'), findsOneWidget);
    expect(tester.widget<StudioButton>(_button('Done')).onPressed, isNull);
    await tester.tap(find.text('21'));
    await tester.pump();
    await tester.tap(find.byType(StudioSwitch));
    await tester.pump();
    expect(tester.widget<StudioButton>(_button('Done')).onPressed, isNull); // multi-day: no end yet
    await tester.tap(find.text('23'));
    await tester.pump();
    await tester.tap(_button('Done'));
    await tester.pumpAndSettle();
    final sel = result! as HostDateSelection;
    expect((sel.multiDay, sel.startDate, sel.endDate), (true, DateTime(2037, 11, 21), DateTime(2037, 11, 23)));
  });

  testWidgets('tag pieces: grouped, selected count, Done returns them', (tester) async {
    setBoardViewport(tester, height: 1000);
    Object? result;
    const amara = EventLineupPerson(username: 'amara', name: 'Amara Osei');
    const me = EventLineupPerson(username: 'sarah', name: 'Sarah');
    final groups = [
      (
        person: amara,
        host: false,
        pieces: const [
          PieceSummary(id: 'a1', title: 'Bodies in Color', listingState: 'available'),
          PieceSummary(id: 'a2', title: 'Blue Hour', listingState: 'collected'),
        ],
      ),
      (person: me, host: true, pieces: const [PieceSummary(id: 's1', title: 'Night Garden')]),
    ];
    await tester.pumpWidget(
      _opener(
        (context) => Navigator.of(context).push<List<PieceSummary>>(
          MaterialPageRoute(
            builder: (_) => HostTagPiecesPage(artists: const [amara], selectedIds: const {}, debugGroups: groups),
          ),
        ),
        onResult: (r) => result = r,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Amara Osei'), findsOneWidget);
    expect(find.text('@amara · featured'), findsOneWidget);
    expect(find.text('Your pieces'), findsOneWidget);
    expect(find.text('For sale'), findsOneWidget);
    expect(find.text('Collected'), findsOneWidget);
    expect(find.text('0 selected'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Night Garden'));
    await tester.pump();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect((result! as List<PieceSummary>).single.id, 's1');
  });

  testWidgets('conflict dialog: Continue or Cancel', (tester) async {
    Object? result;
    await tester.pumpWidget(
      _opener(
        (context) => showHostConflictDialog(context, title: 'This will end its current listing', message: 'It closes.'),
        onResult: (r) => result = r,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('This will end its current listing'), findsOneWidget);
    await tester.tap(_button('Continue'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    final theme = dark ? 'dark' : 'light';

    testWidgets('Manage event: cover, numbers, ticket type, rows, bar ($theme)', (tester) async {
      setBoardViewport(tester, height: 1400);
      final e = _event(status: 'published', full: true, going: 120);
      await tester.pumpWidget(_app(HostManagePage(event: e, debugEvent: e, debugNow: _now), dark: dark));
      await tester.pump();
      expect(find.text('Manage event'), findsOneWidget);
      expect(find.text('In 11 days'), findsOneWidget);
      expect(find.text('Sat, Nov 21 · 8:00 PM CST · Dec on Dragon'), findsOneWidget);
      expect(find.text('going of 120'), findsOneWidget);
      expect(find.text('48'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Sold out')).style!.color, c.alert);
      expect(find.text('Piece links and QR codes'), findsOneWidget);
      expect(find.text('Edit event'), findsOneWidget);
      expect(find.text('Cancel event'), findsOneWidget);
      expect(find.text('Doors open'), findsOneWidget);
      expect(_button('Check in guests'), findsOneWidget); // B28, Phase 4.3
      expect(find.text('Reschedule'), findsOneWidget); // Phase 4.4
    });
  }

  testWidgets('Cancel event: what happens, message, the two buttons', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _app(HostCancelPage(event: _event(status: 'published'), debugPreview: const EventCancelPreview(guestsToNotify: 62))),
    );
    await tester.pump();
    expect(find.text('Cancel Inside the Mind of an Artist?'), findsOneWidget);
    expect(find.text('62 people'), findsOneWidget);
    // Free event: no tickets, refund or fee rows.
    expect(find.text('Refunded to guests'), findsNothing);
    expect(find.text('Card fees you pay'), findsNothing);
    expect(find.text('Message to guests (optional)'), findsOneWidget);
    expect(_button('Cancel event and tell guests'), findsOneWidget);
    expect(_button('Keep event'), findsOneWidget);
  });

  testWidgets('Guest list: count and search', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _app(
        HostGuestListPage(
          event: _event(),
          debugGuests: const EventGuestList(
            guests: [
              CheckInTicket(id: 't1', holderUsername: 'jo', holderName: 'Jo Park', ticketTypeName: 'VIP', number: 'S3-T-AAAAAA'),
              CheckInTicket(id: 't2', holderUsername: 'max', holderName: 'Max', ticketTypeName: 'VIP', number: 'S3-T-BBBBBB'),
            ],
            total: 2,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('0 OF 2 CHECKED IN'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'jo');
    await tester.pump();
    expect(find.text('Jo Park'), findsOneWidget);
    expect(find.text('Max'), findsNothing);
  });

  testWidgets('Guest list: one row per guest, their tickets, chips and Who is here', (tester) async {
    setBoardViewport(tester);
    final inAt = DateTime(2037, 11, 21, 20, 14);
    await tester.pumpWidget(
      _app(
        HostGuestListPage(
          event: _event(),
          debugGuests: EventGuestList(
            guests: [
              const CheckInTicket(id: 'a1', holderUsername: 'daisy', holderName: 'Daisy Smith', ticketTypeName: 'VIP'),
              const CheckInTicket(id: 'a2', holderUsername: 'daisy', holderName: 'Daisy Smith', ticketTypeName: 'VIP'),
              CheckInTicket(id: 'b1', holderUsername: 'leo', holderName: 'Leo Hart', ticketTypeName: 'General Admission', status: 'checked_in', checkedInAt: inAt),
              CheckInTicket(id: 'c1', holderUsername: 'ana', holderName: 'Ana Ruiz', ticketTypeName: 'VIP', status: 'checked_in', checkedInAt: inAt),
              const CheckInTicket(id: 'c2', holderUsername: 'ana', holderName: 'Ana Ruiz', ticketTypeName: 'VIP'),
            ],
            checkedIn: 2,
            total: 5,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('2 OF 5 CHECKED IN'), findsOneWidget);
    expect(find.text('All 5'), findsOneWidget);
    expect(find.text('Search by name'), findsOneWidget);
    // Rows group a guest's tickets; no avatars.
    expect(find.text('Daisy Smith'), findsOneWidget);
    expect(find.text('VIP · 2 tickets'), findsOneWidget);
    expect(find.text('General Admission'), findsOneWidget);
    expect(find.text('VIP · 1 of 2 here'), findsOneWidget);
    expect(find.byType(StudioAvatar), findsNothing);
    // Everyone in: the time they came; otherwise Check in for the first ticket still out.
    expect(find.text('8:14 PM'), findsOneWidget);
    expect(find.byKey(const ValueKey('check-in-a1')), findsOneWidget);
    expect(find.byKey(const ValueKey('check-in-c2')), findsOneWidget);
    expect(find.byKey(const ValueKey('check-in-b1')), findsNothing);

    await tester.tap(find.text('Not here'));
    await tester.pump();
    expect(find.text('Leo Hart'), findsNothing);
    expect(find.text('Daisy Smith'), findsOneWidget);
    expect(find.text('Ana Ruiz'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('guest-filter-checkedIn')));
    await tester.pump();
    expect(find.text('Daisy Smith'), findsNothing);
    expect(find.text('Leo Hart'), findsOneWidget);
    expect(find.text('Ana Ruiz'), findsOneWidget);
    await tester.tap(find.text('All 5'));
    await tester.pump();

    // Two tickets out: the sheet asks which came, both ticked to start.
    await tester.tap(find.byKey(const ValueKey('check-in-a1')));
    await tester.pumpAndSettle();
    expect(find.text('Who is here?'), findsOneWidget);
    expect(_button('Check in 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('who-a2')));
    await tester.pump();
    expect(_button('Check in 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('who-a1')));
    await tester.pump();
    expect(
      tester.widget<StudioButton>(find.descendant(of: find.byType(StudioSheet), matching: _button('Check in'))).onPressed,
      isNull,
    );
  });

  testWidgets('Your event is live: frame, headline, details, Share and Manage', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: HostLivePage(
            event: _event(status: 'published'),
            whenLabel: 'Sat, Nov 21 · 8:00 PM CST',
            ticketsLabel: 'Free · 120 total',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Your event is live'), findsOneWidget);
    expect(find.text('Inside the Mind of an Artist is showing in Events now.'), findsOneWidget);
    expect(find.byType(StudioIridescent), findsWidgets);
    expect(find.text('Event details'), findsOneWidget);
    expect(find.text('Free · 120 total'), findsOneWidget);
    expect(_button('Share event'), findsOneWidget);
    expect(_button('Manage event'), findsOneWidget);
  });

  // Testing fix #20: Share event had no anchor, so iPad never opened the share screen.
  testWidgets('Your event is live: Share event opens the phone share screen, anchored', (tester) async {
    setBoardViewport(tester);
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final shared = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      shared.add(call.arguments as Map<Object?, Object?>);
      return 'dev.fluttercommunity.plus/share/success';
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: HostLivePage(
            event: _event(status: 'published'),
            whenLabel: 'Sat, Nov 21 · 8:00 PM CST',
            ticketsLabel: 'Free · 120 total',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(_button('Share event'));
    await tester.tap(_button('Share event'));
    await tester.pump();
    expect(shared, hasLength(1));
    expect(shared.single['text'] as String, contains('/share/event/'));
    expect(shared.single['originWidth']! as double, greaterThan(0));
    expect(shared.single['originHeight']! as double, greaterThan(0));
  });

  // Testing fix #8: the venue and its address, in full, on the Location row, Review and
  // Your event is live.
  group('a long venue and address', () {
    const venue = 'The Dallas Contemporary Annex Gallery and Sculpture Garden';
    const address = '161 Glass Street, Suite 200, Design District, Dallas, Texas 75207, United States';
    StudioEvent long({String status = 'draft'}) {
      final e = _event(status: status);
      return StudioEvent(
        id: e.id,
        title: e.title,
        startsAt: e.startsAt,
        endsAt: e.endsAt,
        status: e.status,
        category: e.category,
        coverMediaUrl: e.coverMediaUrl,
        timezoneName: e.timezoneName,
        venueName: venue,
        address: '$venue, $address',
        capacity: e.capacity,
        isHost: true,
      );
    }

    void inFull(WidgetTester tester, String text, {bool wraps = true}) {
      final found = find.text(text);
      expect(found, findsOneWidget, reason: text);
      final paragraph = tester.renderObject<RenderParagraph>(found);
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$text: no "…"');
      if (wraps) expect(paragraph.size.height, greaterThan(24), reason: '$text wraps');
    }

    testWidgets('the Location row: the venue, its address under it, both wrapping', (tester) async {
      setBoardViewport(tester, height: 1100);
      await tester.pumpWidget(_app(HostEventPage(editing: long(), debugNow: _now)));
      await tester.pump();
      final row = find.ancestor(of: find.text('Location'), matching: find.byType(HostNavRow));
      expect(find.descendant(of: row, matching: find.text(venue)), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text(address)), findsOneWidget);
      inFull(tester, venue);
      inFull(tester, address);
      // The other rows still keep to one line.
      final date = tester.widget<Text>(find.text('Sat, Nov 21 · 8:00 PM CST'));
      expect(date.maxLines, 1);
    });

    testWidgets('Review: venue, then the address once', (tester) async {
      setBoardViewport(tester, height: 1100);
      await tester.pumpWidget(_app(HostEventPage(editing: long(), debugNow: _now, debugStep: 3)));
      await tester.pump();
      inFull(tester, '$venue, $address');
    });

    testWidgets('Your event is live: Where has the venue and the address', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
            child: HostLivePage(
              event: long(status: 'published'),
              whenLabel: 'Sat, Nov 21 · 8:00 PM CST',
              ticketsLabel: 'Free · 120 total',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Where'), findsOneWidget);
      inFull(tester, venue);
      inFull(tester, address);
    });
  });

  // Goldens for the boards.
  for (final (name, height, build) in <(String, double, Widget Function())>[
    ('HostDetails', 960, () => HostEventPage(editing: _event(), debugNow: _now)),
    ('HostTickets', 844, () => HostEventPage(editing: _event(), debugNow: _now, debugStep: 1)),
    ('HostLineup', 1060, () => HostEventPage(editing: _event(), debugNow: _now, debugStep: 2)),
    ('HostReview', 844, () => HostEventPage(editing: _event(), debugNow: _now, debugStep: 3)),
    ('HostCancel', 844, () => HostCancelPage(event: _event(status: 'published'), debugPreview: const EventCancelPreview(guestsToNotify: 62))),
    ('HostManage', 1560, () {
      final e = _event(status: 'published');
      return HostManagePage(event: e, debugEvent: e, debugNow: _now);
    }),
  ]) {
    testWidgets('golden: $name', (tester) async {
      setBoardViewport(tester, height: height);
      await tester.pumpWidget(_app(build()));
      await tester.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
      await checkAcceptance(tester);
    }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
  }

  // Goldens for the sheets, dialogs and pages opened from the steps, over the screen the
  // board draws behind them.
  final goldenPieces = [
    PieceSummary.fromJson(const {'id': 'a1', 'title': 'Bodies in Color', 'listingState': 'available', 'isForSale': true}),
    PieceSummary.fromJson(const {'id': 'a2', 'title': 'Blue Hour'}),
    PieceSummary.fromJson(const {'id': 'a3', 'title': 'Red Moon', 'listingState': 'collected'}),
  ];
  for (final (name, height, build, open) in <(String, double, Widget Function(), Future<void> Function(WidgetTester))>[
    ('HostEditTicket', 1000, () => const HostTicketPage(capacity: 20), (_) async {}),
    (
      'HostTagPieces',
      1000,
      () => HostTagPiecesPage(
        artists: const [],
        selectedIds: const {'a1', 'm1'},
        debugGroups: [
          (person: const EventLineupPerson(username: 'amarasart', name: 'Amara Osei'), host: false, pieces: goldenPieces),
          (
            person: const EventLineupPerson(username: 'mariabruno', name: 'Maria Bruno'),
            host: false,
            pieces: [PieceSummary.fromJson(const {'id': 'm1', 'title': 'Quiet Hours'})],
          ),
          (
            person: const EventLineupPerson(username: 'sarahsunnyart', name: 'Sarah'),
            host: true,
            pieces: [PieceSummary.fromJson(const {'id': 's1', 'title': 'Morning'})],
          ),
        ],
      ),
      (_) async {},
    ),
    (
      'HostLive',
      844,
      () => MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
        child: HostLivePage(
          event: _event(status: 'published'),
          whenLabel: 'Sat, Nov 21 · 8:00 PM CST',
          ticketsLabel: 'Free · 120 total',
        ),
      ),
      (_) async {},
    ),
    (
      'HostArtMode',
      960,
      () => HostEventPage(editing: _event(), debugNow: _now),
      (tester) async {
        await tester.tap(find.text('Event art'));
        await tester.pumpAndSettle();
      },
    ),
    (
      'HostDate',
      844,
      () => HostEventPage(editing: _event(), debugNow: _now),
      (tester) async {
        await tester.tap(find.text('Date and time'));
        await tester.pumpAndSettle();
      },
    ),
    (
      'HostConflict',
      844,
      () => HostEventPage(editing: _event(), debugNow: _now, debugStep: 2),
      (tester) async {
        showHostConflictDialog(
          tester.element(find.byType(HostStepTabs)),
          title: 'This will end its current listing',
          message: 'Bodies in Color is already for sale on its own. Selling it at this event closes that '
              'listing and starts a new one tied to the event.',
        );
        await tester.pumpAndSettle();
      },
    ),
    (
      'HostPieceQR',
      1060,
      () => HostEventPage(editing: _event(), debugNow: _now, debugStep: 2),
      (tester) async {
        await tester.tap(find.text('Link and QR code').first);
        await tester.pumpAndSettle();
      },
    ),
  ]) {
    testWidgets('golden: $name', (tester) async {
      setBoardViewport(tester, height: height);
      await tester.pumpWidget(_app(build()));
      await tester.pump();
      await open(tester);
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
      await checkAcceptance(tester);
    }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
  }
}
