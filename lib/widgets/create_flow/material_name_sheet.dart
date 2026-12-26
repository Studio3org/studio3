import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/post_material_options.dart';
import '../../theme/studio_colors.dart';
import '../../theme/studio_metrics.dart';
import '../../theme/studio_type.dart';
import '../studio/studio_button.dart';
import '../studio/studio_field.dart';
import '../studio/studio_sheet.dart';

/// "Add your own material" (not on the boards; the user's call, 2026-11-11): the name of a
/// material that isn't on the list, in a Name field (60 characters), and Add. It saves to the
/// piece, and the server sends each new one to the Studio 3 team to review for the list.
/// Returns the new entry, or null if dismissed.
class MaterialNameSheet extends StatefulWidget {
  const MaterialNameSheet({super.key, this.initialName = ''});

  final String initialName;

  static const maxLength = 60;

  static Future<PostMaterialOption?> show(BuildContext context, {String initialName = ''}) {
    return showStudioSheet<PostMaterialOption>(
      context: context,
      builder: (_) => MaterialNameSheet(initialName: initialName),
    );
  }

  @override
  State<MaterialNameSheet> createState() => _MaterialNameSheetState();
}

class _MaterialNameSheetState extends State<MaterialNameSheet> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, PostMaterialOption.custom(name));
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
        Text('Add your own material', style: StudioType.title22(color: c.textPrimary)),
        Text(
          "For a material that isn't on the list.",
          style: StudioType.body14(color: c.textSecondary),
        ),
        const SizedBox(height: 10),
        StudioUnderlineField(
          key: const Key('material-name-field'),
          label: 'Name',
          hint: 'e.g. Hand-ground pigment',
          controller: _controller,
          autofocus: true,
          valueSize: 18,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          maxLength: MaterialNameSheet.maxLength,
          inputFormatters: [LengthLimitingTextInputFormatter(MaterialNameSheet.maxLength)],
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 12),
        StudioButton(label: 'Add material', onPressed: empty ? null : _submit),
      ],
    );
  }
}
