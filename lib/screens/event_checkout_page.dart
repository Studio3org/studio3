import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart' show PlatformButtonType, StripeException;

import '../models/collect_checkout.dart';
import '../models/event_order.dart';
import '../models/studio_event.dart';
import '../services/api_exception.dart';
import '../services/checkout_payment.dart';
import '../services/event_service.dart';
import '../services/user_service.dart';
import '../utils/money_format.dart' show formatMoney;
import '../widgets/checkout_pay_button.dart';
import '../widgets/events/event_tab_widgets.dart' show eventCity;
import '../widgets/events/event_tickets_sheet.dart';
import '../widgets/events/event_detail_widgets.dart' show EventCover;
import '../widgets/piece_detail/collect_payment_sheet.dart';
import '../widgets/piece_detail/collect_piece_sheet.dart' show CheckoutNavRow;
import '../widgets/studio/studio.dart';

/// How checkout ended, for the event page.
enum EventCheckoutOutcome {
  /// Paid; the viewer is going.
  paid,

  /// The tickets were changed to free ones only, which skip checkout: the event page
  /// reserves them instead (`NoteEvCheckout`).
  reserveInstead,
}

/// What checkout pops: how it ended, plus the order for the confirmation (B22).
class EventCheckoutResult {
  const EventCheckoutResult.paid({required this.choice, this.orderId, this.order, this.pending = false})
    : outcome = EventCheckoutOutcome.paid;

  const EventCheckoutResult.reserveInstead(this.choice)
    : outcome = EventCheckoutOutcome.reserveInstead,
      orderId = null,
      order = null,
      pending = false;

  final EventCheckoutOutcome outcome;

  /// What was bought, or the free tickets to reserve instead.
  final EventTicketChoice choice;

  /// The order's id; null from a server that doesn't send one.
  final String? orderId;

  /// The order once the server confirmed it, from the poll.
  final EventOrderStatus? order;

  /// The payment went through but the tickets weren't issued before checkout stopped waiting.
  final bool pending;
}

/// What to tell the buyer when an order stopped without tickets (B22).
String eventOrderStoppedMessage(String status) => switch (status) {
  'expired' => 'Your 10 minutes to pay ran out, so the tickets went back on sale. Please try again.',
  'failed' => "Your payment didn't go through. Please try again.",
  'cancelled' => 'This event was cancelled or ended while you were paying. Any money taken is refunded automatically.',
  'refunded' => 'This order was refunded.',
  _ => 'Could not finish checkout. Please try again.',
};

/// `$25.00`: checkout amounts always show cents (`EvCheckout`).
String eventCheckoutMoney(int cents) =>
    '${formatMoney(cents - cents % 100)}.${(cents % 100).toString().padLeft(2, '0')}';

/// Checkout for paid tickets (`EvCheckout`), laid out like buying a piece: the event (56 × 74
/// flyer, name 16/500, Mono start time, venue and city), rows for Tickets (change them),
/// Sent to (the account email) and Payment, then the order summary (each type × count, Free
/// when free, Sales tax, Total; no buyer fee), the refund line and "Confirm and pay $…".
///
/// The server prices the order (fee and tax) and takes the payment: BACKEND_CHANGES B22. Until
/// it can, the fee, tax and total show "–" and the button stays off. Orders of free tickets
/// only never come here.
class EventCheckoutPage extends StatefulWidget {
  const EventCheckoutPage({
    super.key,
    required this.event,
    required this.choice,
    @visibleForTesting this.debugQuote,
    @visibleForTesting this.debugEmail,
    @visibleForTesting this.pollEvery = const Duration(seconds: 1),
    @visibleForTesting this.pollFor = const Duration(seconds: 20),
  });

  final StudioEvent event;
  final EventTicketChoice choice;

  /// Tests only: the server's price, instead of asking for it.
  final EventOrderQuote? debugQuote;
  final String? debugEmail;

  /// After paying, how often to ask whether the tickets are issued, and for how long.
  final Duration pollEvery;
  final Duration pollFor;

  static Future<EventCheckoutResult?> open(
    BuildContext context, {
    required StudioEvent event,
    required EventTicketChoice choice,
  }) {
    return Navigator.of(context).push<EventCheckoutResult>(
      MaterialPageRoute(
        builder: (_) => EventCheckoutPage(event: event, choice: choice),
      ),
    );
  }

  @override
  State<EventCheckoutPage> createState() => _EventCheckoutPageState();
}

