import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'studio/studio_icon.dart';

/// Circular profile photo with network URL or Instagram-style empty placeholder.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    this.url,
    required this.size,
  });

  final String? url;
  final double size;

  static const _emptyBackground = Color(0xFFEFEFEF);
  static const _emptyIconColor = Color(0xFF9E9E9E);

  bool get _hasUrl => url != null && url!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final child = _hasUrl
        ? CachedNetworkImage(
            imageUrl: url!,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorWidget: (context, url, error) => _emptyAvatar(),
          )
        : _emptyAvatar();

    return ClipOval(child: child);
  }

  Widget _emptyAvatar() => Container(
        width: size,
        height: size,
        color: _emptyBackground,
        alignment: Alignment.center,
        child: StudioIcon(StudioIcons.profile, color: _emptyIconColor, size: size * 0.52 + 2),
      );
}
