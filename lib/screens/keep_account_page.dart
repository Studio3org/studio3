import 'package:flutter/material.dart';

import '../services/account_return.dart';
import '../services/auth_service.dart';
import '../utils/app_routes.dart';
import '../widgets/auth_ui.dart';
import '../widgets/studio/studio.dart';

/// Shown when someone logs in to an account that is waiting to be deleted (the
/// deactivate/delete plan, 18 Dec 2026): "Your account will be deleted on …", Keep account
/// (restores it and signs in) or Log out (back to the login screen; the deletion goes ahead).
class KeepAccountPage extends StatefulWidget {
  const KeepAccountPage({super.key, required this.pending});

  final AccountPendingDeletion pending;

  @override
  State<KeepAccountPage> createState() => _KeepAccountPageState();
}

class _KeepAccountPageState extends State<KeepAccountPage> {
  bool _loading = false;

  Future<void> _keep() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await AuthService.instance.restoreAccount(widget.pending.restoreToken);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, resolvePostAuthRoute(), (_) => false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showAuthError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final date = widget.pending.deletionDate;
    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: ''),
      body: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(24, 18, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Keep your account?',
              style: StudioType.sans(24, weight: StudioType.medium, letterSpacing: -0.4, color: c.textPrimary),
            ),
            const SizedBox(height: 14),
            Text(
              date != null
                  ? 'Your account will be deleted on ${accountDate(date)}. Keep it to cancel the deletion '
                        'and log in.'
                  : 'Your account is set to be deleted. Keep it to cancel the deletion and log in.',
              style: StudioType.sans(15, height: 1.5, color: c.textSecondary),
            ),
            const Spacer(),
            StudioButton(label: 'Keep account', loading: _loading, onPressed: _loading ? null : _keep),
            const SizedBox(height: 8),
            StudioButton(
              label: 'Log out',
              variant: StudioButtonVariant.text,
              onPressed: _loading ? null : () => Navigator.maybePop(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// For the login screens: if [error] is the "waiting to be deleted" answer, opens
/// [KeepAccountPage] and returns true.
bool openKeepAccountIfPending(BuildContext context, Object error) {
  if (error is! AccountPendingDeletion) return false;
  Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => KeepAccountPage(pending: error)));
  return true;
}
