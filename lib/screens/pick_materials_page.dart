import 'package:flutter/material.dart';

import '../data/piece_terms.dart';
import '../data/post_material_options.dart';
import '../theme/studio_colors.dart';
import '../theme/studio_metrics.dart';
import '../theme/studio_type.dart';
import '../widgets/studio/studio_button.dart';
import '../widgets/studio/studio_icon.dart';

import '../widgets/studio/studio_tap_area.dart';
import 'add_materials_page.dart' show AddOwnMaterialRow, MaterialsTopBar;

/// Materials search (`PostMaterialsSearch`): the focused field (Card, 1.5 Ink border,
/// radius 12) over the server's list, A to Z, one name per row; typing filters it, with the
/// matched text in 500. Then the typed text as the artist's own material (offered unless it is
/// exactly a listed one), and the note under it. Tapping a row returns it. The list's groups
/// and any brand stay out of sight (the lists doc).
class PickMaterialsPage extends StatefulWidget {
  const PickMaterialsPage({super.key, required this.selected});

  /// Already picked; marked as such for screen readers.
  final List<PostMaterialOption> selected;

  @override
  State<PickMaterialsPage> createState() => _PickMaterialsPageState();
}

class _PickMaterialsPageState extends State<PickMaterialsPage> {
  final _controller = TextEditingController();
  PieceTerms? _terms = PieceTermsService.instance.current;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (_terms == null) _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final terms = await PieceTermsService.instance.load();
      if (mounted) setState(() => _terms = terms);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final query = _controller.text.trim();
    final terms = _terms;
    final results = terms == null ? const <PostMaterialOption>[] : PostMaterialOptions.search(terms, query);
    final listed = terms?.material(query) != null;
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MaterialsTopBar(
              onBack: () => Navigator.pop(context),
              onDone: () => Navigator.pop(context),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(StudioRadius.button),
                  border: Border.all(color: c.textPrimary, width: 1.5),
                ),
                child: Row(
                  children: [
                    StudioIcon(StudioIcons.search, size: 22, color: c.textPrimary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StudioTapArea(child: TextField(
                        controller: _controller,
                        autofocus: true,
                        onChanged: (_) => setState(() {}),
                        style: StudioType.sans(16, color: c.textPrimary),
                        cursorColor: c.textPrimary,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          isCollapsed: true,
                          contentPadding: EdgeInsets.zero,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          hintText: 'Search paints, surfaces, brushes…',
                          hintStyle: StudioType.sans(16, color: c.textTertiary),
                        ),
                      )),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                children: [
                  if (terms == null && !_failed)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator.adaptive()),
                    ),
                  if (_failed) ...[
                    Text(
                      "Couldn't load the list. Check your connection.",
                      style: StudioType.body14(color: c.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    StudioButton(
                      label: 'Try again',
                      variant: StudioButtonVariant.outline,
                      onPressed: _load,
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final m in results)
                    _Suggestion(
                      material: m,
                      query: query,
                      picked: widget.selected.contains(m),
                      onTap: () => Navigator.pop(context, m),
                    ),
                  if (query.isNotEmpty && !listed) ...[
                    if (results.isNotEmpty) const SizedBox(height: 8),
                    AddOwnMaterialRow(
                      label: 'Add “$query” as your own material',
                      onTap: () => Navigator.pop(context, PostMaterialOption.custom(query)),
                    ),
                  ],
                  if (query.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      "Picking from the list keeps things easy to find later. Use your own only "
                      "when it isn't here.",
                      style: StudioType.caption12(height: 1.5, color: c.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name 16 with the matched part in 500; 1 px Line under.
class _Suggestion extends StatelessWidget {
  const _Suggestion({
    required this.material,
    required this.query,
    required this.picked,
    required this.onTap,
  });

  final PostMaterialOption material;
  final String query;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final name = material.name;
    final at = query.isEmpty ? -1 : name.toLowerCase().indexOf(query.toLowerCase());
    final base = StudioType.sans(16, color: c.textPrimary);
    final bold = base.copyWith(fontWeight: StudioType.medium);
    final title = at < 0
        ? TextSpan(text: name)
        : TextSpan(
            children: [
              TextSpan(text: name.substring(0, at)),
              TextSpan(text: name.substring(at, at + query.length), style: bold),
              TextSpan(text: name.substring(at + query.length)),
            ],
          );
    return Semantics(
      button: true,
      selected: picked,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
          child: Text.rich(title, style: base),
        ),
      ),
    );
  }
}
