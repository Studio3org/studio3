import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

import '../services/image_sizes.dart';

/// A network photo decoded at the width it is drawn, not at the photo's full size (testing
/// fix #5, 2 Dec 2026): a grid of full-size photos held tens of MB in memory and made
/// scrolling stutter. The image itself sizes as a plain [CachedNetworkImage] would.
class SizedNetworkImage extends StatelessWidget {
  const SizedNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.placeholder,
    this.error,
  });

  final String url;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// Shown while loading; nothing by default.
  final Widget? placeholder;

  /// Shown when the photo can't load; [placeholder] by default.
  final Widget? error;

  /// The pixel width to decode a photo drawn [logicalWidth] wide at: the screen's pixel
  /// ratio, capped at 2048.
  static int cacheWidthFor(BuildContext context, double logicalWidth) =>
      (logicalWidth * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 2048);

  /// The image a [CachedNetworkImage] with this [cacheWidth] keeps in the cache, so a photo
  /// fetched ahead of time ([precacheImage]) is the one drawn later.
  /// Fetches the photo's small copy for that width when the server made one (B40).
  static ImageProvider providerFor(String url, int cacheWidth) =>
      ResizeImage(CachedNetworkImageProvider(ImageSizes.instance.forWidth(url, cacheWidth)), width: cacheWidth);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final drawn = width ??
            (constraints.maxWidth.isFinite ? constraints.maxWidth : MediaQuery.sizeOf(context).width);
        final hold = placeholder;
        final failed = error ?? hold;
        final px = cacheWidthFor(context, drawn);
        return CachedNetworkImage(
          // The small copy for this width when there is one (B40).
          imageUrl: ImageSizes.instance.forWidth(url, px),
          fit: fit,
          width: width,
          height: height,
          memCacheWidth: px,
          placeholder: hold == null ? null : (_, _) => hold,
          errorWidget: failed == null ? null : (_, _, _) => failed,
        );
      },
    );
  }
}
