import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/post_summary.dart';
import 'package:studio3/screens/edit_scene_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/theme/studio_colors.dart';
import 'package:studio3/widgets/create_flow/post_flow_widgets.dart';
import 'package:studio3/widgets/studio/studio_switch.dart';

/// Phase 8 "No board": editing a piece and a Scene after posting
/// (docs/new-ui/NEW_UI_EXECUTION_PLAN.md).
Widget _app(Widget home, {bool dark = false}) => MaterialApp(
  key: UniqueKey(),
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: home,
);

void main() {
  for (final dark in [false, true]) {
    final c = dark ? StudioColors.dark : StudioColors.light;
    final theme = dark ? 'dark' : 'light';

    testWidgets('edit Scene: caption field, work-in-progress switch, linked pieces row ($theme)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          EditScenePage(
            post: PostSummary.fromJson({
              'id': 's1',
              'caption': 'Underpainting',
              'linkedPieceIds': ['p1'],
              'piece': {'id': 'p1', 'title': 'Portrait Dream'},
            }),
          ),
          dark: dark,
        ),
      );
      await tester.pump();
      expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, c.background);
      expect(find.text('Edit Scene'), findsOneWidget);
      expect(find.text('Underpainting'), findsOneWidget);
      expect(find.byType(StudioSwitch), findsOneWidget);
      expect(tester.widget<PostChevronRow>(find.byType(PostChevronRow)).value, 'Portrait Dream');
      expect(find.byType(Icon), findsNothing);
    });
  }
}
