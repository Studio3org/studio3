import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/data/piece_terms.dart';
import 'package:studio3/data/post_location_options.dart';
import 'package:studio3/data/post_picker_options.dart';
import 'package:studio3/screens/post_page.dart' show PostPickerHeader;
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/theme/studio_colors.dart';
import 'package:studio3/widgets/choose_location_sheet.dart';
import 'package:studio3/widgets/create_flow/term_request_link.dart';
import 'package:studio3/widgets/post_create_option_sheet.dart';
import 'package:studio3/widgets/post_picker_search_field.dart';
import 'package:studio3/widgets/studio/studio_button.dart';
import 'package:studio3/widgets/studio/studio_icon.dart';
import 'package:studio3/widgets/studio/studio_select_row.dart';
import 'package:studio3/widgets/studio/studio_sheet.dart';

import 'golden_harness.dart';
import 'piece_terms_fixture.dart';

/// `PostMedium`, `PostLocation` (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, Phase 8).
Widget _host(void Function(BuildContext) open, {bool dark = false}) => MaterialApp(
  key: UniqueKey(),
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(onPressed: () => open(context), child: const Text('open')),
      ),
    ),
  ),
);

List<PostPickerOption> _options(List<String> names) =>
    [for (final name in names) PostPickerOption(id: name, name: name)];

final _mediums = _options(testPieceTerms.mediums);
final _styles = _options(testPieceTerms.styles);

Finder _row(String title) =>
    find.byWidgetPredicate((w) => w is StudioListRow && w.title == title);

