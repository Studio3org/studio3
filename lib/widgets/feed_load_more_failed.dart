import 'package:flutter/material.dart';

import '../theme/studio_colors.dart';
import '../theme/studio_type.dart';
import 'studio/studio_button.dart';

/// The end of a feed whose next page failed (testing fix #5, 2 Dec 2026): a line and Try
/// again. The next scroll also tries again, so the feed never just stops.
class FeedLoadMoreFailed extends StatelessWidget {
  const FeedLoadMoreFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text("Couldn't load more", style: StudioType.body14(color: c.textSecondary)),
          const SizedBox(height: 10),
          StudioButton(
            label: 'Try again',
            variant: StudioButtonVariant.outline,
            expand: false,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
