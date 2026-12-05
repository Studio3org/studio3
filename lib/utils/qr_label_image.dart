import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/event_qr_code.dart';
import '../models/piece_summary.dart';
import '../theme/studio_type.dart';

/// What one printed label says (`HostQRLabel`, testing fix #31). Never a price: prices can
/// change during an event and a printed label can't, so scanning shows the current one.
class QrLabel {
  const QrLabel({
    required this.url,
    required this.title,
    this.artist,
    this.event,
    this.year,
    this.medium,
    this.size,
  });

  /// A tagged piece on the host's event page.
  factory QrLabel.fromPiece(PieceSummary piece, {required String url, String? event}) => QrLabel(
        url: url,
        title: piece.title,
        artist: _artist(piece.authorName, piece.authorUsername),
        event: event,
        year: piece.yearCreated?.toString(),
        medium: _medium(piece.mediums, piece.medium),
        size: piece.dimensions,
      );

  /// A work on the event's QR codes list (B51).
  factory QrLabel.fromCode(EventQrCode code, {String? event}) => QrLabel(
        url: code.url,
        title: code.title ?? 'Untitled',
        artist: _artist(code.artistName, code.artistUsername),
        event: event,
        year: code.yearCreated?.toString(),
        medium: _medium(code.mediums, code.medium),
        size: code.dimensions,
      );

  /// What the code links to.
  final String url;
  final String title;
  final String? artist;

  /// The event's name, top right.
  final String? event;
  final String? year;
  final String? medium;

  /// "24x36 in" as stored; printed "24 × 36 in".
  final String? size;

  /// YEAR, MEDIUM and SIZE as printed, leaving out any with nothing to say.
  List<({String name, String value})> get fields {
    final printedSize = size?.trim().replaceAllMapped(RegExp(r'(\d)\s*[xX×]\s*(?=\d)'), (m) => '${m[1]} × ');
    return [
      for (final (name, value) in [('YEAR', year), ('MEDIUM', medium), ('SIZE', printedSize)])
        if (value != null && value.trim().isNotEmpty) (name: name, value: value.trim()),
    ];
  }

  /// The title as printed.
  String get printedTitle => title.trim().isEmpty ? 'Untitled' : title.trim();

  /// Every piece of text on the label, top to bottom (what [QrLabelImage.paint] draws).
  List<String> get printed {
    final e = event?.trim() ?? '';
    final a = artist?.trim() ?? '';
    return [
      QrLabelImage.wordmark,
      if (e.isNotEmpty) ...['EVENT', e],
      if (a.isNotEmpty) a.toUpperCase(),
      printedTitle,
      for (final f in fields) ...[f.name, f.value],
    ];
  }

  static String? _artist(String? name, String? username) {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty) return n;
    final u = username?.trim() ?? '';
    return u.isEmpty ? null : u;
  }

  /// Every medium in order (B4), else the single one.
  static String? _medium(List<String> mediums, String? medium) {
    final all = mediums.map((m) => m.trim()).where((m) => m.isNotEmpty).toList();
    if (all.isNotEmpty) return all.join(', ');
    final one = medium?.trim() ?? '';
    return one.isEmpty ? null : one;
  }
}

/// The label as a PNG: 600 × 900 (4 × 6 in at 150 dpi), drawn straight onto a canvas, so it
/// is the same on every phone and needs nothing on screen.
///
/// Measured against the `HostQRLabel` canvas: a white card (radius 28, a 1 px #E3E3E0 border,
/// 36 / 40 padding) on #F0F0EE, 36 in from the edge. The Studio 3 mark and wordmark top left,
/// EVENT and its name top right; 52 below, the artist in Mono capitals over the title 52/500;
/// a dashed tear line with half-circle notches (the ticket's, without its iridescent edge);
/// YEAR, MEDIUM and SIZE; the code (220) on a white panel at the bottom.
abstract final class QrLabelImage {
  QrLabelImage._();

  static const double width = 600;
  static const double height = 900;

  static const String wordmark = 'studio 3';

  static const _ground = Color(0xFFF0F0EE);
  static const _border = Color(0xFFE3E3E0);
  static const _dash = Color(0xFFD4D4D0);
  static const _graphite = Color(0xFF6B6B6B);
  static const _ink = Color(0xFF111111);

