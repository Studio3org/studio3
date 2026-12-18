import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/models/chat_message.dart';
import 'package:studio3/models/user_profile.dart';
import 'package:studio3/screens/delete_account_page.dart';
import 'package:studio3/screens/keep_account_page.dart';
import 'package:studio3/screens/login_password_page.dart';
import 'package:studio3/services/account_return.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/api_exception.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/utils/app_clock.dart';
import 'package:studio3/widgets/studio/studio.dart';
import 'package:studio3/widgets/welcome_back.dart';

import 'golden_harness.dart';

/// Deactivate or delete, Keep account, Welcome back and the seller questions, and a chat with
/// someone who left (the deactivate/delete plan, 18 Dec 2026), against a fake server.

class _Fake implements HttpClientAdapter {
  final requests = <({String method, String path, Object? body})>[];

  /// Login answers "waiting to be deleted".
  var pendingDeletion = false;

  /// Putting pieces back on sale is refused (payouts not set up).
  var payoutsMissing = false;

  Iterable<({String method, String path, Object? body})> to(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path);

  static Map<String, dynamic> _session({String? restored}) => {
    'success': true,
    'data': {
      'accessToken': 'token',
      'user': {'username': 'jordanlee', 'name': 'Jordan Lee', 'email': 'jordan@email.com', 'onboardingComplete': true},
      'accountRestored': ?restored,
    },
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, body: options.data));
    Object json = {'success': true, 'data': {}};
    var status = 200;
    switch ('${options.method} $path') {
      case 'POST /api/auth/login':
        if (pendingDeletion) {
          status = 403;
          json = {
            'success': false,
            'message': 'This account is set to be deleted.',
            'data': {'restoreToken': 'grant-1', 'deletionScheduledFor': '2027-01-17T12:00:00Z'},
          };
        } else {
          json = _session();
        }
      case 'POST /api/auth/restore-account':
        json = _session(restored: 'deletion_scheduled');
      case 'GET /api/user/me/seller-return':
        json = {
          'success': true,
          'data': {
            'pending': true,
            'pieces': [
              {'id': 'p1', 'title': 'Bodies in Color', 'mediaUrl': ''},
              {'id': 'p2', 'title': 'Salt Flats', 'mediaUrl': ''},
            ],
            'auctions': 1,
          },
        };
      case 'POST /api/user/me/seller-return':
        final body = options.data as Map;
        if (payoutsMissing && body['relist'] == true) {
          status = 403;
          json = {'success': false, 'message': 'Finish payout setup before putting pieces back on sale.'};
        } else {
          json = {
            'success': true,
            'data': {'relisted': body['relist'] == true ? 2 : 0, 'sellerEnabled': body['keepSelling']},
          };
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

late _Fake _server;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 350));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first, warnIfMissed: false);
  await _settle(tester);
}

Finder _button(String label) => find.widgetWithText(StudioButton, label);

Widget _app(Widget home) => MaterialApp(
  initialRoute: '/start',
  routes: {
    '/': (_) => const Scaffold(body: Text('Home')),
    '/start': (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: home,
    ),
    '/login': (_) => const Scaffold(body: Text('Sign-in page')),
    '/onboarding': (_) => const Scaffold(body: Text('Onboarding')),
  },
);

final _files = Directory.systemTemp.createTempSync('studio3_account_leave');

