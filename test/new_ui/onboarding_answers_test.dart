import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/screens/onboarding/onboarding_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/user_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// Testing fixes #14 (no taste step) and #15 (several answers to "What brings you"), and how
/// sign up still finishes on a server that has not taken BACKEND_CHANGES B43 / B44 yet.
class _Server implements HttpClientAdapter {
  final requests = <({String method, String path, Object? body})>[];

  /// A server from before B43: finishing needs a saved taste.
  var needsTaste = false;
  var tasteSaved = false;

  List<Object?> bodies(String method, String path) => [
    for (final r in requests)
      if (r.method == method && r.path == path) r.body,
  ];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, body: options.data));
    var status = 200;
    Object json = {
      'success': true,
      'data': {'id': 'u1', 'username': 'amara', 'name': 'Amara Osei'},
    };
    switch ('${options.method} $path') {
      case 'PATCH /api/user/me':
        if ((options.data as Map).containsKey('mediums')) tasteSaved = true;
      case 'POST /api/user/me/onboarding/complete':
        if (needsTaste && !tasteSaved) {
          status = 400;
          json = {'success': false, 'message': 'Set your preferences before completing onboarding.'};
        }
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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

Finder _button(String label) => find.byWidgetPredicate((w) => w is StudioButton && w.label == label);

void main() {
  late _Server server;

  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.accessToken = 'token';
    AuthSession.instance.user = const AuthUser(email: 'amara@studio.test', name: 'Amara Osei', username: 'amara');
  });

  tearDown(() {
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
  });

  Future<void> open(WidgetTester tester, {int step = 0}) async {
    setBoardViewport(tester, height: 900);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        initialRoute: '/onboarding',
        routes: {
          '/': (_) => const Scaffold(body: Text('Home')),
          '/onboarding': (_) => OnboardingPage(initialStep: step),
        },
      ),
    );
    await tester.pump();
  }

  test('the main role: artist wins, then collector, else enthusiast', () {
    expect(UserService.mainRole(['collector', 'artist']), 'artist');
    expect(UserService.mainRole(['enthusiast', 'collector']), 'collector');
    expect(UserService.mainRole(['enthusiast']), 'enthusiast');
    expect(UserService.mainRole(const []), 'enthusiast', reason: 'Skip for now');
  });

  testWidgets('Skip for now saves the neutral role with no answers, then the photo', (tester) async {
    await open(tester);
    await _tap(tester, find.text('Skip for now'));
    expect(server.bodies('PATCH', '/api/user/me/role').single, {'role': 'enthusiast', 'roles': <String>[]});
    expect(find.text('Add a photo'), findsWidgets, reason: 'the taste step is gone');
    expect(find.text('Your taste'), findsNothing);
  });

  testWidgets('Exploring and events picked, then dropped, is not sent', (tester) async {
    await open(tester);
    await _tap(tester, find.text('Exploring and events'));
    await _tap(tester, find.text('Collecting art'));
    await _tap(tester, find.text('Exploring and events'));
    await _tap(tester, _button('Continue'));
    expect(server.bodies('PATCH', '/api/user/me/role').single, {
      'role': 'collector',
      'roles': ['collector'],
    });
    expect(AuthSession.instance.user!.role, 'collector');
  });

  testWidgets('Finish on a server that still wants a taste saves an empty one and finishes', (tester) async {
    server.needsTaste = true;
    await open(tester, step: 1);
    await _tap(tester, _button('Finish'));
    expect(server.bodies('POST', '/api/user/me/onboarding/complete'), hasLength(2));
    expect(server.bodies('PATCH', '/api/user/me').single, {'mediums': <String>[]});
    expect(AuthSession.instance.user!.onboardingComplete, isTrue);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Set your preferences before completing onboarding.'), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // the welcome toast
  });

  testWidgets('Finish on an up-to-date server finishes at once and saves no taste', (tester) async {
    await open(tester, step: 1);
    await _tap(tester, _button('Finish'));
    expect(server.bodies('POST', '/api/user/me/onboarding/complete'), hasLength(1));
    expect(server.bodies('PATCH', '/api/user/me'), isEmpty);
    expect(find.text('Home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
