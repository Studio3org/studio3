import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_link_config.dart';
import '../../models/feed_preview_item.dart';
import '../studio/studio_toast.dart';

/// What a piece or a Scene shares: a line naming it, its story or caption, then its own link
/// last (a piece: `/share/piece/<id>`; a Scene: `/share/post/<id>`, B33; it used to get a piece
/// link built from the Scene's id, which led nowhere).
String buildPieceShareText(FeedPreviewItem item, {int imageIndex = 0}) {
  final story = item.story.trim();
  final lines = <String>[
    item.isScene ? 'A Scene by ${item.displayName} on Studio 3' : '${item.title} by ${item.displayName} on Studio 3',
    if (story.isNotEmpty) story,
    item.isScene ? AppLinkConfig.postUrl(item.id) : AppLinkConfig.pieceUrl(item.id),
  ];
  return lines.join('\n\n');
}

Future<void> shareFeedPreviewItem(
  BuildContext context,
  FeedPreviewItem item, {
  int imageIndex = 0,
}) async {
  await Clipboard.setData(ClipboardData(text: buildPieceShareText(item, imageIndex: imageIndex)));
  if (!context.mounted) return;
  showStudioToast(context, 'Link copied');
}