void main() {
  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => _files.path,
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _server = _Fake();
    ApiClient.instance.debugUseAdapter(_server);
    await CacheService.instance.clearAll();
    AccountReturn.instance.reset();
    appNow = () => DateTime(2026, 12, 18, 10);
  });
  tearDown(() async {
    appNow = DateTime.now;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    AccountReturn.instance.reset();
    await CacheService.instance.clearAll();
  });

  void signIn() {
    AuthSession.instance.accessToken = 'token';
    AuthSession.instance.user = const AuthUser(username: 'jordanlee', name: 'Jordan Lee', email: 'jordan@email.com', onboardingComplete: true);
  }

  group('Deactivate or delete', () {
    testWidgets('both offered; the delete date is 30 days on', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(const DeleteAccountPage(debugCheck: DeletionCheck(canDelete: true))));
      await tester.pump();
      expect(find.text('Deactivate or delete'), findsOneWidget);
      expect(tester.widget<StudioButton>(_button('Deactivate account')).onPressed, isNotNull);
      expect(tester.widget<StudioButton>(_button('Delete account')).onPressed, isNotNull);
      expect(find.textContaining('deletes it for good on 17 January 2027'), findsOneWidget);
    });

    testWidgets('deactivated this week: Deactivate off with the date, Delete still on', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(DeleteAccountPage(
        debugCheck: DeletionCheck(canDelete: true, canDeactivate: false, canDeactivateAt: DateTime(2026, 12, 22)),
      )));
      await tester.pump();
      expect(find.text('You can deactivate again on 22 December 2026.'), findsOneWidget);
      expect(tester.widget<StudioButton>(_button('Deactivate account')).onPressed, isNull);
      expect(tester.widget<StudioButton>(_button('Delete account')).onPressed, isNotNull);
    });

    testWidgets('deactivate asks only for the password and an optional reason, then signs out', (tester) async {
      signIn();
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(const DeleteAccountPage(debugCheck: DeletionCheck(canDelete: true))));
      await tester.pump();
      await _tap(tester, _button('Deactivate account'));
      expect(find.text('Deactivate your account?'), findsOneWidget);
      expect(find.text('Type DELETE'), findsNothing);
      final confirm = _button('Deactivate account').last;
      expect(tester.widget<StudioButton>(confirm).onPressed, isNull);
      await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'secret');
      await _tap(tester, find.widgetWithText(StudioChip, 'Privacy'));
      await _tap(tester, _button('Deactivate account').last);
      expect(_server.to('POST', '/api/user/me/deactivate').single.body, {'password': 'secret', 'reason': 'privacy'});
      expect(_server.to('POST', '/api/user/me/delete'), isEmpty);
      expect(find.text('Sign-in page'), findsOneWidget);
      expect(AuthSession.instance.isLoggedIn, isFalse);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  group('Keep account', () {
    testWidgets('a login to an account waiting to be deleted opens Keep account; keeping it signs in', (
      tester,
    ) async {
      _server.pendingDeletion = true;
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(const LoginPasswordPage(email: 'jordan@email.com', accountKnown: true)));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'secret');
      await _tap(tester, _button('Log in'));
      expect(find.byType(KeepAccountPage), findsOneWidget);
      expect(find.textContaining('Your account will be deleted on 17 January 2027.'), findsOneWidget);
      expect(AuthSession.instance.isLoggedIn, isFalse);

      await _tap(tester, _button('Keep account'));
      expect(_server.to('POST', '/api/auth/restore-account').single.body, {'restoreToken': 'grant-1'});
      expect(AuthSession.instance.isLoggedIn, isTrue);
      expect(find.text('Home'), findsOneWidget);
      expect(AccountReturn.instance.restoredFrom, 'deletion_scheduled');
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('Log out goes back and signs nobody in', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(Builder(
        builder: (context) => TextButton(
          onPressed: () => openKeepAccountIfPending(
            context,
            const AccountPendingDeletion(message: 'm', restoreToken: 'grant-1'),
          ),
          child: const Text('open'),
        ),
      )));
      await _tap(tester, find.text('open'));
      expect(find.text('Your account is set to be deleted. Keep it to cancel the deletion and log in.'), findsOneWidget);
      await _tap(tester, _button('Log out'));
      expect(find.byType(KeepAccountPage), findsNothing);
      expect(_server.to('POST', '/api/auth/restore-account'), isEmpty);
    });
  });

  group('Welcome back', () {
    Widget host() => _app(Builder(
      builder: (context) => TextButton(onPressed: () => showWelcomeBack(context), child: const Text('home')),
    ));

    void note({Map<String, dynamic>? sellerReturn}) => AccountReturn.instance.noteSignIn({
      'accountRestored': 'deactivated',
      'user': {'sellerReturn': ?sellerReturn},
    });

    testWidgets('only "Welcome back" for someone who sold nothing, and only once', (tester) async {
      signIn();
      note();
      await tester.pumpWidget(host());
      await _tap(tester, find.text('home'));
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Keep selling on Studio 3?'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await _tap(tester, find.text('home'));
      expect(find.text('Welcome back'), findsNothing);
      expect(_server.requests, isEmpty);
    });

    testWidgets('a seller: keep selling, sees the pieces, puts them back on sale', (tester) async {
      signIn();
      setBoardViewport(tester, height: 1400);
      note(sellerReturn: {'pieces': 2, 'auctions': 1});
      await tester.pumpWidget(host());
      await _tap(tester, find.text('home'));
      expect(find.text('Keep selling on Studio 3?'), findsOneWidget);
      await _tap(tester, _button('Yes, keep selling'));
      expect(find.text('Put these back on sale?'), findsOneWidget);
      expect(find.text('Bodies in Color'), findsOneWidget);
      expect(find.text('Salt Flats'), findsOneWidget);
      expect(find.textContaining('Your auction ended while you were away.'), findsOneWidget);
      await _tap(tester, _button('Put back on sale'));
      expect(_server.to('POST', '/api/user/me/seller-return').single.body, {'keepSelling': true, 'relist': true});
      expect(find.text('2 pieces are back on sale'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('a seller: Not now turns selling off', (tester) async {
      signIn();
      setBoardViewport(tester, height: 1400);
      note(sellerReturn: {'pieces': 2, 'auctions': 0});
      await tester.pumpWidget(host());
      await _tap(tester, find.text('home'));
      await _tap(tester, _button('Not now'));
      expect(_server.to('POST', '/api/user/me/seller-return').single.body, {'keepSelling': false, 'relist': false});
      expect(_server.to('GET', '/api/user/me/seller-return'), isEmpty);
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('payouts not set up: says so, keeps selling on, pieces stay off sale', (tester) async {
      signIn();
      _server.payoutsMissing = true;
      setBoardViewport(tester, height: 1400);
      note(sellerReturn: {'pieces': 2, 'auctions': 0});
      await tester.pumpWidget(host());
      await _tap(tester, find.text('home'));
      await _tap(tester, _button('Yes, keep selling'));
      await _tap(tester, _button('Put back on sale'));
      expect(find.text('Finish payout setup before putting pieces back on sale.'), findsOneWidget);
      expect(_server.to('POST', '/api/user/me/seller-return').map((r) => r.body), [
        {'keepSelling': true, 'relist': true},
        {'keepSelling': true, 'relist': false},
      ]);
      await tester.pump(const Duration(seconds: 4));
    });
  });

  test('a chat with someone who left: canMessage false; missing means true (older servers)', () {
    expect(ChatThread.fromJson({'id': 'c1', 'otherParty': {'name': 'Studio 3 user', 'canMessage': false}}).canMessage, isFalse);
    expect(ChatThread.fromJson({'id': 'c1', 'otherParty': {'name': 'Amara'}}).canMessage, isTrue);
  });

  test('AccountPendingDeletion only from a 403 that carries a restore token', () {
    final pending = AccountPendingDeletion.from(
      _apiError(403, {'restoreToken': 'g', 'deletionScheduledFor': '2027-01-17T12:00:00Z'}),
    );
    expect(pending?.restoreToken, 'g');
    expect(pending?.deletionDate, isNotNull);
    expect(AccountPendingDeletion.from(_apiError(403, null)), isNull);
    expect(AccountPendingDeletion.from(_apiError(401, {'restoreToken': 'g'})), isNull);
  });
}

ApiException _apiError(int status, Map<String, dynamic>? data) =>
    ApiException('m', statusCode: status, data: data);
