import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/order.dart';
import '../services/api_exception.dart';
import '../services/order_service.dart';
import '../services/piece_service.dart';
import '../widgets/orders/order_row.dart';
import '../widgets/orders/report_issue_sheet.dart';
import '../widgets/piece_detail/collected_bar.dart' show DeliveryTracker, PieceDelivery;
import '../widgets/settings_tile.dart' show SettingsSectionLabel;
import '../widgets/sized_network_image.dart';
import '../widgets/studio/studio.dart';

class OrderDetailPage extends StatefulWidget {
  const OrderDetailPage({
    super.key,
    required this.orderId,
    this.isSeller = false,
    this.arrivalWindow,
    this.debugOrder,
  });

  final String orderId;
  final bool isSeller;

  /// The piece's `viewerOrder.arrivalWindow`, when the piece page opens this: the order
  /// endpoints don't carry it. Without it, the piece is asked while the order is on its way.
  final ArrivalWindow? arrivalWindow;

  /// For tests: the order, instead of asking the server.
  @visibleForTesting
  final Order? debugOrder;

  @override
  State<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends State<OrderDetailPage> {
  Order? _order;
  bool _loading = true;
  bool _updating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final given = widget.debugOrder;
    if (given != null) {
      setState(() {
        _order = given.withArrivalWindow(widget.arrivalWindow);
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final order = await OrderService.instance.getOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = order.withArrivalWindow(widget.arrivalWindow ?? _order?.arrivalWindow);
        _loading = false;
      });
      _loadArrivalWindow();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Could not load order';
        _loading = false;
      });
    }
  }

  /// The estimated arrival (FRONTEND_HANDOFF, 11 Dec) is on the piece's `viewerOrder` only:
  /// read it there while the order is on its way. Best effort; nothing shows without it.
  Future<void> _loadArrivalWindow() async {
    final order = _order;
    if (order == null || order.arrivalWindow != null || order.shipment == null) return;
    if (order.status != 'paid' && order.status != 'shipped') return;
    final pieceId = order.items.isEmpty ? null : order.items.first.pieceId;
    if (pieceId == null || pieceId.isEmpty) return;
    try {
      final piece = await PieceService.instance.getById(pieceId);
      final viewerOrder = piece.viewerOrder;
      if (!mounted || viewerOrder == null || viewerOrder.id != order.id) return;
      final current = _order;
      if (current == null) return;
      setState(() => _order = current.withArrivalWindow(viewerOrder.arrivalWindow));
    } catch (_) {
      // No estimate.
    }
  }

  /// Cancels the order (FRONTEND_HANDOFF 2.1). Before payment either side may. Once paid only
  /// the artist can, after a confirmation, and the server refunds the buyer in full: the order
  /// comes back `refunded`.
  Future<void> _cancel(Order order) async {
    final refunds = order.status == 'paid';
    if (refunds) {
      final confirmed = await showStudioConfirm(
        context,
        title: 'Cancel this sale?',
        message: 'The buyer will be refunded in full and the piece goes back on sale.',
        confirmLabel: 'Cancel sale',
        cancelLabel: 'Keep sale',
      );
      if (!confirmed || !mounted) return;
    }
    setState(() => _updating = true);
    try {
      final updated = await OrderService.instance.updateOrderStatus(widget.orderId, 'cancelled');
      if (!mounted) return;
      setState(() {
        _order = updated;
        _updating = false;
      });
      if (refunds && updated.status == 'refunded') {
        showStudioToast(context, 'Sale cancelled. The buyer is being refunded.');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _updating = false);
      showStudioToast(context, cancelErrorMessage(e), icon: null);
      // "Already going through": the payment is landing, so the order is about to be paid.
      if (e.statusCode == 409) _load();
    } catch (_) {
      if (!mounted) return;
      setState(() => _updating = false);
      showStudioToast(context, 'Could not update order', icon: null);
    }
  }

  /// "Confirm received" (FRONTEND_HANDOFF 8.4): the buyer says it arrived, which completes the
  /// order and pays the artist.
  Future<void> _confirmReceived() async {
    setState(() => _updating = true);
    try {
      final updated = await OrderService.instance.confirmReceived(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = updated.withArrivalWindow(_order?.arrivalWindow);
        _updating = false;
      });
      showStudioToast(context, 'Thanks for confirming');
    } catch (e) {
      if (!mounted) return;
      setState(() => _updating = false);
      showStudioToast(context, e is ApiException ? e.message : 'Could not confirm. Try again.', icon: null);
    }
  }

  /// "Track shipment": Convelio's tracking page, outside the app.
  Future<void> _track(String url) async {
    try {
      final launched = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!launched && mounted) showStudioToast(context, "Couldn't open tracking", icon: null);
    } catch (_) {
      if (mounted) showStudioToast(context, "Couldn't open tracking", icon: null);
    }
  }

  /// "Report an issue" (FRONTEND_HANDOFF 2.1): the buyer's route once an order is paid. It
  /// holds the artist's payment and opens a dispute; the order comes back `disputed`. What
  /// happened, photos (required for damage) and the description (11 Dec).
  Future<void> _reportIssue() async {
    final report = await showStudioSheet<ReportIssueResult>(
      context: context,
      builder: (_) => ReportIssueSheet(deliveredAt: _order?.deliveredAt),
    );
    if (report == null || report.reason.isEmpty || !mounted) return;
    setState(() => _updating = true);
    try {
      final updated = await OrderService.instance.reportIssue(
        widget.orderId,
        report.reason,
        kind: report.kind,
        photoUrls: report.photoUrls,
      );
      if (!mounted) return;
      setState(() {
        _order = updated.withArrivalWindow(_order?.arrivalWindow);
        _updating = false;
      });
      showStudioToast(context, "Thanks. We'll look into it and get back to you.");
    } catch (e) {
      if (!mounted) return;
      setState(() => _updating = false);
      showStudioToast(context, e is ApiException ? e.message : 'Could not report the issue', icon: null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.studio.background,
      appBar: StudioTopBar(context: context, title: 'Order details'),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    final c = context.studio;
    if (_loading) {
      return Center(
        child: SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary),
        ),
      );
    }
    final order = _order;
    if (order == null) {
      return Center(
        child: StudioEmptyState(
          title: "This order didn't load",
          message: _error,
          actionLabel: 'Try again',
          onAction: _load,
        ),
      );
    }

    final address = order.shippingAddress;
    final line = StudioType.body15(color: c.textPrimary);
    final actions = widget.isSeller ? _sellerActions(order) : _buyerActions(order);

    return ListView(
      padding: const EdgeInsets.fromLTRB(StudioSpace.marginForm, 8, StudioSpace.marginForm, 40),
      children: [
        Text('Status', style: StudioType.label13(color: c.textSecondary)),
        const SizedBox(height: 4),
        Text(
          orderStatusLabel(order.status),
          // Ink, except the status colours (Completed green, Cancelled grey).
          style: StudioType.header17(color: orderStatusColor(c, order.status, neutral: c.textPrimary)),
        ),
        if (_arrivalLine(order) case final arrival?) ...[
          const SizedBox(height: 4),
          Text(arrival, style: StudioType.body14(color: c.textSecondary)),
        ],
        ..._disputeSection(order),
        if (address != null) ...[
          const SettingsSectionLabel('Shipping address', top: 28),
          const SizedBox(height: 8),
          Text(address.fullName, style: line),
          Text(address.line1, style: line),
          if (address.line2 != null && address.line2!.isNotEmpty) Text(address.line2!, style: line),
          Text('${address.city}, ${address.state} ${address.zip}', style: line),
        ],
        ..._shippingSection(order),
        const SizedBox(height: 28),
        Text(
          'Order summary',
          style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
        ),
        const SizedBox(height: 6),
        _SummaryLine(label: 'Piece', value: order.artworkDisplay),
        if (order.insuranceCents > 0) ...[
          // Shipping includes the insurance (FRONTEND_HANDOFF 8.3): shown on separate lines.
          _SummaryLine(label: 'Shipping', value: _money(order.shippingCents - order.insuranceCents)),
          _SummaryLine(label: 'Insurance', value: _money(order.insuranceCents)),
        ] else
          _SummaryLine(label: 'Shipping', value: order.shippingDisplay),
        _SummaryLine(label: 'Tax', value: order.taxDisplay),
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.line)),
          ),
          child: _SummaryLine(label: 'Total', value: order.totalDisplay, bold: true),
        ),
        if (actions.isNotEmpty) ...[const SizedBox(height: 28), ...actions],
      ],
    );
  }

  static String _money(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';

  /// "Estimated arrival: Dec 29–Jan 12" while it's on its way (FRONTEND_HANDOFF, 11 Dec), or
  /// "Delivered Dec 20" once the courier delivered it; null when neither is known.
  static String? _arrivalLine(Order order) {
    final window = order.arrivalWindow;
    if (window != null && !window.estimate) return 'Delivered ${PieceDelivery.monthDay(window.from)}';
    final delivered = order.deliveredAt;
    if (delivered != null) return 'Delivered ${PieceDelivery.monthDay(delivered)}';
    if (window == null || const {'completed', 'awaiting_confirmation'}.contains(order.status)) {
      return null;
    }
    return 'Estimated arrival: ${PieceDelivery.arrivalRange(window)}';
  }

  /// The buyer's report (FRONTEND_HANDOFF, 11 Dec): what happened, the description, the photos,
  /// and whether it came after Convelio's 48 hours.
  List<Widget> _disputeSection(Order order) {
    final dispute = order.dispute;
    if (dispute == null || widget.isSeller) return const [];
    final c = context.studio;
    final kind = dispute.kind;
    return [
      const SettingsSectionLabel('Your report', top: 28),
      const SizedBox(height: 8),
      if (kind != null) Text(DisputeKind.label(kind), style: StudioType.body15(color: c.textPrimary)),
      if (dispute.reason.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(dispute.reason, style: StudioType.body14(color: c.textSecondary)),
      ],
      if (dispute.photoUrls.isNotEmpty) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final url in dispute.photoUrls)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedNetworkImage(
                  url: url,
                  width: 64,
                  height: 64,
                  placeholder: ColoredBox(color: c.surface),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          dispute.photoUrls.length == 1 ? '1 photo' : '${dispute.photoUrls.length} photos',
          style: StudioType.caption12(color: c.textSecondary),
        ),
      ],
      if (dispute.late == true) ...[
        const SizedBox(height: 10),
        Text(
          "Reported after 48 hours; Convelio may not cover it. We'll still look into it.",
          style: StudioType.body14(color: c.textPrimary),
        ),
      ],
    ];
  }

  /// Convelio's tracking (FRONTEND_HANDOFF 8.4), when the order carries it: the tracker, a hold
  /// or cancellation, the reference in Mono, and Track shipment.
  List<Widget> _shippingSection(Order order) {
    final shipment = order.shipment;
    if (shipment == null || (shipment.steps.isEmpty && (shipment.trackingUrl ?? '').isEmpty)) return const [];
    final c = context.studio;
    final delivered = order.status == 'awaiting_confirmation' || order.status == 'completed' || shipment.isDelivered;
    final step = delivered ? 3 : (PieceDelivery.trackerStep(shipment) ?? 0);
    final flag = shipment.cancelled ? 'Shipment cancelled' : (shipment.onHold ? 'Shipment on hold' : null);
    final reference = (shipment.reference ?? '').isNotEmpty ? shipment.reference! : shipment.trackingNumber;
    final url = shipment.trackingUrl ?? '';
    return [
      const SettingsSectionLabel('Shipping', top: 28),
      const SizedBox(height: 12),
      DeliveryTracker(step: step, forArtist: widget.isSeller),
      if (flag != null) ...[
        const SizedBox(height: 10),
        Text(flag, style: StudioType.body14(color: c.textPrimary)),
      ],
      if (reference.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(reference, style: StudioType.mono(14, color: c.textPrimary)),
      ],
      if (url.isNotEmpty) ...[
        const SizedBox(height: 14),
        StudioButton(
          label: 'Track shipment',
          variant: StudioButtonVariant.outline,
          onPressed: () => _track(url),
        ),
      ],
    ];
  }

  /// The artist only cancels: shipping is updated by Studio 3 (and Convelio), and completion
  /// comes from the buyer's Confirm received (FRONTEND_HANDOFF 2.1).
  List<Widget> _sellerActions(Order order) {
    final actions = <Widget>[];
    if (order.status == 'pending_payment' || order.status == 'paid') {
      actions.add(_actionButton('Cancel order', () => _cancel(order), secondary: true));
    }
    return actions;
  }

  /// The buyer cancels only before payment; after it, they report an issue instead.
  List<Widget> _buyerActions(Order order) {
    final actions = <Widget>[];
    if (order.status == 'pending_payment') {
      actions.add(_actionButton('Cancel order', () => _cancel(order), secondary: true));
    }
    // Delivered (FRONTEND_HANDOFF 8.4): confirm it, or it completes by itself in 7 days.
    if (order.canConfirmReceipt) {
      // Convelio's insurance needs damage reported within 48 hours of delivery (2 Dec).
      actions.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'Check your artwork and the packaging. Report any damage within 48 hours, with photos.',
            style: StudioType.body14(color: context.studio.textPrimary),
          ),
        ),
      );
      actions.add(_actionButton('Confirm received', _confirmReceived));
      actions.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(
            'or it completes automatically in 7 days',
            textAlign: TextAlign.center,
            style: StudioType.caption12(color: context.studio.textSecondary),
          ),
        ),
      );
    }
    if (order.canReportIssue) {
      actions.add(_actionButton('Report an issue', _reportIssue, secondary: true));
    }
    return actions;
  }

  /// The order's next step in Ink; Cancel order as an outline (never red, `HandoffRules`).
  Widget _actionButton(String label, VoidCallback onTap, {bool secondary = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StudioButton(
        label: label,
        variant: secondary ? StudioButtonVariant.outline : StudioButtonVariant.primary,
        loading: _updating && !secondary,
        onPressed: _updating ? null : onTap,
      ),
    );
  }
}

/// What to show when a cancel is refused. The server's line as it is, except the rare 409 for an
/// artist already paid out: that text is for staff, so the artist is sent to support instead.
@visibleForTesting
String cancelErrorMessage(ApiException e) {
  if (e.statusCode == 409 && e.message.contains('already been paid')) {
    return 'We couldn\'t cancel this sale. Please contact support.';
  }
  return e.message.isNotEmpty ? e.message : 'Could not update order';
}

/// 14 Graphite label and Ink value, 6 above and below; Total 15/500 (the checkout summary).
class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value, this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final strong = StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(label, style: bold ? strong : StudioType.body14(color: c.textSecondary)),
          const Spacer(),
          Text(value, style: bold ? strong : StudioType.body14(color: c.textPrimary)),
        ],
      ),
    );
  }
}
