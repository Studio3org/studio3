import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:studio3/models/auth_user.dart';
import 'package:studio3/models/collect_checkout.dart';
import 'package:studio3/models/feed_preview_item.dart';
import 'package:studio3/services/api_client.dart';
import 'package:studio3/services/auth_session.dart';
import 'package:studio3/services/cache_service.dart';
import 'package:studio3/services/checkout_payment.dart';
import 'package:studio3/theme/app_theme.dart';
import 'package:studio3/utils/wallet_address.dart';
import 'package:studio3/widgets/piece_detail/collect_order_confirmation_sheet.dart';
import 'package:studio3/widgets/piece_detail/collect_piece_sheet.dart';
import 'package:studio3/widgets/piece_detail/wallet_total_sheet.dart';
import 'package:studio3/widgets/studio/studio.dart';

import 'fake_stripe.dart';
import 'golden_harness.dart';

/// Checkout, Apple Pay first (`BuyCheckoutEmpty`, `BuyCheckoutCard`; the 30 Dec board, after
/// App Review couldn't find Apple Pay): the wallet's own button opens its sheet, which collects
/// the delivery address and is priced from the server's estimate (B60) as addresses are
/// picked; the order is made for the full address once they pay, and charged with the
/// wallet's card. A total that isn't the figure the sheet showed is confirmed first.

Map<String, dynamic> _order(String status, {int shipping = 18000, int insurance = 0, int tax = 28875}) => {
  'id': 'o1',
  'status': status,
  'artworkCents': 350000,
  'shippingCents': shipping,
  'insuranceCents': insurance,
  'taxCents': tax,
  'totalCents': 350000 + shipping + tax,
  'items': [
    {'pieceId': 'p1', 'priceCents': 350000, 'quantity': 1},
  ],
  'createdAt': DateTime.utc(2026, 12, 31, 10).toIso8601String(),
};

class _Server implements HttpClientAdapter {
  final requests = <({String method, String path, Map<String, dynamic> query, Object? body})>[];

  /// Convelio on: a live quote; off: the flat tiers.
  bool live = false;
  bool quotePending = false;
  int quoteShipping = 18000;
  int quoteInsurance = 0;
  Map<String, dynamic> estimate = {
    'artworkCents': 350000,
    'shippingCents': 18000,
    'shippingExact': false,
    'insurance': false,
    'taxCents': 28875,
    'totalCents': 396875,
  };

  Iterable<({String method, String path, Map<String, dynamic> query, Object? body})> to(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path);

