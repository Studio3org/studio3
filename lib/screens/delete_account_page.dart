import 'package:flutter/material.dart';

import '../models/user_profile.dart';
import '../services/account_return.dart';
import '../services/api_exception.dart';
import '../services/auth_service.dart';
import '../services/device_service.dart';
import '../services/user_service.dart';
import '../utils/app_clock.dart';
import '../widgets/feed_skeleton.dart';
import '../widgets/settings_tile.dart';
import '../widgets/studio/studio.dart';

/// Deactivate or delete account (`SettingsDelete`, Flow 12; Apple requires deletion; the
/// deactivate/delete plan of 18 Dec 2026). While anything is in progress: "Finish these first"
/// and a row for each of the server's blockers (`/api/user/me/deletion-check`), both buttons
/// off. Otherwise: Deactivate (hidden until the next login, once a week) and Delete (hidden
/// now, gone after 30 days unless they log in). Delete asks them to type DELETE; both ask for
/// the password and, optionally, why.
class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key, this.debugCheck});

  /// For tests: the server's check, instead of loading it.
  @visibleForTesting
  final DeletionCheck? debugCheck;

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  DeletionCheck _check = const DeletionCheck(canDelete: true);
  bool _loading = true;
  _Busy? _busy;

  @override
  void initState() {
    super.initState();
    final given = widget.debugCheck;
    if (given != null) {
      _check = given;
      _loading = false;
      return;
    }
    _load();
  }

  /// Reads the server's check. If it can't be read, Delete stays on: the server still refuses
  /// while anything is in progress and says why.
  Future<void> _load() async {
    if (widget.debugCheck != null) return;
    DeletionCheck check;
    try {
      check = await UserService.instance.getDeletionCheck();
    } catch (_) {
      check = const DeletionCheck(canDelete: true);
    }
    if (!mounted) return;
    setState(() {
      _check = check;
      _loading = false;
    });
  }

  Future<void> _leave({required bool delete}) async {
    final answer = await showStudioSheet<({String password, String? reason})>(
      context: context,
      builder: (_) => _ConfirmLeaveSheet(delete: delete),
    );
    if (answer == null || answer.password.isEmpty || !mounted) return;
    setState(() => _busy = delete ? _Busy.delete : _Busy.deactivate);
    try {
      await AuthService.instance.deleteAccount(answer.password, deactivate: !delete, reason: answer.reason);
      // Only once the account is hidden: a refused request keeps this phone's notifications.
      await DeviceService.instance.unregisterCurrentDevice();
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
    } on ApiException catch (e) {
      // A wrong password, something in progress this page didn't see, or once a week: the
      // server says which.
      if (!mounted) return;
      setState(() => _busy = null);
      showStudioToast(context, e.message, icon: null);
      _load();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = null);
      showStudioToast(context, 'Something went wrong. Please try again.', icon: null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final blocked = !_check.canDelete;
    final deleteOn = appNow().add(const Duration(days: 30));
    final deactivateAt = _check.canDeactivateAt;
    final heading = StudioType.sans(17, weight: StudioType.medium, color: c.textPrimary);
    final body = StudioType.sans(14, height: 1.5, color: c.textSecondary);
    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: 'Deactivate or delete'),
      body: _loading
          ? const SettingsListSkeleton()
          : ListView(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
              children: [
                if (blocked) ...[
                  Text(
                    'Finish these first',
                    style: StudioType.sans(24, weight: StudioType.medium, letterSpacing: -0.4, color: c.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Your account can be deactivated or deleted once nothing is in progress.',
                    style: StudioType.sans(15, height: 1.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  for (final blocker in _check.blockers) SettingsRow(label: blocker.message, chevron: false),
                  const SizedBox(height: 24),
                ],
                Text('Deactivate account', style: heading),
                const SizedBox(height: 8),
                Text(
                  'Hides your profile, pieces and Scenes until you log in again. Nothing is deleted.',
                  style: body,
                ),
                if (!blocked && !_check.canDeactivate && deactivateAt != null) ...[
                  const SizedBox(height: 8),
                  Text('You can deactivate again on ${accountDate(deactivateAt)}.', style: body),
                ],
                const SizedBox(height: 14),
                StudioButton(
                  label: 'Deactivate account',
                  variant: StudioButtonVariant.outline,
                  loading: _busy == _Busy.deactivate,
                  onPressed: blocked || !_check.canDeactivate || _busy != null
                      ? null
                      : () => _leave(delete: false),
                ),
                const SizedBox(height: 32),
                Text('Delete account', style: heading),
                const SizedBox(height: 8),
                Text(
                  'Hides your account now and deletes it for good on ${accountDate(deleteOn)}. '
                  'Log in before then to keep it.',
                  style: body,
                ),
                const SizedBox(height: 8),
                Text(
                  'Removes your profile, pieces, Scenes and messages. Sale records are kept as the law requires.',
                  style: StudioType.sans(13, height: 1.5, color: c.textSecondary),
                ),
                const SizedBox(height: 14),
                StudioButton(
                  label: 'Delete account',
                  loading: _busy == _Busy.delete,
                  onPressed: blocked || _busy != null ? null : () => _leave(delete: true),
                ),
              ],
            ),
    );
  }
}

enum _Busy { deactivate, delete }

/// Delete: "Delete your account?", type DELETE and the password. Deactivate: "Deactivate your
/// account?" and the password. Both: an optional reason. Pops the password and reason, or null.
class _ConfirmLeaveSheet extends StatefulWidget {
  const _ConfirmLeaveSheet({required this.delete});

  final bool delete;

  @override
  State<_ConfirmLeaveSheet> createState() => _ConfirmLeaveSheetState();
}

class _ConfirmLeaveSheetState extends State<_ConfirmLeaveSheet> {
  final _word = TextEditingController();
  final _password = TextEditingController();
  String? _reason;

  @override
  void dispose() {
    _word.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _ready =>
      (!widget.delete || _word.text.trim().toUpperCase() == 'DELETE') && _password.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final delete = widget.delete;
    final action = delete ? 'Delete account' : 'Deactivate account';
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 14,
      // The reasons make it tall: with the keyboard up on a small phone it scrolls.
      scrollable: true,
      children: [
        Text(delete ? 'Delete your account?' : 'Deactivate your account?', style: StudioType.title22(color: c.textPrimary)),
        Text(
          delete ? 'Type DELETE to confirm.' : 'Enter your password to confirm.',
          style: StudioType.body14(color: c.textSecondary),
        ),
        if (delete)
          StudioUnderlineField(
            label: 'Type DELETE',
            controller: _word,
            autofocus: true,
            onChanged: (_) => setState(() {}),
          ),
        StudioUnderlineField(
          label: 'Your password',
          controller: _password,
          obscureText: true,
          autofocus: !delete,
          autofillHints: const [AutofillHints.password],
          onChanged: (_) => setState(() {}),
        ),
        Text('Why are you leaving? (optional)', style: StudioType.body14(color: c.textSecondary)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final MapEntry(:key, :value) in leaveReasons.entries)
              StudioChip(
                label: value,
                dense: true,
                selected: _reason == key,
                onTap: () => setState(() => _reason = _reason == key ? null : key),
              ),
          ],
        ),
        const SizedBox(height: 4),
        StudioButton(
          label: action,
          onPressed: _ready ? () => Navigator.pop(context, (password: _password.text, reason: _reason)) : null,
        ),
        StudioButton(label: 'Cancel', variant: StudioButtonVariant.text, onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

/// Settings' Deactivate or delete account row: the page above.
Future<void> openDeleteAccount(BuildContext context) =>
    Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => const DeleteAccountPage()));
