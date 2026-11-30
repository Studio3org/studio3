import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/studio/studio_tab_bar.dart';
import 'package:studio3/widgets/studio/studio_top_bar.dart';

/// The header with tabs under it (FollowList, 30 Nov 2026): the handle and back chevron sat on
/// top of the Followers / Following tabs, because the title row was pinned to the bottom of
/// the whole bar, tabs included.
void main() {
  for (final scale in [1.0, 1.6]) {
    testWidgets('the title row sits above the tabs, not on them (text ×$scale)', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              padding: const EdgeInsets.only(top: 47),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => DefaultTabController(
                        length: 2,
                        child: Scaffold(
                          appBar: StudioTopBar(
                            context: context,
                            title: '@amaanamyyy',
                            bottom: const StudioTabBar(labels: ['Followers', 'Following']),
                          ),
                          body: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final title = tester.getRect(find.text('@amaanamyyy'));
      final back = tester.getRect(find.byTooltip('Back'));
      final tabs = tester.getRect(find.byType(StudioTabBar));
      for (final label in ['Followers', 'Following']) {
        final tab = tester.getRect(find.text(label));
        expect(title.overlaps(tab), isFalse, reason: 'the handle is drawn over "$label"');
        expect(back.overlaps(tab), isFalse, reason: 'the back chevron is drawn over "$label"');
      }
      expect(title.bottom, lessThanOrEqualTo(tabs.top));
      expect(back.bottom, lessThanOrEqualTo(tabs.top));
      expect(title.top, greaterThanOrEqualTo(47), reason: 'below the status bar');
    });
  }
}
