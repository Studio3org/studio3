import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/user_service.dart';

/// The profile page was slow to show an edit: a save dropped the cached profile, so the page
/// went on showing the old one until another `GET /api/user/me` came back. The profile a save
/// sends back is now the cached one (UserService `_keepAsMe`).
class _Server implements HttpClientAdapter {
  final requests = <String>[];
  var name = 'Amara Osei';
  var cover = 'https://media.example.com/amara/cover/banner-000000000000.png?v=1';

  Map<String, dynamic> _me({bool withUpcoming = false}) => {
    'id': 'u1',
    'username': 'amara',
    'name': name,
    'bio': 'Painter',
    'coverPhotoUrl': cover,
    if (withUpcoming) 'upcomingEvent': {'id': 'ev1', 'title': 'Open studio'},
  };

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    requests.add('${options.method} ${options.uri.path}');
    Map<String, dynamic> data;
    switch ('${options.method} ${options.uri.path}') {
      case 'GET /api/user/me':
        data = _me(withUpcoming: true);
      case 'PATCH /api/user/me':
        name = (options.data as Map)['name'] as String? ?? name;
        data = _me(); // a save's reply has no Upcoming show card
      case 'POST /api/user/me/onboarding/photos':
        cover = (options.data as Map)['coverPhotoUrl'] as String? ?? cover;
        data = _me();
      default:
        data = {};
    }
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
  late _Server server;

  setUpAll(() async {
    dotenv.loadFromString(envString: '', isOptional: true);
    final tmp = Directory.systemTemp.createTempSync('profile_refresh');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    await CacheService.instance.init();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await CacheService.instance.invalidate('user.me');
    server = _Server();
    ApiClient.instance.debugUseAdapter(server);
    AuthSession.instance.accessToken = 'token';
  });

  test('after Edit profile saves, the profile shows the change with no reload', () async {
    final before = await UserService.instance.getMeCached();
    expect(before.name, 'Amara Osei');
    expect(server.requests, ['GET /api/user/me']);

    await UserService.instance.updateMe(name: 'Amara O.');
    server.requests.clear();

    // What the profile page reads when Edit profile closes.
    final after = await UserService.instance.getMeCached();
    expect(after.name, 'Amara O.');
    expect(server.requests, isEmpty, reason: 'from the save itself, no GET to wait for');
    expect(UserService.instance.peekMeCached()!.name, 'Amara O.', reason: 'Settings and Edit profile paint it too');

    // The save's reply is kept as it came: nothing is carried over from before (the Upcoming
    // show card it used to keep is gone from the app, testing fix #25).
    final raw = CacheService.instance.peekCache<Map<String, dynamic>>(
      key: 'user.me',
      parse: (json) => json['data'] as Map<String, dynamic>,
    )!;
    expect(raw.containsKey('upcomingEvent'), isFalse);
    expect(raw['name'], 'Amara O.');
  });

  test('photos added in sign up show on the profile at once too', () async {
    expect((await UserService.instance.getMeCached()).coverPhotoUrl, contains('banner-000000000000'));
    await UserService.instance.setOnboardingPhotos(
      coverPhotoUrl: 'https://media.example.com/amara/cover/banner-0123456789ab.png?v=1',
    );
    server.requests.clear();
    final after = await UserService.instance.getMeCached();
    expect(after.coverPhotoUrl, endsWith('banner-0123456789ab.png?v=1'));
    expect(server.requests, isEmpty);
  });
}
