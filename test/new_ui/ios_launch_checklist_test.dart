import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/utils/qr_image_share.dart';

/// iOS launch checklist (`docs/new-ui/APPLE_LAUNCH_CHECKLIST.md`). 1.1: sharing a QR code and tapping
/// the share sheet's "Save Image" crashed on iPhone (no photo-saving text in Info.plist), and
/// the sheet could not open at all on an iPad when no anchor was given. 1.2: the build answers
/// Apple's export (encryption) question itself.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Info.plist', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();

    String? text(String key) =>
        RegExp('<key>$key</key>\\s*<string>([^<]*)</string>').firstMatch(plist)?.group(1)?.trim();

    test('says why the app saves to Photos (Save Image on a shared QR code)', () {
      expect(text('NSPhotoLibraryAddUsageDescription'), 'Studio3 saves the QR codes you choose to your photo library.');
    });

    // Launch checklist 1.2: answers Apple's export question in the build, so uploads stop
    // asking. True to the app: HTTPS through iOS, and Ed25519 only to check the signature on
    // ticket codes (lib/services/offline_check_in.dart), both exempt.
    test('declares no non-exempt encryption', () {
      expect(plist, matches(RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>')));
    });

    // Launch checklist 1.7: the build number comes from pubspec.yaml (`version: x.y.z+N`), so
    // raising it there is enough for the next upload.
    test('takes its version and build number from pubspec.yaml', () {
      expect(plist, matches(RegExp(r'<key>CFBundleShortVersionString</key>\s*<string>\$\(FLUTTER_BUILD_NAME\)</string>')));
      expect(plist, matches(RegExp(r'<key>CFBundleVersion</key>\s*<string>\$\(FLUTTER_BUILD_NUMBER\)</string>')));
      final version = RegExp(r'^version: (\d+\.\d+\.\d+)\+(\d+)$', multiLine: true)
          .firstMatch(File('pubspec.yaml').readAsStringSync());
      expect(version, isNotNull, reason: 'pubspec.yaml needs version: x.y.z+N');
      expect(int.parse(version!.group(2)!), greaterThanOrEqualTo(15), reason: 'build 14 was the last upload');
    });

    test('says why for every permission the app asks for', () {
      for (final key in [
        'NSPhotoLibraryUsageDescription', // picking photos and videos to post
        'NSPhotoLibraryAddUsageDescription', // Save Image
        'NSCameraUsageDescription', // scanning piece codes and tickets (photos come from the library)
        'NSLocationWhenInUseUsageDescription', // addresses, nearby sellers
        'NSCalendarsWriteOnlyAccessUsageDescription', // adding an event
      ]) {
        expect(text(key), isNotEmpty, reason: '$key is missing or empty: iOS stops the app when it asks');
      }
    });

    // ITMS-90683 on build 13: geolocator_apple's code calls requestAlwaysAuthorization (only
    // when the When In Use text is missing, so the app never asks for it), and Apple's upload
    // scan wants the Always text for any such call. The text must not claim background use.
    test('has the Always location text Apple asks for, saying the app only uses it while open', () {
      final always = text('NSLocationAlwaysAndWhenInUseUsageDescription');
      expect(always, isNotEmpty, reason: 'Apple flags every upload without it (ITMS-90683)');
      expect(always, contains('only while you are using the app'));
      expect(text('NSLocationWhenInUseUsageDescription'), isNotEmpty,
          reason: 'geolocator asks for When In Use only while this text is present');
    });
  });

  // Launch checklist 1.3: the privacy manifest exists, says what the app collects (in step with
  // the App Privacy answers, checklist 4.2), and is copied into the app.
  group('privacy manifest', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    final pbxproj = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

    test('no tracking, no tracking domains', () {
      expect(manifest, matches(RegExp(r'<key>NSPrivacyTracking</key>\s*<false/>')));
      expect(manifest, matches(RegExp(r'<key>NSPrivacyTrackingDomains</key>\s*<array/>')));
    });

    test('declares what the app collects, linked, never for tracking, for its own features', () {
      const collected = [
        'Name', 'EmailAddress', 'PhoneNumber', 'UserID', 'DeviceID', 'PhysicalAddress', 'PreciseLocation',
        'PhotosorVideos', 'EmailsOrTextMessages', 'OtherUserContent', 'PurchaseHistory', 'PaymentInfo',
      ];
      final entries = RegExp(r'<dict>\s*<key>NSPrivacyCollectedDataType</key>(.*?)</dict>', dotAll: true)
          .allMatches(manifest)
          .map((m) => m.group(1)!)
          .toList();
      final types = [
        for (final e in entries) RegExp(r'<string>NSPrivacyCollectedDataType(\w+)</string>').firstMatch(e)!.group(1),
      ];
      expect(types, unorderedEquals(collected));
      for (final e in entries) {
        expect(e, matches(RegExp(r'<key>NSPrivacyCollectedDataTypeLinked</key>\s*<true/>')));
        expect(e, matches(RegExp(r'<key>NSPrivacyCollectedDataTypeTracking</key>\s*<false/>')));
        expect(e, contains('NSPrivacyCollectedDataTypePurposeAppFunctionality'));
      }
    });

    test('gives the reasons for the APIs plugins without their own manifest use', () {
      String? reasons(String category) => RegExp(
        '<string>NSPrivacyAccessedAPICategory$category</string>\\s*<key>NSPrivacyAccessedAPITypeReasons</key>\\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(manifest)?.group(1);
      expect(reasons('UserDefaults'), contains('CA92.1'), reason: 'stripe_ios uses UserDefaults');
      expect(reasons('FileTimestamp'), contains('C617.1'), reason: 'easy_video_editor reads file dates');
    });

    test('is copied into the app (Runner group and Resources phase)', () {
      final fileRef = RegExp(r'(\w{24}) /\* PrivacyInfo\.xcprivacy \*/ = \{isa = PBXFileReference;').firstMatch(pbxproj);
      expect(fileRef, isNotNull, reason: 'no file reference in project.pbxproj');
      final buildFile = RegExp('(\\w{24}) /\\* PrivacyInfo\\.xcprivacy in Resources \\*/ = \\{isa = PBXBuildFile; fileRef = ${fileRef!.group(1)}')
          .firstMatch(pbxproj);
      expect(buildFile, isNotNull, reason: 'no build file for it');
      final resources = RegExp(r'/\* Resources \*/ = \{\s*isa = PBXResourcesBuildPhase;(.*?)\};', dotAll: true)
          .allMatches(pbxproj)
          .map((m) => m.group(1)!)
          .where((phase) => phase.contains('Assets.xcassets in Resources'));
      expect(resources.single, contains('${buildFile!.group(1)} /* PrivacyInfo.xcprivacy in Resources */'));
    });
  });

  // Launch checklist 1.5: iPhone and iPad (the user's call, 17 Nov 2026).
  group('iPhone and iPad', () {
    final pbxproj = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final plist = File('ios/Runner/Info.plist').readAsStringSync();

    test('every build configuration targets iPhone and iPad', () {
      final families = RegExp(r'TARGETED_DEVICE_FAMILY = "?([\d,]+)"?;').allMatches(pbxproj).map((m) => m.group(1));
      expect(families, isNotEmpty);
      expect(families, everyElement('1,2'));
    });

    test('iPad supports every orientation (needed for iPad multitasking)', () {
      final ipad = RegExp(r'<key>UISupportedInterfaceOrientations~ipad</key>\s*<array>(.*?)</array>', dotAll: true)
          .firstMatch(plist)
          ?.group(1);
      expect(ipad, isNotNull);
      for (final o in ['Portrait', 'PortraitUpsideDown', 'LandscapeLeft', 'LandscapeRight']) {
        expect(ipad, contains('<string>UIInterfaceOrientation$o</string>'));
      }
    });
  });

  group('sharing codes as printable labels', () {
    final calls = <Map<Object?, Object?>>[];
    late Directory tmp;

    setUp(() {
      calls.clear();
      tmp = Directory.systemTemp.createTempSync('qr_share');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
        return tmp.path;
      });
      messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (call) async {
        calls.add(call.arguments as Map<Object?, Object?>);
        return 'dev.fluttercommunity.plus/share/unavailable';
      });
    });

    tearDown(() {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), null);
      messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), null);
      tmp.deleteSync(recursive: true);
    });

    void expectAnchored(Map<Object?, Object?> args) {
      expect(args['originWidth'], greaterThan(0), reason: 'no anchor: the sheet cannot open on an iPad');
      expect(args['originHeight'], greaterThan(0));
    }

    testWidgets('one label: the PNG and the link go out, anchored even without a button', (tester) async {
      await tester.runAsync(
        () => QrImageShare.share(const QrLabel(title: 'Bodies in Color', url: 'https://studio-3.co/p/1')),
      );
      final args = calls.single;
      final paths = (args['paths'] as List).cast<String>();
      expect(paths.single, endsWith('bodies-in-color-qr-label.png'));
      expect(File(paths.single).lengthSync(), greaterThan(0));
      expect((args['mimeTypes'] as List).single, 'image/png');
      expect(args['text'], 'Bodies in Color\nhttps://studio-3.co/p/1');
      expectAnchored(args);
    });

    testWidgets('a given anchor is kept', (tester) async {
      await tester.runAsync(
        () => QrImageShare.share(
          const QrLabel(title: 'A', url: 'https://studio-3.co/p/2'),
          origin: const Rect.fromLTWH(10, 20, 30, 40),
        ),
      );
      final args = calls.single;
      expect([args['originX'], args['originY'], args['originWidth'], args['originHeight']], [10, 20, 30, 40]);
    });

    testWidgets('Download all: every label, names kept apart, anchored', (tester) async {
      await tester.runAsync(
        () => QrImageShare.shareAll(const [
          QrLabel(title: 'Dusk', url: 'https://studio-3.co/p/1'),
          QrLabel(title: 'Dusk', url: 'https://studio-3.co/p/2'),
        ]),
      );
      final args = calls.single;
      final paths = (args['paths'] as List).cast<String>();
      expect(paths.map((p) => p.split(Platform.pathSeparator).last.split('/').last), ['dusk-qr-label.png', 'dusk-2-qr-label.png']);
      expect(args['text'], 'Dusk\nhttps://studio-3.co/p/1\n\nDusk\nhttps://studio-3.co/p/2');
      expectAnchored(args);
    });
  });

  // The name under the icon is the same on both phones (30 Nov 2026: Android showed "studio3").
  test('the app is called Studio3 under its icon on iPhone and Android', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(RegExp(r'<key>CFBundleDisplayName</key>\s*<string>([^<]*)</string>').firstMatch(plist)?.group(1), 'Studio3');
    expect(RegExp(r'<application[^>]*android:label="([^"]*)"').firstMatch(manifest)?.group(1), 'Studio3');
  });

  // Launch checklist 2.3: `applinks:studio-3.co` only opens the app when the site's
  // apple-app-site-association names this app (Team ID + bundle id), served as JSON. The site
  // is deployed from app/ (Vercel); app/dist and app/.dist are committed copies of it.
  group('studio-3.co app links file', () {
    final pbxproj = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final team = RegExp(r'DEVELOPMENT_TEAM = (\w+);').firstMatch(pbxproj)!.group(1);
    final bundle = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = (com\.studio3\.discover);').firstMatch(pbxproj)!.group(1);

    for (final dir in ['app/public', 'app/dist', 'app/.dist']) {
      test('$dir names the app by its Team ID', () {
        final aasa = File('$dir/.well-known/apple-app-site-association').readAsStringSync();
        final appIds = RegExp(r'"appIDs":\s*\[\s*"([^"]+)"').firstMatch(aasa)?.group(1);
        expect(appIds, '$team.$bundle');
      });
    }

    for (final config in ['app/vercel.json', 'app/vercel.static.json', 'app/dist/vercel.json', 'app/.dist/vercel.json']) {
      test('$config serves it as JSON', () {
        final text = File(config).readAsStringSync();
        expect(
          text,
          matches(RegExp(r'"source": "/\.well-known/apple-app-site-association",\s*"headers": \[\{ "key": "Content-Type", "value": "application/json" \}\]')),
        );
      });
    }
  });

  // Launch checklist 2.1 / guideline 1.5: App Store Connect's Support URL is
  // https://studio-3.co/support. The web app has no /support route, so without its own page
  // the site would answer 200 with the web app's home screen: a page with no way to reach us.
  group('studio-3.co support page', () {
    final page = File('app/public/support.html').readAsStringSync();

    test('gives the support and privacy emails, and links to the policy', () {
      expect(page, contains('<h1>Support</h1>'));
      expect(page, contains('href="mailto:support@studio-3.co"'));
      expect(page, contains('href="mailto:privacy@studio-3.co"'));
      expect(page, contains('href="https://studio-3.co/privacy"'));
      expect(page, contains('href="https://studio-3.co/delete-account"'));
    });

    test('names the app\'s real menu items', () {
      for (final label in ['Settings → Help', 'Forgot password?', 'Report', 'Block', 'Settings → Blocked accounts', 'Settings → Account → Deactivate or delete account']) {
        expect(page, contains(label), reason: label);
      }
      final settings = File('lib/screens/profile_settings_page.dart').readAsStringSync();
      expect(settings, contains("label: 'Help'"));
      final account = File('lib/screens/account_settings_page.dart').readAsStringSync();
      expect(account, contains("label: 'Deactivate or delete account'"));
    });

    test('the deploy copies match', () {
      for (final dir in ['app/dist', 'app/.dist']) {
        expect(File('$dir/support.html').readAsStringSync(), page, reason: dir);
      }
    });

    for (final config in ['app/vercel.json', 'app/vercel.static.json', 'app/dist/vercel.json', 'app/.dist/vercel.json']) {
      test('$config serves /support, before the web app catch-all', () {
        final text = File(config).readAsStringSync();
        final rule = text.indexOf('{ "source": "/support", "destination": "/support.html" }');
        expect(rule, isNonNegative);
        expect(rule, lessThan(text.indexOf('{ "source": "/:path*", "destination": "/index.html" }')));
      });
    }
  });
}
