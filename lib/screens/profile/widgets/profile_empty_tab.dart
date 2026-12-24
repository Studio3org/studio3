import 'package:flutter/material.dart';

import '../../../widgets/studio/studio.dart';

/// What an empty profile tab shows, as Instagram does (the user's call, 23 Dec 2026), in
/// place of the blank space it left before. Centred under the tabs: a 72 ring with the tab's
/// icon, a 17/500 title, a grey 14 line, and on your own Pieces and Scenes a button that
/// starts that post.
///
/// Your own profile invites you to fill it ("Share your first piece"); someone else's just
/// says there's nothing yet.
class ProfileEmptyTab extends StatelessWidget {
  const ProfileEmptyTab({super.key, required this.tab, required this.own, this.onCreate});

  /// `pieces`, `scenes` or `collection`.
  final String tab;

  /// Your own profile (not viewing it as others see it).
  final bool own;

  /// Starts a new piece or Scene. Only used on your own Pieces and Scenes.
  final VoidCallback? onCreate;

  static String titleFor(String tab, {required bool own}) => switch ((tab, own)) {
    ('pieces', true) => 'Share your first piece',
    ('scenes', true) => 'Share your first Scene',
    ('collection', true) => 'Pieces you collect',
    ('pieces', false) => 'No pieces yet',
    ('scenes', false) => 'No Scenes yet',
    _ => 'Nothing collected yet',
  };

  static String? messageFor(String tab, {required bool own}) => switch ((tab, own)) {
    ('pieces', true) => 'Post your work and its story. Pieces you post will appear here.',
    ('scenes', true) => 'Show your studio, your process or a show. Your Scenes will appear here.',
    ('collection', true) => 'When you collect a piece, it will appear here.',
    ('pieces', false) => 'Pieces they post will appear here.',
    ('scenes', false) => 'Scenes they post will appear here.',
    _ => 'Pieces they collect will appear here.',
  };

  static String? actionFor(String tab, {required bool own}) => switch ((tab, own)) {
    ('pieces', true) => 'Post a piece',
    ('scenes', true) => 'Post a Scene',
    _ => null,
  };

  String get _icon => switch (tab) {
    'pieces' => StudioIcons.image,
    'scenes' => StudioIcons.scene,
    _ => StudioIcons.collection,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final message = messageFor(tab, own: own);
    final action = onCreate == null ? null : actionFor(tab, own: own);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 56, 32, 48),
      child: Semantics(
        container: true,
        child: Column(
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: c.textPrimary, width: 1.5),
              ),
              alignment: Alignment.center,
              child: StudioIcon(_icon, size: 32, color: c.textPrimary),
            ),
            const SizedBox(height: 16),
            Text(
              titleFor(tab, own: own),
              textAlign: TextAlign.center,
              style: StudioType.sans(17, weight: StudioType.medium, color: c.textPrimary),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: StudioType.body14(color: c.textSecondary),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: 20),
              StudioButton(
                label: action,
                onPressed: onCreate,
                variant: StudioButtonVariant.inline,
                expand: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
