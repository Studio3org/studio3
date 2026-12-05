import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/event_order.dart';
import '../models/studio_event.dart';
import '../services/api_exception.dart';
import '../services/event_service.dart';
import '../utils/money_format.dart';
import '../widgets/events/event_detail_widgets.dart' show eventDayLabel, openEventDirections, rescheduledNote;
import '../widgets/events/event_tab_widgets.dart' show eventCity;
import '../widgets/events/event_wallet_button.dart';
import '../widgets/studio/studio.dart';

/// The ticket (`EvTicket`): one per screen, swiped left and right with small bars showing
/// which; each a white card in a thin iridescent border with the event at the top and, under a
/// dashed tear line, the QR code scanned at the door, the ticket type and the Mono number.
/// Then Add to Apple / Google Wallet for the ticket on screen, when the server says that wallet
/// can take it (B25), and Directions.
///
/// Tickets come from `GET /api/user/me/tickets` (BACKEND_CHANGES B22); this page opens only for
/// events with tickets.
///
/// Under the card, "Refund this ticket" while the server says the ticket on screen can be
/// refunded (Phase 4.1); nothing when it can't. After a reschedule, a line says so (4.4).
class EventTicketPage extends StatefulWidget {
  const EventTicketPage({super.key, required this.event, this.tickets, this.onRefunded});

  final StudioEvent event;

  /// Already loaded (tests); fetched otherwise.
  final List<EventTicket>? tickets;

  /// Called after a refund, so whatever opened the page can refresh the event's count.
  final VoidCallback? onRefunded;

  /// True when tickets were refunded while it was open, so the caller reloads the event's
  /// `ticketCount` / `viewerIsGoing`.
  static Future<bool> open(BuildContext context, StudioEvent event) async {
    var refunded = false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => EventTicketPage(event: event, onRefunded: () => refunded = true)),
    );
    return refunded;
  }

  @override
  State<EventTicketPage> createState() => _EventTicketPageState();
}

class _EventTicketPageState extends State<EventTicketPage> {
  final _pages = PageController();
  List<EventTicket>? _tickets;
  bool _failed = false;
  int _index = 0;
  bool _refunding = false;

