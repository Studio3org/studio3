import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:studio3/models/event_qr_code.dart';
import 'package:studio3/models/piece_summary.dart';
import 'package:studio3/models/studio_event.dart';
import 'package:studio3/utils/qr_label_image.dart';

/// The printable QR label (`HostQRLabel`, testing fix #31).
///
/// Drawn on a canvas rather than screenshotted from the widget tree, so it can be checked
/// without putting anything on screen, which is also why it works for a code the host isn't
/// looking at.
const _piece = PieceSummary(
  id: 'p1',
  title: 'Bodies in Color',
  authorName: 'Amara Osei',
  authorUsername: 'amara',
  priceCents: 350000,
  yearCreated: 2025,
  medium: 'Oil on canvas',
  dimensions: '24x36 in',
);

const _url = 'https://studio-3.co/share/piece/p1';

QrLabel _label({PieceSummary piece = _piece, String? event = 'Inside the Mind', String url = _url}) =>
    QrLabel.fromPiece(piece, url: url, event: event);

int _pngWidth(Uint8List png) => ByteData.sublistView(png, 16, 20).getUint32(0);
int _pngHeight(Uint8List png) => ByteData.sublistView(png, 20, 24).getUint32(0);

Future<ByteData> _pixels(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData();
  frame.image.dispose();
  return data!;
}

