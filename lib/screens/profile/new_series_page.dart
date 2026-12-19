import 'package:flutter/material.dart';

import '../../models/piece_summary.dart';
import '../../models/series_summary.dart';
import '../../services/api_exception.dart';
import '../../services/series_service.dart';
import '../../widgets/create_flow/post_flow_widgets.dart';
import '../../widgets/create_flow/series_picker_sheet.dart';
import '../../widgets/sized_network_image.dart';
import '../../widgets/studio/studio.dart';
import '../../utils/refused_text.dart';
import 'profile_constants.dart';

/// "+ New series" on your own profile (testing fix #19): pick the pieces that go in it from a
/// grid of yours (in the order tapped, numbered), then the name and an optional description
/// (`SeriesNew`), and it is made with those pieces. A piece already in a series says so
/// ("In Strolls") and moves into the new one (a piece is in one series at most; B45). No board for the picking step: the profile's
/// 3:4 tiles in two columns with a numbered check, under a top bar, Next pinned at the bottom.
/// Pops the new series.
class NewSeriesPage extends StatefulWidget {
  const NewSeriesPage({super.key, required this.pieces, this.create});

  /// The artist's pieces to choose from.
  final List<PieceSummary> pieces;

  /// Makes the series; defaults to [SeriesService.create]. Tests pass their own.
  @visibleForTesting
  final Future<SeriesSummary> Function({required String name, String? description, List<String>? pieceIds})?
  create;

  static Future<SeriesSummary?> open(BuildContext context, List<PieceSummary> pieces) {
    return Navigator.of(context).push<SeriesSummary>(
      MaterialPageRoute<SeriesSummary>(builder: (_) => NewSeriesPage(pieces: pieces)),
    );
  }

  @override
  State<NewSeriesPage> createState() => _NewSeriesPageState();
}

class _NewSeriesPageState extends State<NewSeriesPage> {
  final List<String> _picked = [];
  bool _creating = false;

  void _toggle(PieceSummary piece) {
    setState(() {
      if (!_picked.remove(piece.id)) _picked.add(piece.id);
    });
  }

  Future<void> _next({SeriesDraft? retry}) async {
    if (_picked.isEmpty || _creating) return;
    final count = _picked.length;
    final moving = widget.pieces.where((p) => _picked.contains(p.id) && p.series != null).length;
    final picked = count == 1 ? 'The piece you picked will be in it.' : 'The $count pieces you picked will be in it.';
    final draft = await SeriesNewSheet.show(
      context,
      initial: retry,
      subtitle: switch (moving) {
        0 => picked,
        1 => '$picked One moves from the series it is in now.',
        _ => '$picked $moving move from the series they are in now.',
      },
    );
    if (draft == null || !mounted) return;
    setState(() => _creating = true);
    try {
      final create = widget.create ?? SeriesService.instance.create;
      final series = await create(name: draft.name, description: draft.description, pieceIds: List.of(_picked));
      if (!mounted) return;
      showStudioToast(context, 'Series created');
      Navigator.of(context).pop(series);
    } catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      showStudioToast(
        context,
        e is ApiException && e.statusCode == 400 ? e.message : "Couldn't make the series. Try again.",
        icon: null,
      );
      // Refused for its words (guideline 1.2): the sheet comes back with what was typed.
      if (isRefusedText(e)) await _next(retry: draft);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final count = _picked.length;
    return Scaffold(
      backgroundColor: c.background,
      appBar: StudioTopBar(context: context, title: 'New series'),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kProfileHorizontalPad, 8, kProfileHorizontalPad, 16),
            child: Text(
              'Pick the pieces that belong together.',
              style: StudioType.sans(15, color: c.textSecondary),
            ),
          ),
          Expanded(
            child: widget.pieces.isEmpty
                ? const StudioEmptyState(
                    title: 'No pieces yet',
                    message: 'Post a piece first, then group it into a series.',
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final width = (constraints.maxWidth - kProfileHorizontalPad * 2 - StudioSpace.s16) / 2;
                      double line(double size) =>
                          MediaQuery.textScalerOf(context).scale(size) * StudioType.normalLineHeight(size);
                      final inSeries = widget.pieces.any((p) => p.series != null);
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(kProfileHorizontalPad, 0, kProfileHorizontalPad, 24),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: StudioSpace.s16,
                          mainAxisSpacing: 22,
                          mainAxisExtent: width * 4 / 3 + 8 + line(14) + (inSeries ? 2 + line(13) : 0),
                        ),
                        itemCount: widget.pieces.length,
                        itemBuilder: (context, i) {
                          final piece = widget.pieces[i];
                          final order = _picked.indexOf(piece.id);
                          return _PickTile(
                            piece: piece,
                            width: width,
                            order: order < 0 ? null : order + 1,
                            onTap: () => _toggle(piece),
                          );
                        },
                      );
                    },
                  ),
          ),
          PostBottomAction(
            button: StudioButton(
              label: count == 0 ? 'Next' : 'Next · $count',
              height: 54,
              loading: _creating,
              onPressed: count == 0 || _creating ? null : _next,
            ),
          ),
        ],
      ),
    );
  }
}

/// A 3:4 piece tile (radius 12) with its title 14/500 under it; picked shows a 2 px Ink
/// outline and a 24 Ink disc with its place in the series, top right.
class _PickTile extends StatelessWidget {
  const _PickTile({required this.piece, required this.width, required this.order, required this.onTap});

  final PieceSummary piece;
  final double width;
  final int? order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final url = piece.mediaUrl;
    final picked = order != null;
    return Semantics(
      button: true,
      selected: picked,
      label: piece.title,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('new-series-piece-${piece.id}'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: width,
              height: width * 4 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(StudioRadius.button),
                    child: url == null || url.isEmpty
                        ? ColoredBox(color: c.surface)
                        : SizedNetworkImage(
                            url: url,
                            width: width,
                            height: width * 4 / 3,
                            error: ColoredBox(color: c.surface),
                          ),
                  ),
                  if (picked)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(StudioRadius.button),
                          border: Border.all(color: c.textPrimary, width: 2),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: picked ? c.textPrimary : Colors.black.withValues(alpha: 0.2),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: picked
                          ? Center(
                              child: Text(
                                '$order',
                                style: StudioType.mono(12, weight: StudioType.medium, color: c.background),
                              ),
                            )
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              piece.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: StudioType.body14(weight: StudioType.medium, color: c.textPrimary),
            ),
            if (piece.series != null) ...[
              const SizedBox(height: 2),
              Text(
                'In ${piece.series!.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: StudioType.label13(color: c.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