  @override
  void initState() {
    super.initState();
    _tickets = widget.tickets;
    if (_tickets == null) _load();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final tickets = await EventService.instance.myTickets(widget.event.id);
      if (mounted) setState(() => _tickets = tickets);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Refund the ticket on screen, or every refundable one in its order (Phase 4.1). The
  /// confirmation names the amount the server will return.
  Future<void> _refund(EventTicket ticket) async {
    final orderId = ticket.orderId;
    final tickets = _tickets;
    if (orderId == null || tickets == null || _refunding) return;
    setState(() => _refunding = true);
    final service = EventService.instance;
    EventOrderStatus? order;
    var types = widget.event.ticketTypes;
    try {
      order = await service.getOrder(widget.event.id, orderId);
    } catch (_) {
      // The confirmation goes without the amount.
    }
    if (types.isEmpty) {
      try {
        types = (await service.getById(widget.event.id)).ticketTypes;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _refunding = false);
    final prices = {for (final t in types.reversed) t.name: t.priceCents};
    final inOrder = tickets.where((t) => t.orderId == orderId).toList();
    final live = order?.ticketCount ?? inOrder.length;
    final refundable = inOrder.where((t) => t.refundable).toList();
    int? amount(List<EventTicket> picked) =>
        ticketRefundCents(order: order, unitPrices: [for (final t in picked) prices[t.typeName]], liveInOrder: live);
    final one = amount([ticket]);
    final all = refundable.length > 1 ? amount(refundable) : null;
    String money(int? cents) => cents == null ? '' : ' ${formatMoney(cents)}';
    String? choice;
    if (refundable.length > 1) {
      choice = await showStudioSheet<String>(
        context: context,
        builder: (sheetContext) {
          final c = sheetContext.studio;
          return StudioSheet(
            horizontalPadding: StudioSpace.marginForm,
            gap: 14,
            children: [
              Text('Refund tickets?', style: StudioType.title22(color: c.textPrimary)),
              Text(
                'The money goes back to your card. It may take a few days to appear.',
                style: StudioType.body14(color: c.textSecondary),
              ),
              const SizedBox(height: 2),
              StudioButton(
                label: 'Refund this ticket${money(one)}',
                onPressed: () => Navigator.pop(sheetContext, 'one'),
              ),
              StudioButton(
                label: 'Refund all ${refundable.length} tickets${money(all)}',
                variant: StudioButtonVariant.outline,
                height: 52,
                onPressed: () => Navigator.pop(sheetContext, 'all'),
              ),
              StudioButton(
                label: 'Keep tickets',
                variant: StudioButtonVariant.text,
                onPressed: () => Navigator.pop(sheetContext),
              ),
            ],
          );
        },
      );
    } else {
      final ok = await showStudioConfirm(
        context,
        title: 'Refund this ticket?',
        message: one == null
            ? 'The money goes back to your card. It may take a few days to appear.'
            : "We'll refund ${formatMoney(one)} to your card. It may take a few days to appear.",
        confirmLabel: 'Refund',
        cancelLabel: 'Keep ticket',
      );
      choice = ok ? 'one' : null;
    }
    if (choice == null || !mounted) return;
    setState(() => _refunding = true);
    try {
      final result = await service.refundTickets(
        widget.event.id,
        orderId,
        ticketIds: choice == 'all' ? null : [ticket.id],
      );
      if (!mounted) return;
      widget.onRefunded?.call();
      showStudioToast(
        context,
        result.amountCents > 0 ? 'Refunded ${formatMoney(result.amountCents)}' : 'Refunded',
      );
    } on ApiException catch (e) {
      if (mounted) showStudioToast(context, e.message, icon: null);
    } catch (_) {
      if (mounted) showStudioToast(context, "The refund didn't go through. Try again.", icon: null);
    }
    if (!mounted) return;
    setState(() => _refunding = false);
    await _load();
    if (!mounted) return;
    setState(() => _index = 0);
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final tickets = _tickets;
    final safe = MediaQuery.viewPaddingOf(context).bottom;
    final current = tickets == null || tickets.isEmpty ? null : tickets[_index.clamp(0, tickets.length - 1)];

    Widget body;
    if (tickets == null) {
      body = Center(
        child: _failed
            ? StudioEmptyState(title: "Your tickets didn't load", actionLabel: 'Try again', onAction: _load)
            : SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary),
              ),
      );
    } else if (tickets.isEmpty) {
      body = const Center(
        child: StudioEmptyState(
          title: 'No tickets for this event',
          message: 'Tickets you get for it show up here.',
        ),
      );
    } else {
      final many = tickets.length > 1;
      body = ListView(
        padding: const EdgeInsets.only(top: 12),
        children: [
          // The pager is as tall as a card: an unseen copy of the first sets the height (the
          // name wraps, and text can be larger), and the pages fill it.
          SizedToFirst(
            measure: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: EventTicketCard(event: widget.event, ticket: tickets.first, position: 1, of: tickets.length),
            ),
            child: PageView.builder(
                  controller: _pages,
                  itemCount: tickets.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: EventTicketCard(
                      event: widget.event,
                      ticket: tickets[i],
                      position: i + 1,
                      of: tickets.length,
                    ),
                  ),
            ),
          ),
          if (many) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < tickets.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  AnimatedContainer(
                    duration: StudioMotion.quick,
                    width: i == _index ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _index ? c.textPrimary : c.lineStrong,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              many
                  ? 'Swipe for your other ${tickets.length == 2 ? 'ticket' : 'tickets'}. '
                        'Turn your brightness up at the door.'
                  : 'Turn your brightness up at the door.',
              textAlign: TextAlign.center,
              style: StudioType.label13(color: c.textSecondary),
            ),
          ),
          if (widget.event.rescheduledAt != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                rescheduledNote(widget.event),
                textAlign: TextAlign.center,
                style: StudioType.label13(color: c.textSecondary),
              ),
            ),
          ],
          if (current != null && current.refundable && current.orderId != null) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: StudioButton(
                key: const ValueKey('refund-ticket'),
                label: 'Refund this ticket',
                variant: StudioButtonVariant.text,
                loading: _refunding,
                onPressed: _refunding ? null : () => _refund(current),
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      );
    }

    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: 'Ticket'),
      body: body,
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(24, 8, 24, safe > 0 ? safe : StudioSize.noInsetBottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (current?.orderId case final orderId? when EventWalletButton.showsFor(current!.walletPasses)) ...[
              EventWalletButton(
                key: ValueKey('wallet-${current.id}'),
                eventId: widget.event.id,
                orderId: orderId,
                passes: current.walletPasses,
                ticketId: current.id,
              ),
              const SizedBox(height: 10),
            ],
            StudioButton(
              label: 'Directions',
              variant: StudioButtonVariant.outline,
              height: 50,
              onPressed: () => openEventDirections(context, widget.event),
            ),
          ],
        ),
      ),
    );
  }
}