class _EventCheckoutPageState extends State<EventCheckoutPage> {
  late EventTicketChoice _choice = widget.choice;
  EventOrderQuote? _quote;
  bool _quoting = false;
  bool _paying = false;
  CollectPaymentMethod? _payment;
  /// What this phone can pay with (Apple Pay or Google Pay first when it has them, then a
  /// card); null while it's being asked. Empty when the build can't take payments.
  List<CollectPaymentMethod>? _methods;
  String? _email;

  @override
  void initState() {
    super.initState();
    _loadMethods();
    _email = widget.debugEmail ?? UserService.instance.peekMeCached()?.email;
    if (widget.debugQuote != null) {
      _quote = widget.debugQuote;
      return;
    }
    if (_email == null) _loadEmail();
    _loadQuote();
  }

  Future<void> _loadEmail() async {
    try {
      final me = await UserService.instance.getMeCached();
      if (mounted) setState(() => _email = me.email);
    } catch (_) {}
  }

  Future<void> _loadQuote() async {
    if (widget.debugQuote != null) return;
    setState(() {
      _quoting = true;
      _quote = null;
    });
    try {
      final quote = await EventService.instance.quoteOrder(widget.event.id, _choice.counts);
      if (mounted) setState(() => _quote = quote);
    } catch (_) {
      // Fee, tax and total stay "–" and Confirm and pay stays off.
    } finally {
      if (mounted) setState(() => _quoting = false);
    }
  }

  Future<void> _changeTickets() async {
    final next = await EventTicketsSheet.show(context, widget.event, initial: _choice);
    if (next == null || !mounted) return;
    if (next.isFree) {
      Navigator.of(context).pop(EventCheckoutResult.reserveInstead(next));
      return;
    }
    setState(() => _choice = next);
    _loadQuote();
  }

  Future<void> _loadMethods() async {
    final methods = await CheckoutPayment.instance.methods();
    if (!mounted) return;
    setState(() {
      _methods = methods;
      // Keep a choice this phone supports; otherwise start on the wallet (or the card).
      if (methods.isNotEmpty && (_payment == null || !methods.contains(_payment))) {
        _payment = methods.first;
      }
    });
  }

  Future<void> _openPayment() async {
    final methods = _methods;
    if (methods == null || methods.isEmpty) return;
    final result = await CollectPaymentSheet.show(context, initial: _payment, methods: methods);
    if (result != null && mounted) setState(() => _payment = result);
  }

  /// No Stripe key in a store build: say so on the Payment row rather than at the last step.
  bool get _paymentsUnavailable => _methods != null && _methods!.isEmpty && !kDebugMode;

  Future<void> _pay() async {
    setState(() => _paying = true);
    try {
      final order = await EventService.instance.placeOrder(
        widget.event.id,
        _choice.counts,
        method: _payment ?? CollectPaymentMethod.card,
      );
      // Free or a development server (`status: paid`), or a server that doesn't say: done.
      if (order.status == null || order.isPaid || order.id.isEmpty) {
        if (mounted) {
          Navigator.of(context).pop(
            EventCheckoutResult.paid(choice: _choice, orderId: order.id.isEmpty ? null : order.id),
          );
        }
        return;
      }
      // The server issues the tickets once Stripe confirms, a second or two after the sheet.
      final settled = await _waitForTickets(order.id);
      if (!mounted) return;
      if (settled == null) {
        Navigator.of(context).pop(EventCheckoutResult.paid(choice: _choice, orderId: order.id, pending: true));
        return;
      }
      if (settled.isPaid) {
        Navigator.of(context).pop(EventCheckoutResult.paid(choice: _choice, orderId: order.id, order: settled));
        return;
      }
      setState(() => _paying = false);
      showStudioToast(context, eventOrderStoppedMessage(settled.status), icon: null);
      _loadQuote();
    } on StripeException catch (e) {
      if (!mounted) return;
      setState(() => _paying = false);
      // Closed the sheet: nothing was charged. Declined: say why, they can try again.
      if (!CheckoutPayment.isCanceled(e)) {
        showStudioToast(context, CheckoutPayment.failureMessage(e), icon: null);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _paying = false);
      showStudioToast(context, e.message, icon: null);
      // A type may have sold out while this was open.
      _loadQuote();
    } catch (_) {
      if (!mounted) return;
      setState(() => _paying = false);
      showStudioToast(context, 'Could not finish checkout. Please try again.', icon: null);
    }
  }

