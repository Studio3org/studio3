import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';
import '../services/api_exception.dart';

/// A material on the list. [group] is for Studio 3's records only: never shown in the app
/// (the lists doc), kept so a later version can use it.
@immutable
class PieceMaterialTerm {
  const PieceMaterialTerm({required this.name, this.group});

  final String name;
  final String? group;
}

/// The lists artists pick from when posting a piece (`GET /api/catalog/piece-terms`): one
/// medium, up to [maxStyles] styles, and any number of materials. They live on the server so
/// a term can change without a new app version; terms are shown exactly as the server writes
/// them.
@immutable
class PieceTerms {
  const PieceTerms({
    required this.mediums,
    required this.styles,
    required this.materials,
    this.maxStyles = 3,
    this.termLength = 60,
  });

  /// In the server's order.
  final List<String> mediums;
  final List<String> styles;

  /// A to Z.
  final List<PieceMaterialTerm> materials;
  final int maxStyles;

  /// The longest own material or "Let us know" term.
  final int termLength;

  /// The listed material named [name] (any case), or null for an artist's own.
  PieceMaterialTerm? material(String name) {
    final key = name.trim().toLowerCase();
    for (final m in materials) {
      if (m.name.toLowerCase() == key) return m;
    }
    return null;
  }

  factory PieceTerms.fromJson(Map<String, dynamic> json) {
    List<String> names(Object? raw) => [
          for (final item in (raw as List?) ?? const [])
            if (item is Map && item['name'] is String) item['name'] as String,
        ];
    final materials = [
      for (final item in (json['materials'] as List?) ?? const [])
        if (item is Map && item['name'] is String)
          PieceMaterialTerm(name: item['name'] as String, group: item['group'] as String?),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final limits = json['limits'] is Map ? json['limits'] as Map : const {};
    return PieceTerms(
      mediums: names(json['mediums']),
      styles: names(json['styles']),
      materials: materials,
      maxStyles: (limits['styles'] as num?)?.toInt() ?? 3,
      termLength: (limits['termLength'] as num?)?.toInt() ?? 60,
    );
  }

  Map<String, dynamic> toJson() => {
        'mediums': [for (final m in mediums) {'name': m}],
        'styles': [for (final s in styles) {'name': s}],
        'materials': [for (final m in materials) {'name': m.name, 'group': ?m.group}],
        'limits': {'mediums': 1, 'styles': maxStyles, 'termLength': termLength},
      };

  bool get isEmpty => mediums.isEmpty && styles.isEmpty && materials.isEmpty;
}

/// Which list a "Can't find it? Let us know." request is about.
enum PieceTermList { medium, style, material }

/// Loads [PieceTerms]: the last copy on this phone at once, the server's in the background, so
/// the pickers open without waiting once the lists have been seen. The first time, they wait
/// for the server.
class PieceTermsService {
  PieceTermsService._();
  static final instance = PieceTermsService._();

  static const _cacheKey = 'piece_terms_v1';

  PieceTerms? _terms;
  Future<PieceTerms>? _fetching;

  /// What's loaded now, if anything.
  PieceTerms? get current => _terms;

  /// Tests: the lists without the network (null forgets them).
  @visibleForTesting
  void debugSet(PieceTerms? terms) {
    _terms = terms;
    _fetching = null;
  }

  /// The lists: in memory, else this phone's copy (refreshed behind it), else the server.
  /// Throws [ApiException] only when there is no copy and the server can't be reached.
  Future<PieceTerms> load() async {
    final terms = _terms;
    if (terms != null) return terms;
    final cached = await _readCache();
    if (cached != null) {
      _terms = cached;
      refresh().ignore();
      return cached;
    }
    return refresh();
  }

  /// The server's lists, kept for next time. One request at a time.
  Future<PieceTerms> refresh() => _fetching ??= _fetch().whenComplete(() => _fetching = null);

  Future<PieceTerms> _fetch() async {
    final json = await ApiClient.instance.get('/api/catalog/piece-terms');
    final data = json['data'];
    if (data is! Map<String, dynamic>) throw ApiException("Couldn't load the lists.");
    final terms = PieceTerms.fromJson(data);
    if (terms.isEmpty) throw ApiException("Couldn't load the lists.");
    _terms = terms;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(terms.toJson()));
    } catch (_) {}
    return terms;
  }

  Future<PieceTerms?> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return null;
      final terms = PieceTerms.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return terms.isEmpty ? null : terms;
    } catch (_) {
      return null;
    }
  }

  /// "Can't find it? Let us know.": sends [term] to the Studio 3 team. It doesn't add it.
  Future<void> requestTerm(PieceTermList list, String term) async {
    await ApiClient.instance.post(
      '/api/catalog/term-requests',
      body: {'list': list.name, 'term': term.trim()},
      auth: true,
    );
  }
}