  static const _outer = 36.0;
  static const _padX = 40.0;
  static const _padY = 36.0;
  static const _qr = 220.0;
  static const _qrPad = 18.0;

  /// The card, the border's outer edge.
  static const Rect card = Rect.fromLTRB(_outer, _outer, width - _outer, height - _outer);

  /// Draws [label] and encodes it as a PNG.
  static Future<Uint8List> render(QrLabel label) async {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder), label);
    final image = await recorder.endRecording().toImage(width.toInt(), height.toInt());
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Could not render the label.');
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Draws [label] on a 600 × 900 [canvas]: the text is [QrLabel.printed]. Returns where the
  /// tear line went.
  static double paint(Canvas canvas, QrLabel label) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), Paint()..color = _ground);
    final rrect = RRect.fromRectAndRadius(card.deflate(0.5), const Radius.circular(28));
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = _border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    final left = card.left + 1 + _padX;
    final right = card.right - 1 - _padX;
    final inner = right - left;
    var y = card.top + 1 + _padY;

    // Top row: the logo left, EVENT and its name right.
    final logoBottom = _logo(canvas, Offset(left, y));
    var topBottom = logoBottom;
    final event = label.event?.trim() ?? '';
    if (event.isNotEmpty) {
      final logoWidth = 34 + 10 + _text(wordmark, _outfit).width;
      final room = inner - logoWidth - 24;
      final caption = _text('EVENT', _mono, align: TextAlign.right);
      caption.paint(canvas, Offset(right - caption.width, y));
      final name = _text(event, _sans(20), maxWidth: room, maxLines: 2, align: TextAlign.right);
      name.paint(canvas, Offset(right - name.width, y + caption.height + 4));
      topBottom = [topBottom, y + caption.height + 4 + name.height].reduce((a, b) => a > b ? a : b);
    }
    y = topBottom + 52;

    // The artist over the title.
    final artist = label.artist?.trim() ?? '';
    if (artist.isNotEmpty) {
      final a = _text(artist.toUpperCase(), _mono, maxWidth: inner, maxLines: 1);
      a.paint(canvas, Offset(left, y));
      y += a.height + 6;
    }
    final title = _text(
      label.printedTitle,
      _sans(52, weight: FontWeight.w500, letterSpacing: -1.5, height: 1.05),
      maxWidth: inner,
      maxLines: 3,
    );
    title.paint(canvas, Offset(left, y));
    y += title.height;

    // The tear line, halfway between the title and the fields (26 each side: the canvas's 52).
    final tear = y + 26;
    _tearLine(canvas, tear);
    y = tear + 26;

    _fields(canvas, label.fields, left, right, y);

    // The code at the bottom, centred.
    const panel = _qr + _qrPad * 2 + 2;
    final panelRect = Rect.fromLTWH(
      (width - panel) / 2,
      card.bottom - 1 - _padY - panel,
      panel,
      panel,
    );
    final panelRRect = RRect.fromRectAndRadius(panelRect.deflate(0.5), const Radius.circular(16));
    canvas.drawRRect(panelRRect, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawRRect(
      panelRRect,
      Paint()
        ..color = _border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.save();
    canvas.translate(panelRect.left + 1 + _qrPad, panelRect.top + 1 + _qrPad);
    QrPainter(
      data: label.url,
      version: QrVersions.auto,
      // As on the printed cards: survives a scuff or a thumbprint without getting so dense a
      // phone can't read it across a room.
      errorCorrectionLevel: QrErrorCorrectLevel.M,
      gapless: true,
      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _ink),
      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: _ink),
    ).paint(canvas, const Size.square(_qr));
    canvas.restore();
    return tear;
  }

  /// The three-circle mark (34 × 27, the canvas's viewBox 40 28 370 292) and "studio 3" in
  /// Outfit 22/700. Returns the row's bottom.
  static double _logo(Canvas canvas, Offset at) {
    const s = 34 / 370; // fits the width; the height then leaves 0.08 each side
    const dy = (27 - 292 * s) / 2;
    final ink = Paint()..color = _ink;
    for (final (cx, cy, r) in const [(147.0, 213.0, 102.0), (305.0, 98.0, 66.0), (366.0, 220.0, 40.0)]) {
      canvas.drawCircle(at + Offset((cx - 40) * s, (cy - 28) * s + dy), r * s, ink);
    }
    final word = _text(wordmark, _outfit);
    final rowHeight = word.height > 27 ? word.height : 27.0;
    word.paint(canvas, at + Offset(34 + 10, (rowHeight - word.height) / 2));
    return at.dy + rowHeight;
  }

  /// A dashed line across the card, 40 in from each side, with a 24 half-circle notch at each
  /// edge in the ground, its inner side ringed in the border colour.
  static void _tearLine(Canvas canvas, double y) {
    final dash = Paint()
      ..color = _dash
      ..strokeWidth = 1;
    for (var x = card.left + 1 + _padX; x < card.right - 1 - _padX; x += 8) {
      final end = x + 4 < card.right - 1 - _padX ? x + 4 : card.right - 1 - _padX;
      canvas.drawLine(Offset(x, y + 0.5), Offset(end, y + 0.5), dash);
    }
    final ground = Paint()..color = _ground;
    final ring = Paint()
      ..color = _border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const r = 12.0;
    for (final (cx, start) in [(card.left, -math.pi / 2), (card.right, math.pi / 2)]) {
      final centre = Offset(cx, y + 0.5);
      canvas.drawCircle(centre, r, ground);
      // The half inside the card, so the notch reads as cut out of it.
      canvas.drawArc(Rect.fromCircle(center: centre, radius: r - 0.5), start, math.pi, false, ring);
    }
  }

  /// YEAR, MEDIUM and SIZE, spread across the card (the first at the left, the last right
  /// aligned at the right); a field with nothing to say is left out. MEDIUM wraps to two
  /// lines rather than crowd the others.
  static void _fields(
    Canvas canvas,
    List<({String name, String value})> fields,
    double left,
    double right,
    double y,
  ) {
    if (fields.isEmpty) return;
    const gap = 24.0;
    final inner = right - left;
    final value = _sans(20);
    final natural = [
      for (final f in fields)
        [_text(f.name, _mono).width, _text(f.value, value).width].reduce((a, b) => a > b ? a : b),
    ];
    final spare = inner - gap * (fields.length - 1);
    final widths = [...natural];
    // Too wide together: the medium (or else the widest) gives way and wraps.
    if (widths.fold(0.0, (a, b) => a + b) > spare) {
      final give = fields.indexWhere((f) => f.name == 'MEDIUM');
      final i = give >= 0 ? give : widths.indexOf(widths.reduce((a, b) => a > b ? a : b));
      final others = widths.fold(0.0, (a, b) => a + b) - widths[i];
      widths[i] = (spare - others).clamp(spare / fields.length, spare);
      // Still too wide (two long fields): share the room evenly.
      if (widths.fold(0.0, (a, b) => a + b) > spare) {
        for (var j = 0; j < widths.length; j++) {
          widths[j] = spare / fields.length;
        }
      }
    }
    final between = fields.length < 2
        ? 0.0
        : (inner - widths.fold(0.0, (a, b) => a + b)) / (fields.length - 1);
    var x = left;
    for (var i = 0; i < fields.length; i++) {
      final end = fields.length > 1 && i == fields.length - 1;
      final align = end ? TextAlign.right : TextAlign.left;
      final caption = _text(fields[i].name, _mono, maxWidth: widths[i], align: align);
      final text = _text(fields[i].value, value, maxWidth: widths[i], maxLines: 2, align: align);
      double place(TextPainter p) => end ? x + widths[i] - p.width : x;
      caption.paint(canvas, Offset(place(caption), y));
      text.paint(canvas, Offset(place(text), y + caption.height + 4));
      x += widths[i] + between;
    }
  }

  static const _mono = TextStyle(
    fontFamily: StudioType.geistMono,
    fontSize: 12,
    letterSpacing: 1,
    color: _graphite,
  );

  static const _outfit = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: _ink,
  );

  static TextStyle _sans(double size, {FontWeight? weight, double? letterSpacing, double? height}) => TextStyle(
        fontFamily: StudioType.geist,
        fontSize: size,
        fontWeight: weight ?? FontWeight.w400,
        letterSpacing: letterSpacing,
        height: height,
        color: _ink,
      );

  static TextPainter _text(
    String text,
    TextStyle style, {
    double maxWidth = double.infinity,
    int? maxLines,
    TextAlign align = TextAlign.left,
  }) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textAlign: align,
        maxLines: maxLines,
        ellipsis: maxLines == null ? null : '…',
      )..layout(maxWidth: maxWidth);
}
