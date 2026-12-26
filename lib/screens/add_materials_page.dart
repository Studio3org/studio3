import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/piece_terms.dart';
import '../data/post_material_options.dart';
import '../theme/studio_colors.dart';
import '../theme/studio_metrics.dart';
import '../theme/studio_type.dart';
import '../widgets/create_flow/material_name_sheet.dart';
import '../widgets/create_flow/post_flow_widgets.dart';
import '../widgets/studio/studio_icon.dart';
import 'pick_materials_page.dart';

/// Materials picked on this device most recently, by name, for the Recent chips. (Before the
/// lists doc this kept catalog ids under `recent_materials`; those named brands, so they are
/// left behind.)
class RecentMaterialsStore {
  RecentMaterialsStore._();
  static final instance = RecentMaterialsStore._();

  static const _key = 'recent_materials_v2';
  static const _max = 6;

  Future<List<PostMaterialOption>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final terms = PieceTermsService.instance.current;
      return [
        for (final name in prefs.getStringList(_key) ?? const <String>[])
          PostMaterialOptions.fromName(name, terms),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> remember(Iterable<PostMaterialOption> used) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final names = <String>[];
      for (final name in [...used.map((m) => m.name), ...?prefs.getStringList(_key)]) {
        if (!names.any((n) => n.toLowerCase() == name.toLowerCase())) names.add(name);
      }
      await prefs.setStringList(_key, names.take(_max).toList());
    } catch (_) {}
  }
}

/// "Materials" (`PostMaterials`, renamed by the lists doc): heading and subline, a search field
/// that opens the search (`PostMaterialsSearch`), Recent chips that add in one tap, and what
/// was picked (Mono count) with × to remove. Done returns them. Names only: no brands, and the
/// list's groups are never shown.
class AddMaterialsPage extends StatefulWidget {
  const AddMaterialsPage({super.key, required this.initialMaterials, this.recent});

  final List<PostMaterialOption> initialMaterials;

  /// Recent picks; read from the device when null. Tests pass their own.
  final List<PostMaterialOption>? recent;

  @override
  State<AddMaterialsPage> createState() => _AddMaterialsPageState();
}

class _AddMaterialsPageState extends State<AddMaterialsPage> {
  late final List<PostMaterialOption> _selected = List.of(widget.initialMaterials);
  List<PostMaterialOption> _recent = const [];

  @override
  void initState() {
    super.initState();
    final given = widget.recent;
    if (given != null) {
      _recent = given;
    } else {
      RecentMaterialsStore.instance.load().then((r) {
        if (mounted) setState(() => _recent = r);
      });
    }
  }

  void _add(PostMaterialOption m) {
    if (_selected.contains(m)) return;
    setState(() => _selected.add(m));
  }

  Future<void> _openSearch() async {
    final picked = await Navigator.push<PostMaterialOption>(
      context,
      MaterialPageRoute<PostMaterialOption>(
        builder: (_) => PickMaterialsPage(selected: List.of(_selected)),
      ),
    );
    if (picked != null && mounted) _add(picked);
  }

  Future<void> _addOwn() async {
    final own = await MaterialNameSheet.show(context);
    if (own != null && mounted) _add(own);
  }

  void _done() {
    RecentMaterialsStore.instance.remember(_selected);
    Navigator.pop(context, _selected);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final recent = _recent.where((m) => !_selected.contains(m)).toList();
    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MaterialsTopBar(onBack: () => Navigator.pop(context), onDone: _done),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                children: [
                  const PostHeading(
                    title: 'Materials',
                    subtitle: "Credit where it's due. Brushes included.",
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    button: true,
                    label: 'Search paints, surfaces, brushes',
                    excludeSemantics: true,
                    child: GestureDetector(
                      onTap: _openSearch,
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(StudioRadius.button),
                        ),
                        child: Row(
                          children: [
                            StudioIcon(StudioIcons.search, size: 22, color: c.textSecondary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Search paints, surfaces, brushes…',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: StudioType.sans(15, color: c.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AddOwnMaterialRow(label: 'Add your own material', onTap: _addOwn),
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Recent',
                      style: StudioType.label13(weight: StudioType.medium, color: c.textSecondary),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in recent) _RecentChip(material: m, onTap: () => _add(m)),
                      ],
                    ),
                  ],
                  if (_selected.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _Group(
                      title: 'Materials',
                      items: _selected,
                      onRemove: (m) => setState(() => _selected.remove(m)),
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

/// Back 22 on the left, "Done" 15/500 text on the right (12 8 padding).
class MaterialsTopBar extends StatelessWidget {
  const MaterialsTopBar({super.key, required this.onBack, required this.onDone});

  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      child: Row(
        children: [
          PostIconButton(icon: StudioIcons.backBold, label: 'Back', onTap: onBack),
          const Spacer(),
          Semantics(
            button: true,
            child: GestureDetector(
              onTap: onDone,
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                height: StudioSize.tapTarget,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: Text(
                      'Done',
                      style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A plus and 15 Ink text on a 48 row: types the name of a material by hand (not on the
/// boards; the user's call, 2026-11-11).
class AddOwnMaterialRow extends StatelessWidget {
  const AddOwnMaterialRow({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              StudioIcon(StudioIcons.addBold, size: 20, color: c.textPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 34 pill, 1 px Line Strong, 12 sides: a plus and the material's name 13, 6 apart
/// ("+ Round brush").
class _RecentChip extends StatelessWidget {
  const _RecentChip({required this.material, required this.onTap});

  final PostMaterialOption material;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Semantics(
      button: true,
      label: 'Add ${material.name}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(color: c.lineStrong),
            borderRadius: BorderRadius.circular(StudioRadius.round),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              StudioIcon(StudioIcons.addBold, size: 16, color: c.textPrimary),
              const SizedBox(width: 6),
              Text(material.name, style: StudioType.label13(color: c.textPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 17/500 title with a Mono count in a 1 px Line circle, then rows: the name 16, a 20 × in
/// Tertiary, 1 px Line under each.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.items, required this.onRemove});

  final String title;
  final List<PostMaterialOption> items;
  final ValueChanged<PostMaterialOption> onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              title,
              style: StudioType.sans(17, weight: StudioType.medium, color: c.textPrimary),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(StudioRadius.round),
              ),
              child: Text('${items.length}', style: StudioType.mono(10, color: c.textSecondary)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (final m in items)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
            child: Row(
              children: [
                Expanded(child: Text(m.name, style: StudioType.sans(16, color: c.textPrimary))),
                Semantics(
                  button: true,
                  label: 'Remove ${m.name}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: () => onRemove(m),
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox.square(
                      dimension: 36,
                      child: Center(
                        child: StudioIcon(StudioIcons.close, size: 20, color: c.textTertiary),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