/// What refunding [unitPrices] (one entry per ticket; null when its price is unknown) of an
/// order returns, as the server works it out (`ticket_refunds._split`): the tickets' prices
/// plus their tax, or exactly what's left when they are the order's last [liveInOrder]
/// tickets. Null without the order's totals.
@visibleForTesting
int? ticketRefundCents({required EventOrderStatus? order, required List<int?> unitPrices, required int liveInOrder}) {
  final total = order?.totalCents;
  if (order == null || total == null || unitPrices.isEmpty) return null;
  final remaining = math.max(0, total - order.refundedCents);
  if (unitPrices.length >= liveInOrder) return remaining;
  if (unitPrices.any((p) => p == null)) {
    return liveInOrder <= 0 ? null : (remaining * unitPrices.length / liveInOrder).round();
  }
  final subtotal = unitPrices.fold<int>(0, (sum, p) => sum + p!);
  final tax = _taxFor(subtotal, orderSubtotal: order.subtotalCents ?? total - (order.taxCents ?? 0), orderTax: order.taxCents ?? 0);
  return math.min(subtotal + tax, remaining);
}

/// The server's tax on [cents] (`(cents × bps + 5000) ÷ 10000`), with the rate read back from
/// the order's own subtotal and tax. When several rates fit the order, the roundest one (a
/// configured rate like 8.25 % is 825) is taken; the order's ratio is the last resort.
int _taxFor(int cents, {required int orderSubtotal, required int orderTax}) {
  if (cents <= 0 || orderTax <= 0 || orderSubtotal <= 0) return 0;
  int roundness(int bps) => bps % 100 == 0 ? 3 : bps % 25 == 0 ? 2 : bps % 5 == 0 ? 1 : 0;
  int? best;
  for (var bps = 1; bps <= 10000; bps++) {
    if ((orderSubtotal * bps + 5000) ~/ 10000 != orderTax) continue;
    if (best == null || roundness(bps) > roundness(best)) best = bps;
  }
  if (best == null) return (cents * orderTax / orderSubtotal).round();
  return (cents * best + 5000) ~/ 10000;
}

/// One ticket (`EvTicket`, testing fix #30), styled like a boarding pass: a 2 px iridescent
/// edge (115°) that drifts slowly (8 s; still with reduced motion) around a white card at
/// radius 20. The Studio 3 logo top left; DATE and STARTS (the start time with its zone,
/// decision #30: no doors time) top right; the venue in Mono capitals over the event name
/// 26/500; a dashed tear line with half-circle notches in the page's ground; TICKET, AGE and
/// ADMIT "1 of 2"; the QR code (150) in a bordered panel, with the ticket number in Mono 11
/// and "Bring your ID" for 21+. White in both themes so the code always scans.
class EventTicketCard extends StatelessWidget {
  const EventTicketCard({
    super.key,
    required this.event,
    required this.ticket,
    required this.position,
    required this.of,
  });

  final StudioEvent event;
  final EventTicket ticket;
  final int position;
  final int of;

  static const _graphite = Color(0xFF6B6B6B);

  /// The AGE field: "21+", "18+", "All ages"; null hides it (an older server).
  static String? ageLabel(String? ageLimit) => switch (ageLimit) {
    null || '' => null,
    'all' => 'All ages',
    '18' || '21' => '$ageLimit+',
    final other => other,
  };

