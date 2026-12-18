import 'package:flutter/material.dart';

import '../models/piece_summary.dart';
import '../services/account_return.dart';
import '../services/api_exception.dart';
import 'studio/studio.dart';

/// After a sign-in that brought the account back (the deactivate/delete plan, 18 Dec 2026):
/// "Welcome back", then, for a seller who left with things for sale, "Keep selling on
/// Studio 3?" and "Put these back on sale?". Called by the home screen once it's up.
Future<void> showWelcomeBack(BuildContext context) async {
  final note = AccountReturn.instance.take();
  if (note.restoredFrom != null) {
    showStudioToast(context, 'Welcome back');
  }
  final seller = note.sellerReturn;
  if (seller == null || (seller.pieces == 0 && seller.auctions == 0) || !context.mounted) return;

  final keep = await showStudioSheet<bool>(context: context, builder: (_) => const _KeepSellingSheet());
  if (!context.mounted) return;
  if (keep != true) {
    // "Not now" and a dismissed sheet both mean not now: selling goes off until they turn it on.
    await _answer(context, keepSelling: false);
    return;
  }
  var pieces = const <PieceSummary>[];
  if (seller.pieces > 0) {
    try {
      pieces = await AccountReturn.instance.sellerReturnPieces();
    } catch (_) {}
  }
  if (!context.mounted) return;
  final relist = pieces.isEmpty && seller.auctions == 0
      ? false
      : await showStudioSheet<bool>(
            context: context,
            builder: (_) => _RelistSheet(pieces: pieces, auctions: seller.auctions),
          ) ==
          true;
  if (!context.mounted) return;
  await _answer(context, keepSelling: true, relist: relist && pieces.isNotEmpty);
}

Future<void> _answer(BuildContext context, {required bool keepSelling, bool relist = false}) async {
  try {
    final relisted = await AccountReturn.instance.answerSellerReturn(keepSelling: keepSelling, relist: relist);
    if (relisted > 0 && context.mounted) {
      showStudioToast(context, relisted == 1 ? '1 piece is back on sale' : '$relisted pieces are back on sale');
    }
  } on ApiException catch (e) {
    // "Finish payout setup before putting pieces back on sale.": they stay off sale, and
    // selling stays on so they can set up payouts and put them back themselves.
    if (!context.mounted) return;
    showStudioToast(context, e.message, icon: null);
    if (relist) {
      try {
        await AccountReturn.instance.answerSellerReturn(keepSelling: true);
      } catch (_) {}
    }
  } catch (_) {
    // Offline: asked again next time they sign in.
  }
}

class _KeepSellingSheet extends StatelessWidget {
  const _KeepSellingSheet();

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 14,
      children: [
        Text('Keep selling on Studio 3?', style: StudioType.title22(color: c.textPrimary)),
        Text(
          'Your pieces were taken off sale while you were away.',
          style: StudioType.body14(color: c.textSecondary),
        ),
        const SizedBox(height: 4),
        StudioButton(label: 'Yes, keep selling', onPressed: () => Navigator.pop(context, true)),
        StudioButton(
          label: 'Not now',
          variant: StudioButtonVariant.text,
          onPressed: () => Navigator.pop(context, false),
        ),
      ],
    );
  }
}

class _RelistSheet extends StatelessWidget {
  const _RelistSheet({required this.pieces, required this.auctions});

  final List<PieceSummary> pieces;
  final int auctions;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final body = StudioType.body14(color: c.textSecondary);
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 12,
      children: [
        Text(
          pieces.isEmpty ? 'Your auctions' : 'Put these back on sale?',
          style: StudioType.title22(color: c.textPrimary),
        ),
        for (final piece in pieces.take(5))
          Text(piece.title.isEmpty ? 'Untitled' : piece.title, style: StudioType.body14(color: c.textPrimary)),
        if (pieces.length > 5) Text('and ${pieces.length - 5} more', style: body),
        if (auctions > 0)
          Text(
            auctions == 1
                ? 'Your auction ended while you were away. You can start it again from the piece.'
                : 'Your $auctions auctions ended while you were away. You can start them again from each piece.',
            style: body,
          ),
        const SizedBox(height: 4),
        if (pieces.isNotEmpty) ...[
          StudioButton(label: 'Put back on sale', onPressed: () => Navigator.pop(context, true)),
          StudioButton(
            label: "I'll do it later",
            variant: StudioButtonVariant.text,
            onPressed: () => Navigator.pop(context, false),
          ),
        ] else
          StudioButton(label: 'OK', onPressed: () => Navigator.pop(context, false)),
      ],
    );
  }
}
