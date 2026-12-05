// Testing fix #2 (2 Dec 2026): photo access when posting. Only the phone's own prompt shows,
// and only while the person hasn't decided; "Selected photos" counts as access; refused shows
// one line linking to Settings (decision #2), with no popup of ours; coming back from Settings
// with access fills the grid in place; and posting notes where to come back to, since iPhone
// ends the app when photo access changes in Settings.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/screens/post_page.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/app_state_store.dart';
import 'package:studio3/widgets/post_gallery/post_gallery_picker.dart';

import 'golden_harness.dart';

// photo_manager's PermissionState, by index.
const _notDetermined = 0;
const _denied = 2;
const _authorized = 3;
const _limited = 4;

/// Stands in for photo_manager's method channel.
class _Library {
  _Library({required this.state, this.answer = _authorized});

  int state;
  int answer;
  int asked = 0;
  int settingsOpened = 0;

  void install(WidgetTester tester) {
    const channel = MethodChannel('com.fluttercandies/photo_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getPermissionState':
          return state;
        case 'requestPermissionExtend':
          asked++;
          state = answer;
          return answer;
        case 'openSetting':
          settingsOpened++;
          return null;
        case 'getAssetPathList':
          return <String, dynamic>{'data': <dynamic>[]};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  }
}

Future<void> _pumpPicker(WidgetTester tester, {bool allowVideos = false}) async {
  setBoardViewport(tester);
  final open = ValueNotifier(false);
  addTearDown(open.dispose);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: PostGalleryPicker(
        openNotifier: open,
        allowVideos: allowVideos,
        onAlbumChanged: (_) {},
        onSelectionChanged: (_) {},
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

final _settingsLine = find.text('Allow photo access in Settings');
final _grid = find.byType(GridView);

void _expectNoPopup() {
  expect(find.text('Photo access needed'), findsNothing);
  expect(find.text('Please give access to your gallery'), findsNothing);
  expect(find.text('Allow access'), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
  expect(find.byType(Dialog), findsNothing);
}

void main() {
  testWidgets('access already given: no prompt, no popup, the grid shows', (tester) async {
    final library = _Library(state: _authorized)..install(tester);
    await _pumpPicker(tester);
    expect(library.asked, 0);
    expect(_grid, findsOneWidget);
    expect(_settingsLine, findsNothing);
    _expectNoPopup();
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('"Selected photos" (Limited) counts as access: no prompt', (tester) async {
    final library = _Library(state: _limited)..install(tester);
    await _pumpPicker(tester, allowVideos: true);
    expect(library.asked, 0);
    expect(_grid, findsOneWidget);
    _expectNoPopup();
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS, TargetPlatform.android}));

  testWidgets('iPhone, not decided yet: the phone asks once, and Allow shows the grid', (tester) async {
    final library = _Library(state: _notDetermined, answer: _authorized)..install(tester);
    await _pumpPicker(tester);
    expect(library.asked, 1);
    expect(_grid, findsOneWidget);
    _expectNoPopup();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone, "Don\'t allow" at the prompt: the Settings line, no popup', (tester) async {
    final library = _Library(state: _notDetermined, answer: _denied)..install(tester);
    await _pumpPicker(tester);
    expect(library.asked, 1);
    expect(_settingsLine, findsOneWidget);
    _expectNoPopup();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone, refused before: no prompt; the line opens Settings', (tester) async {
    final library = _Library(state: _denied)..install(tester);
    await _pumpPicker(tester);
    expect(library.asked, 0, reason: 'iPhone shows its prompt only once');
    expect(_grid, findsNothing);
    expect(_settingsLine, findsOneWidget);
    _expectNoPopup();
    await tester.tap(_settingsLine);
    await tester.pump();
    expect(library.settingsOpened, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android: not granted asks, and Android decides whether its prompt shows', (tester) async {
    // Android 13+ reports "denied" before the first ask too.
    final library = _Library(state: _denied, answer: _denied)..install(tester);
    await _pumpPicker(tester, allowVideos: true);
    expect(library.asked, 1, reason: 'one request covers photos and videos');
    expect(_settingsLine, findsOneWidget);
    _expectNoPopup();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('back from Settings with access given: the grid fills in place', (tester) async {
    final library = _Library(state: _denied)..install(tester);
    await _pumpPicker(tester);
    expect(_settingsLine, findsOneWidget);

    library.state = _authorized; // turned on in Settings
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(_settingsLine, findsNothing);
    expect(_grid, findsOneWidget);
    expect(library.asked, 0, reason: 'coming back only checks, never asks');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('the library cannot answer: the Settings line, not a spinner for good', (tester) async {
    const channel = MethodChannel('com.fluttercandies/photo_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'boom'),
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await _pumpPicker(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(_settingsLine, findsOneWidget);
    _expectNoPopup();
  });

  group('coming back to posting after Settings', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppStateStore.instance.initialize();
    });

    testWidgets('the Settings link on the post screen notes Scene and the tab', (tester) async {
      final library = _Library(state: _denied)..install(tester);
      await AppStateStore.instance.saveNavIndex(3);
      setBoardViewport(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/post', arguments: 'scene'),
          builder: (_) => const PostPage(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(_settingsLine);
      await tester.pump();
      expect(library.settingsOpened, 1);

      final back = AppStateStore.instance.takeReturnToPost();
      expect(back?.postType, 'scene');
      expect(back?.navIndex, 3);
      expect(AppStateStore.instance.takeReturnToPost(), isNull, reason: 'read once');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    test('a note older than 15 minutes is from another visit', () async {
      final then = DateTime(2026, 12, 2, 10);
      await AppStateStore.instance.noteReturnToPost('piece', now: then);
      expect(AppStateStore.instance.takeReturnToPost(now: then.add(const Duration(minutes: 16))), isNull);

      await AppStateStore.instance.noteReturnToPost('piece', now: then);
      final back = AppStateStore.instance.takeReturnToPost(now: then.add(const Duration(minutes: 2)));
      expect(back?.postType, 'piece');
      expect(back?.editPieceId, isNull, reason: 'a new post');
    });

    test('from Edit piece the note names the piece, so the launch reopens its edit', () async {
      await AppStateStore.instance.noteReturnToPost('piece', editPieceId: 'p1');
      final back = AppStateStore.instance.takeReturnToPost();
      expect([back?.postType, back?.editPieceId], ['piece', 'p1']);
    });
  });
}
