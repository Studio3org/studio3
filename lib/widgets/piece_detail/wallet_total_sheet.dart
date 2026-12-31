import 'package:flutter/material.dart';

import '../../models/address.dart';
import '../../models/collect_checkout.dart';
import '../../models/order.dart';
import '../../theme/studio_colors.dart';
import '../../theme/studio_metrics.dart';
import '../../theme/studio_type.dart';
import '../../utils/money_format.dart' show formatMoneyAmount;
import '../studio/studio_button.dart';
import '../studio/studio_sheet.dart';

/// After Apple Pay or Google Pay, when the order's total isn't the figure the wallet sheet
/// showed (insurance, or shipping without an estimate, is only priced once the full address
/// is known): "Your total" with the order's own lines, "Pay $X" with the same wallet card,
/// and Cancel (nothing charged). Returns true to pay.
class WalletTotalSheet extends StatelessWidget {
  const WalletTotalSheet({super.key, required this.order, required this.wallet, required this.address});

  final Order order;
  final CollectPaymentMethod wallet;
  final Address address;

  static Future<bool> show(
    BuildContext context, {
    required Order order,
    required CollectPaymentMethod wallet,
    required Address address,
  }) async {
    final pay = await showStudioSheet<bool>(
      context: context,
      builder: (_) => WalletTotalSheet(order: order, wallet: wallet, address: address),
    );
    return pay ?? false;
  }

  static String _usd(int cents) {
    final amount = formatMoneyAmount(cents);
    return '\$${amount.contains('.') ? amount : '$amount.00'}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final insurance = order.insuranceCents;
    final place = [address.line1, address.city, address.state].where((p) => p.trim().isNotEmpty).join(', ');

    Widget line(String label, int cents, {bool strong = false}) {
      final style = strong
          ? StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary)
          : StudioType.body14(color: c.textPrimary);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(label, style: strong ? style : StudioType.body14(color: c.textSecondary)),
            const Spacer(),
            Text(_usd(cents), style: style),
          ],
        ),
      );
    }

    return StudioSheet(
      horizontalPadding: 24,
      gap: 14,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your total',
              style: StudioType.sans(22, weight: StudioType.medium, color: c.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              'Shipping is priced for $place. Nothing is charged until you pay.',
              style: StudioType.body15(height: 1.45, color: c.textSecondary),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line('Artwork', order.artworkCents),
            line('Shipping', order.shippingCents - insurance),
            if (insurance > 0) line('Insurance', insurance),
            line('Sales tax', order.taxCents),
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
              child: line('Total', order.totalCents, strong: true),
            ),
          ],
        ),
        StudioButton(
          label: 'Pay ${_usd(order.totalCents)} with ${wallet.label}',
          height: StudioSize.buttonPrimaryTall,
          onPressed: () => Navigator.pop(context, true),
        ),
        StudioButton(
          label: 'Cancel',
          variant: StudioButtonVariant.text,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
  }
}
