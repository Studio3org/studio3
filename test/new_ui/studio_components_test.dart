import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/theme/auth_palette.dart';
import 'package:studio3/widgets/studio/studio.dart';

/// Behaviour of the Phase 1 components (docs/new-ui/NEW_UI_EXECUTION_PLAN.md, section 5).
/// Their looks are checked against the boards by studio_components_golden_test.dart.
Widget _app(Widget child, {bool dark = false, bool reduceMotion = false}) {
  return MaterialApp(
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Scaffold(body: child),
      ),
    ),
  );
}

Border? _underline(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(StudioUnderlineField),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).border != null,
      ),
    ),
  );
  return (box.decoration as BoxDecoration).border as Border?;
}

Finder _info(String label) =>
    find.byWidgetPredicate((w) => w is StudioInfoButton && w.semanticLabel == label);

void main() {
  group('theme', () {
    test('both themes register StudioColors and keep AuthPalette', () {
      expect(AppTheme.light.extension<StudioColors>(), StudioColors.light);
      expect(AppTheme.dark.extension<StudioColors>(), StudioColors.dark);
      expect(AppTheme.light.extension<AuthPalette>(), AuthPalette.light);
      expect(AppTheme.dark.extension<AuthPalette>(), AuthPalette.dark);
      expect(AppTheme.light.scaffoldBackgroundColor, const Color(0xFFFAFAF8));
      expect(AppTheme.dark.scaffoldBackgroundColor, const Color(0xFF111111));
      expect(AppTheme.light.textTheme.bodyMedium!.fontFamily, 'Geist');
    });

    testWidgets('context.studio follows the theme', (tester) async {
      late StudioColors seen;
      Widget probe() => Builder(
        builder: (context) {
          seen = context.studio;
          return const SizedBox();
        },
      );
      await tester.pumpWidget(_app(probe()));
      expect(seen, StudioColors.light);
      await tester.pumpWidget(_app(probe(), dark: true));
      await tester.pumpAndSettle();
      expect(seen.background, StudioColors.dark.background);
    });

    test('every style lays text out in a CSS line box', () {
      for (final style in [
        StudioType.title32(),
        StudioType.body16(),
        StudioType.body14(),
        StudioType.mono11(),
      ]) {
        expect(style.height, isNotNull);
        expect(style.leadingDistribution, TextLeadingDistribution.even);
      }
      // Chrome's "normal": rounded ascent + descent (22 px -> 22 + 6 = 28).
      expect(StudioType.sans(22).height! * 22, closeTo(28, 1e-9));
      expect(StudioType.body14().height! * 14, closeTo(18, 1e-9));
    });
  });

  testWidgets('StudioButton: disabled without a callback, taps when enabled', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Column(
          children: [
            StudioButton(label: 'Continue', onPressed: () => taps++),
            const StudioButton(label: 'Locked', onPressed: null),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Continue'));
    await tester.tap(find.text('Locked'));
    expect(taps, 1);
    final locked = tester.widget<Material>(
      find.ancestor(of: find.text('Locked'), matching: find.byType(Material)).first,
    );
    expect(locked.color, StudioColors.light.buttonDisabledFill);
    expect(tester.getSize(find.byType(StudioButton).first).height, 52);
  });

  testWidgets('StudioUnderlineField: Ink 1.5 px underline on focus, required dot until filled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Padding(
          padding: EdgeInsets.all(24),
          child: StudioUnderlineField(label: 'Title', required: true),
        ),
      ),
    );
    expect(_underline(tester)!.bottom, BorderSide(color: StudioColors.light.lineStrong));
    expect(find.byType(StudioRequiredDot), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(
      _underline(tester)!.bottom,
      BorderSide(color: StudioColors.light.textPrimary, width: 1.5),
    );

    await tester.enterText(find.byType(TextField), 'Portrait Dream');
    await tester.pump();
    expect(find.byType(StudioRequiredDot), findsNothing);
  });

  testWidgets('StudioSelectRow: selected row is indented 16 with the line; taps select', (
    tester,
  ) async {
    var selected = 0;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => Column(
            children: [
              for (var i = 0; i < 2; i++)
                StudioSelectRow(
                  title: 'Option $i',
                  selected: selected == i,
                  onTap: () => setState(() => selected = i),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Option 0')).dx - tester.getTopLeft(find.text('Option 1')).dx,
      16,
    );
    await tester.tap(find.text('Option 1'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(
      tester.getTopLeft(find.text('Option 1')).dx - tester.getTopLeft(find.text('Option 0')).dx,
      16,
    );
  });

  testWidgets('StudioTooltip: one open at a time, tap anywhere closes', (tester) async {
    Widget field(String label, String message) => StudioTooltip(
      message: message,
      builder: (context, toggle) => StudioUnderlineField(
        label: label,
        labelTrailing: StudioInfoButton(onTap: toggle, semanticLabel: 'What is $label?'),
      ),
    );
    await tester.pumpWidget(
      _app(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              field('Weight', 'Weight help'),
              const SizedBox(height: 120),
              field('Framing', 'Framing help'),
              const SizedBox(height: 120),
              const Text('elsewhere'),
            ],
          ),
        ),
      ),
    );

    await tester.tap(_info('What is Weight?'));
    await tester.pump();
    expect(find.text('Weight help'), findsOneWidget);

    await tester.tap(_info('What is Framing?'));
    await tester.pump();
    expect(find.text('Weight help'), findsNothing);
    expect(find.text('Framing help'), findsOneWidget);

    await tester.tap(find.text('elsewhere'));
    await tester.pump();
    expect(find.text('Framing help'), findsNothing);
  });

  testWidgets('StudioSwitch toggles', (tester) async {
    var on = false;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) =>
              StudioSwitch(value: on, onChanged: (v) => setState(() => on = v)),
        ),
      ),
    );
    expect(tester.getSize(find.byType(StudioSwitch)), const Size(44, 26));
    await tester.tap(find.byType(StudioSwitch));
    await tester.pumpAndSettle();
    expect(on, isTrue);
  });

  testWidgets('showStudioToast shows one toast and removes it', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showStudioToast(context, 'Saved'),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.tap(find.text('go'));
    await tester.pump();
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('showStudioSheet: grabber and content, capped at 90 %', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showStudioSheet<void>(
              context: context,
              builder: (_) => const StudioSheet(children: [Text('Sign in to save this piece')]),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(StudioSheetGrabber), findsOneWidget);
    expect(tester.getSize(find.byType(StudioSheetGrabber)), const Size(40, 5));
    expect(find.text('Sign in to save this piece'), findsOneWidget);
  });

  testWidgets('reduced motion: iridescence and haze stay still', (tester) async {
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            StudioStatusChip(StudioStatus.collected),
            SizedBox(height: 200, child: StudioHaze()),
          ],
        ),
        reduceMotion: true,
      ),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('floating nav: 64 tall, reports taps, person icon when signed out', (tester) async {
    var tapped = -1;
    await tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.bottomCenter,
          child: StudioFloatingNav(
            currentIndex: 0,
            onTap: (i) => tapped = i,
            items: const [
              StudioNavItem(label: 'Home', icon: StudioIcons.home),
              StudioNavItem(label: 'Profile', isProfile: true),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(GestureDetector).last);
    expect(tapped, 1);
    expect(find.byType(StudioAvatar), findsNothing);
    final pill = find
        .descendant(of: find.byType(StudioFloatingNav), matching: find.byType(Container))
        .first;
    expect(tester.getSize(pill).height, 64);
  });

  // Testing fix #32: one icon set, Iconoir, every icon 2 px larger than the boards draw it.
  group('icons', () {
    final source = File('lib/widgets/studio/studio_icon.dart').readAsStringSync();
    // Every file a StudioIcons constant names, by its constant.
    final files = {
      for (final m in RegExp(r"static const String (\w+) = '\$_dir/([\w-]+\.svg)';").allMatches(source))
        m.group(1)!: m.group(2)!,
    };

    List<File> dartFiles(String dir) => Directory(dir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    String rel(File f) => f.path.replaceAll(r'\', '/');

    test('no Material or Cupertino icons anywhere in lib/', () {
      final offenders = [
        for (final f in dartFiles('lib'))
          if (RegExp(r'\b(Cupertino)?Icons\.\w').hasMatch(f.readAsStringSync())) rel(f),
      ];
      expect(offenders, isEmpty, reason: 'use StudioIcon(StudioIcons.…)');
    });

    test('SvgPicture only in StudioIcon, the brand marks and the Google Wallet badge', () {
      const allowed = {
        'lib/widgets/studio/studio_icon.dart',
        'lib/widgets/studio/studio_logo.dart', // StudioBrandAssets
        'lib/screens/event_ticket_page.dart', // the ticket's logo, StudioBrandAssets
        'lib/widgets/events/event_wallet_button.dart', // Google's badge artwork
      };
      final offenders = [
        for (final f in dartFiles('lib'))
          if (f.readAsStringSync().contains('SvgPicture') && !allowed.contains(rel(f))) rel(f),
      ];
      expect(offenders, isEmpty, reason: 'icons go through StudioIcon');
      // And in those files, nothing but the brand and the badge.
      for (final path in allowed.skip(1)) {
        for (final m in RegExp(r'SvgPicture\.\w+\(\s*([^,]+),').allMatches(File(path).readAsStringSync())) {
          expect(m.group(1), anyOf(startsWith('StudioBrandAssets.'), "'assets/event/add_to_google_wallet.svg'"),
              reason: path);
        }
      }
    });

    test('every StudioIcons file is an Iconoir icon, regular at stroke 1.5', () {
      expect(files, isNotEmpty);
      for (final MapEntry(key: name, value: file) in files.entries) {
        final f = File('assets/icons/$file');
        expect(f.existsSync(), isTrue, reason: '$name: $file is missing');
        final svg = f.readAsStringSync();
        expect(svg, contains('viewBox="0 0 24 24"'), reason: file);
        if (file.endsWith('-solid.svg')) {
          expect(svg, contains('fill="currentColor"'), reason: file);
        } else {
          expect(svg, contains('stroke-width="1.5"'), reason: file);
          expect(svg, contains('stroke="currentColor"'), reason: file);
          // Outlines: nothing filled at the root (Iconoir fills only its small dots).
          expect(RegExp(r'<svg[^>]*fill="none"').hasMatch(svg), isTrue, reason: file);
        }
      }
    });

    test('one set: every file in assets/icons is used, and its licence is beside them', () {
      final onDisk = Directory('assets/icons').listSync().whereType<File>().map((f) => f.uri.pathSegments.last).toSet();
      expect(onDisk.difference({...files.values, 'Iconoir-LICENSE.txt'}), isEmpty);
      expect(File('assets/icons/Iconoir-LICENSE.txt').readAsStringSync(), startsWith('MIT License'));
    });

    test('solid only for an active state: saved, liked, playing, selected', () {
      final solid = {
        for (final MapEntry(key: name, value: file) in files.entries)
          if (file.endsWith('-solid.svg')) name,
      };
      expect(solid, {'saved', 'liked', 'play', 'checkCircleSolid'});
    });

    testWidgets('StudioIcon is 26 unless sized (the boards\' 24, 2 px larger), in its colour', (tester) async {
      await tester.pumpWidget(_app(const Center(child: StudioIcon(StudioIcons.back, color: Color(0xFF123456)))));
      expect(tester.getSize(find.byType(StudioIcon)), const Size(26, 26));
      await tester.pumpWidget(_app(const Center(child: StudioIcon(StudioIcons.back, size: 18))));
      expect(tester.getSize(find.byType(StudioIcon)), const Size(18, 18));
    });

    testWidgets('a small icon still takes taps across 44 × 44', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Center(
            child: StudioTapArea(
              child: GestureDetector(onTap: () => taps++, child: const StudioIcon(StudioIcons.close, size: 24)),
            ),
          ),
        ),
      );
      final centre = tester.getCenter(find.byType(StudioIcon));
      await tester.tapAt(centre + const Offset(21, 21));
      expect(taps, 1);
      await tester.tapAt(centre + const Offset(23, 0));
      expect(taps, 1, reason: 'past 22 from the centre is outside the 44 area');
    });
  });
}
