import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/piece_terms.dart';
import '../../services/api_exception.dart';
import '../../theme/studio_colors.dart';
import '../../theme/studio_metrics.dart';
import '../../theme/studio_type.dart';
import '../studio/studio_button.dart';
import '../studio/studio_field.dart';
import '../studio/studio_sheet.dart';
import '../studio/studio_toast.dart';

/// "Can't find it? Let us know." under the Medium and Style lists (the lists doc): a small
/// underlined link (13 Graphite) that opens [TermRequestSheet]. It sends the missing term to
/// the Studio 3 team; it doesn't add it to the list.
class TermRequestLink extends StatelessWidget {
  const TermRequestLink({super.key, required this.list, this.sender});

  final PieceTermList list;

  /// Sends the request; defaults to [PieceTermsService.requestTerm]. Tests pass their own.
  final Future<void> Function(PieceTermList list, String term)? sender;

  static const label = "Can't find it? Let us know.";

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => TermRequestSheet.show(context, list: list, sender: sender),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            label,
            style: StudioType.label13(color: c.textSecondary).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// What's missing: a Name field ([PieceTerms.termLength] characters) and Send. Sent, it closes
/// with "Thanks. We'll take a look."; a refusal stays open with the server's words.
class TermRequestSheet extends StatefulWidget {
  const TermRequestSheet({super.key, required this.list, this.sender});

  final PieceTermList list;
  final Future<void> Function(PieceTermList list, String term)? sender;

  static Future<void> show(
    BuildContext context, {
    required PieceTermList list,
    Future<void> Function(PieceTermList list, String term)? sender,
  }) {
    return showStudioSheet<void>(
      context: context,
      builder: (_) => TermRequestSheet(list: list, sender: sender),
    );
  }

  @override
  State<TermRequestSheet> createState() => _TermRequestSheetState();
}

class _TermRequestSheetState extends State<TermRequestSheet> {
  final _controller = TextEditingController();
  bool _sending = false;
  String? _error;

  int get _maxLength => PieceTermsService.instance.current?.termLength ?? 60;

  String get _noun => switch (widget.list) {
        PieceTermList.medium => 'medium',
        PieceTermList.style => 'style',
        PieceTermList.material => 'material',
      };

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final term = _controller.text.trim();
    if (term.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final send = widget.sender ?? PieceTermsService.instance.requestTerm;
      await send(widget.list, term);
      if (!mounted) return;
      final messenger = Navigator.of(context);
      messenger.pop();
      showStudioToast(messenger.context, "Thanks. We'll take a look.");
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't send it. Try again.");
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final empty = _controller.text.trim().isEmpty;
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 6,
      scrollable: true,
      children: [
        Text("What's missing?", style: StudioType.title22(color: c.textPrimary)),
        Text(
          "Tell us the $_noun you couldn't find. We'll look at adding it to the list.",
          style: StudioType.body14(color: c.textSecondary),
        ),
        const SizedBox(height: 10),
        StudioUnderlineField(
          key: const Key('term-request-field'),
          label: 'Name',
          controller: _controller,
          autofocus: true,
          valueSize: 18,
          errorText: _error,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.send,
          maxLength: _maxLength,
          inputFormatters: [LengthLimitingTextInputFormatter(_maxLength)],
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _send(),
        ),
        const SizedBox(height: 12),
        StudioButton(label: 'Send', loading: _sending, onPressed: empty ? null : _send),
      ],
    );
  }
}