  @override
  Widget build(BuildContext context) {
    const ink = StudioColors.ink;
    final place = [event.venue, ?eventCity(event)].where((p) => p.isNotEmpty).join(', ');
    final used = ticket.scannedAt != null;
    final age = ageLabel(event.ageLimit);
    final start = event.localStart;
    final hour = start.hour % 12 == 0 ? 12 : start.hour % 12;
    final starts = '$hour:${start.minute.toString().padLeft(2, '0')} ${start.hour < 12 ? 'AM' : 'PM'}'
        '${event.zoneLabel.isEmpty ? '' : ' ${event.zoneLabel}'}';
    final number = [
      ticket.label,
      if (event.ageLimit == '21') 'Bring your ID',
      if (used) 'Scanned in',
    ].join(' · ');
    return Align(
      alignment: Alignment.topCenter,
      child: TicketHoloEdge(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Row(
                  children: [
                    const _TicketLogo(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _TicketField(key: const ValueKey('ticket-date'), label: 'DATE', value: eventDayLabel(event), end: true),
                              const SizedBox(width: 18),
                              _TicketField(key: const ValueKey('ticket-starts'), label: 'STARTS', value: starts, end: true),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (place.isNotEmpty) ...[
                      Text(
                        place.toUpperCase(),
                        key: const ValueKey('ticket-venue'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: StudioType.mono(10, letterSpacing: 0.8, color: _graphite),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      event.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: StudioType.sans(26, weight: StudioType.medium, height: 1.1, letterSpacing: -0.6, color: ink),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const _TearLine(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _TicketField(key: const ValueKey('ticket-type'), label: 'TICKET', value: ticket.typeName)),
                    if (age != null) ...[
                      const SizedBox(width: 16),
                      _TicketField(key: const ValueKey('ticket-age'), label: 'AGE', value: age),
                    ],
                    const SizedBox(width: 16),
                    _TicketField(key: const ValueKey('ticket-admit'), label: 'ADMIT', value: '$position of $of', end: true),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  children: [
                    Container(
                      key: const ValueKey('ticket-qr-panel'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: Border.all(color: StudioColors.light.line),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Semantics(
                        label: used ? 'Ticket QR code, scanned in' : 'Ticket QR code',
                        image: true,
                        child: Opacity(
                          opacity: used ? 0.25 : 1,
                          child: QrImageView(
                            data: ticket.code,
                            size: 150,
                            padding: EdgeInsets.zero,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: ink),
                            dataModuleStyle: const QrDataModuleStyle(
                              dataModuleShape: QrDataModuleShape.square,
                              color: ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      number,
                      key: const ValueKey('ticket-number'),
                      textAlign: TextAlign.center,
                      // The ticket is white in both themes, so the grey is fixed: Graphite, as
                      // the field labels (the canvas's #8E8E8E is under 4.5:1 on white).
                      style: StudioType.mono(11, color: _graphite),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The three-circle mark (22) and the "studio 3" wordmark (15), in Ink.
class _TicketLogo extends StatelessWidget {
  const _TicketLogo();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Studio 3',
      image: true,
      excludeSemantics: true,
      child: Row(
        key: const ValueKey('ticket-logo'),
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(StudioBrandAssets.mark(white: false), width: 22),
          const SizedBox(width: 6),
          SvgPicture.asset(StudioBrandAssets.headerWordmark(white: false), height: 15),
        ],
      ),
    );
  }
}

/// A labelled field: Mono 10 capitals in Graphite (0.8 tracking) over the value 15 in Ink.
class _TicketField extends StatelessWidget {
  const _TicketField({super.key, required this.label, required this.value, this.end = false});

  final String label;
  final String value;

  /// Right-aligned (the last field in a row).
  final bool end;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: StudioType.mono(10, letterSpacing: 0.8, color: EventTicketCard._graphite)),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: StudioType.sans(15, color: StudioColors.ink),
        ),
      ],
    );
  }
}

/// The tear line: dashed, 20 in from each side, with a 20 half-circle notch at each edge in
/// the page's own ground, so the card reads as torn there.
class _TearLine extends StatelessWidget {
  const _TearLine();

  @override
  Widget build(BuildContext context) {
    final ground = context.studio.background;
    Widget notch(Key key) => Container(
      key: key,
      width: 20,
      height: 20,
      decoration: BoxDecoration(color: ground, shape: BoxShape.circle),
    );
    return SizedBox(
      height: 1,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned(
            left: 20,
            right: 20,
            top: 0,
            height: 1,
            child: CustomPaint(painter: _DashedLine(Color(0xFFD4D4D0))),
          ),
          // Over the 2 px edge and 11 past it, as the canvas has them.
          Positioned(left: -13, top: -9.5, child: notch(const ValueKey('ticket-notch-left'))),
          Positioned(right: -13, top: -9.5, child: notch(const ValueKey('ticket-notch-right'))),
        ],
      ),
    );
  }
}

/// The ticket's 2 px iridescent edge at radius 22. The colours drift slowly across it, one
/// full turn in [period] (the canvas's `holo` animation), and hold still with reduced motion.
class TicketHoloEdge extends StatefulWidget {
  const TicketHoloEdge({super.key, required this.child});

  /// Off in widget tests (test/flutter_test_config.dart), so a screen with a ticket still
  /// settles; the edge's own tests turn it on.
  @visibleForTesting
  static bool debugAnimate = true;

  static const Duration period = Duration(seconds: 8);

  final Widget child;

  @override
  State<TicketHoloEdge> createState() => _TicketHoloEdgeState();
}

class _TicketHoloEdgeState extends State<TicketHoloEdge> with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(vsync: this, duration: TicketHoloEdge.period);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moves = TicketHoloEdge.debugAnimate && !MediaQuery.disableAnimationsOf(context);
    if (moves && !_drift.isAnimating) {
      _drift.repeat();
    } else if (!moves && _drift.isAnimating) {
      _drift
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _drift,
      child: widget.child,
      builder: (context, child) => Container(
        key: const ValueKey('ticket-holo-edge'),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(22)),
          // Twice the card's size at 115° (`background-size: 200%`), repeated, slid along its
          // own direction: one full stretch per turn, so the loop has no jump.
          gradient: LinearGradient(
            begin: const Alignment(-1, -0.47),
            end: const Alignment(3, 1.41),
            colors: StudioColors.iridescentStops,
            stops: StudioColors.iridescentPositions,
            tileMode: TileMode.repeated,
            transform: _Drift(_drift.value),
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Moves the doubled gradient by [t] of its length along its own direction.
class _Drift extends GradientTransform {
  const _Drift(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(-bounds.width * 2 * t, -bounds.height * 0.94 * t, 0);
}

/// `border-bottom: 1px dashed`.
class _DashedLine extends CustomPainter {
  const _DashedLine(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dash = 3.0;
    for (var x = 0.0; x < size.width; x += dash * 2) {
      canvas.drawLine(Offset(x, 0.5), Offset(x + dash, 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedLine old) => old.color != color;
}

/// Gives [child] the height [measure] takes at the same width: [measure] is laid out but never
/// painted, touched, read out or found by tests (it isn't on screen), and its animations are
/// paused. For a pager whose pages are as tall as their content.
@visibleForTesting
class SizedToFirst extends MultiChildRenderObjectWidget {
  SizedToFirst({super.key, required Widget measure, required Widget child})
    : super(children: [TickerMode(enabled: false, child: measure), child]);

  @override
  MultiChildRenderObjectElement createElement() => _SizedToFirstElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizedToFirst();
}

class _SizedToFirstElement extends MultiChildRenderObjectElement {
  _SizedToFirstElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) => children.skip(1).forEach(visitor);
}

class _SizedToFirstParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSizedToFirst extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SizedToFirstParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SizedToFirstParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SizedToFirstParentData) child.parentData = _SizedToFirstParentData();
  }

  RenderBox get _measure => firstChild!;
  RenderBox get _shown => lastChild!;

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _measure.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final height = constraints.constrainHeight(_measure.size.height);
    _shown.layout(BoxConstraints.tight(Size(width, height)));
    size = Size(width, height);
  }

  @override
  void paint(PaintingContext context, Offset offset) => context.paintChild(_shown, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _shown.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_shown);

}
