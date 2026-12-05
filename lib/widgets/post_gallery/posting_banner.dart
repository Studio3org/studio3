import 'package:flutter/material.dart';

import '../../theme/home_feed_tokens.dart';
import '../../theme/app_fonts.dart';
import '../studio/studio_icon.dart';

/// Close / Recents / Next bar (Figma 2757:10777).
class PostingBanner extends StatelessWidget {
  const PostingBanner({
    super.key,
    required this.topInset,
    required this.onClose,
    required this.hasSelection,
    required this.onNext,
    required this.albumName,
    required this.menuOpen,
  });

  static const double height = 53;

  final double topInset;
  final VoidCallback onClose;
  final bool hasSelection;
  final VoidCallback? onNext;
  final String albumName;
  final ValueNotifier<bool> menuOpen;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: HomeFeedTokens.background,
      child: Padding(
        padding: EdgeInsets.only(top: topInset),
        child: SizedBox(
          height: height,
          child: Padding(
            // No vertical padding: the row is centred in the 53, and a 44 tap box fits.
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  children: [
                    GestureDetector(
                      onTap: onClose,
                      behavior: HitTestBehavior.opaque,
                      // 44 × 44, the icon at its left edge where the banner's margin puts it.
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: StudioIcon(StudioIcons.close, size: 24, color: HomeFeedTokens.textPrimary),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Opacity(
                      opacity: hasSelection ? 1 : 0.3,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: onNext,
                          child: Text(
                            'Next',
                            style: AppFonts.geist(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: HomeFeedTokens.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: menuOpen,
                  builder: (context, open, _) => GestureDetector(
                    onTap: () => menuOpen.value = !open,
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          albumName,
                          style: AppFonts.geist(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: HomeFeedTokens.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: const StudioIcon(StudioIcons.chevronDown, size: 16, color: HomeFeedTokens.textPrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
