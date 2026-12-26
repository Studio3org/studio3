import 'piece_terms.dart';

/// A material on a piece: one from the server's list (`PieceTerms.materials`), or the artist's
/// own. Just the name (the lists doc: no brands, no material / tool tags, no group names in the
/// app); a listed one keeps its [group] in the data for later. [name] is what the piece saves.
class PostMaterialOption {
  const PostMaterialOption({required this.name, this.group, this.isCustom = false});

  /// One from the list.
  factory PostMaterialOption.listed(PieceMaterialTerm term) =>
      PostMaterialOption(name: term.name, group: term.group);

  /// The artist's own, typed by name.
  factory PostMaterialOption.custom(String text) =>
      PostMaterialOption(name: text.trim(), isCustom: true);

  final String name;
  final String? group;
  final bool isCustom;

  @override
  bool operator ==(Object other) =>
      other is PostMaterialOption && other.name.toLowerCase() == name.toLowerCase();

  @override
  int get hashCode => name.toLowerCase().hashCode;
}

abstract final class PostMaterialOptions {
  PostMaterialOptions._();

  /// A saved name as an option: the listed material when [terms] lists it, else the artist's
  /// own. Without the lists yet, every name counts as listed (it was saved, so it's valid).
  static PostMaterialOption fromName(String name, PieceTerms? terms) {
    if (terms == null) return PostMaterialOption(name: name.trim());
    final listed = terms.material(name);
    return listed == null ? PostMaterialOption.custom(name) : PostMaterialOption.listed(listed);
  }

  /// The list A to Z, filtered to names containing [query] when there is one.
  static List<PostMaterialOption> search(PieceTerms terms, String query) {
    final q = query.trim().toLowerCase();
    return [
      for (final term in terms.materials)
        if (q.isEmpty || term.name.toLowerCase().contains(q)) PostMaterialOption.listed(term),
    ];
  }
}
