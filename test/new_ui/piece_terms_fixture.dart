import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:studio3/data/piece_terms.dart';

/// The server's lists (`GET /api/catalog/piece-terms`) for tests: the full medium and style
/// lists, and a slice of the materials (A to Z, with groups as the server sends them).
const testPieceTerms = PieceTerms(
  mediums: [
    'Painting', 'Drawing', 'Printmaking', 'Photography', 'Sculpture', 'Ceramics', 'Glass',
    'Textile and fiber', 'Collage', 'Mixed media', 'Digital art', 'Illustration', 'Video',
    'Installation', 'Performance', 'Street art and murals', 'Jewelry and metalwork', 'Woodwork',
    'Book art and zines', 'Sound art', 'Design objects',
  ],
  styles: [
    'Abstract', 'Abstract expressionism', 'Figurative', 'Figurative abstraction', 'Realism',
    'Hyperrealism', 'Photorealism', 'Impressionism', 'Expressionism', 'Surrealism', 'Pop art',
    'Minimalism', 'Conceptual', 'Contemporary', 'Cubism', 'Color field', 'Geometric', 'Op art',
    'Gestural', 'Naive', 'Folk and outsider', 'Lowbrow', 'Psychedelic', 'Afrofuturism',
    'Fantasy', 'Street art', 'Graffiti', 'Cartoon', 'Anime and manga inspired',
    'Typography and text based', 'Pattern based', 'Monochrome', 'Black and white',
    'Documentary', 'Narrative', 'Portraiture', 'Self-portrait', 'Landscape', 'Cityscape',
    'Seascape', 'Still life', 'Botanical', 'Nature', 'Animals', 'Interiors', 'The body',
    'Spiritual', 'Political and social',
  ],
  materials: [
    PieceMaterialTerm(name: 'Acrylic paint', group: 'Paint'),
    PieceMaterialTerm(name: 'Beeswax', group: 'Mediums and grounds'),
    PieceMaterialTerm(name: 'Cold wax', group: 'Mediums and grounds'),
    PieceMaterialTerm(name: 'Filbert brush', group: 'Tools'),
    PieceMaterialTerm(name: 'Gesso', group: 'Mediums and grounds'),
    PieceMaterialTerm(name: 'Linen canvas', group: 'Surfaces'),
    PieceMaterialTerm(name: 'Oil paint', group: 'Paint'),
    PieceMaterialTerm(name: 'Oil pastel', group: 'Drawing'),
    PieceMaterialTerm(name: 'Oil stick', group: 'Paint'),
    PieceMaterialTerm(name: 'Palette knife', group: 'Tools'),
    PieceMaterialTerm(name: 'Round brush', group: 'Tools'),
    PieceMaterialTerm(name: 'Walnut ink', group: 'Ink'),
  ],
);

/// A fake server for the lists: `GET /api/catalog/piece-terms` (503 while [down]) and
/// `POST /api/catalog/term-requests` (kept in [requests]; [refuse] answers 400 with it).
class TermsServer implements HttpClientAdapter {
  bool down = false;
  String? refuse;
  final requests = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    ResponseBody reply(int status, Object json) => ResponseBody.fromString(jsonEncode(json), status, headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
    if (path == '/api/catalog/piece-terms') {
      if (down) return reply(503, {'success': false, 'message': 'Unavailable'});
      return reply(200, {'success': true, 'data': testPieceTerms.toJson()});
    }
    if (path == '/api/catalog/term-requests' && options.method == 'POST') {
      final body = options.data is String ? jsonDecode(options.data as String) : options.data;
      requests.add(Map<String, dynamic>.from(body as Map));
      final refused = refuse;
      if (refused != null) return reply(400, {'success': false, 'message': refused});
      return reply(202, {'success': true, 'message': "Thanks. We'll take a look.", 'data': {'received': true}});
    }
    return reply(200, {'success': true, 'data': <String, Object>{}});
  }

  @override
  void close({bool force = false}) {}
}
