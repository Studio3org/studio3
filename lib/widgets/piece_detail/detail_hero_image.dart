import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../models/feed_preview_item.dart';
import '../../utils/image_preview_route.dart';
import '../home_feed/home_feed_widgets.dart';

/// Hero image for detail pages — matches feed aspect ratio and carousel index. With 2+
/// photos it pages sideways with the board's dots (`BuyPiece`: 6 px, 5 apart, 14 from the
/// bottom, white and 50 % white).
class DetailHeroImage extends StatefulWidget {
  const DetailHeroImage({super.key, required this.item, this.initialImageIndex = 0});

  final FeedPreviewItem item;
  final int initialImageIndex;

  @override
  State<DetailHeroImage> createState() => _DetailHeroImageState();
}

class _DetailHeroImageState extends State<DetailHeroImage> {
  PageController? _pageController;
  int _page = 0;
  List<String> _urls = const [];

  FeedPreviewItem get item => widget.item;

  /// Every photo of the piece in the order posted, the cover first (testing fix #3, 2 Dec
  /// 2026). It used to page only when the piece had no cover URL, and every piece has one,
  /// so a piece posted with 3 photos showed only the first.
  static List<String> _photoUrls(FeedPreviewItem item) {
    final gallery = item.galleryImageUrls.where((url) => url.isNotEmpty).toList();
    if (gallery.isNotEmpty) return gallery;
    final hero = item.heroImageUrl;
    return hero != null && hero.isNotEmpty ? [hero] : const [];
  }

  @override
  void initState() {
    super.initState();
    _urls = _photoUrls(item);
    _page = _urls.length > 1 ? widget.initialImageIndex.clamp(0, _urls.length - 1) : 0;
    _pageController = _urls.length > 1 ? PageController(initialPage: _page) : null;
  }

  /// The page often opens with the feed's copy of the piece and gets the full one (with all
  /// its photos) a moment later: take the new photos, keeping the photo on screen when it
  /// is still there.
  @override
  void didUpdateWidget(DetailHeroImage old) {
    super.didUpdateWidget(old);
    final urls = _photoUrls(item);
    if (listEquals(urls, _urls)) return;
    final showing = _page < _urls.length ? _urls[_page] : null;
    final keep = showing == null ? -1 : urls.indexOf(showing);
    _urls = urls;
    _page = keep >= 0 ? keep : 0;
    _pageController?.dispose();
    _pageController = urls.length > 1 ? PageController(initialPage: _page) : null;
  }

  @override
  void dispose() {
    _pageController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = _urls;
    final controller = _pageController;
    if (urls.length > 1 && controller != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: controller,
            physics: const BouncingScrollPhysics(),
            itemCount: urls.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) {
              return Semantics(
                label: 'Open the picture',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => openImagePreview(context, imageUrls: urls, initialIndex: index),
                  child: FeedPicsumImage(url: urls[index]),
                ),
              );
            },
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: IgnorePointer(
              child: Semantics(
                label: 'Photo ${_page + 1} of ${urls.length}',
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < urls.length; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white.withValues(alpha: i == _page ? 1 : 0.5),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final url = urls.isNotEmpty ? urls.first : feedPreviewImageUrl(item);
    return Semantics(
      label: 'Open the picture',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openImagePreview(context, imageUrls: [url], initialIndex: 0),
        child: FeedPicsumImage(url: url),
      ),
    );
  }
}
