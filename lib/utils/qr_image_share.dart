import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'qr_label_image.dart';
import 'system_share.dart';

export 'qr_label_image.dart' show QrLabel;

/// Sharing a piece's code as a printable label (`HostQRLabel`, testing fix #31): "Download QR
/// code" on a tagged piece, "Download all" on the host's event page, and "Share code" on the
/// QR codes list.
///
/// The PDF covers a whole room's worth of cards. This covers the other half of the job: a
/// host saving one label to print at 4 × 6 in, messaging one artist "here's the code for
/// your piece", or saving every label at once. Drawn by [QrLabelImage] rather than
/// screenshotted from the widget tree, so the image is the same on every phone and needs
/// nothing on screen.
abstract final class QrImageShare {
  QrImageShare._();

  /// Set in widget tests to see which labels a button would share, without rendering or
  /// opening the share sheet.
  @visibleForTesting
  static void Function(List<QrLabel> labels)? debugOnShare;

  /// Render [label] and hand it to the system share sheet ("Save Image" keeps it).
  ///
  /// The link goes along as the share text, so a recipient whose app strips the image, or who
  /// can't scan a code on the screen they are reading it from, still has something to tap.
  static Future<void> share(QrLabel label, {Rect? origin}) async {
    if (debugOnShare case final hook?) return hook([label]);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_slug(label.title)}-qr-label.png');
    await file.writeAsBytes(await QrLabelImage.render(label));

    await SharePlus.instance.share(
      ShareParams(
        text: '${label.title}\n${label.url}',
        files: [XFile(file.path, mimeType: 'image/png')],
        sharePositionOrigin: origin ?? SystemShare.recentTap() ?? _screenCentre(),
      ),
    );
  }

  /// Render every label and hand them to the share sheet together (`HostPieceQR` "Download
  /// all"), with each title and link as the text. Two pieces with one title get their own files.
  static Future<void> shareAll(List<QrLabel> labels, {Rect? origin}) async {
    if (debugOnShare case final hook?) return hook(labels);
    final dir = await getTemporaryDirectory();
    final files = <XFile>[];
    final used = <String>{};
    for (final label in labels) {
      var name = _slug(label.title);
      for (var n = 2; !used.add(name); n++) {
        name = '${_slug(label.title)}-$n';
      }
      final file = File('${dir.path}/$name-qr-label.png');
      await file.writeAsBytes(await QrLabelImage.render(label));
      files.add(XFile(file.path, mimeType: 'image/png'));
    }
    await SharePlus.instance.share(
      ShareParams(
        text: labels.map((l) => '${l.title}\n${l.url}').join('\n\n'),
        files: files,
        sharePositionOrigin: origin ?? SystemShare.recentTap() ?? _screenCentre(),
      ),
    );
  }

  /// Where the share sheet points from when the caller has no button to anchor it to.
  /// iPhones ignore it, but on an iPad the sheet is a popover and won't open without one,
  /// so sharing a code (and its "Save Image") failed there.
  static Rect _screenCentre() {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final view = dispatcher.implicitView ?? dispatcher.views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    return Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
  }

  static String _slug(String title) {
    final slug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'studio3' : slug;
  }
}
