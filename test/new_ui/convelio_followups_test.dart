import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/address.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/models/order.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/shipping_quote.dart';
import 'package:studio3/screens/order_detail_page.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/app_clock.dart';
import 'package:studio3/utils/profile_photo_upload.dart' show debugSkipDiskCache;
import 'package:studio3/widgets/orders/report_issue_sheet.dart';
import 'package:studio3/widgets/piece_detail/collect_shipping_method_sheet.dart';
import 'package:studio3/widgets/piece_detail/collected_bar.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'golden_harness.dart';

/// Convelio follow-ups (FRONTEND_HANDOFF, 11 Dec): each speed's transit from the server (or
/// Convelio's figures), the estimated arrival, the 48-hour damage notice, and Report an issue
/// with what happened and photos. Against a fake server.

typedef _Req = ({String method, String path, Object? body});

class _Fake implements HttpClientAdapter {
  final requests = <_Req>[];
  final routes = <String, (int, Object)>{};

  void on(String key, Object data, {int status = 200}) =>
      routes[key] = (status, status < 300 ? {'success': true, 'data': data} : data);

  Iterable<_Req> to(String method, String path) => requests.where((r) => r.method == method && r.path == path);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, body: options.data));
    final answer = routes['${options.method} $path'];
    var (status, json) = answer ??
        (options.method == 'GET'
            ? (200, <String, Object?>{'success': true, 'data': {'items': <Object>[], 'nextCursor': null}})
            : (404, <String, Object?>{'success': false, 'message': 'no route'}));
    return ResponseBody.fromString(jsonEncode(json), status, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

late _Fake _server;

const _address = Address(
  id: 'a1',
  firstName: 'Jordan',
  lastName: 'Lee',
  phone: '2145550100',
  line1: '1 Main St',
  city: 'Dallas',
  state: 'TX',
  zip: '75201',
  isDefault: true,
);

/// Fixed "now" for the 48-hour lines.
final _now = DateTime(2026, 12, 21, 12);

Map<String, dynamic> _quote({String speed = 'regular_speed', Map<String, dynamic>? transit}) => {
      'id': 'q1',
      'status': 'created',
      'pending': false,
      'speed': speed,
      'deliveryType': 'curbside',
      'insurance': true,
      'shippingCents': 34000,
      'insuranceCents': 2500,
      'totalShippingCents': 36500,
      'currency': 'USD',
      'transit': ?transit,
    };

Map<String, dynamic> _options({Map<String, dynamic>? transit}) => {
      'methods': <Object>[],
      'live': true,
      'speeds': ['regular_speed', 'express'],
      'deliveryTypes': ['curbside', 'white_glove'],
      'insuranceDefault': true,
      'transit': ?transit,
      if (transit != null) 'quoteValidHours': 168,
    };

Map<String, dynamic> _shipment({DateTime? deliveredAt}) => {
      'provider': 'convelio',
      'status': deliveredAt == null ? 'in_transit' : 'delivered',
      'courier': 'Convelio',
      'trackingNumber': 'CVO-123',
      'reference': 'CVO-123',
      'steps': [
        {'key': 'booked', 'done': true},
        {'key': 'picked_up', 'done': true},
        {'key': 'in_transit', 'done': true},
        {'key': 'out_for_delivery', 'done': deliveredAt != null},
        {'key': 'delivered', 'done': deliveredAt != null},
      ],
      if (deliveredAt != null) 'deliveredAt': deliveredAt.toIso8601String(),
    };

Map<String, dynamic> _orderJson(String status, {Map<String, dynamic>? shipment, Map<String, dynamic>? dispute}) => {
      'id': 'o1',
      'status': status,
      'artworkCents': 350000,
      'shippingCents': 36500,
      'taxCents': 0,
      'totalCents': 386500,
      'items': [
        {'pieceId': 'p1', 'priceCents': 350000, 'quantity': 1},
      ],
      'shipment': ?shipment,
      'dispute': ?dispute,
    };

const _estimate = {'from': '2026-12-29', 'to': '2027-01-12', 'estimate': true, 'speed': 'regular_speed', 'transit': '15–25 business days'};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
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
StudioButton _buttonWidget(WidgetTester tester, String label) => tester.widget<StudioButton>(_button(label).last);

Widget _app(Widget home) => MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: home,
        ),
      ),
    );

