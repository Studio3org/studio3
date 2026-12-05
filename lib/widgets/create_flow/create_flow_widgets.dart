import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/home_feed_tokens.dart';
import '../../theme/app_fonts.dart';
import '../studio/studio_icon.dart';

/// Shared horizontal inset for create / listing flow dividers.
const double createFlowHorizontalInset = 15.0;

class CreateFlowBanner extends StatelessWidget {
  const CreateFlowBanner({
    super.key,
    required this.topInset,
    required this.title,
    required this.onClose,
    this.useBackChevron = false,
    this.height = 64,
  });

  final double topInset;
  final String title;
  final VoidCallback onClose;
  final bool useBackChevron;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: HomeFeedTokens.background,
      child: Padding(
        padding: EdgeInsets.only(top: topInset),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  // The icon itself is small (24) — sizing the tap
                  // target to just that was easy to miss on a real touch
                  // screen, which read as "the back button doesn't work"
                  // rather than "it's hard to hit". 44x44 is the standard
                  // minimum touch target, centered on the same icon.
                  child: GestureDetector(
                    onTap: onClose,
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: StudioIcon(
                          useBackChevron ? StudioIcons.back : StudioIcons.close,
                          size: 24,
                          color: HomeFeedTokens.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  title,
                  style: AppFonts.geist(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: HomeFeedTokens.textPrimary,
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

class CreateFlowDivider extends StatelessWidget {
  const CreateFlowDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 0.5,
      color: HomeFeedTokens.skeletonBase,
    );
  }
}

/// Pill text field matching login page [AuthIconInput] styling.
class CreateFlowTextField extends StatelessWidget {
  const CreateFlowTextField({
    super.key,
    required this.controller,
    required this.hint,
    this.style = CreateFlowTextFieldStyle.title,
    this.maxLines = 1,
    this.minLines,
    this.keyboardType,
    this.prefixText,
  });

  static const _textDim = Color(0x998C8880);
  static const _border = Color(0x26231F1B);
  static const _borderFocus = Color(0x55231F1B);

  final TextEditingController controller;
  final String hint;
  final CreateFlowTextFieldStyle style;
  final int maxLines;
  final int? minLines;
  final TextInputType? keyboardType;
  final String? prefixText;

  InputDecoration _decoration({required bool multiline}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: AppFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        color: _textDim,
        height: multiline ? 1.35 : null,
      ),
      prefixText: prefixText,
      prefixStyle: AppFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: HomeFeedTokens.textPrimary,
      ),
      filled: true,
      fillColor: HomeFeedTokens.detailBackground,
      contentPadding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: multiline ? 14 : 0,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _border, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _border, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _borderFocus, width: 1.2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final multiline = maxLines > 1;
    final field = TextField(
      controller: controller,
      maxLines: maxLines,
      minLines: minLines,
      keyboardType: keyboardType,
      style: AppFonts.inter(
        fontSize: 15,
        fontWeight: style == CreateFlowTextFieldStyle.title
            ? FontWeight.w500
            : FontWeight.w400,
        color: HomeFeedTokens.textPrimary,
        height: multiline ? 1.35 : null,
      ),
      cursorColor: HomeFeedTokens.textPrimary,
      decoration: _decoration(multiline: multiline),
    );

    if (multiline) {
      return field;
    }

    return SizedBox(
      height: AppDims.pillInputHeight,
      child: field,
    );
  }
}

enum CreateFlowTextFieldStyle { title, body }

class CreateFlowBottomButton extends StatelessWidget {
  const CreateFlowBottomButton({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.textColor,
    required this.onTap,
    this.width,
    this.height = 32,
    this.child,
  });

  final String label;
  final Color backgroundColor;
  final Color textColor;
  final VoidCallback? onTap;
  final double? width;
  final double height;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: child ??
                Text(
                  label,
                  style: AppFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: textColor,
                  ),
                ),
          ),
        ),
      ),
    );
  }
}