  /// Polls the order until it leaves `pending_payment`; null when it hasn't by [pollFor].
  Future<EventOrderStatus?> _waitForTickets(String orderId) async {
    final tries = widget.pollFor.inMilliseconds ~/ widget.pollEvery.inMilliseconds;
    for (var i = 0; i < tries; i++) {
      await Future<void>.delayed(widget.pollEvery);
      if (!mounted) return null;
      try {
        final status = await EventService.instance.getOrder(widget.event.id, orderId);
        if (!status.isPending) return status;
      } catch (_) {
        // A dropped poll: ask again next time.
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final e = widget.event;
    final quote = _quote;
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final place = [e.venue, ?eventCity(e)].where((p) => p.isNotEmpty).join(', ');
    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: 'Checkout'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(StudioRadius.small),
                      child: SizedBox(width: 56, height: 74, child: EventCover(url: e.imageUrl)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            e.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: StudioType.sans(16, weight: StudioType.medium, color: c.textPrimary),
                          ),
                          const SizedBox(height: 3),
                          Text(eventStartLabel(e), style: StudioType.mono(12, color: c.textSecondary)),
                          if (place.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(place, style: StudioType.label13(color: c.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: c.line)),
                  ),
                  child: Column(
                    children: [
                      CheckoutNavRow(
                        label: 'Tickets',
                        value: _choice.summary,
                        placeholder: 'Choose tickets',
                        onTap: _paying ? null : _changeTickets,
                      ),
                      CheckoutNavRow(
                        label: 'Sent to',
                        value: _email,
                        placeholder: 'Your account email',
                        onTap: null,
                      ),
                      CheckoutNavRow(
                        label: 'Payment',
                        value: _paymentsUnavailable ? null : _payment?.label,
                        placeholder: _paymentsUnavailable
                            ? "Payments aren't available in this version"
                            : 'Add a payment method',
                        onTap: _paying || _paymentsUnavailable ? null : _openPayment,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _EventOrderSummary(choice: _choice, quote: quote),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, safe > 0 ? safe : StudioSize.noInsetBottomPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (quote?.refundPolicy?.trim().isNotEmpty == true) ...[
                  _RefundLine(policy: quote!.refundPolicy!.trim()),
                  // Google Pay: at least 8 dp clear around the button.
                  const SizedBox(height: 12),
                ],
                CheckoutPayButton(
                  label: quote == null
                      ? 'Confirm and pay'
                      : 'Confirm and pay ${eventCheckoutMoney(quote.totalCents)}',
                  method: _payment,
                  walletType: PlatformButtonType.book,
                  loading: _paying || _quoting,
                  onPressed: quote == null || _paying || _paymentsUnavailable ? null : _pay,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Order summary" 15/500; each type × count (Free when free), Sales tax (14,
/// label Graphite, 6 above and below); a Line, then Total 15/500. "–" in Mono until the server
/// has priced the order.
class _EventOrderSummary extends StatelessWidget {
  const _EventOrderSummary({required this.choice, required this.quote});

  final EventTicketChoice choice;
  final EventOrderQuote? quote;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    Widget line(String label, String? value, {bool strong = false}) {
      final style = strong
          ? StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary)
          : StudioType.body14(color: c.textPrimary);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: strong ? style : StudioType.body14(color: c.textSecondary)),
            ),
            Text(
              value ?? '–',
              style: value == null
                  ? StudioType.mono(strong ? 15 : 14, weight: style.fontWeight!, color: c.textPrimary)
                  : style,
            ),
          ],
        ),
      );
    }

    final q = quote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Order summary',
          style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        for (final e in choice.counts.entries)
          if (e.value > 0)
            line(
              '${e.key.name} × ${e.value}',
              e.key.isFree ? 'Free' : eventCheckoutMoney(e.key.priceCents * e.value),
            ),
        line('Sales tax', q == null ? null : eventCheckoutMoney(q.taxCents)),
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: line('Total', q == null ? null : eventCheckoutMoney(q.totalCents), strong: true),
        ),
        if (q == null) ...[
          const SizedBox(height: 8),
          Text(
            'Tax is added once the order is priced.',
            style: StudioType.caption12(color: c.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// "Refunds up to 24 hours before the event. See policy" (12 Graphite, centred; the link in
/// Ink, opening the terms).
class _RefundLine extends StatefulWidget {
  const _RefundLine({required this.policy});

  final String policy;

  @override
  State<_RefundLine> createState() => _RefundLineState();
}

class _RefundLineState extends State<_RefundLine> {
  late final TapGestureRecognizer _link = TapGestureRecognizer()
    ..onTap = () => Navigator.of(context).pushNamed('/terms');

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final style = StudioType.caption12(height: 1.5, color: c.textSecondary);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: '${widget.policy} '),
          TextSpan(
            text: 'See policy',
            recognizer: _link,
            style: style.copyWith(
              color: c.textPrimary,
              decoration: TextDecoration.underline,
              decorationColor: c.textPrimary,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
