import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/data/piece_terms.dart';
import 'package:studio3/data/post_material_options.dart';
import 'package:studio3/screens/add_materials_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/screens/pick_materials_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/theme/studio_colors.dart';
import 'package:studio3/widgets/studio/studio_button.dart';

import 'golden_harness.dart';
import 'piece_terms_fixture.dart';

/// `PostMaterials`, `PostMaterialsSearch` (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, Phase 8).
/// Names only, from the server's list (the lists doc).
PostMaterialOption _m(String name) => PostMaterialOptions.fromName(name, testPieceTerms);

final _picked = [_m('Oil paint'), _m('Linen canvas'), _m('Cold wax'), _m('Palette knife')];
final _recent = [_m('Round brush'), _m('Filbert brush'), _m('Gesso')];

Widget _host(Widget Function(BuildContext) open, {bool dark = false, void Function(Object?)? onResult}) =>
    MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final r = await Navigator.push<Object?>(
                context,
                MaterialPageRoute(builder: open),
              );
              onResult?.call(r);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PieceTermsService.instance.debugSet(testPieceTerms);
  });
  tearDown(() => PieceTermsService.instance.debugSet(null));

  test('materials: names only, A to Z, filtered by what is typed; own ones by name', () {
    expect(PostMaterialOptions.search(testPieceTerms, '').map((m) => m.name).take(3),
        ['Acrylic paint', 'Beeswax', 'Cold wax']);
    expect(PostMaterialOptions.search(testPieceTerms, 'oil').map((m) => m.name),
        ['Oil paint', 'Oil pastel', 'Oil stick']);
    expect(PostMaterialOptions.search(testPieceTerms, 'BRUSH').map((m) => m.name),
        ['Filbert brush', 'Round brush']);
    final listed = PostMaterialOptions.fromName('oil paint', testPieceTerms);
    expect((listed.name, listed.group, listed.isCustom), ('Oil paint', 'Paint', false));
    final own = PostMaterialOptions.fromName(' Hand-ground pigment ', testPieceTerms);
    expect((own.name, own.group, own.isCustom), ('Hand-ground pigment', null, true));
    expect(PostMaterialOption.custom('beeswax'), PostMaterialOption.custom('Beeswax'));
    // Before the lists load, a saved name is just itself.
    expect(PostMaterialOptions.fromName('Anything', null).isCustom, isFalse);
  });

  test('PieceTerms.fromJson: names as sent, materials A to Z, limits', () {
    final terms = PieceTerms.fromJson({
      'mediums': [{'name': 'Painting'}, {'name': 'Drawing'}],
      'styles': [{'name': 'Abstract'}],
      'materials': [{'name': 'Wire', 'group': 'Metal'}, {'name': 'acrylic ink', 'group': 'Ink'}],
      'limits': {'mediums': 1, 'styles': 3, 'termLength': 60},
    });
    expect(terms.mediums, ['Painting', 'Drawing']);
    expect(terms.materials.map((m) => m.name), ['acrylic ink', 'Wire']);
    expect((terms.maxStyles, terms.termLength), (3, 60));
    final back = PieceTerms.fromJson(terms.toJson());
    expect(back.styles, ['Abstract']);
    expect(back.materials.first.group, 'Ink');
  });

  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    testWidgets('list: heading, search, Recent chips, one group of names (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      setBoardViewport(tester, height: 1000);
      Object? result;
      await tester.pumpWidget(
        _host(
          (_) => AddMaterialsPage(initialMaterials: _picked, recent: _recent),
          dark: dark,
          onResult: (r) => result = r,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor, c.background);
      expect(find.text('Materials and tools'), findsNothing);
      expect(find.text('Materials'), findsNWidgets(2)); // the heading and the group
      expect(find.text("Credit where it's due. Brushes included."), findsOneWidget);
      expect(find.text('Search paints, surfaces, brushes…'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.bySemanticsLabel('Add Round brush'), findsOneWidget);
      expect(find.text('Round brush'), findsOneWidget);
      expect(find.text('Tools'), findsNothing);
      expect(find.text('Paint'), findsNothing); // groups stay out of sight
      expect(find.textContaining('·'), findsNothing); // no brands
      expect(find.text('4'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Add Gesso'));
      await tester.pump();
      expect(find.text('5'), findsOneWidget);
      expect(find.bySemanticsLabel('Add Gesso'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Remove Linen canvas'));
      await tester.pump();

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      final names = (result! as List<PostMaterialOption>).map((m) => m.name);
      expect(names, contains('Gesso'));
      expect(names, isNot(contains('Linen canvas')));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('recent_materials_v2'), contains('Gesso'));
    });
  }

  testWidgets('search: the whole list A to Z, typing filters it, match in 500, own entry', (
    tester,
  ) async {
    setBoardViewport(tester, height: 1400);
    Object? result;
    await tester.pumpWidget(
      _host((_) => const PickMaterialsPage(selected: []), onResult: (r) => result = r),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Acrylic paint'), findsOneWidget);
    expect(find.text('Walnut ink'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Oil pa');
    await tester.pump();
    expect(find.text('material'), findsNothing);
    expect(find.text('tool'), findsNothing);
    final rows = tester
        .widgetList<RichText>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().startsWith('Oil')))
        .map((w) => w.text.toPlainText());
    expect(rows, ['Oil paint', 'Oil pastel']);
    final title = tester.widget<RichText>(
      find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == 'Oil paint').first,
    );
    final spans = (title.text as TextSpan).children!.first as TextSpan;
    expect((spans.children![1] as TextSpan).style!.fontWeight, FontWeight.w500);
    expect(find.bySemanticsLabel('Add “Oil pa” as your own material'), findsOneWidget);
    expect(find.textContaining('Picking from the list'), findsOneWidget);

    // An exact listed name offers no own entry.
    await tester.enterText(find.byType(TextField), 'gesso');
    await tester.pump();
    expect(find.textContaining('as your own material'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Hand-ground pigment');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Add “Hand-ground pigment” as your own material'));
    await tester.pumpAndSettle();
    final own = result! as PostMaterialOption;
    expect((own.name, own.isCustom), ('Hand-ground pigment', true));
  });

  testWidgets("search: the list can't load, then Try again", (tester) async {
    PieceTermsService.instance.debugSet(null);
    setBoardViewport(tester);
    final server = TermsServer()..down = true;
    ApiClient.instance.debugUseAdapter(server);
    await tester.pumpWidget(_host((_) => const PickMaterialsPage(selected: [])));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load the list. Check your connection."), findsOneWidget);
    server.down = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Oil paint'), findsOneWidget);
  });

  testWidgets('add your own material: by name, saved with the others', (tester) async {
    setBoardViewport(tester, height: 1000);
    Object? result;
    await tester.pumpWidget(
      _host(
        (_) => const AddMaterialsPage(initialMaterials: [], recent: []),
        onResult: (r) => result = r,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Add your own material or tool'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Add your own material'));
    await tester.pumpAndSettle();
    expect(find.text('Add your own material'), findsWidgets);
    expect(find.byKey(const Key('material-kind-tool')), findsNothing);
    final add = find.widgetWithText(StudioButton, 'Add material');
    expect(tester.widget<StudioButton>(add).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '  Bone folder ');
    await tester.pump();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Bone folder'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final picked = result! as List<PostMaterialOption>;
    expect(picked.map((m) => (m.name, m.isCustom)), [('Bone folder', true)]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('recent_materials_v2'), ['Bone folder']);
  });

  testWidgets('golden: PostMaterials', (tester) async {
    setBoardViewport(tester, height: 1000);
    await tester.pumpWidget(
      _host((_) => AddMaterialsPage(initialMaterials: _picked, recent: _recent)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/PostMaterials.png'));
    await checkAcceptance(tester);
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');

  testWidgets('golden: PostMaterialsSearch', (tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(_host((_) => const PickMaterialsPage(selected: [])));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Oil pa');
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/PostMaterialsSearch.png'),
    );
    await checkAcceptance(tester);
  }, skip: Platform.environment['NEW_UI_GOLDENS'] != '1');
}
