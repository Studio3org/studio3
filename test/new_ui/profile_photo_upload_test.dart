import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/screens/edit_profile_page.dart';
import 'package:studio3/screens/onboarding/onboarding_page.dart';
import 'package:studio3/screens/photo_crop_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/profile_photo_upload.dart';
import 'package:studio3/widgets/picked_photo.dart';
import 'package:studio3/widgets/studio/studio.dart';
import 'package:studio3/widgets/studio_loading.dart';

import 'golden_harness.dart';

/// Testing fix #9: a second cover (or profile photo) in sign up and Edit profile used to come
/// back with the first one's URL (one file name per person on the server), so the cached first
/// photo kept showing. The server here answers like that: the same URL for every upload.
const _base = 'https://media.example.com';
const _coverUrl = '$_base/amara/cover/banner.png';
const _avatarUrl = '$_base/amara/profile/avatar.png';

// A 1 × 1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// The camera roll: one photo per pick, in order.
class _FakePicker extends ImagePickerPlatform {
  _FakePicker(this.paths);

  final List<String> paths;
  var picks = 0;

  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async =>
      picks < paths.length ? XFile(paths[picks++]) : null;
}

class _Server implements HttpClientAdapter {
  final requests = <({String method, String path, Object? body})>[];

  /// Holds the next upload until completed.
  Completer<void>? hold;

  /// Refuses the next upload.
  var failNext = false;

  List<Object?> bodies(String method, String path) => [
    for (final r in requests)
      if (r.method == method && r.path == path) r.body,
  ];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, body: options.data));
    var status = 200;
    Object json;
    switch ('${options.method} $path') {
      case 'POST /api/media/presign':
        final gate = hold;
        if (gate != null) {
          hold = null;
          await gate.future;
        }
        if (failNext) {
          failNext = false;
          status = 500;
          json = {'success': false, 'message': 'Upload failed. Try again.'};
          break;
        }
        final url = (options.data as Map)['purpose'] == 'cover' ? _coverUrl : _avatarUrl;
        json = {
          'success': true,
          'data': {'presignedPutUrl': url, 'url': url, 'key': 'k', 'devMode': true},
        };
      case 'GET /api/user/me':
        json = {
          'success': true,
          'data': {
            'id': 'u1',
            'username': 'amara',
            'name': 'Amara Osei',
            'coverPhotoUrl': _coverUrl,
            'profilePhotoUrl': _avatarUrl,
          },
        };
      default:
        json = {'success': true, 'data': {'id': 'u1', 'username': 'amara', 'name': 'Amara Osei'}};
    }
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Lets real file reads and the fake server finish.
Future<void> _settle(WidgetTester tester, [int rounds = 6]) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await _settle(tester);
}

PickedPhoto _picked(WidgetTester tester, String slot) =>
    tester.widget<PickedPhoto>(find.byKey(ValueKey('picked-$slot')));