const _dallas = PostLocationOption(
  id: 'dallas',
  name: 'Dallas, TX',
  subtitle: 'United States',
  displayName: 'Dallas, TX, United States',
);

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    final theme = dark ? 'dark' : 'light';

    testWidgets('medium: one from the list, search, the Let us know link ($theme)', (
      tester,
    ) async {
      setBoardViewport(tester, height: 1400);
      final picks = <Set<String>>[];
      await tester.pumpWidget(
        _host(
          (context) => PostCreateOptionSheet.show(
            context,
            title: 'Medium',
            searchHint: 'Search mediums',
            options: _mediums,
            selectedIds: {'Painting'},
            mode: PostPickerSelectionMode.singleRadio,
            footer: const TermRequestLink(list: PieceTermList.medium),
            onSelectionChanged: picks.add,
          ),
          dark: dark,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(StudioSheetGrabber), findsOneWidget);
      expect(tester.widget<Text>(find.text('Medium')).style!.fontSize, 22);
      expect(find.text('Pick one.'), findsOneWidget);
      expect(find.byType(PostPickerSearchField), findsOneWidget);
      expect(find.textContaining('selected'), findsNothing);
      expect(tester.widget<StudioListRow>(_row('Painting')).selected, isTrue);
      final drawing = tester.widget<Text>(
        find.descendant(of: _row('Drawing'), matching: find.text('Drawing')),
      );
      expect(drawing.style!.color, c.textBody);
      expect(find.text('Other'), findsNothing);
      await tester.scrollUntilVisible(find.text(TermRequestLink.label), 200,
          scrollable: find.descendant(of: find.byType(PostCreateOptionSheet), matching: find.byType(Scrollable)).last);
      expect(find.text(TermRequestLink.label), findsOneWidget);
      expect(_row('Design objects'), findsOneWidget); // the link comes after the last medium

      await tester.enterText(find.byType(TextField), 'photo');
      await tester.pump();
      expect(_row('Photography'), findsOneWidget);
      expect(_row('Painting'), findsNothing);

      await tester.tap(_row('Photography'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(picks.last.toList(), ['Photography']);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('style: up to three, the fourth shows a toast', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _host(
        (context) => PostCreateOptionSheet.show(
          context,
          title: 'Style',
          searchHint: 'Search styles',
          options: _styles,
          selectedIds: _styles.take(3).map((o) => o.id).toSet(),
          mode: PostPickerSelectionMode.multiCheckbox,
          maxSelections: 3,
          onSelectionChanged: (_) {},
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Pick up to 3.'), findsOneWidget);
    expect(find.text('3 of 3 selected'), findsOneWidget);
    await tester.tap(_row(_styles[4].name));
    await tester.pump();
    expect(find.text('You can pick up to 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('location: current city row, selected city, privacy footer, Done returns it', (
    tester,
  ) async {
    setBoardViewport(tester);
    PostLocationOption? picked;
    await tester.pumpWidget(
      _host(
        (context) => ChooseLocationSheet.show(
          context,
          selected: _dallas,
          onLocationSelected: (l) => picked = l,
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Where the piece is now.'), findsOneWidget);
    expect(find.text('Use my current city'), findsOneWidget);
    expect(tester.widget<StudioListRow>(_row('Dallas, TX')).selected, isTrue);
    expect(
      find.text(
        'Only the city shows on your piece. Your exact pickup address stays private in '
        'payout settings.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(StudioButton, 'Done'));
    await tester.pumpAndSettle();
    expect(picked, _dallas);
    expect(find.byType(ChooseLocationSheet), findsNothing);
  });

  testWidgets('location: Done is off until a city is chosen', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _host((context) => ChooseLocationSheet.show(context, onLocationSelected: (_) {})),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<StudioButton>(find.widgetWithText(StudioButton, 'Done')).onPressed,
      isNull,
    );
  });

  // Testing fix #27: the album name has a small down arrow; the name and arrow open the list.
  group('album switcher', () {
    Widget header({
      VoidCallback? onAlbum,
      ValueNotifier<bool>? open,
      bool dark = false,
      bool reduceMotion = false,
      String album = 'Recents',
    }) => MaterialApp(
      key: UniqueKey(),
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(
        body: PostPickerHeader(
          title: 'New piece',
          albumName: album,
          onClose: () {},
          onNext: null,
          onAlbum: onAlbum,
          albumOpen: open,
          countLabel: '0 of 10 selected',
        ),
      ),
    );

    final arrow = find.byKey(const Key('post-album-arrow'));

    for (final dark in [false, true]) {
      final c = dark ? StudioColors.dark : StudioColors.light;
      testWidgets('an 18 down arrow 4 after the name, in Ink (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        await tester.pumpWidget(header(onAlbum: () {}, dark: dark));
        expect(arrow, findsOneWidget);
        final icon = tester.widget<StudioIcon>(find.descendant(of: arrow, matching: find.byType(StudioIcon)));
        expect(icon.asset, StudioIcons.chevronDown);
        expect(icon.color, c.textPrimary);
        final name = tester.getRect(find.text('Recents'));
        final box = tester.getRect(arrow);
        expect(box.size, const Size(18, 18)); // the board's 16 + 2
        expect(box.left - name.right, closeTo(4, 0.01));
        expect(box.center.dy, closeTo(name.center.dy, 1));
        expect(tester.widget<AnimatedRotation>(arrow).turns, 0);
      });
    }

    testWidgets('tapping the name or the arrow opens the album list', (tester) async {
      final open = ValueNotifier(false);
      addTearDown(open.dispose);
      await tester.pumpWidget(header(onAlbum: () => open.value = !open.value, open: open));
      await tester.tap(find.text('Recents'));
      await tester.pumpAndSettle();
      expect(open.value, isTrue);
      await tester.tap(arrow);
      await tester.pumpAndSettle();
      expect(open.value, isFalse);
    });

    testWidgets('the arrow turns up while the list is open, and says so', (tester) async {
      final open = ValueNotifier(false);
      addTearDown(open.dispose);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(header(onAlbum: () {}, open: open));
      final switcher = find.byKey(const Key('post-album-switcher'));
      expect(
        tester.getSemantics(switcher),
        matchesSemantics(
          label: 'Recents',
          hint: 'Choose an album',
          isButton: true,
          hasTapAction: true,
          hasExpandedState: true,
          isExpanded: false,
        ),
      );
      open.value = true; // the list opens (or the picker closes it on a pick)
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedRotation>(arrow).turns, 0.5);
      expect(tester.getSemantics(switcher), matchesSemantics(
        label: 'Recents',
        hint: 'Choose an album',
        isButton: true,
        hasTapAction: true,
        hasExpandedState: true,
        isExpanded: true,
      ));
      open.value = false;
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedRotation>(arrow).turns, 0);
      semantics.dispose();
    });

    testWidgets('turns at once with reduced motion; 150 ms otherwise', (tester) async {
      await tester.pumpWidget(header(onAlbum: () {}, open: ValueNotifier(false)));
      expect(tester.widget<AnimatedRotation>(arrow).duration, const Duration(milliseconds: 150));
      await tester.pumpWidget(header(onAlbum: () {}, open: ValueNotifier(false), reduceMotion: true));
      expect(tester.widget<AnimatedRotation>(arrow).duration, Duration.zero);
    });

    testWidgets('a long album name ellipsizes and keeps the arrow on screen', (tester) async {
      setBoardViewport(tester);
      await tester.pumpWidget(header(onAlbum: () {}, album: 'Screenshots from the summer show in Marfa ' * 3));
      expect(tester.takeException(), isNull);
      final box = tester.getRect(arrow);
      expect(box.right, lessThanOrEqualTo(390));
      expect(box.left, greaterThan(20));
    });

    testWidgets('no arrow when the album can\'t be switched', (tester) async {
      await tester.pumpWidget(header());
      expect(arrow, findsNothing);
      expect(find.text('Recents'), findsOneWidget);
    });
  });

  group("Can't find it? Let us know.", () {
    late TermsServer server;
    setUp(() {
      server = TermsServer();
      ApiClient.instance.debugUseAdapter(server);
      PieceTermsService.instance.debugSet(testPieceTerms);
    });
    tearDown(() => PieceTermsService.instance.debugSet(null));

    Future<void> openSheet(WidgetTester tester, PieceTermList list) async {
      setBoardViewport(tester);
      await tester.pumpWidget(
        _host((context) => showModalBottomSheet<void>(
              context: context,
              builder: (_) => Material(child: TermRequestLink(list: list)),
            )),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(TermRequestLink.label));
      await tester.pumpAndSettle();
    }

    testWidgets('sends the missing style to the team, then thanks', (tester) async {
      await openSheet(tester, PieceTermList.style);
      expect(find.text("What's missing?"), findsOneWidget);
      expect(find.textContaining('the style you couldn'), findsOneWidget);
      final send = find.widgetWithText(StudioButton, 'Send');
      expect(tester.widget<StudioButton>(send).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('term-request-field')), '  Vaporwave ');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(server.requests, [
        {'list': 'style', 'term': 'Vaporwave'},
      ]);
      expect(find.text("What's missing?"), findsNothing);
      expect(find.text("Thanks. We'll take a look."), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets("a refusal stays open with the server's words", (tester) async {
      server.refuse = 'Try a different word.';
      await openSheet(tester, PieceTermList.medium);
      expect(find.textContaining('the medium you couldn'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('term-request-field')), 'Bad word');
      await tester.pump();
      await tester.tap(find.widgetWithText(StudioButton, 'Send'));
      await tester.pumpAndSettle();
      expect(server.requests.single['list'], 'medium');
      expect(find.text("What's missing?"), findsOneWidget);
      expect(find.text('Try a different word.'), findsOneWidget);
    });
  });

  testWidgets('golden: PostMedium', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(
      _host(
        (context) => PostCreateOptionSheet.show(
          context,
          title: 'Medium',
          searchHint: 'Search mediums',
          options: _mediums,
          selectedIds: {'Painting'},
          mode: PostPickerSelectionMode.singleRadio,
          footer: const TermRequestLink(list: PieceTermList.medium),
          onSelectionChanged: (_) {},
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/PostMedium.png'));
    await checkAcceptance(tester);
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
}
