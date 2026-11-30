import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/push_router_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/app_destination.dart';

/// A push that arrives while the app is open (30 Nov 2026). Android never shows it on its own
/// then, so the app shows it as a banner: title and text, and View when it leads somewhere.
/// (iOS shows its own system banner; see PushRouterService.start.)
void main() {
  late BuildContext ctx;

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) {
            ctx = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );
  }

  RemoteMessage message({String? title, String? body, Map<String, dynamic> data = const {}}) => RemoteMessage(
    notification: RemoteNotification(title: title, body: body),
    data: data,
  );

  testWidgets('a follow: its title and text, and View opens the follower', (tester) async {
    await pumpApp(tester);
    final opened = <AppDestination>[];
    PushRouterService.showForeground(
      ctx,
      message(
        title: 'New follower',
        body: 'Amara Osei started following you',
        data: {'type': 'follow', 'targetType': 'user', 'targetId': 'u-1', 'actorUsername': 'amara'},
      ),
      open: (_, d) => opened.add(d),
    );
    await tester.pump();
    expect(find.text('New follower: Amara Osei started following you'), findsOneWidget);
    await tester.tap(find.text('View'));
    await tester.pump();
    expect(opened.single.type, AppDestinationType.profile);
    expect(opened.single.id, 'amara');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an order for the artist opens it as the seller', (tester) async {
    await pumpApp(tester);
    final opened = <AppDestination>[];
    PushRouterService.showForeground(
      ctx,
      message(title: 'You made a sale', body: 'Bodies in Color sold', data: {'type': 'sale', 'targetType': 'order', 'targetId': 'o-9'}),
      open: (_, d) => opened.add(d),
    );
    await tester.pump();
    await tester.tap(find.text('View'));
    await tester.pump();
    expect((opened.single.type, opened.single.id, opened.single.asSeller), (AppDestinationType.order, 'o-9', true));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('nowhere to go: the banner without View', (tester) async {
    await pumpApp(tester);
    PushRouterService.showForeground(ctx, message(title: 'Studio 3', body: 'Something new to look at'));
    await tester.pump();
    expect(find.text('Studio 3: Something new to look at'), findsOneWidget);
    expect(find.text('View'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a data-only push (no title or text) shows nothing', (tester) async {
    await pumpApp(tester);
    PushRouterService.showForeground(ctx, message(data: {'type': 'message', 'conversationId': 'c1'}));
    await tester.pump();
    expect(find.text('View'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('only a title: shown on its own', (tester) async {
    await pumpApp(tester);
    PushRouterService.showForeground(ctx, message(title: 'You were outbid', data: {'type': 'outbid', 'targetType': 'piece', 'targetId': 'p1'}));
    await tester.pump();
    expect(find.text('You were outbid'), findsOneWidget);
    expect(find.text('View'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
