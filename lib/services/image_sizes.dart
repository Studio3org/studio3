import 'package:flutter/foundation.dart';

/// The smaller copies of uploaded photos the server makes (BACKEND_CHANGES B40; testing fix
/// #5): 480 and 1080 pixels wide, never wider than the original.
///
/// Every API response may carry them next to `data`, as one map for the photos in it:
/// `"imageSizes": {"<original url>": {"480": "<url>", "1080": "<url>"}}`. [ApiClient] hands each
/// response's map here, and so does [CacheService] for a response it serves from the phone, so
/// a feed painted from the cache on launch gets them too. A photo not in the map (still being
/// made, too small to need one, an older server) is drawn from its original.
///
/// Grids and feeds ask [forWidth] for the copy that fits the width they decode at; the piece
/// page and full-screen viewers keep the original.
class ImageSizes {
  ImageSizes._();
  static final ImageSizes instance = ImageSizes._();

  /// The most photos remembered; the oldest seen go first.
  @visibleForTesting
  static const maxEntries = 5000;

  /// A copy up to this much narrower than the decode width is still used: a 1080 copy for a
  /// 390-point-wide card on a 3× phone (1170 pixels) looks the same as the original and is a
  /// fraction of the download.
  static const _stretch = 1.1;

  /// Original URL → copy width → copy URL, oldest first.
  final _sizes = <String, Map<int, String>>{};

  /// Takes in a response's `imageSizes` map. Anything not shaped as above is ignored.
  void absorb(Object? raw) {
    if (raw is! Map) return;
    raw.forEach((original, copies) {
      if (original is! String || original.isEmpty || copies is! Map) return;
      final widths = <int, String>{};
      copies.forEach((width, url) {
        final w = int.tryParse('$width');
        if (w != null && w > 0 && url is String && url.isNotEmpty) widths[w] = url;
      });
      if (widths.isEmpty) return;
      _sizes.remove(original); // re-inserted as the newest
      _sizes[original] = widths;
    });
    while (_sizes.length > maxEntries) {
      _sizes.remove(_sizes.keys.first);
    }
  }

  /// The URL to draw [url] from when it is decoded [pixelWidth] pixels wide: the smallest copy
  /// at least that wide (within 10 %), else the original.
  String forWidth(String url, int pixelWidth) {
    final widths = _sizes[url];
    if (widths == null) return url;
    final ascending = widths.keys.toList()..sort();
    for (final w in ascending) {
      if (w * _stretch >= pixelWidth) return widths[w]!;
    }
    return url;
  }

  @visibleForTesting
  int get length => _sizes.length;

  @visibleForTesting
  void debugClear() => _sizes.clear();
}
