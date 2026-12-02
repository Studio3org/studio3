import 'package:flutter/widgets.dart';

import '../models/feed_item.dart';
import '../widgets/sized_network_image.dart';

/// A fresh first page for a feed that has already loaded more pages below it (testing fix #5,
/// 2 Dec 2026). Replacing the list with page 1 dropped everything scrolled through and moved
/// the list under the person's finger. Instead: what is loaded stays, in place, each item
/// swapped for its fresh copy (counts, availability); posts that are new go on top when
/// [newOnTop] (Home, Explore), or are left for the next pull-to-refresh (Reels, where the
/// video on screen must not move).
List<FeedItem> mergeFreshFirstPage(List<FeedItem> loaded, List<FeedItem> fresh, {bool newOnTop = true}) {
  String key(FeedItem item) => '${item.type.name}:${item.id}';
  final freshByKey = {for (final item in fresh) key(item): item};
  final loadedKeys = {for (final item in loaded) key(item)};
  return [
    if (newOnTop) ...fresh.where((item) => !loadedKeys.contains(key(item))),
    for (final item in loaded) freshByKey[key(item)] ?? item,
  ];
}

/// Fetches and decodes the photos of the next few posts while the person is still on this
/// one, so they are ready by the time they scroll to them (testing fix #5). Each photo is
/// asked for once.
class FeedImagePrefetch {
  FeedImagePrefetch({this.ahead = 6});

  /// How many posts past the one being drawn.
  final int ahead;

  final _asked = <ImageProvider>{};

  /// What fetching one photo does; tests record the calls instead.
  @visibleForTesting
  static void Function(ImageProvider provider, BuildContext context) precache = _precache;

  static void _precache(ImageProvider provider, BuildContext context) {
    // A failed photo shows its own placeholder when it comes on screen; nothing to do here.
    precacheImage(provider, context, onError: (_, _) {});
  }

  /// The covers of the [ahead] posts after [index] in [urls], decoded for a photo drawn
  /// [width] wide (as [SizedNetworkImage] and the feed card do).
  void after(BuildContext context, List<String?> urls, int index, {required double width}) {
    final cacheWidth = SizedNetworkImage.cacheWidthFor(context, width);
    for (var i = index + 1; i <= index + ahead && i < urls.length; i++) {
      final url = urls[i];
      if (url == null || url.isEmpty) continue;
      final provider = SizedNetworkImage.providerFor(url, cacheWidth);
      if (_asked.add(provider)) precache(provider, context);
    }
  }
}
