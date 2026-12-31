/// How long a shipping speed takes (Convelio, 2 Dec): the server's text, shown as is, and the
/// business-day range in it. `transit` on the shipping options and on each quote (11 Dec).
class ShippingTransit {
  const ShippingTransit({required this.label, this.minBusinessDays, this.maxBusinessDays});

  final String label;
  final int? minBusinessDays;
  final int? maxBusinessDays;

  /// Convelio's figures, for a server that doesn't send `transit` yet.
  static const regular = ShippingTransit(label: '15–25 business days', minBusinessDays: 15, maxBusinessDays: 25);
  static const express = ShippingTransit(label: '10–12 business days', minBusinessDays: 10, maxBusinessDays: 12);

  /// The built-in transit for [speed] (`regular_speed` / `express`, or the flat tiers'
  /// `standard`); null for one we don't know.
  static ShippingTransit? fallbackFor(String speed) => switch (speed) {
        'regular_speed' || 'standard' || 'free' => regular,
        'express' => express,
        _ => null,
      };

  /// Null without a usable label.
  static ShippingTransit? maybeFrom(Object? raw) {
    if (raw is! Map) return null;
    final label = (raw['label'] as String? ?? '').trim();
    if (label.isEmpty) return null;
    return ShippingTransit(
      label: label,
      minBusinessDays: (raw['minBusinessDays'] as num?)?.toInt(),
      maxBusinessDays: (raw['maxBusinessDays'] as num?)?.toInt(),
    );
  }
}

/// A shipping method option returned by GET /api/pieces/:id/shipping-quote.
class ShippingMethodQuote {
  const ShippingMethodQuote({required this.id, required this.cents});

  final String id;
  final int cents;

  factory ShippingMethodQuote.fromJson(Map<String, dynamic> json) {
    return ShippingMethodQuote(
      id: json['id'] as String? ?? '',
      cents: (json['cents'] as num?)?.toInt() ?? 0,
    );
  }

  String get priceDisplay => '\$${(cents / 100).toStringAsFixed(2)}';

  String get title {
    switch (id) {
      case 'standard':
        return 'Standard Shipping';
      case 'express':
        return 'Express Shipping';
      case 'overnight':
        return 'Overnight Shipping';
      case 'free':
        return 'Free Shipping';
      default:
        return id;
    }
  }

  /// The flat tiers carry no transit time: Convelio's own (standard and free go at the
  /// regular speed).
  String get duration {
    if (id == 'overnight') return 'Next Business Day';
    return ShippingTransit.fallbackFor(id)?.label ?? '';
  }
}

/// `GET /api/pieces/:id/shipping-quote` (FRONTEND_HANDOFF 8.0): [live] when Convelio prices
/// shipping on this server (pick speed, delivery and insurance, then POST a quote); otherwise
/// the flat [methods] as before.
class ShippingOptions {
  const ShippingOptions({
    this.live = false,
    this.methods = const [],
    this.speeds = const ['regular_speed', 'express'],
    this.deliveryTypes = const ['curbside', 'white_glove'],
    this.insuranceDefault = true,
    this.transit = const {},
    this.quoteValidHours,
  });

  final bool live;
  final List<ShippingMethodQuote> methods;
  final List<String> speeds;
  final List<String> deliveryTypes;
  final bool insuranceDefault;

  /// Per speed (11 Dec); empty from an older server.
  final Map<String, ShippingTransit> transit;

  /// How long a quote can be bought on (168); null from an older server.
  final num? quoteValidHours;

  /// The server's transit for [speed], or the built-in one.
  ShippingTransit? transitFor(String speed) => transit[speed] ?? ShippingTransit.fallbackFor(speed);

  factory ShippingOptions.fromJson(Map<String, dynamic> json) {
    List<String>? strings(Object? raw) {
      final list = (raw as List?)?.whereType<String>().toList();
      return list == null || list.isEmpty ? null : list;
    }

    return ShippingOptions(
      live: json['live'] as bool? ?? false,
      methods: (json['methods'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ShippingMethodQuote.fromJson)
              .toList() ??
          const [],
      speeds: strings(json['speeds']) ?? const ['regular_speed', 'express'],
      deliveryTypes: strings(json['deliveryTypes']) ?? const ['curbside', 'white_glove'],
      insuranceDefault: json['insuranceDefault'] as bool? ?? true,
      transit: {
        if (json['transit'] case final Map raw)
          for (final MapEntry(:key, :value) in raw.entries)
            if ((key, ShippingTransit.maybeFrom(value)) case (final String speed, final ShippingTransit t)) speed: t,
      },
      quoteValidHours: json['quoteValidHours'] as num?,
    );
  }

  static String speedLabel(String speed) => switch (speed) {
        'regular_speed' => 'Regular',
        'express' => 'Express',
        _ => speed,
      };

  static String deliveryLabel(String type) => switch (type) {
        'curbside' => 'Curbside',
        'white_glove' => 'White-glove',
        _ => type,
      };
}

/// A Convelio shipping quote (`POST /api/pieces/:id/shipping-quotes`, FRONTEND_HANDOFF 8.3).
/// [pending] while Convelio prices it by hand (the prices are null until it's ready).
class ShippingQuote {
  const ShippingQuote({
    required this.id,
    this.status = 'created',
    this.pending = false,
    this.speed = 'regular_speed',
    this.deliveryType = 'curbside',
    this.insurance = true,
    this.shippingCents,
    this.insuranceCents,
    this.totalShippingCents,
    this.currency = 'USD',
    this.reference,
    this.expiresAt,
    this.transit,
  });

