import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/image_sizes.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/widgets/sized_network_image.dart';
import 'package:studio3/widgets/studio/studio.dart';

/// The app's half of BACKEND_CHANGES B40 (testing fix #5): grids and feeds draw a photo from
/// the server's 480 or 1080 wide copy when one fits, instead of downloading the original.
const _photo = 'https://cdn.test/pieces/p1/photo.jpg';
const _small = 'https://cdn.test/pieces/p1/photo@480-1a2b3c4d.jpg';
const _large = 'https://cdn.test/pieces/p1/photo@1080-1a2b3c4d.jpg';
const _sizes = {
  _photo: {'480': _small, '1080': _large},
};

class _Server implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(
      jsonEncode({
        'success': true,
        'data': {'id': 'p1', 'mediaUrl': _photo},
        'imageSizes': _sizes,
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Widget _app(Widget child, {double dpr = 3}) => MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(size: const Size(390, 844), devicePixelRatio: dpr),
        child: Scaffold(body: Center(child: child)),
      ),
    );

String _drawnUrl(WidgetTester tester) => tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).imageUrl;

void main() {
  setUp(() => ImageSizes.instance.debugClear());

  group('picking a copy', () {
    test('the smallest copy at least as wide as the decode width', () {
      ImageSizes.instance.absorb(_sizes);
      final s = ImageSizes.instance;
      expect(s.forWidth(_photo, 84), _small, reason: 'an avatar');
      expect(s.forWidth(_photo, 480), _small);
      expect(s.forWidth(_photo, 528), _small, reason: 'within 10 %');
      expect(s.forWidth(_photo, 585), _large, reason: 'a half-width tile on a 3× phone');
      expect(s.forWidth(_photo, 1170), _large, reason: 'a full-width card on a 3× phone, within 10 %');
      expect(s.forWidth(_photo, 1290), _photo, reason: 'wider than any copy: the original');
    });

    test('a photo with no copies (still being made, small, an older server) stays the original', () {
      expect(ImageSizes.instance.forWidth(_photo, 300), _photo);
      // An 800 wide original gets the 480 copy only.
      ImageSizes.instance.absorb({
        _photo: {'480': _small},
      });
      expect(ImageSizes.instance.forWidth(_photo, 300), _small);
      expect(ImageSizes.instance.forWidth(_photo, 700), _photo);
    });

    test('anything not shaped like the map is ignored', () {
      for (final junk in [null, 'x', 3, [], {'': {'480': _small}}, {_photo: 'x'}, {_photo: {'wide': _small}}, {_photo: {'480': ''}}]) {
        ImageSizes.instance.absorb(junk);
      }
      expect(ImageSizes.instance.length, 0);
    });

    test('remembers the newest photos only', () {
      for (var i = 0; i < ImageSizes.maxEntries + 10; i++) {
        ImageSizes.instance.absorb({
          'https://cdn.test/$i.jpg': {'480': 'https://cdn.test/$i@480.jpg'},
        });
      }
      expect(ImageSizes.instance.length, ImageSizes.maxEntries);
      expect(ImageSizes.instance.forWidth('https://cdn.test/0.jpg', 100), 'https://cdn.test/0.jpg');
      final last = ImageSizes.maxEntries + 9;
      expect(ImageSizes.instance.forWidth('https://cdn.test/$last.jpg', 100), 'https://cdn.test/$last@480.jpg');
    });
  });

  group('where the copies come from', () {
    setUpAll(() async {
      dotenv.loadFromString(envString: '', isOptional: true);
      final tmp = Directory.systemTemp.createTempSync('image_sizes');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tmp.path,
      );
      await CacheService.instance.init();
    });

    test('every API response', () async {
      ApiClient.instance.debugUseAdapter(_Server());
      await ApiClient.instance.get('/api/pieces/p1');
      expect(ImageSizes.instance.forWidth(_photo, 300), _small);
    });

    test('a response kept on the phone, so a feed painted from the cache on launch has them', () async {
      await CacheService.instance.write('image_sizes_test', {
        'success': true,
        'data': {'id': 'p1', 'mediaUrl': _photo},
        'imageSizes': _sizes,
      });
      ImageSizes.instance.debugClear(); // as after a restart
      CacheService.instance.peekCache<Object?>(key: 'image_sizes_test', parse: (json) => json['data']);
      expect(ImageSizes.instance.forWidth(_photo, 300), _small);
      await CacheService.instance.invalidate('image_sizes_test');
    });
  });

  group('what draws them', () {
    testWidgets('a grid tile draws the copy for its width, decoded at that width', (tester) async {
      ImageSizes.instance.absorb(_sizes);
      await tester.pumpWidget(_app(const SizedBox(width: 120, child: SizedNetworkImage(url: _photo))));
      expect(_drawnUrl(tester), _small, reason: '120 × 3 = 360 px');
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).memCacheWidth, 360);
      await tester.pumpWidget(_app(const SizedBox(width: 390, child: SizedNetworkImage(url: _photo))));
      expect(_drawnUrl(tester), _large, reason: '1170 px');
    });

    testWidgets('a photo fetched ahead is the same file the tile draws', (tester) async {
      ImageSizes.instance.absorb(_sizes);
      final provider = SizedNetworkImage.providerFor(_photo, 360) as ResizeImage;
      expect((provider.imageProvider as CachedNetworkImageProvider).url, _small);
    });

    testWidgets('avatars draw the small copy, decoded at their size', (tester) async {
      ImageSizes.instance.absorb(_sizes);
      await tester.pumpWidget(_app(const StudioAvatar(url: _photo, size: 40)));
      expect(_drawnUrl(tester), _small);
      expect(tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage)).memCacheWidth, 120);
    });

    testWidgets('without copies the original is drawn', (tester) async {
      await tester.pumpWidget(_app(const SizedBox(width: 120, child: SizedNetworkImage(url: _photo))));
      expect(_drawnUrl(tester), _photo);
    });
  });
}
