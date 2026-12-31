import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/main.dart' show MainShell;
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/screens/edit_piece_flow.dart';
import 'package:studio3/screens/event_page.dart';
import 'package:studio3/screens/explore_page.dart';
import 'package:studio3/screens/home_feed_page.dart';
import 'package:studio3/screens/post_page.dart';
import 'package:studio3/screens/profile_page.dart';
import 'package:studio3/screens/reels_page.dart';
import 'package:studio3/screens/saved_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/app_state_store.dart';
import 'package:studio3/widgets/bottom_nav.dart' show BottomNavIndex;

import 'golden_harness.dart';

/// The shell's tabs load the way Instagram's do (the user's call, 30 Nov 2026): a tab loads
/// the first time it's opened, not at launch and not in a fixed order, and once opened it stays
/// as it was, so coming back shows it at once instead of loading it again (which flashed the
/// Events tab's old content away).
class _Fake implements HttpClientAdapter {
  final paths = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    paths.add(options.uri.path);
    final data = options.uri.path == '/api/pieces/p1'
        ? {'id': 'p1', 'title': 'Bodies in Color', 'status': 'live', 'mediaUrl': '', 'author': {'username': 'amara'}}
        : {'items': <Object>[], 'nextCursor': null};
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Fake server;
  AuthUser? wasUser;
  String? wasToken;

  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '.',
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Fake();
    ApiClient.instance.debugUseAdapter(server);
    wasUser = AuthSession.instance.user;
    wasToken = AuthSession.instance.accessToken;
    AuthSession.instance.user = const AuthUser(username: 'amara', name: 'Amara Osei', email: 'amara@email.com');
    AuthSession.instance.accessToken = 'token';
  });
  tearDown(() {
    AuthSession.instance.user = wasUser;
    AuthSession.instance.accessToken = wasToken;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder built(Type type) => find.byType(type, skipOffstage: false);

  Future<void> launch(WidgetTester tester) async {
    setBoardViewport(tester);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const MainShell()));
    await settle(tester);
  }

  // Testing fix #2 (2 Dec 2026): iPhone ends the app when photo access changes in Settings.
  // The picker's Settings link leaves a note; the next launch reopens posting on that tab.
  testWidgets('back from Settings: launch reopens posting (a Scene) on the tab it came from', (tester) async {
    const photos = MethodChannel('com.fluttercandies/photo_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(photos, (call) async {
      if (call.method == 'getPermissionState' || call.method == 'requestPermissionExtend') return 2;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(photos, null));
    await AppStateStore.instance.initialize();
    await AppStateStore.instance.saveNavIndex(BottomNavIndex.events);
    await AppStateStore.instance.noteReturnToPost('scene');

    setBoardViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const MainShell(),
      routes: {'/post': (_) => const PostPage()},
    ));
    await settle(tester);
    expect(find.byType(PostPage), findsOneWidget);
    expect(ModalRoute.of(tester.element(find.byType(PostPage)))!.settings.arguments, 'scene');
    expect(built(EventPage), findsOneWidget, reason: 'under posting, the Events tab it came from');
    expect(AppStateStore.instance.takeReturnToPost(), isNull, reason: 'the note is used once');
    await tester.pump(const Duration(seconds: 11));
  });

  // From Edit piece's Add photos the note names the piece: the launch reopens its edit, not
  // a new post (it opened New piece before, 5 Dec 2026).
  testWidgets("back from Settings in Edit piece: launch reopens that piece's edit", (tester) async {
    await AppStateStore.instance.initialize();
    await AppStateStore.instance.saveNavIndex(BottomNavIndex.profile);
    await AppStateStore.instance.noteReturnToPost('piece', editPieceId: 'p1');

    setBoardViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: const MainShell(),
      routes: {'/post': (_) => const PostPage()},
    ));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 600)); // the edit's page slides in
    expect(find.byType(PostPage), findsNothing, reason: 'not a new post');
    expect(find.byType(EditPieceFlow), findsOneWidget);
    expect(tester.widget<EditPieceFlow>(find.byType(EditPieceFlow)).piece.id, 'p1');
    expect(server.paths, contains('/api/pieces/p1'));
    expect(AppStateStore.instance.takeReturnToPost(), isNull, reason: 'the note is used once');
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('a launch with no note opens on Home, with no posting', (tester) async {
    await AppStateStore.instance.initialize();
    await launch(tester);
    expect(find.byType(PostPage), findsNothing);
    expect(find.byType(HomePage), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('at launch only Home loads: Explore, Events, Saved and Profile wait to be opened', (tester) async {
    await launch(tester);
    expect(find.byType(HomePage), findsOneWidget);
    for (final type in [ExplorePage, EventPage, SavedPage, ProfilePage]) {
      expect(built(type), findsNothing, reason: '$type should not load before it is opened');
    }
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('any tab can load first: Events straight from launch, then Profile', (tester) async {
    await launch(tester);
    await tester.tap(find.bySemanticsLabel('Events').first);
    await settle(tester);
    expect(find.byType(EventPage), findsOneWidget);
    expect(built(ExplorePage), findsNothing, reason: 'Explore is not loaded on the way to Events');

    await tester.tap(find.bySemanticsLabel('Profile').first);
    await settle(tester);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(built(ExplorePage), findsNothing);
    await tester.pump(const Duration(seconds: 11));
  });

  for (final (label, type) in [('Explore', ExplorePage), ('Events', EventPage)]) {
    testWidgets('$label, once opened, stays as it was: no rebuild, no second load', (tester) async {
      await launch(tester);
      await tester.tap(find.bySemanticsLabel(label).first);
      await settle(tester);
      final first = tester.state(find.byType(type));
      final asked = server.paths.toSet();

      await tester.tap(find.bySemanticsLabel('Home').first);
      await settle(tester);
      expect(tester.getRect(find.byType(HomePage)).left, 0);
      expect(built(type), findsOneWidget, reason: '$label is kept while away');

      final before = server.paths.length;
      await tester.tap(find.bySemanticsLabel(label).first);
      await settle(tester);
      expect(tester.state(find.byType(type)), same(first), reason: '$label was rebuilt');
      final again = server.paths.sublist(before).where(asked.contains).toList();
      expect(again, isEmpty, reason: '$label loaded again on the way back: $again');
      await tester.pump(const Duration(seconds: 11));
    });
  }

  // The user's call (31 Dec 2026): a swipe goes through the bottom bar's tabs in its order;
  // Reels and Saved are not in the way (they open over the tabs from a video or the Saved
  // button).
  testWidgets('swiping follows the bottom bar: Home, Explore, Events, Profile; never Reels or Saved', (
    tester,
  ) async {
    await launch(tester);
    final width = tester.getSize(find.byType(MainShell)).width;
    final pager = find.byType(PageView).first;
    Type onScreen() {
      for (final type in [HomePage, ExplorePage, EventPage, ProfilePage, ReelsPage, SavedPage]) {
        final page = find.byType(type);
        if (page.evaluate().isNotEmpty && tester.getRect(page.first).left.abs() < 1) return type;
      }
      return Null;
    }

    final seen = [onScreen()];
    for (var i = 0; i < 4; i++) {
      await tester.fling(pager, Offset(-width * 0.6, 0), 2000);
      await settle(tester);
      seen.add(onScreen());
    }
    expect(seen, [HomePage, ExplorePage, EventPage, ProfilePage, ProfilePage], reason: 'Profile is the last page');
    for (final type in [ReelsPage, SavedPage]) {
      expect(built(type), findsNothing, reason: '$type was passed on the way');
    }

    // And back the same way.
    for (var i = 0; i < 3; i++) {
      await tester.fling(pager, Offset(width * 0.6, 0), 2000);
      await settle(tester);
    }
    expect(onScreen(), HomePage);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("Saved opens over Home from its button; its back arrow returns to Home", (tester) async {
    await launch(tester);
    await tester.tap(find.bySemanticsLabel('Saved').first);
    await settle(tester);
    expect(find.byType(SavedPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(find.byType(SavedPage), findsNothing, reason: 'hidden');
    expect(built(SavedPage), findsOneWidget, reason: 'but kept');
    expect(tester.getRect(find.byType(HomePage)).left, 0, reason: 'Home, where it was');
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('Profile loads on its first visit and is kept after', (tester) async {
    await launch(tester);
    await tester.tap(find.bySemanticsLabel('Profile').first);
    await settle(tester);
    final first = tester.state(find.byType(ProfilePage));

    await tester.tap(find.bySemanticsLabel('Home').first);
    await settle(tester);
    expect(find.byType(ProfilePage), findsNothing, reason: 'hidden');
    expect(built(ProfilePage), findsOneWidget, reason: 'but kept');

    await tester.tap(find.bySemanticsLabel('Profile').first);
    await settle(tester);
    expect(tester.state(find.byType(ProfilePage)), same(first));
    await tester.pump(const Duration(seconds: 11));
  });
}
