import 'package:flutter/material.dart';

import '../../models/address.dart';
import '../../services/address_service.dart';
import '../../services/api_exception.dart';
import '../../utils/payout_setup.dart';
import '../piece_detail/collect_shipping_sheet.dart';
import '../studio/studio_sheet.dart';
import '../studio/studio_toast.dart';

/// Picks the artist's pickup address (FRONTEND_HANDOFF 8.1, B31): the saved-address picker
/// titled "Pickup address", then `PUT /api/user/me/pickup-address`. The server's 400s ("US
/// only", "Add a phone number…") are toasted as they are. Returns the address once it is set.
Future<Address?> choosePickupAddress(
  BuildContext context, {
  Address? current,
  @visibleForTesting Future<Address?> Function(BuildContext context)? debugPick,
}) async {
  final picked = debugPick != null
      ? await debugPick(context)
      : await CollectShippingSheet.show(context, initial: current, title: 'Pickup address');
  if (picked == null || !context.mounted) return null;
  try {
    final saved = await AddressService.instance.setPickupAddress(picked.id);
    if (context.mounted) showStudioToast(context, 'Pickup address saved');
    return saved ?? picked;
  } on ApiException catch (e) {
    if (context.mounted) showStudioToast(context, e.message, icon: null, duration: const Duration(seconds: 5));
  } catch (_) {
    if (context.mounted) showStudioToast(context, "Couldn't save the pickup address.", icon: null);
  }
  return null;
}

/// Whether a listing refusal names the pickup address (8.1: "To sell this piece, add its …
/// pickup address (Settings, Selling).").
bool mentionsPickupAddress(String message) => message.toLowerCase().contains('pickup address');

/// A refused listing: the server's message as it is; when it names the pickup address, the
/// toast offers to set it there and then, and when it is about payouts, to finish them.
void showListingError(BuildContext context, String message) {
  final pickup = mentionsPickupAddress(message);
  final payouts = !pickup && isPayoutSetupRequiredMessage(message);
  showStudioToast(
    context,
    message,
    icon: null,
    duration: const Duration(seconds: 6),
    actionLabel: pickup
        ? 'Pickup address'
        : payouts
        ? 'Set up payouts'
        : null,
    onAction: pickup
        ? () {
            if (context.mounted) choosePickupAddress(context);
          }
        : payouts
        ? () {
            if (context.mounted) openPayoutSetup(context);
          }
        : null,
  );
}

/// Before a piece goes up for sale: the courier collects it from the artist's pickup address,
/// and the server refuses a sale listing without one (FRONTEND_HANDOFF 8.1). Asking here, as
/// the artist leaves the details step, beats a refusal on the very last tap. True when an
/// address is set (or was just added); false keeps the artist where they are. When the check
/// itself fails (offline), it lets them carry on: the server's own refusal still explains.
Future<bool> ensurePickupAddress(
  BuildContext context, {
  @visibleForTesting Future<Address?> Function()? debugCurrent,
  @visibleForTesting Future<Address?> Function(BuildContext context)? debugPick,
}) async {
  Address? current;
  try {
    current = await (debugCurrent ?? AddressService.instance.getPickupAddress)();
  } catch (_) {
    return true;
  }
  if (current != null) return true;
  if (!context.mounted) return false;
  final add = await showStudioConfirm(
    context,
    title: 'Add your pickup address',
    message: 'The courier collects sold pieces from here, so a piece can\'t go up for sale without '
        'it. Use a US address with a phone number. Buyers never see it.',
    confirmLabel: 'Add pickup address',
    cancelLabel: 'Not now',
  );
  if (!add || !context.mounted) return false;
  final saved = await choosePickupAddress(context, debugPick: debugPick);
  return saved != null;
}
