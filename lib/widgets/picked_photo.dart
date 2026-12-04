import 'dart:io';

import 'package:flutter/material.dart';

import 'studio_loading.dart';

/// A profile photo or cover just picked, shown from the phone at once (testing fix #9) instead
/// of waiting for the upload: the file itself, and while it uploads a dim layer with the
/// bubble loader over it. [circle] for a profile photo.
class PickedPhoto extends StatelessWidget {
  const PickedPhoto({
    super.key,
    required this.file,
    required this.width,
    required this.height,
    this.uploading = false,
    this.circle = false,
  });

  final File file;
  final double width;
  final double height;
  final bool uploading;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    Widget photo = Stack(
      fit: StackFit.expand,
      children: [
        Image.file(file, width: width, height: height, fit: BoxFit.cover, gaplessPlayback: true),
        if (uploading)
          ColoredBox(
            color: Colors.black.withValues(alpha: 0.35),
            child: Center(
              child: StudioBubbleLoader(
                width: (width.isFinite ? width : height) < 100 ? 32 : 48,
                color: Colors.white,
                semanticLabel: 'Uploading',
              ),
            ),
          ),
      ],
    );
    if (circle) photo = ClipOval(child: photo);
    return SizedBox(width: width, height: height, child: photo);
  }
}