/// RGB at (x, y) as 0xRRGGBB.
int _rgb(ByteData px, int x, int y) {
  final i = (y * QrLabelImage.width.toInt() + x) * 4;
  return (px.getUint8(i) << 16) | (px.getUint8(i + 1) << 8) | px.getUint8(i + 2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the PNG', () {
    test('is a real PNG, 600 × 900 (4 × 6 in at 150 dpi)', () async {
      final png = await QrLabelImage.render(_label());
      // PNG magic number: catches a renderer that produced something else.
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect([_pngWidth(png), _pngHeight(png)], [600, 900]);
    });

    test('a white card on the light ground, the code dark on white at the bottom', () async {
      final px = await _pixels(await QrLabelImage.render(_label()));
      expect(_rgb(px, 4, 4), 0xF0F0EE, reason: 'the ground, 36 around the card');
      expect(_rgb(px, 300, 20), 0xF0F0EE);
      expect(_rgb(px, 36, 450), 0xE3E3E0, reason: "the card's 1 px border");
      expect(_rgb(px, 70, 840), 0xFFFFFF, reason: 'the card');
      // The code's 220 square: centred, 36 + 1 + 18 + 1 up from the card's bottom edge.
      var dark = 0;
      for (var y = 570; y < 830; y += 2) {
        for (var x = 170; x < 430; x += 2) {
          if (_rgb(px, x, y) == 0x111111) dark++;
        }
      }
      expect(dark, greaterThan(2000), reason: 'the code is drawn in Ink');
      // Its corner finder pattern is solid Ink.
      expect(_rgb(px, 300 - 110 + 3, 827 - 18 - 1 - 220 + 3), 0x111111);
    });

    test('a long link and the custom scheme still encode', () async {
      for (final url in [
        'https://api.studio-3.co/share/piece/0f4d1a8c-1111-2222-3333-444455556666',
        'studio3://piece/p1',
      ]) {
        final png = await QrLabelImage.render(_label(url: url));
        expect(_pngWidth(png), 600);
      }
    });

    test('a long title, event and medium still leave room for the code', () {
      const long = PieceSummary(
        id: 'p2',
        title: 'A very long title for a painting that goes on and on across the whole card',
        authorName: 'Someone With A Long Name Indeed',
        yearCreated: 2024,
        mediums: ['Oil', 'acrylic', 'charcoal', 'gold leaf', 'found fabric on linen'],
        dimensions: '120x180x4.5 cm',
      );
      final canvas = ui.Canvas(ui.PictureRecorder());
      final tear = QrLabelImage.paint(
        canvas,
        _label(piece: long, event: 'An Evening Inside the Studio of Five Dallas Painters, Part Two'),
      );
      // Title (3 lines at most) and the tear line well above the code panel (top at 569),
      // with room for two lines of fields under it.
      expect(tear, lessThan(569 - 26 - 15 - 4 - 2 * 25));
    });
  });

  group('what it says', () {
    test('logo, event, artist in capitals, title, YEAR, MEDIUM, SIZE', () {
      expect(_label().printed, [
        'studio 3',
        'EVENT',
        'Inside the Mind',
        'AMARA OSEI',
        'Bodies in Color',
        'YEAR',
        '2025',
        'MEDIUM',
        'Oil on canvas',
        'SIZE',
        '24 × 36 in',
      ]);
    });

    test('never the price: it can change during the event and a printed label cannot', () {
      final text = _label().printed.join(' ');
      expect(text, isNot(contains(r'$')));
      expect(text, isNot(contains('3,500')));
      expect(text, isNot(contains('3500')));
      expect(text, isNot(contains('sale')));
    });

    test('every medium in order; the handle without a name; a field with nothing is left out', () {
      const p = PieceSummary(
        id: 'p3',
        title: '  ',
        authorUsername: 'maria',
        medium: 'Oil',
        mediums: ['Oil', 'wax'],
      );
      final label = _label(piece: p, event: null);
      expect(label.printed, ['studio 3', 'MARIA', 'Untitled', 'MEDIUM', 'Oil, wax']);
      expect(QrLabel.fromPiece(const PieceSummary(id: 'p4', title: 'Bare'), url: _url).printed, [
        'studio 3',
        'Bare',
      ]);
    });

    test('sizes read with a times sign: 24x36x1.5 in, 40 X 60 cm', () {
      String size(String raw) => QrLabel(url: _url, title: 't', size: raw).fields.single.value;
      expect(size('24x36x1.5 in'), '24 × 36 × 1.5 in');
      expect(size('40 X 60 cm'), '40 × 60 cm');
      expect(size('Triptych, each 1 ft'), 'Triptych, each 1 ft');
    });

    test("from the QR codes list (B51), the size given either way the API stores it", () {
      final code = EventQrCode.fromJson({
        'pieceId': 'p1',
        'url': _url,
        'title': 'Bodies in Color',
        'mode': 'sale',
        'priceCents': 350000,
        'artistName': 'Amara Osei',
        'yearCreated': 2025,
        'medium': 'Oil',
        'mediums': ['Oil on canvas'],
        'dimensions': {'width': 40, 'height': 60, 'unit': 'cm'},
      });
      expect(code.yearCreated, 2025);
      expect(code.dimensions, '40x60 cm');
      final label = QrLabel.fromCode(code, event: 'Inside the Mind');
      expect(label.url, _url);
      expect(label.printed, [
        'studio 3',
        'EVENT',
        'Inside the Mind',
        'AMARA OSEI',
        'Bodies in Color',
        'YEAR',
        '2025',
        'MEDIUM',
        'Oil on canvas',
        'SIZE',
        '40 × 60 cm',
      ]);
      // An older server: no facts, and the label just leaves them out.
      final old = EventQrCode.fromJson({'pieceId': 'p1', 'url': _url, 'title': 'Dusk'});
      expect(old.mediums, isEmpty);
      expect(QrLabel.fromCode(old).printed, ['studio 3', 'Dusk']);
    });

    test("a saved event's lineup carries the facts for its labels (B51)", () {
      final item = EventLineupItem.fromJson({
        'id': 'l1',
        'pieceId': 'p1',
        'mode': 'featured',
        'yearCreated': 2019,
        'medium': 'Ink',
        'mediums': ['Ink', 'paper'],
        'dimensions': '9x12 in',
      });
      expect([item.yearCreated, item.medium, item.mediums, item.dimensions], [2019, 'Ink', ['Ink', 'paper'], '9x12 in']);
      final bare = EventLineupItem.fromJson({'id': 'l2', 'pieceId': 'p2', 'mode': 'featured'});
      expect([bare.yearCreated, bare.medium, bare.mediums, bare.dimensions], [null, null, isEmpty, null]);
    });
  });
}