  final String id;

  /// `created`, `processing`, `ready`, `expired`, `used` or `failed`.
  final String status;
  final bool pending;
  final String speed;
  final String deliveryType;
  final bool insurance;
  final int? shippingCents;
  final int? insuranceCents;
  final int? totalShippingCents;
  final String currency;
  final String? reference;
  final DateTime? expiresAt;

  /// How long its speed takes (11 Dec); null from an older server.
  final ShippingTransit? transit;

  /// The server's transit for this quote's speed, or the built-in one.
  ShippingTransit? get transitOrFallback => transit ?? ShippingTransit.fallbackFor(speed);

  /// Priced and usable for an order.
  bool get isPriced => !pending && totalShippingCents != null && (status == 'created' || status == 'ready');

  /// "Regular · Curbside".
  String get title =>
      '${ShippingOptions.speedLabel(speed)} · ${ShippingOptions.deliveryLabel(deliveryType)}';

  factory ShippingQuote.fromJson(Map<String, dynamic> json) {
    int? cents(Object? v) => v is num ? v.toInt() : null;
    return ShippingQuote(
      id: json['id'] as String? ?? '',
      status: json['status'] as String? ?? 'created',
      pending: json['pending'] as bool? ?? false,
      speed: json['speed'] as String? ?? 'regular_speed',
      deliveryType: json['deliveryType'] as String? ?? 'curbside',
      insurance: json['insurance'] as bool? ?? true,
      shippingCents: cents(json['shippingCents']),
      insuranceCents: cents(json['insuranceCents']),
      totalShippingCents: cents(json['totalShippingCents']),
      currency: json['currency'] as String? ?? 'USD',
      reference: json['reference'] as String?,
      expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
      transit: ShippingTransit.maybeFrom(json['transit']),
    );
  }
}

/// The piece page's shipping range (`GET /api/pieces/:id/shipping-estimate`, 8.2); null
/// prices when [available] is false.
class ShippingEstimate {
  const ShippingEstimate({
    required this.available,
    this.lowCents,
    this.highCents,
    this.source,
    this.message,
  });

  final bool available;
  final int? lowCents;
  final int? highCents;

  /// `convelio` (one figure), `table` (a range) or `on_request` (priced at checkout, with
  /// [message]).
  final String? source;
  final String? message;

  bool get showable => available && lowCents != null && highCents != null;

  /// "about $937", "about $120 to $220", or null without prices.
  String? get amountPhrase {
    if (!showable) return null;
    String usd(int cents) => '\$${((cents + 50) ~/ 100).toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (_) => ',',
        )}';
    return lowCents == highCents ? 'about ${usd(highCents!)}' : 'about ${usd(lowCents!)} to ${usd(highCents!)}';
  }

  factory ShippingEstimate.fromJson(Map<String, dynamic> json) => ShippingEstimate(
        available: json['available'] as bool? ?? false,
        lowCents: (json['lowCents'] as num?)?.toInt(),
        highCents: (json['highCents'] as num?)?.toInt(),
        source: json['source'] as String?,
        message: json['message'] as String?,
      );
}

/// What the Apple Pay sheet shows while the buyer picks an address in it
/// (`GET /api/pieces/:id/checkout-estimate`, BACKEND_CHANGES B60). Apple Pay gives only the
/// city, state and ZIP before payment, so this is an estimate: [shippingExact] when it's
/// Convelio's own figure, otherwise shipping is left pending. Insurance is priced only by the
/// quote after payment, so the sheet just says it will be added when [insurance] is on.
class CheckoutEstimate {
  const CheckoutEstimate({
    required this.artworkCents,
    this.shippingCents,
    this.shippingExact = false,
    this.insurance = false,
    required this.taxCents,
    required this.totalCents,
    this.message,
  });

  final int artworkCents;
  final int? shippingCents;
  final bool shippingExact;
  final bool insurance;
  final int taxCents;
  final int totalCents;
  final String? message;

  /// Every figure is known, so the sheet's total is the order's.
  bool get exact => shippingCents != null && shippingExact && !insurance;

  factory CheckoutEstimate.fromJson(Map<String, dynamic> json) => CheckoutEstimate(
        artworkCents: (json['artworkCents'] as num?)?.toInt() ?? 0,
        shippingCents: (json['shippingCents'] as num?)?.toInt(),
        shippingExact: json['shippingExact'] as bool? ?? false,
        insurance: json['insurance'] as bool? ?? false,
        taxCents: (json['taxCents'] as num?)?.toInt() ?? 0,
        totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
        message: json['message'] as String?,
      );
}
