import 'package:flutter/material.dart';

import '../../widgets/studio/studio.dart';
import 'models/profile_series_data.dart';
import 'profile_constants.dart';
import 'widgets/profile_series_grid.dart';

/// Every series on a profile, from See all on the Series shelf at the top of the Pieces tab.
/// The boards have no Series tab (`HandoffProfiles`: tabs are Pieces, Scenes, Collection; the
/// shelf lives in Pieces) and draw no page for See all, so it is a top bar over the shelf's
/// cards in two columns (16 apart, 22 between rows). Tapping a series opens it.
///
/// Your own (testing fix #19): **+ New series** at the top, over the grid; the grid takes the
/// new one when it's made.
class ProfileAllSeriesPage extends StatefulWidget {
  const ProfileAllSeriesPage({super.key, required this.series, required this.onSeriesTap, this.onNewSeries});

  final List<ProfileSeriesData> series;
  final void Function(ProfileSeriesData series) onSeriesTap;

  /// Makes a series and gives back every series after it; null for a visitor.
  final Future<List<ProfileSeriesData>?> Function()? onNewSeries;

  @override
  State<ProfileAllSeriesPage> createState() => _ProfileAllSeriesPageState();
}

class _ProfileAllSeriesPageState extends State<ProfileAllSeriesPage> {
  late List<ProfileSeriesData> _series = widget.series;

  Future<void> _newSeries() async {
    final fresh = await widget.onNewSeries?.call();
    if (fresh != null && mounted) setState(() => _series = fresh);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final series = _series;
    final onSeriesTap = widget.onSeriesTap;
    return Scaffold(
      backgroundColor: context.studio.background,
      appBar: StudioTopBar(context: context, title: 'Series'),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final size = (constraints.maxWidth - kProfileHorizontalPad * 2 - StudioSpace.s16) / 2;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              kProfileHorizontalPad,
              kProfileGridTopGap,
              kProfileHorizontalPad,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.onNewSeries != null) ...[
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      key: const Key('all-series-new'),
                      onTap: _newSeries,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            StudioIcon(StudioIcons.plus, size: 20, color: c.textPrimary),
                            const SizedBox(width: 10),
                            Text(
                              'New series',
                              style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Wrap(
                  spacing: StudioSpace.s16,
                  runSpacing: 22,
                  children: [
                    for (final item in series)
                      ProfileSeriesCard(data: item, size: size, onTap: () => onSeriesTap(item)),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