  int get _total => 350000 + quoteShipping + 28875;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    requests.add((method: options.method, path: path, query: options.uri.queryParameters, body: options.data));
    Object json = {'success': true, 'data': <String, dynamic>{}};
    var status = 200;
    switch ('${options.method} $path') {
      case 'GET /api/pieces/p1/checkout-estimate':
        if (options.uri.queryParameters['state'] == null) {
          status = 400;
          json = {'success': false, 'message': 'Shipping is US only for now.'};
        } else {
          json = {'success': true, 'data': estimate};
        }
      case 'POST /api/user/me/addresses':
        json = {
          'success': true,
          'data': {...(options.data as Map<String, dynamic>), 'id': 'a1'},
        };
      case 'GET /api/pieces/p1/shipping-quote':
        json = {
          'success': true,
          'data': live
              ? {'methods': <Object>[], 'live': true, 'insuranceDefault': quoteInsurance > 0}
              : {
                  'methods': [
                    {'id': 'express', 'cents': 32000},
                    {'id': 'standard', 'cents': 18000},
                  ],
                  'live': false,
                },
        };
      case 'POST /api/pieces/p1/shipping-quotes':
        json = {
          'success': true,
          'data': {
            'id': 'q1',
            'status': quotePending ? 'processing' : 'created',
            'pending': quotePending,
            'speed': 'regular_speed',
            'deliveryType': 'curbside',
            'insurance': quoteInsurance > 0,
            'shippingCents': quotePending ? null : quoteShipping - quoteInsurance,
            'insuranceCents': quotePending ? null : quoteInsurance,
            'totalShippingCents': quotePending ? null : quoteShipping,
            'currency': 'USD',
          },
        };
      case 'POST /api/pieces/p1/collect':
        json = {'success': true, 'data': _order('pending_payment', shipping: quoteShipping, insurance: quoteInsurance)};
      case 'POST /api/orders/o1/create-payment-intent':
        json = {
          'success': true,
          'data': {'clientSecret': 'pi_1_secret_x', 'paymentIntentId': 'pi_1', 'amountCents': _total},
        };
      case 'GET /api/orders/o1/payment-status':
        json = {
          'success': true,
          'data': {'orderId': 'o1', 'status': 'paid', 'paid': true},
        };
      case 'GET /api/orders/o1':
        json = {'success': true, 'data': _order('paid', shipping: quoteShipping, insurance: quoteInsurance)};
      case 'PATCH /api/orders/o1':
        json = {'success': true, 'data': _order('cancelled')};
      default:
        if (options.method != 'GET') {
          status = 404;
          json = {'success': false, 'message': 'no route'};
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

const _item = FeedPreviewItem(
  id: 'p1',
  imageSeeds: [1],
  title: 'Bodies in Color',
  medium: 'Oil on canvas',
  year: 2025,
  dimensions: '24 × 36 in',
  story: '',
  handle: '@amara',
  authorUsername: 'amara',
  authorName: 'Amara Osei',
  isAvailable: true,
  aspectRatio: FeedAspectRatio.portrait3x4,
  priceCents: 350000,
  status: 'live',
);

late _Server _server;
late FakeStripe _stripe;

final _files = Directory.systemTemp.createTempSync('studio3_checkout_wallet');

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump();
  }
  // A sheet pushed during the last round (Your total) starts sliding in on this frame and has
  // finished by the next.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _open(WidgetTester tester, {bool dark = false}) async {
  setBoardViewport(tester, height: 900);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.dark : AppTheme.light,
      routes: {'/orders': (_) => const Scaffold(body: Text('Purchases page'))},
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => CollectPieceSheet.show(context, item: _item),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
}

Finder _button(String label) => find.widgetWithText(StudioButton, label);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pump();
  await tester.tap(finder.first, warnIfMissed: false);
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: '', isOptional: true);
    await loadStudioFonts();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => _files.path,
    );
  });

  setUp(() {
    _server = _Server();
    ApiClient.instance.debugUseAdapter(_server);
    _stripe = FakeStripe()
      ..sheetAddresses = [FakeStripe.contact(street: null)]
      ..paidContact = FakeStripe.contact();
    CheckoutPayment.debugDriver = _stripe;
    CheckoutPayment.debugPlatform = TargetPlatform.iOS;
    AuthSession.instance.accessToken = 'token';
    AuthSession.instance.user = const AuthUser(
      username: 'jordanlee',
      name: 'Jordan Lee',
      email: 'jordan@email.com',
      onboardingComplete: true,
    );
  });
  tearDown(() async {
    CheckoutPayment.debugDriver = null;
    CheckoutPayment.debugPlatform = null;
    AuthSession.instance.accessToken = null;
    AuthSession.instance.user = null;
    await CacheService.instance.clearAll();
  });

  for (final dark in [false, true]) {
    testWidgets('Apple Pay first (${dark ? 'dark' : 'light'}): the summary, the wallet button and '
        'Pay another way', (tester) async {
      await _open(tester, dark: dark);
      expect(find.text('Checkout'), findsOneWidget);
      expect(find.text('Shipping and tax are added once you choose an address.'), findsOneWidget);
      // No rows: the wallet collects the address.
      expect(find.text('Add a delivery address'), findsNothing);
      // The wallet's own button (drawn as its label in tests), always tappable.
      expect(tester.widget<StudioButton>(_button('Apple Pay')).onPressed, isNotNull);
      expect(tester.widget<StudioButton>(_button('Pay another way')).variant, StudioButtonVariant.outline);
      expect(tester.takeException(), isNull);
      // The thumbnail's cache clean-up timer.
      await tester.pump(const Duration(seconds: 11));
    });
  }

  testWidgets('the sheet is priced as addresses are picked; a total that is an estimate is '
      'confirmed, then paid with the wallet card', (tester) async {
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));

    // The sheet opened on the artwork, shipping and tax pending until an address is picked.
    expect(_stripe.walletOpened.single.wallet, CollectPaymentMethod.applePay);
    final first = _stripe.sheetSummaries.first;
    expect(first.map((l) => (l.label, l.pending)), [('Artwork', false), ('Shipping', true), ('Sales tax', true)]);
    expect(first.first.cents, 350000);
    // The picked address (city, state, ZIP) was priced, and the sheet updated.
    final estimate = _server.to('GET', '/api/pieces/p1/checkout-estimate').single;
    expect(estimate.query, {'zip': '75225', 'state': 'TX', 'city': 'Dallas'});
    final updated = _stripe.sheetSummaries[1];
    expect(updated.map((l) => (l.label, l.cents, l.pending)), [
      ('Artwork', 350000, false),
      ('Shipping', 18000, false),
      ('Sales tax', 28875, false),
    ]);

    // Once paid: the full address saved, the cheapest flat tier (no Convelio here), the order.
    final saved = _server.to('POST', '/api/user/me/addresses').single.body as Map<String, dynamic>;
    expect(saved, containsPair('line1', '4521 Lovers Ln'));
    expect(saved, containsPair('firstName', 'Jordan'));
    expect(saved, containsPair('phone', '2145550100'));
    expect(saved, containsPair('state', 'TX'));
    expect(_server.to('POST', '/api/pieces/p1/collect').single.body, {'addressId': 'a1', 'shippingMethod': 'standard'});

    // A range, not Convelio's own figure: the order's total is shown before anything is charged.
    expect(find.byType(WalletTotalSheet), findsOneWidget);
    expect(find.text('Your total'), findsOneWidget);
    expect(_stripe.paidWith, isEmpty);
    await _tap(tester, _button(r'Pay $3,968.75 with Apple Pay'));

    expect(_stripe.paidWith.single, (clientSecret: 'pi_1_secret_x', paymentMethodId: 'pm_wallet'));
    expect(find.byType(CollectPieceSheet), findsNothing);
    expect(find.byType(CollectOrderConfirmationSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets("Convelio's own figure is the order's: charged with no second step", (tester) async {
    _server
      ..live = true
      ..estimate = {
        'artworkCents': 350000,
        'shippingCents': 18000,
        'shippingExact': true,
        'insurance': false,
        'taxCents': 28875,
        'totalCents': 396875,
      };
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));

    final quote = _server.to('POST', '/api/pieces/p1/shipping-quotes').single.body as Map<String, dynamic>;
    expect(quote, {'addressId': 'a1', 'speed': 'regular_speed', 'deliveryType': 'curbside', 'insurance': false});
    expect(_server.to('POST', '/api/pieces/p1/collect').single.body, {'addressId': 'a1', 'quoteId': 'q1'});
    expect(find.byType(WalletTotalSheet), findsNothing);
    expect(_stripe.paidWith, hasLength(1));
    expect(find.byType(CollectOrderConfirmationSheet), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('insurance is only priced by the quote: pending on the sheet, then confirmed', (tester) async {
    _server
      ..live = true
      ..quoteShipping = 20500
      ..quoteInsurance = 2500
      ..estimate = {
        'artworkCents': 350000,
        'shippingCents': 18000,
        'shippingExact': true,
        'insurance': true,
        'taxCents': 28875,
        'totalCents': 396875,
      };
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));
    final updated = _stripe.sheetSummaries[1];
    expect(updated.map((l) => (l.label, l.pending)), [
      ('Artwork', false),
      ('Shipping', false),
      ('Insurance', true),
      ('Sales tax', false),
    ]);
    expect(find.byType(WalletTotalSheet), findsOneWidget);
    Finder inTotal(String text) => find.descendant(of: find.byType(WalletTotalSheet), matching: find.text(text));
    expect(inTotal('Insurance'), findsOneWidget);
    expect(inTotal(r'$25.00'), findsOneWidget);
    expect(inTotal(r'$180.00'), findsOneWidget);
  });

  testWidgets('Cancel on Your total: nothing charged, the piece freed', (tester) async {
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));
    await _tap(tester, _button('Cancel'));
    expect(_stripe.paidWith, isEmpty);
    expect(_server.to('PATCH', '/api/orders/o1').single.body, {'status': 'cancelled'});
    expect(find.byType(CollectPieceSheet), findsOneWidget);
    expect(tester.widget<StudioButton>(_button('Apple Pay')).onPressed, isNotNull);
  });

  testWidgets('closing the wallet sheet changes nothing', (tester) async {
    _stripe.paidContact = null;
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));
    expect(_server.to('POST', '/api/user/me/addresses'), isEmpty);
    expect(_server.to('POST', '/api/pieces/p1/collect'), isEmpty);
    expect(find.byType(CollectPieceSheet), findsOneWidget);
    expect(tester.widget<StudioButton>(_button('Apple Pay')).onPressed, isNotNull);
  });

  testWidgets('an address outside the US: the sheet says it cannot ship there', (tester) async {
    _stripe
      ..sheetAddresses = [FakeStripe.contact(street: null, country: 'GB', state: '', zip: 'SW1A 1AA', city: 'London')]
      ..paidContact = null;
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));
    expect(_server.to('GET', '/api/pieces/p1/checkout-estimate'), isEmpty);
    expect(_stripe.sheetErrors.single, 'Shipping is US only for now.');
  });

  testWidgets('a quote priced by hand: nothing charged, they hear it is on its way', (tester) async {
    _server
      ..live = true
      ..quotePending = true;
    await _open(tester);
    await _tap(tester, _button('Apple Pay'));
    expect(_server.to('POST', '/api/pieces/p1/collect'), isEmpty);
    expect(_stripe.paidWith, isEmpty);
    expect(find.textContaining('priced by hand'), findsOneWidget);
  });

  testWidgets('Pay another way: Back returns to the wallet; the card is the only way there', (tester) async {
    await _open(tester);
    await _tap(tester, _button('Pay another way'));
    expect(find.text('Pay another way'), findsOneWidget);
    expect(find.text('Add a delivery address'), findsOneWidget);
    expect(find.text('Add a card'), findsOneWidget);
    await _tap(tester, find.text('Add a card'));
    expect(find.text('Credit / Debit card'), findsOneWidget);
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('Back'));
    expect(_button('Pay another way'), findsOneWidget);
    expect(find.text('Add a delivery address'), findsNothing);
  });

  testWidgets('an iPhone with no card in Wallet: "Set up Apple Pay", never nothing', (tester) async {
    _stripe.walletAvailable = false;
    await _open(tester);
    expect(_button('Set up Apple Pay'), findsOneWidget);
    await _tap(tester, _button('Set up Apple Pay'));
    expect(_stripe.setupOpened, 1);
    expect(_stripe.walletOpened, isEmpty);
  });

  testWidgets('an Android phone without Google Pay opens on the rows', (tester) async {
    _stripe.walletAvailable = false;
    CheckoutPayment.debugPlatform = TargetPlatform.android;
    await _open(tester);
    expect(find.text('Checkout'), findsOneWidget);
    expect(find.text('Add a delivery address'), findsOneWidget);
    expect(_button('Pay another way'), findsNothing);
  });

  group('the wallet address', () {
    test('street lines, the state as a code, digits of the phone', () {
      final a = walletContactAddress(
        FakeStripe.contact(street: '4521 Lovers Ln\nApt 2', state: 'Texas', phone: '+1 (214) 555-0100'),
      );
      expect(a.line1, '4521 Lovers Ln');
      expect(a.line2, 'Apt 2');
      expect(a.state, 'TX');
      expect(a.phone, '+12145550100');
      expect(a.country, 'US');
    });

    test("no name from the wallet: the account's", () {
      final a = walletContactAddress(FakeStripe.contact(given: null, family: null), fallbackName: 'Jordan Lee');
      expect((a.firstName, a.lastName), ('Jordan', 'Lee'));
    });

    test('usStateCode', () {
      expect(usStateCode('tx'), 'TX');
      expect(usStateCode('new york'), 'NY');
      expect(usStateCode('Ontario'), isNull);
      expect(usStateCode(''), isNull);
    });
  });
}