void main() {
  late Directory dir;
  late ImagePickerPlatform realPicker;
  late _Server server;
  late String first;
  late String second;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    debugSkipDiskCache = true;
    final tmp = Directory.systemTemp.createTempSync('photo_upload_cache').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp,
    );
  });

  setUp(() async {
    realPicker = ImagePickerPlatform.instance;
    dir = await Directory.systemTemp.createTemp('photo_upload');
    first = '${dir.path}/first.png';
    second = '${dir.path}/second.png';
    await File(first).writeAsBytes(_png);
    await File(second).writeAsBytes(_png);
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    // These tests are about uploading: the crop screen (testing fix #22) hands the photo on
    // as picked. The crop group below goes through the real one.
    debugCropPhoto = (path, shape) async => File(path);
    final token = AuthSession.instance.accessToken;
    AuthSession.instance.accessToken = 'token';
    addTearDown(() => AuthSession.instance.accessToken = token);
  });

  tearDown(() async {
    debugCropPhoto = null;
    ImagePickerPlatform.instance = realPicker;
    await dir.delete(recursive: true);
  });

  test('a fresh URL each time, its other parts kept', () {
    final a = freshPhotoUrl(_coverUrl, at: DateTime(2026, 12, 4, 10));
    final b = freshPhotoUrl(_coverUrl, at: DateTime(2026, 12, 4, 10, 0, 1));
    expect(a, startsWith('$_coverUrl?v='));
    expect(a, isNot(b));
    // An earlier `v` is replaced, not added to.
    expect(Uri.parse(freshPhotoUrl(a)).queryParametersAll['v'], hasLength(1));
    expect(Uri.parse(freshPhotoUrl('$_coverUrl?w=2')).queryParameters['w'], '2');
  });

  group('sign up: Add a photo', () {
    Future<void> open(WidgetTester tester) async {
      setBoardViewport(tester, height: 1000);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          initialRoute: '/onboarding',
          routes: {
            '/': (_) => const Scaffold(body: Text('Home')),
            '/onboarding': (_) => const OnboardingPage(initialStep: 1),
          },
        ),
      );
      await tester.pump();
    }

    final finish = find.byWidgetPredicate((w) => w is StudioButton && w.label == 'Finish');

    testWidgets('two covers in a row: the second shows, and its fresh URL is saved', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([first, second]);
      await open(tester);

      await _tap(tester, find.text('Add cover photo'));
      expect(_picked(tester, 'cover').file.path, first);
      expect(find.text('Cover photo added'), findsOneWidget);

      await _tap(tester, find.text('Cover photo added'));
      expect(_picked(tester, 'cover').file.path, second, reason: 'the second photo, not the first');
      expect(server.bodies('POST', '/api/media/presign'), hasLength(2));

      await _tap(tester, finish);
      final saved = server.bodies('POST', '/api/user/me/onboarding/photos').single! as Map;
      expect(saved['coverPhotoUrl'], startsWith('$_coverUrl?v='), reason: 'a URL no cache has seen');
      await tester.pump(const Duration(seconds: 5)); // the welcome toast
    });

    testWidgets('the picked photo shows at once with a loader while it uploads; Finish waits', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([first]);
      await open(tester);
      final hold = server.hold = Completer<void>();

      await _tap(tester, find.text('Add cover photo'));
      expect(_picked(tester, 'cover').uploading, isTrue);
      final loader = find.descendant(of: find.byKey(const ValueKey('picked-cover')), matching: find.byType(StudioBubbleLoader));
      expect(loader, findsOneWidget);
      expect(tester.widget<StudioButton>(finish).onPressed, isNull);
      expect(tester.widget<StudioLoadingGate>(find.byType(StudioLoadingGate)).loading, isFalse,
          reason: 'the screen stays usable: no full-screen loader');

      hold.complete();
      await _settle(tester);
      expect(_picked(tester, 'cover').uploading, isFalse);
      expect(loader, findsNothing);
      expect(tester.widget<StudioButton>(finish).onPressed, isNotNull);
    });

    testWidgets('a failed upload goes back to the photo before, and says so', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([first, second, second]);
      await open(tester);
      await _tap(tester, find.text('Add cover photo'));

      server.failNext = true;
      await _tap(tester, find.text('Cover photo added'));
      expect(_picked(tester, 'cover').file.path, first);
      expect(find.text('Upload failed. Try again.'), findsOneWidget);

      // A profile photo works the same way, on its own.
      await _tap(tester, find.text('Add a photo').last);
      expect(_picked(tester, 'profile').file.path, second);
      expect(find.text('Profile photo added'), findsOneWidget);
    });
  });

  testWidgets('Edit profile: two covers in a row, the second shows and is saved fresh', (tester) async {
    ImagePickerPlatform.instance = _FakePicker([first, second]);
    setBoardViewport(tester, height: 1400);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const EditProfilePage()));
    await _settle(tester);

    await _tap(tester, find.bySemanticsLabel('Change cover photo'));
    expect(_picked(tester, 'cover').file.path, first);
    await _tap(tester, find.bySemanticsLabel('Change cover photo'));
    expect(_picked(tester, 'cover').file.path, second);

    await _tap(tester, find.byType(StudioSaveAction));
    final saved = [
      for (final r in server.requests)
        if (r.body is Map && (r.body! as Map).containsKey('coverPhotoUrl')) r.body! as Map,
    ].last;
    expect(saved['coverPhotoUrl'], startsWith('$_coverUrl?v='));
    expect(saved['coverPhotoUrl'], isNot(_coverUrl));
    await tester.pump(const Duration(seconds: 11)); // the Saved toast, the photo cache's tidy-up
  });

  // Testing fix #22: a crop screen after picking. Round for the profile photo, as wide as the
  // profile's cover for the cover; Done uploads the frame as a JPEG, Cancel uploads nothing.
  group('crop', () {
    late String wide;

    setUp(() async {
      debugCropPhoto = null;
      wide = '${dir.path}/wide.png';
      // 120 × 60: neither square nor the cover's shape.
      await File(wide).writeAsBytes(img.encodePng(img.Image(width: 120, height: 60)));
    });

    Future<void> openEdit(WidgetTester tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const EditProfilePage()));
      await _settle(tester);
    }

    /// Lets the crop screen read the photo, then the renderer bake and encode it.
    Future<void> settleLong(WidgetTester tester) async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(PhotoCropPage).evaluate().isEmpty) return;
      }
    }

    (int, int) size(File file) {
      final decoded = img.decodeJpg(file.readAsBytesSync())!;
      return (decoded.width, decoded.height);
    }

    testWidgets('the cover: a wide frame; Done uploads a JPEG of its shape', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([wide]);
      await openEdit(tester);
      await _tap(tester, find.bySemanticsLabel('Change cover photo'));
      await _settle(tester);

      expect(find.byType(PhotoCropPage), findsOneWidget);
      expect(find.text('Cover photo'), findsOneWidget);
      final frame = tester.getSize(find.byKey(const ValueKey('photo-crop-frame')));
      expect(frame.width / frame.height, closeTo(PhotoCropShape.cover.aspect, 0.01));
      expect(server.bodies('POST', '/api/media/presign'), isEmpty, reason: 'nothing until Done');

      // Pinch in and drag: still a frame of the same shape.
      final centre = tester.getCenter(find.byKey(const ValueKey('photo-crop-frame')));
      final a = await tester.startGesture(centre - const Offset(20, 0));
      final b = await tester.startGesture(centre + const Offset(20, 0), pointer: 2);
      await a.moveBy(const Offset(-40, 0));
      await b.moveBy(const Offset(40, 0));
      await a.up();
      await b.up();
      await tester.pump();

      await tester.runAsync(() async {
        await tester.tap(find.text('Done'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await settleLong(tester);
      await _settle(tester);

      expect(find.byType(PhotoCropPage), findsNothing);
      final file = _picked(tester, 'cover').file;
      expect(file.path, endsWith('.jpg'));
      final (w, h) = size(file);
      expect(w / h, closeTo(PhotoCropShape.cover.aspect, 0.01));
      final presign = server.bodies('POST', '/api/media/presign').single! as Map;
      expect((presign['purpose'], presign['contentType']), ('cover', 'image/jpeg'));
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('the profile photo: a round frame on a square; Done uploads a square', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([wide]);
      await openEdit(tester);
      await _tap(tester, find.bySemanticsLabel('Change profile photo'));
      await _settle(tester);

      expect(find.text('Profile photo'), findsOneWidget);
      final frame = tester.getSize(find.byKey(const ValueKey('photo-crop-frame')));
      expect(frame.width, frame.height);
      expect(find.bySemanticsLabel(RegExp('Profile photo crop')), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Done'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await settleLong(tester);
      await _settle(tester);

      final (w, h) = size(_picked(tester, 'profile').file);
      expect((w, h), (1080, 1080));
      expect((server.bodies('POST', '/api/media/presign').single! as Map)['purpose'], 'profile');
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('Cancel uploads nothing and keeps the photo there was', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([wide]);
      await openEdit(tester);
      final before = tester.widgetList<PickedPhoto>(find.byKey(const ValueKey('picked-cover'))).map((p) => p.file).toList();
      await _tap(tester, find.bySemanticsLabel('Change cover photo'));
      await _settle(tester);
      expect(find.byType(PhotoCropPage), findsOneWidget);

      await _tap(tester, find.descendant(of: find.byType(PhotoCropPage), matching: find.text('Cancel')));
      await tester.pump(const Duration(seconds: 1)); // the screen slides away
      expect(find.byType(PhotoCropPage), findsNothing);
      expect(server.bodies('POST', '/api/media/presign'), isEmpty);
      expect(
        tester.widgetList<PickedPhoto>(find.byKey(const ValueKey('picked-cover'))).map((p) => p.file).toList(),
        before,
      );
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('sign up: the photo is cropped before it is kept', (tester) async {
      ImagePickerPlatform.instance = _FakePicker([wide]);
      setBoardViewport(tester, height: 1000);
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light, home: const OnboardingPage(initialStep: 1)));
      await tester.pump();
      await _tap(tester, find.text('Add a photo').last);
      await _settle(tester);
      expect(find.text('Profile photo'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Done'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await settleLong(tester);
      await _settle(tester);
      final (w, h) = size(_picked(tester, 'profile').file);
      expect(w, h);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
