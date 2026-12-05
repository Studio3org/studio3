import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/screens/event_page.dart';
import 'package:studio3/screens/my_events_page.dart';
import 'package:studio3/services/event_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/events/event_tab_widgets.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// `EvTab`, the Events tab (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, section 17.1).
/// Saturday, Nov 21, 10:00.
final _now = DateTime(2026, 11, 21, 10);

StudioEvent _e(
  String id,
  String title, {
  required DateTime start,
  Duration length = const Duration(hours: 2),
  String? category,
  String venue = 'Cedars Union',
  String address = '1 Main St, Dallas, TX 75201',
  String? host,
}) => StudioEvent(
  id: id,
  title: title,
  startsAt: start,
  endsAt: start.add(length),
  status: 'published',
  category: category,
  timezoneName: 'CST',
  venueName: venue,
  address: address,
  hostName: host,
);

DateTime _at(int dayOffset, int hour) => DateTime(2026, 11, 21 + dayOffset, hour);

final _featured = _e(
  'f',
  'Inside the Mind of an Artist',
  start: _at(0, 18),
  category: 'gallery_walk',
  venue: 'Dec on Dragon',
);
final _today = _e("t", "Collector's Preview and Auction", start: _at(0, 20));
final _browse = EventBrowse(
  today: [_featured, _today],
  following: [
    _e('a', "Amara's Open Studio", start: _at(1, 18), host: 'Amara Osei'),
    _e('p', 'Paper Planes Release', start: _at(2, 14), venue: 'Deep Ellum'),
    _e('c', 'Color Lab', start: _at(5, 19), venue: 'Bishop Arts', address: '2 Elm St, Fort Worth, TX'),
  ],
  upcoming: [
    _e('w1', 'Intro to Encaustic', start: _at(1, 11), category: 'workshop', venue: 'Studio 3'),
    _e('w2', 'Figure Drawing', start: _at(4, 19), category: 'workshop'),
    _e('w3', 'Print Night', start: _at(6, 18), category: 'workshop', venue: 'Deep Ellum'),
    _e('x1', 'New Figures', start: _at(-3, 10), length: const Duration(days: 21), category: 'exhibition', venue: 'Dec on Dragon'),
    _e('x2', 'Small Works', start: _at(-1, 10), length: const Duration(days: 44), category: 'exhibition', venue: 'Oak Cliff'),
    _e('x3', 'Bodies in Color', start: _at(7, 10), length: const Duration(days: 30), category: 'exhibition', venue: 'Design District'),
  ],
  categories: const [
    EventCategoryCount(id: 'studio_visits', upcomingCount: 6),
    EventCategoryCount(id: 'pop_ups', upcomingCount: 4),
    EventCategoryCount(id: 'workshop', upcomingCount: 9),
  ],
);

Widget _app({bool dark = false, EventBrowse? browse, Future<List<StudioEvent>> Function()? hosting}) => MaterialApp(
  key: UniqueKey(),
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: EventPage(debugBrowse: browse ?? _browse, debugNow: _now, debugLoadHosting: hosting),
);

/// One of the viewer's own events (My events, testing fix #6).
StudioEvent _mine(String id, String title, DateTime start, {String status = 'published', bool cohost = false, int going = 0}) =>
    StudioEvent(
      id: id,
      title: title,
      startsAt: start,
      endsAt: start.add(const Duration(hours: 2)),
      status: status,
      timezoneName: 'CST',
      venueName: 'Cedars Union',
      address: '1 Main St, Dallas, TX 75201',
      rsvpCount: going,
      isHost: !cohost,
      viewerCanEdit: cohost,
    );

List<String> _myCards(WidgetTester tester) => tester
    .widgetList<EventPosterCard>(find.byType(EventPosterCard))
    .where((card) => card.key is ValueKey<String> && (card.key! as ValueKey<String>).value.startsWith('my-event-'))
    .map((card) => card.event.id)
    .toList();

