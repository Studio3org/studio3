import 'package:flutter/material.dart';

import '../services/api_exception.dart';
import '../services/auth_session.dart';
import '../screens/seller/seller_setup_flow.dart';
import '../services/payout_service.dart';
import '../widgets/studio/studio.dart';

/// True when the piece API rejected a listing because Connect is incomplete.
bool isPayoutSetupRequiredMessage(String message) {
  final lower = message.toLowerCase();
  return lower.contains('payout setup') || lower.contains('finish payout');
}

/// Ensures the signed-in user can list a piece for sale.
///
/// Seller profile first (Turn on selling first, then seller setup), then Connect
/// `canListForSale`. Returns true only after a fresh status fetch says they can be paid.
Future<bool> ensureCanListForSale(BuildContext context) async {
  if (!AuthSession.instance.sellerEnabled) {
    if (!await SellerSetupPage.prompt(context)) return false;
    if (!context.mounted) return false;
  }

  try {
    final status = await PayoutService.instance.getStatus();
    if (status.canListForSale) return true;
  } on ApiException catch (e) {
    if (!context.mounted) return false;
    if (e.statusCode == 403) {
      if (!await SellerSetupPage.prompt(context)) return false;
      if (!context.mounted) return false;
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      return false;
    }
  } catch (_) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not check payout setup.')));
    return false;
  }

  if (!context.mounted) return false;
  await SellerSetupPage.resume(context);
  if (!context.mounted) return false;

  try {
    final status = await PayoutService.instance.getStatus();
    return status.canListForSale;
  } catch (_) {
    return AuthSession.instance.canListForSale == true;
  }
}

/// Back into seller setup at Stripe when a listing call 403s for payouts.
Future<void> openPayoutSetup(BuildContext context) {
  return SellerSetupPage.resume(context);
}

/// What [ensurePayoutsReady] decided.
enum PayoutCheck {
  /// Payouts work (or the check couldn't run): carry on selling.
  ready,

  /// The artist chose to post it as not for sale instead.
  notForSale,

  /// Still not ready, or the sheet was closed: stay on this step.
  stay,
}

/// Before a piece goes up for sale: the server refuses a sale listing until Stripe can pay
/// the artist ("Finish payout setup before listing work for sale…", 403). Asking here, as the
/// artist leaves the details step, beats a refusal on the very last tap (client report,
/// 18 Dec 2026). When the check itself fails (offline), it lets them carry on: the server's
/// own refusal still explains.
Future<PayoutCheck> ensurePayoutsReady(
  BuildContext context, {
  @visibleForTesting Future<bool> Function()? debugCanList,
  @visibleForTesting Future<void> Function(BuildContext context)? debugSetUp,
}) async {
  Future<bool> canList() async =>
      debugCanList != null ? debugCanList() : (await PayoutService.instance.getStatus()).canListForSale;
  try {
    if (await canList()) return PayoutCheck.ready;
  } catch (_) {
    return PayoutCheck.ready;
  }
  if (!context.mounted) return PayoutCheck.stay;
  final choice = await showPayoutPrompt(context);
  if (!context.mounted || choice == null) return PayoutCheck.stay;
  if (choice == SellerPromptChoice.notForSale) return PayoutCheck.notForSale;
  if (debugSetUp != null) {
    await debugSetUp(context);
  } else {
    await SellerSetupPage.start(context, returnLabel: 'Back to your draft', startAtStripe: true);
  }
  try {
    return await canList() ? PayoutCheck.ready : PayoutCheck.stay;
  } catch (_) {
    return PayoutCheck.stay;
  }
}

/// "Finish payout setup to sell": the seller profile is on, but Stripe can't pay them yet.
Future<SellerPromptChoice?> showPayoutPrompt(BuildContext context) {
  return showStudioSheet<SellerPromptChoice>(
    context: context,
    builder: (sheetContext) {
      final c = sheetContext.studio;
      return StudioSheet(
        horizontalPadding: StudioSpace.marginForm,
        gap: 0,
        children: [
          const SizedBox(height: 15),
          Text('Finish payout setup to sell', style: StudioType.title22(color: c.textPrimary)),
          const SizedBox(height: 5),
          Text(
            'Stripe still needs a few details before we can pay you when this sells. Your draft '
            'stays here.',
            style: StudioType.sans(15, height: 1.5, color: c.textSecondary),
          ),
          const SizedBox(height: 15),
          StudioButton(
            label: 'Set up payouts',
            height: 54,
            onPressed: () => Navigator.pop(sheetContext, SellerPromptChoice.setUp),
          ),
          const SizedBox(height: 6),
          StudioButton(
            label: 'Post it as not for sale instead',
            variant: StudioButtonVariant.text,
            height: 44,
            onPressed: () => Navigator.pop(sheetContext, SellerPromptChoice.notForSale),
          ),
          const SizedBox(height: 16),
        ],
      );
    },
  );
}