class _Runner extends StatelessWidget {
  const _Runner(this.open);

  final Future<void> Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: TextButton(onPressed: () => open(context), child: const Text('open'))));
}

final _files = Directory.systemTemp.createTempSync('studio3_convelio_followups');

/// A real 1×1 PNG, so the thumbnail decodes.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

XFile _photo(String name) {
  final file = File('${_files.path}/$name.png')..writeAsBytesSync(_png);
  return XFile(file.path);
}

const _photoUrl = 'https://cdn.example.test/u/jordanlee/disputes/1.png';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    debugSkipDiskCache = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => _files.path,
    );
  });

  setUp(() {
    _server = _Fake();
    ApiClient.instance.debugUseAdapter(_server);
    AuthSession.instance.accessToken = 'token';
    AuthSession.instance.user = const AuthUser(
      username: 'jordanlee',
      name: 'Jordan Lee',
      email: 'jordan@email.com',
      onboardingComplete: true,
    );
    appNow = () => _now;
  });

  tearDown(() async {
    appNow = DateTime.now;
    debugPickDisputePhotos = null;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    CollectShippingMethodSheet.pendingQuoteAddresses.clear();
    await CacheService.instance.clearAll();
  });

  group('transit', () {
    test('options and quotes read the server transit; an older server gets Convelio\'s figures', () {
      final options = ShippingOptions.fromJson(_options(transit: {
        'regular_speed': {'label': '16–26 business days', 'minBusinessDays': 16, 'maxBusinessDays': 26},
        'express': {'label': '9–11 business days', 'minBusinessDays': 9, 'maxBusinessDays': 11},
      }));
      expect(options.transitFor('regular_speed')!.label, '16–26 business days');
      expect(options.transitFor('express')!.maxBusinessDays, 11);
      expect(options.quoteValidHours, 168);

      final old = ShippingOptions.fromJson(_options());
      expect(old.transit, isEmpty);
      expect(old.quoteValidHours, isNull);
      expect(old.transitFor('regular_speed')!.label, '15–25 business days');
      expect(old.transitFor('express')!.label, '10–12 business days');

      final quote = ShippingQuote.fromJson(_quote(transit: {'label': '15–25 business days', 'minBusinessDays': 15, 'maxBusinessDays': 25}));
      expect(quote.transit!.minBusinessDays, 15);
      expect(ShippingQuote.fromJson(_quote(speed: 'express')).transit, isNull);
      expect(ShippingQuote.fromJson(_quote(speed: 'express')).transitOrFallback!.label, '10–12 business days');

      // The flat tiers use the same figures.
      expect(ShippingMethodQuote.fromJson({'id': 'standard', 'cents': 1}).duration, '15–25 business days');
      expect(ShippingMethodQuote.fromJson({'id': 'express', 'cents': 1}).duration, '10–12 business days');
    });

    test('no 4–6 / 2–3 business-day labels are left in the app', () {
      final legacy = RegExp(r'(4\s*[-–]\s*6|2\s*[-–]\s*3)\s*business', caseSensitive: false);
      final hits = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (legacy.hasMatch(lines[i])) hits.add('${entity.path}:${i + 1}');
        }
      }
      expect(hits, isEmpty);
    });

    Future<void> openSheet(WidgetTester tester) async {
      setBoardViewport(tester, height: 1100);
      await tester.pumpWidget(_app(_Runner(
        (context) => CollectShippingMethodSheet.show(context, pieceId: 'p1', address: _address),
      )));
      await _tap(tester, find.text('open'));
    }

    testWidgets('the speed rows show the server labels; Express adds the price line', (tester) async {
      _server.on('GET /api/pieces/p1/shipping-quote', _options(transit: {
        'regular_speed': {'label': '16–26 business days', 'minBusinessDays': 16, 'maxBusinessDays': 26},
        'express': {'label': '9–11 business days', 'minBusinessDays': 9, 'maxBusinessDays': 11},
      }));
      _server.on('POST /api/pieces/p1/shipping-quotes', _quote(), status: 201);
      await openSheet(tester);
      expect(find.text('16–26 business days'), findsOneWidget);
      expect(find.text('9–11 business days · Faster, for a higher price'), findsOneWidget);
    });

    testWidgets("the quote's own transit wins for its speed", (tester) async {
      _server.on('GET /api/pieces/p1/shipping-quote', _options());
      _server.on(
        'POST /api/pieces/p1/shipping-quotes',
        _quote(transit: {'label': '14–20 business days', 'minBusinessDays': 14, 'maxBusinessDays': 20}),
        status: 201,
      );
      await openSheet(tester);
      expect(find.text('14–20 business days'), findsOneWidget);
    });

    testWidgets('an older server: Convelio\'s figures', (tester) async {
      _server.on('GET /api/pieces/p1/shipping-quote', _options());
      _server.on('POST /api/pieces/p1/shipping-quotes', _quote(), status: 201);
      await openSheet(tester);
      expect(find.text('15–25 business days'), findsOneWidget);
      expect(find.text('10–12 business days · Faster, for a higher price'), findsOneWidget);
    });
  });

  group('arrival', () {
    test('viewerOrder carries the window through the cache and onto the order', () {
      final piece = PieceSummary.fromJson({
        'id': 'p1',
        'title': 'T',
        'viewerOrder': {'id': 'o1', 'side': 'buyer', 'status': 'shipped', 'shipment': _shipment(), 'arrivalWindow': _estimate},
      });
      final again = PieceSummary.fromJson(piece.toJson());
      final window = again.viewerOrder!.toOrder().arrivalWindow!;
      expect(window.from, DateTime(2026, 12, 29));
      expect(window.to, DateTime(2027, 1, 12));
      expect(window.estimate, isTrue);
      expect(window.transit, '15–25 business days');
      expect(PieceDelivery.arrivalRange(window), 'Dec 29–Jan 12');
      expect(
        PieceDelivery.arrivalRange(ArrivalWindow(from: DateTime(2026, 12, 15), to: DateTime(2026, 12, 23))),
        'Dec 15–23',
      );
      // Not booked yet (or an older server): none.
      expect(PieceViewerOrder.maybeFrom({'id': 'o1', 'arrivalWindow': null})!.arrivalWindow, isNull);
    });

    test("the collector's card: the estimate on the way, the date once delivered", () {
      final moving = PieceViewerOrder.maybeFrom(
        {'id': 'o1', 'side': 'buyer', 'status': 'shipped', 'shipment': _shipment(), 'arrivalWindow': _estimate},
      )!.toOrder();
      final card = PieceDelivery.fromOrder(moving, forArtist: false, artistName: 'Amara Osei')!;
      expect(card.arrival, 'Estimated arrival: Dec 29–Jan 12');
      expect(card.detail, startsWith('Estimated arrival: Dec 29–Jan 12. '));

      final delivered = PieceViewerOrder.maybeFrom({
        'id': 'o1',
        'side': 'buyer',
        'status': 'awaiting_confirmation',
        'shipment': _shipment(deliveredAt: DateTime(2026, 12, 20, 9)),
        'arrivalWindow': {'from': '2026-12-20', 'to': '2026-12-20', 'estimate': false},
      })!.toOrder();
      final done = PieceDelivery.fromOrder(delivered, forArtist: false, artistName: 'Amara Osei')!;
      expect(done.title, 'Delivered Dec 20');
      expect(done.arrival, isNull);
    });

    testWidgets('order detail: Estimated arrival from the piece page', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(OrderDetailPage(
        orderId: 'o1',
        arrivalWindow: ArrivalWindow.maybeFrom(_estimate),
        debugOrder: Order.fromJson(_orderJson('shipped', shipment: _shipment())),
      )));
      await tester.pump();
      expect(find.text('Estimated arrival: Dec 29–Jan 12'), findsOneWidget);
    });

    testWidgets('order detail opened from Purchases asks the piece for the window', (tester) async {
      setBoardViewport(tester, height: 1400);
      _server.on('GET /api/orders/o1', _orderJson('shipped', shipment: _shipment()));
      _server.on('GET /api/pieces/p1', {
        'id': 'p1',
        'title': 'T',
        'viewerOrder': {'id': 'o1', 'side': 'buyer', 'status': 'shipped', 'shipment': _shipment(), 'arrivalWindow': _estimate},
      });
      await tester.pumpWidget(_app(const OrderDetailPage(orderId: 'o1')));
      await _settle(tester);
      expect(_server.to('GET', '/api/pieces/p1'), hasLength(1));
      expect(find.text('Estimated arrival: Dec 29–Jan 12'), findsOneWidget);
    });

    testWidgets('delivered: the date instead of the estimate', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(OrderDetailPage(
        orderId: 'o1',
        arrivalWindow: ArrivalWindow.maybeFrom({'from': '2026-12-20', 'to': '2026-12-20', 'estimate': false}),
        debugOrder: Order.fromJson(_orderJson('awaiting_confirmation', shipment: _shipment())),
      )));
      await tester.pump();
      expect(find.text('Delivered Dec 20'), findsOneWidget);
      expect(find.textContaining('Estimated arrival'), findsNothing);
    });

    testWidgets('no window and no delivery: no line', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(OrderDetailPage(
        orderId: 'o1',
        debugOrder: Order.fromJson(_orderJson('shipped', shipment: _shipment())),
      )));
      await tester.pump();
      expect(find.textContaining('Estimated arrival'), findsNothing);
      expect(find.textContaining('Delivered '), findsNothing);
    });
  });

  group('48-hour notice', () {
    const notice = 'Check your artwork and the packaging. Report any damage within 48 hours, with photos.';

    testWidgets('delivered, not confirmed: above Confirm received', (tester) async {
      setBoardViewport(tester, height: 1400);
      await tester.pumpWidget(_app(OrderDetailPage(
        orderId: 'o1',
        debugOrder: Order.fromJson(
          _orderJson('awaiting_confirmation', shipment: _shipment(deliveredAt: _now.subtract(const Duration(hours: 3)))),
        ),
      )));
      await tester.pump();
      expect(find.text(notice), findsOneWidget);
      expect(tester.getTopLeft(find.text(notice)).dy, lessThan(tester.getTopLeft(_button('Confirm received')).dy));
    });

    testWidgets('not before delivery, nor once confirmed', (tester) async {
      setBoardViewport(tester, height: 1400);
      for (final status in ['shipped', 'completed']) {
        await tester.pumpWidget(_app(OrderDetailPage(
          key: ValueKey(status),
          orderId: 'o1',
          debugOrder: Order.fromJson(_orderJson(status, shipment: _shipment())),
        )));
        await tester.pump();
        expect(find.text(notice), findsNothing, reason: status);
      }
    });
  });

  group('report an issue', () {
    Future<void> openReport(WidgetTester tester, {DateTime? deliveredAt}) async {
      setBoardViewport(tester, height: 1600);
      await tester.pumpWidget(_app(OrderDetailPage(
        orderId: 'o1',
        debugOrder: Order.fromJson(_orderJson('awaiting_confirmation', shipment: _shipment(deliveredAt: deliveredAt))),
      )));
      await tester.pump();
      await _tap(tester, _button('Report an issue'));
      expect(find.byType(ReportIssueSheet), findsOneWidget);
    }

    Future<void> describe(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField).last, text);
      await tester.pump();
    }

    testWidgets('Damaged without photos: Send stays off, and says why', (tester) async {
      await openReport(tester, deliveredAt: _now.subtract(const Duration(hours: 10)));
      for (final t in ['What happened?', 'Damaged in shipping', "Didn't arrive", 'Something else']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      await _tap(tester, find.text('Damaged in shipping'));
      await describe(tester, 'The corner of the frame is cracked');
      expect(_buttonWidget(tester, 'Send').onPressed, isNull);
      expect(
        find.text('Add at least one photo to send: the damage, and the packaging inside and out.'),
        findsOneWidget,
      );
      // Something else needs no photos.
      await _tap(tester, find.text('Something else'));
      expect(_buttonWidget(tester, 'Send').onPressed, isNotNull);
    });

    testWidgets('Damaged with a photo: uploaded as dispute, then kind and photoUrls are sent', (tester) async {
      _server.on('POST /api/media/presign', {'url': _photoUrl, 'key': 'u/jordanlee/disputes/1.png', 'devMode': true});
      _server.on(
        'POST /api/orders/o1/report-issue',
        _orderJson('disputed', shipment: _shipment(deliveredAt: _now.subtract(const Duration(hours: 10))), dispute: {
          'status': 'open',
          'reason': 'The corner of the frame is cracked',
          'openedAt': _now.toIso8601String(),
          'kind': 'damaged',
          'photoUrls': [_photoUrl],
          'late': false,
        }),
      );
      var asked = 0;
      debugPickDisputePhotos = (max) async {
        asked = max;
        return [_photo('damage')];
      };
      await openReport(tester, deliveredAt: _now.subtract(const Duration(hours: 10)));
      await _tap(tester, find.text('Damaged in shipping'));
      await describe(tester, 'The corner of the frame is cracked');
      await _tap(tester, find.bySemanticsLabel('Add photos'));
      expect(asked, 10);
      final presign = _server.to('POST', '/api/media/presign').single;
      expect((presign.body as Map)['purpose'], 'dispute');
      expect(find.text('1 of 10 photos'), findsOneWidget);
      // The 72 tile decodes the photo near its size, not whole (ten full camera photos are
      // hundreds of MB).
      final thumb = tester.widget<Image>(
        find.descendant(of: find.byType(ReportIssueSheet), matching: find.byType(Image)).first,
      );
      final dpr = tester.view.devicePixelRatio;
      expect((thumb.image as ResizeImage).width, (72 * 2 * dpr).round());
      expect(_buttonWidget(tester, 'Send').onPressed, isNotNull);

      await _tap(tester, _button('Send'));
      final sent = _server.to('POST', '/api/orders/o1/report-issue').single;
      expect(sent.body, {
        'reason': 'The corner of the frame is cracked',
        'kind': 'damaged',
        'photoUrls': [_photoUrl],
      });
      // The order shows the report.
      expect(find.byType(ReportIssueSheet), findsNothing);
      expect(find.text('YOUR REPORT'), findsOneWidget);
      expect(find.text('Damaged in shipping'), findsOneWidget);
      expect(find.text('1 photo'), findsOneWidget);
      expect(find.textContaining('Convelio may not cover it'), findsNothing);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('a failed upload: Retry, and Send waits', (tester) async {
      _server.on('POST /api/media/presign', {'success': false, 'message': 'Upload failed.'}, status: 400);
      debugPickDisputePhotos = (_) async => [_photo('fails')];
      await openReport(tester, deliveredAt: _now.subtract(const Duration(hours: 10)));
      await describe(tester, 'Scratched');
      await _tap(tester, find.bySemanticsLabel('Add photos'));
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Remove or retry the photos that failed.'), findsOneWidget);
      expect(_buttonWidget(tester, 'Send').onPressed, isNull);
      await _tap(tester, find.bySemanticsLabel('Remove photo'));
      expect(_buttonWidget(tester, 'Send').onPressed, isNotNull);
    });

    testWidgets('inside 48 hours: the time left', (tester) async {
      await openReport(tester, deliveredAt: _now.subtract(const Duration(hours: 10)));
      expect(find.text('You have 38 hours left to report damage.'), findsOneWidget);
      expect(find.textContaining('Convelio may not cover it'), findsNothing);
    });

    testWidgets('after 48 hours: late, but it can still be sent', (tester) async {
      _server.on('POST /api/orders/o1/report-issue', _orderJson('disputed', dispute: {
        'status': 'open',
        'reason': 'It arrived broken',
        'kind': 'other',
        'photoUrls': <String>[],
        'late': true,
      }));
      await openReport(tester, deliveredAt: _now.subtract(const Duration(hours: 50)));
      const late = "Reported after 48 hours; Convelio may not cover it. We'll still look into it.";
      expect(find.text(late), findsOneWidget);
      expect(find.textContaining('left to report damage'), findsNothing);
      await describe(tester, 'It arrived broken');
      await _tap(tester, _button('Send'));
      expect(_server.to('POST', '/api/orders/o1/report-issue').single.body, {'reason': 'It arrived broken', 'kind': 'other'});
      // The order says so too.
      expect(find.text('YOUR REPORT'), findsOneWidget);
      expect(find.text(late), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('an order with no delivery time (older server): no 48-hour line', (tester) async {
      await openReport(tester);
      expect(find.textContaining('left to report damage'), findsNothing);
      expect(find.textContaining('Convelio may not cover it'), findsNothing);
      await describe(tester, 'Never arrived');
      await _tap(tester, find.text("Didn't arrive"));
      expect(_buttonWidget(tester, 'Send').onPressed, isNotNull);
    });
  });
}