Finder _tab(String label) => find.descendant(
  of: find.byType(EventRangeTabs),
  matching: find.text(label),
);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    final tmp = Directory.systemTemp.createTempSync('ev_tab').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  group('date lines', () {
    test('today, this week, later; a run of days says when it runs', () {
      expect(eventCardWhen(_today, _now), 'Today · 8:00 PM CST');
      expect(eventCardWhen(_e('s', 'S', start: _at(1, 18)), _now), 'Sun · 6:00 PM CST');
      expect(eventCardWhen(_e('l', 'L', start: _at(10, 18)), _now), 'Dec 1 · 6:00 PM CST');
      expect(
        eventCardWhen(_e('r', 'R', start: _at(-3, 10), length: const Duration(days: 21)), _now),
        'Through Dec 9',
      );
      expect(
        eventCardWhen(_e('o', 'O', start: _at(7, 10), length: const Duration(days: 30)), _now),
        'Opens Nov 28',
      );
      expect(eventFeaturedWhen(_featured), 'Sat, Nov 21 · 6:00 PM CST');
      expect(eventVenuePrice(_today), 'Cedars Union · Free');
    });

    test('ranges and the city in an address', () {
      expect(EventRange.today.includes(_today, _now), isTrue);
      expect(EventRange.today.includes(_browse.following.first, _now), isFalse);
      expect(EventRange.week.includes(_browse.following.last, _now), isTrue);
      expect(EventRange.week.includes(_browse.upcoming.last, _now), isFalse);
      expect(EventRange.month.includes(_browse.upcoming.last, _now), isTrue);
      // Home: anything not over yet, however far ahead; nothing already over.
      final february = _e('feb', 'Winter Salon', start: DateTime(2027, 2, 11, 19));
      expect(EventRange.month.includes(february, _now), isFalse);
      expect(EventRange.home.includes(february, _now), isTrue);
      expect(EventRange.home.includes(_e('old', 'Old', start: _at(-2, 10)), _now), isFalse);
      expect(EventRange.home.endFrom(_now), isNull);
      // Home first, then the canvas's three; All is gone.
      expect(EventRange.values.map((r) => r.label), ['Home', 'Today', 'This week', 'This month']);
      expect(eventCity(_today), 'Dallas');
      expect(eventCity(_browse.following.last), 'Fort Worth');
    });
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    testWidgets('header, search, ranges, featured, today list (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      setBoardViewport(tester, height: 2560);
      await tester.pumpWidget(_app(dark: dark));
      await tester.pump();

      expect(find.bySemanticsLabel('Host an event'), findsOneWidget);
      expect(find.bySemanticsLabel('Your events'), findsOneWidget);
      expect(find.text('Near me'), findsOneWidget);
      expect(find.text('Search events'), findsOneWidget);
      // The tab opens on Home (testing fix #21), not Today.
      final homeTab = tester.widget<Text>(_tab('Home'));
      expect((homeTab.style!.fontWeight, homeTab.style!.color), (StudioType.medium, c.textPrimary));
      expect(tester.widget<Text>(_tab('Today')).style!.color, c.textTertiary);
      expect(_tab('All'), findsNothing);
      await tester.tap(_tab('Today'));
      await tester.pump();
      final todayTab = tester.widget<Text>(_tab('Today'));
      expect((todayTab.style!.fontWeight, todayTab.style!.color), (StudioType.medium, c.textPrimary));
      expect(tester.widget<Text>(_tab('This week')).style!.color, c.textTertiary);

      // Featured: the soonest event in range, full width, 390 × 470.
      final featured = find.byType(FeaturedEventCard);
      expect(tester.getSize(featured), const Size(390, 470));
      expect(find.text('GALLERY WALK'), findsOneWidget);
      expect(find.text('Sat, Nov 21 · 6:00 PM CST'), findsOneWidget);
      // "Featured" is white at the top: a shade there (Ink 35 %, as on the event page's flyer)
      // keeps it readable over a light photo or the grey while it loads.
      final shade = tester
          .widgetList<DecoratedBox>(find.descendant(of: featured, matching: find.byType(DecoratedBox)))
          .map((b) => (b.decoration as BoxDecoration).gradient)
          .whereType<LinearGradient>()
          .single;
      expect(shade.colors.first, const Color(0x59111111));

      // Today: the other events today, as list rows with a Mono date line.
      expect(find.text('Today'), findsNWidgets(2)); // the tab and the section
      expect(find.text("Collector's Preview and Auction"), findsOneWidget);
      final when = tester.widget<Text>(find.text('Today · 8:00 PM CST'));
      expect(when.style!.fontFamily, contains('Mono'));
      expect(when.style!.fontSize, 11);
      // Today filters everything below: nothing from later days.
      expect(find.text('From artists you follow'), findsNothing);
      // No category has an event today (until the server's answer for today says otherwise).
      expect(find.text('Browse by category'), findsNothing);
      expect(find.byType(Icon), findsNothing);
    });
  }

  testWidgets('This week brings in the rows; See all on each', (tester) async {
    setBoardViewport(tester, height: 2560);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(_tab('This week'));
    await tester.pump();
    for (final title in ['From artists you follow', 'Workshops and classes', 'Exhibitions']) {
      expect(find.text(title), findsOneWidget, reason: title);
      expect(
        find.byWidgetPredicate((w) => w is EventSectionTitle && w.title == title && w.onSeeAll != null),
        findsOneWidget,
      );
    }
    final poster = find.byType(EventPosterCard).first;
    expect(tester.getSize(find.descendant(of: poster, matching: find.byType(ClipRRect)).first), const Size(150, 200));
    expect(find.text('Through Dec 9'), findsWidgets);
    expect(find.text('Bodies in Color'), findsNothing); // opens after this week
    // Categories with an event this week; Studio visits has none on screen.
    expect(find.text('Browse by category'), findsOneWidget);
    expect(find.text('9 upcoming'), findsOneWidget);
    expect(find.text('Studio visits'), findsNothing);
  });

  testWidgets('search and filters narrow everything; the dot shows a filter is on', (tester) async {
    setBoardViewport(tester, height: 2560);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(_tab('This month'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'encaustic');
    await tester.pump();
    expect(find.text('Intro to Encaustic'), findsWidgets);
    expect(find.text('Figure Drawing'), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Free only'), findsOneWidget);
    await tester.tap(find.text('Exhibition'));
    await tester.pump();
    await tester.tap(find.text('Show events'));
    await tester.pumpAndSettle();
    expect(find.text('Intro to Encaustic'), findsNothing);
    expect(find.text('New Figures'), findsWidgets);
    expect(tester.widget<EventRangeTabs>(find.byType(EventRangeTabs)).filtersActive, isTrue);
  });

  testWidgets('Near me lists the cities and narrows to one', (tester) async {
    setBoardViewport(tester, height: 2560);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(_tab('This week'));
    await tester.pump();
    await tester.tap(find.text('Near me'));
    await tester.pumpAndSettle();
    expect(find.text('Dallas'), findsOneWidget);
    await tester.tap(find.text('Fort Worth'));
    await tester.pumpAndSettle();
    expect(find.text('Fort Worth'), findsOneWidget);
    expect(find.text('Color Lab'), findsWidgets);
    expect(find.text('Intro to Encaustic'), findsNothing);
  });

  // BACKEND_CHANGES B23: the range, place and search go to the server; its Featured pick and
  // cities are used.
  group('from the server', () {
    Widget app({
      required Future<EventBrowse> Function(DateTime from, DateTime? to, String? city, String? q) refine,
      Future<List<String>> Function()? cities,
    }) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: EventPage(debugBrowse: _browse, debugNow: _now, debugRefine: refine, debugCities: cities),
    );

    testWidgets('the range, place and search are asked for; the team pick is Featured', (tester) async {
      setBoardViewport(tester, height: 2560);
      final asked = <(DateTime, DateTime?, String?, String?)>[];
      final pick = _e('pick', 'Team Pick', start: _at(3, 18));
      await tester.pumpWidget(app(
        refine: (from, to, city, q) async {
          asked.add((from, to, city, q));
          return EventBrowse(featured: pick, upcoming: [pick, ..._browse.upcoming]);
        },
        cities: () async => ['Austin', 'Dallas', 'Fort Worth'],
      ));
      await tester.pump();
      // Home first: from now, with no end.
      expect(asked.single, (_now, null, null, null));
      await tester.tap(_tab('Today'));
      await tester.pump();
      expect(asked.last, (_now, DateTime(2026, 11, 22), null, null));

      await tester.tap(_tab('This week'));
      await tester.pump();
      expect(asked.last, (_now, DateTime(2026, 11, 28), null, null));
      // The team's pick, though others start sooner.
      final featured = tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard));
      expect(featured.event.id, 'pick');

      await tester.tap(find.text('Near me'));
      await tester.pumpAndSettle();
      expect(find.text('Austin'), findsOneWidget);
      await tester.tap(find.text('Austin'));
      await tester.pumpAndSettle();
      expect(asked.last.$3, 'Austin');

      await tester.enterText(find.byType(TextField), 'tide');
      await tester.pump(const Duration(milliseconds: 100));
      final before = asked.length;
      await tester.pump(const Duration(milliseconds: 300));
      // Once, after the typing stops.
      expect(asked.length, before + 1);
      expect(asked.last.$4, 'tide');
    });

    testWidgets("no match on the server says so, not 'No events yet'", (tester) async {
      setBoardViewport(tester, height: 2560);
      await tester.pumpWidget(app(refine: (from, to, city, q) async => const EventBrowse()));
      await tester.pump();
      await tester.pump();
      expect(find.text('No events yet'), findsNothing);
      expect(find.text('Nothing coming up yet.'), findsOneWidget);
    });

    // 1 Dec 2026, "appears and goes blank in a blink": nothing on the tab may vanish when the
    // server's answer for the view arrives.
    testWidgets('nothing appears and then vanishes when the answer comes, in Home or Today', (tester) async {
      setBoardViewport(tester, height: 2560);
      final salon = _e('feb', 'Winter Salon', start: DateTime(2027, 2, 11, 19), category: 'exhibition');
      final whole = EventBrowse(
        upcoming: [salon],
        categories: const [EventCategoryCount(id: 'exhibition', upcomingCount: 1)],
      );
      final answers = <String, Completer<EventBrowse>>{};
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: EventPage(
          debugBrowse: whole,
          debugNow: _now,
          debugRefine: (from, to, city, q) => (answers[to == null ? 'home' : 'today'] = Completer()).future,
        ),
      ));
      await tester.pump();
      List<bool> seen() => [
        find.text('Winter Salon').evaluate().isNotEmpty,
        find.text('Browse by category').evaluate().isNotEmpty,
      ];
      expect(seen(), [true, true], reason: 'Home shows February at once');
      answers['home']!.complete(whole);
      await tester.pump();
      expect(seen(), [true, true], reason: 'still there after the answer');

      await tester.tap(_tab('Today'));
      await tester.pump();
      expect(seen(), [false, false], reason: 'nothing today, and no category row borrowed from Home');
      answers['today']!.complete(const EventBrowse());
      await tester.pump();
      expect(seen(), [false, false]);
    });

    test('city from the server first, else from the address; filter query in UTC', () {
      final known = StudioEvent.fromJson({
        'id': 'e', 'title': 'T', 'startsAt': '2026-11-21T18:00:00Z', 'endsAt': '2026-11-21T20:00:00Z',
        'address': '1 Main St, Dallas, TX 75201', 'city': 'Highland Park', 'featured': true,
      });
      expect((eventCity(known), known.featured), ('Highland Park', true));
      expect(eventCity(_today), 'Dallas');
      final browse = EventBrowse.fromJson({
        'featured': {'id': 'f', 'title': 'F', 'startsAt': '2026-11-21T18:00:00Z', 'endsAt': '2026-11-21T20:00:00Z'},
      });
      expect(browse.featured?.id, 'f');
      expect(EventBrowse.fromJson({'featured': null}).featured, isNull);
      expect(
        eventFilterQuery(from: DateTime.utc(2026, 11, 21, 16), to: DateTime.utc(2026, 11, 22), city: ' ', q: ' tide '),
        {'from': '2026-11-21T16:00:00.000Z', 'to': '2026-11-22T00:00:00.000Z', 'q': 'tide'},
      );
    });
  });

  testWidgets('the tab opens on Home: an event months away shows, under For you', (tester) async {
    setBoardViewport(tester, height: 2000);
    await tester.pumpWidget(_app(browse: EventBrowse(upcoming: [
      _e('feb', 'Winter Salon', start: DateTime(2027, 2, 11, 19)),
      _e('jun', 'Summer Show', start: DateTime(2027, 6, 26, 19)),
    ])));
    await tester.pumpAndSettle();
    expect(find.text('Winter Salon'), findsWidgets, reason: 'Featured');
    expect(find.text('Summer Show'), findsWidgets);
    expect(find.text('For you'), findsOneWidget);
    expect(find.textContaining('Nothing on'), findsNothing);
  });

  // Testing fix #21: Home is in the server's order for this viewer (BACKEND_CHANGES B47).
  group('Home', () {
    final soon = _e('soon', 'Soonest Sketch Night', start: _at(0, 19));
    final friend = _e('friend', "Amara's Open Studio", start: _at(12, 18), host: 'Amara Osei');
    final photo = _e('photo', 'Photo Book Fair', start: _at(6, 11));
    final auction = _e('auction', 'Winter Auction', start: _at(3, 18), category: 'auction');
    final unranked = _e('extra', 'Late Addition', start: _at(1, 18));
    final ranked = EventBrowse(
      home: [friend, photo, auction, soon],
      upcoming: [soon, unranked, auction, photo, friend],
    );

    List<String> rows(WidgetTester tester) =>
        tester.widgetList<EventListRow>(find.byType(EventListRow)).map((r) => r.event.id).toList();

    testWidgets("Featured is the best fit and For you follows the server's order", (tester) async {
      setBoardViewport(tester, height: 2000);
      await tester.pumpWidget(_app(browse: ranked));
      await tester.pump();
      expect(tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard)).event.id, 'friend');
      expect(find.text('For you'), findsOneWidget);
      // Not a second "Home" next to the tab bar's, for a screen reader.
      expect(find.bySemanticsLabel('Home, events for you'), findsOneWidget);
      // Ranked first, then the one the server left out, by date.
      expect(rows(tester), ['photo', 'auction', 'soon']);
    });

    testWidgets("the other ranges stay by date, and Home's order comes back", (tester) async {
      setBoardViewport(tester, height: 2000);
      await tester.pumpWidget(_app(browse: ranked));
      await tester.pump();
      await tester.tap(_tab('This week'));
      await tester.pump();
      expect(tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard)).event.id, 'soon');
      expect(rows(tester), ['extra', 'auction', 'photo']);
      expect(find.text('For you'), findsNothing);
      await tester.tap(_tab('Home'));
      await tester.pump();
      expect(tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard)).event.id, 'friend');
    });

    testWidgets("an older server without Home: by date, nothing missing", (tester) async {
      setBoardViewport(tester, height: 2000);
      await tester.pumpWidget(_app(browse: EventBrowse(upcoming: [friend, photo, soon])));
      await tester.pump();
      expect(tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard)).event.id, 'soon');
      expect(rows(tester), ['photo', 'friend']);
    });

    testWidgets("the team's pick stays Featured on Home", (tester) async {
      setBoardViewport(tester, height: 2000);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: EventPage(
          debugBrowse: ranked,
          debugNow: _now,
          debugRefine: (from, to, city, q) async =>
              EventBrowse(featured: auction, home: ranked.home, upcoming: ranked.upcoming),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<FeaturedEventCard>(find.byType(FeaturedEventCard)).event.id, 'auction');
      expect(rows(tester), ['friend', 'photo', 'soon']);
    });

    test('home from the server, and the location in the query', () {
      final browse = EventBrowse.fromJson({
        'home': [
          {'id': 'b', 'title': 'B', 'startsAt': '2026-11-29T18:00:00Z', 'endsAt': '2026-11-29T20:00:00Z'},
          {'id': 'a', 'title': 'A', 'startsAt': '2026-11-22T18:00:00Z', 'endsAt': '2026-11-22T20:00:00Z'},
        ],
      });
      expect(browse.home.map((e) => e.id), ['b', 'a']);
      expect(browse.isEmpty, isFalse);
      expect(EventBrowse.fromJson(const {}).home, isEmpty);
      expect(eventFilterQuery(limit: 50, near: (lat: 32.78, lng: -96.8)), {'limit': '50', 'lat': '32.78', 'lng': '-96.8'});
    });
  });

  testWidgets('an empty range says what is next and offers to show it', (tester) async {
    setBoardViewport(tester);
    final market = _e('n', 'Night Market', start: _at(7, 10));
    await tester.pumpWidget(_app(browse: EventBrowse(upcoming: [_e('s', 'Saturday Sketch', start: _at(3, 10)), market])));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing on today. Next up: Saturday Sketch'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('events-next-up')));
    await tester.pumpAndSettle();
    expect(find.text('Saturday Sketch'), findsWidgets);
    expect(find.textContaining('Nothing on today'), findsNothing);
  });

  // Testing fix #6 (2 Dec 2026): a host's own events on the tab, as My events.
  group('My events', () {
    final mine = [
      _mine('past', 'Last Month', _at(-30, 19)),
      _mine('off', 'Called Off', _at(4, 19), status: 'cancelled'),
      _mine('draft', 'Untitled draft', _at(3, 19), status: 'draft'),
      _mine('later', 'Print Night Two', _at(9, 19), going: 3),
      _mine('soon', 'Studio Night', _at(2, 19), going: 12),
      _mine('co', 'Shared Show', _at(5, 19), cohost: true, going: 5),
    ];

    testWidgets('above Featured: upcoming soonest first, then drafts; no bookmark', (tester) async {
      setBoardViewport(tester, height: 1600);
      await tester.pumpWidget(_app(hosting: () async => mine));
      await tester.pump();
      await tester.pump();
      expect(find.text('My events'), findsOneWidget);
      expect(_myCards(tester), ['soon', 'co', 'later', 'draft'], reason: 'past and cancelled are under See all');
      expect(
        tester.getTopLeft(find.text('My events')).dy,
        lessThan(tester.getTopLeft(find.byType(FeaturedEventCard)).dy),
      );
      expect(find.text('Cedars Union · 12 going'), findsOneWidget);
      expect(find.text('Co-host · Cedars Union · 5 going'), findsOneWidget);
      expect(find.text('Draft'), findsOneWidget);
      for (final id in ['soon', 'draft']) {
        expect(
          find.descendant(of: find.byKey(ValueKey('my-event-$id')), matching: find.byType(EventBookmark)),
          findsNothing,
        );
      }

      // Theirs: the range doesn't cut it.
      await tester.tap(_tab('Today'));
      await tester.pump();
      expect(_myCards(tester), ['soon', 'co', 'later', 'draft']);
    });

    testWidgets('See all opens My events with every one', (tester) async {
      setBoardViewport(tester, height: 1600);
      await tester.pumpWidget(_app(hosting: () async => mine));
      await tester.pump();
      await tester.pump();
      await tester.tap(
        find.descendant(of: find.widgetWithText(EventSectionTitle, 'My events'), matching: find.text('See all')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HostedEventsPage), findsOneWidget);
      expect(find.text('Last Month'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testWidgets('a failed request says so with Try again, which loads them', (tester) async {
      setBoardViewport(tester, height: 1600);
      var calls = 0;
      await tester.pumpWidget(
        _app(
          hosting: () async {
            if (++calls == 1) throw Exception('down');
            return [mine[4]];
          },
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('My events'), findsOneWidget);
      expect(find.text("Your events didn't load."), findsOneWidget);
      await tester.tap(find.widgetWithText(StudioButton, 'Try again'));
      await tester.pump();
      await tester.pump();
      expect(calls, 2);
      expect(find.text("Your events didn't load."), findsNothing);
      expect(_myCards(tester), ['soon']);
    });

    testWidgets('nothing coming up of their own, or a guest: no row', (tester) async {
      await tester.pumpWidget(_app(hosting: () async => [mine[0], mine[1]]));
      await tester.pump();
      await tester.pump();
      expect(find.text('My events'), findsNothing);
      await tester.pumpWidget(_app());
      await tester.pump();
      expect(find.text('My events'), findsNothing);
    });
  });

  testWidgets('no events: the empty state offers hosting', (tester) async {
    await tester.pumpWidget(_app(browse: const EventBrowse()));
    await tester.pump();
    expect(find.text('No events yet'), findsOneWidget);
    expect(find.text('Host an event'), findsOneWidget);
  });

  testWidgets('golden: EvTab', (tester) async {
    setBoardViewport(tester, height: 2560);
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(_tab('This week'));
    await tester.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/EvTab.png'));
    await checkAcceptance(tester);
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
}
