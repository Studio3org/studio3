import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../data/post_material_options.dart';
import '../models/listing_details.dart';
import '../models/piece_summary.dart';
import '../models/auction.dart';
import '../models/post_image_transform.dart';
import '../models/post_summary.dart';
import '../services/api_exception.dart';
import '../utils/crop_cover_math.dart' show CropAspectRatio;
import '../utils/refused_text.dart';
import '../services/media_service.dart';
import '../services/piece_service.dart';
import '../services/post_service.dart';
import '../services/series_service.dart';
import '../utils/post_image_renderer.dart';

/// Draft state carried through the posting flow.
class PostDraft {
  const PostDraft({
    required this.postType,
    required this.imagePaths,
    this.mediaKind = 'image',
    this.videoPath,
    this.videoThumbnailBytes,
    this.title = '',
    this.description = '',
    this.mediumIds = const [],
    this.styleTags = const [],
    this.location,
    this.materials = const [],
    this.listingDetails,
    this.selectedSeriesId,
    this.newSeriesName,
    this.newSeriesDescription,
    this.auction,
    this.relatedScenes = const [],
    this.transforms = const [],
    this.previewImageIndex = 0,
    this.aiDisclosed = false,
    this.altText,
    this.linkedPieceIds = const [],
    this.linkedPieceId,
    this.isProcess = false,
    this.isForSale = false,
  });

  final String postType;

  /// Pieces: every photo in order, the first is the cover. Scenes: the photo at
  /// [previewImageIndex] is posted.
  final List<String> imagePaths;
  final String mediaKind;
  final String? videoPath;
  final Uint8List? videoThumbnailBytes;
  final String title;
  final String description;

  /// The medium picked, by its name on the list (the lists doc: one). A list so an old draft
  /// still reads; only the first is sent.
  final List<String> mediumIds;
  final List<String> styleTags;
  final String? location;
  final List<PostMaterialOption> materials;
  final ListingDetails? listingDetails;
  final String? selectedSeriesId;
  final String? newSeriesName;
  final String? newSeriesDescription;
  final List<PostImageTransform> transforms;
  final int previewImageIndex;
  final bool aiDisclosed;
  final String? altText;

  /// Scenes: the pieces it shows on, in order.
  final List<String> linkedPieceIds;

  /// The single linked piece of the earlier Scene flow (restored `SceneCreatePage`); used
  /// when [linkedPieceIds] is empty.
  final String? linkedPieceId;

  List<String> get _linkedIds => linkedPieceIds.isNotEmpty
      ? linkedPieceIds
      : [if (linkedPieceId != null && linkedPieceId!.isNotEmpty) linkedPieceId!];
  final bool isProcess;
  final bool isForSale;

  /// Set when the piece is posted for auction (`PostAvailAuction`).
  final AuctionTerms? auction;

  /// Pieces: Scenes to link to it once it exists (`PostRelatedScenes`).
  final List<PostSummary> relatedScenes;

  bool get isVideo => mediaKind == 'video';
}

class PostPublishService {
  PostPublishService._();
  static final PostPublishService instance = PostPublishService._();

  final _media = MediaService.instance;
  final _pieces = PieceService.instance;
  final _posts = PostService.instance;
  final _series = SeriesService.instance;

  /// Set by [saveDraft] when the piece was saved but its new series' name was refused for its
  /// words (guideline 1.2); [takeSeriesRefusal] hands it to the screen once.
  String? _seriesRefusal;

  /// The server's message when the last [saveDraft] couldn't make the new series because of
  /// its name, then cleared. The piece itself was saved.
  String? takeSeriesRefusal() {
    final message = _seriesRefusal;
    _seriesRefusal = null;
    return message;
  }

  /// The `POST /api/pieces` body for [draft] with its uploaded [images].
  @visibleForTesting
  static Map<String, dynamic> pieceBody(PostDraft draft, List<Map<String, dynamic>> images) {
    final details = draft.listingDetails;
    final caption = draft.description.trim();
    final materials = draft.materials.map((m) => m.name).toList();
    return <String, dynamic>{
      'title': draft.title.trim().isNotEmpty ? draft.title.trim() : 'Untitled',
      'images': images,
      'mediaUrl': images.first['mediaUrl'],
      'mediaType': 'image',
      'mediaAspectRatio': images.first['mediaAspectRatio'],
      if (caption.isNotEmpty) 'caption': caption,
      if (draft.mediumIds.isNotEmpty) ...{
        'medium': draft.mediumIds.first,
        'mediums': [draft.mediumIds.first],
      },
      if (details?.yearCreated != null) 'yearCreated': details!.yearCreated,
      if (details?.framingMounting?.trim().isNotEmpty == true)
        'framingMounting': details!.framingMounting!.trim(),
      if (details?.provenance?.trim().isNotEmpty == true)
        'provenance': details!.provenance!.trim(),
      if (details?.handlingNotes?.trim().isNotEmpty == true)
        'handlingNotes': details!.handlingNotes!.trim(),
      if (details?.edition != null) 'edition': details!.edition,
      if (details?.signed != null) 'signed': details!.signed,
      if (details?.dimensionsString != null) 'dimensions': details!.dimensionsString,
      if (materials.isNotEmpty) 'materials': materials,
      if (draft.styleTags.isNotEmpty) 'styleTags': draft.styleTags,
      if (draft.location != null && draft.location!.isNotEmpty) 'location': draft.location,
      'status': draft.auction != null ? 'live' : 'draft',
      'aiDisclosed': draft.aiDisclosed,
      if (draft.altText != null && draft.altText!.trim().isNotEmpty)
        'altText': draft.altText!.trim(),
      if (draft.isForSale) ...{
        'isForSale': true,
        if (draft.auction != null)
          ...draft.auction!.toJson()
        else if (details?.priceCents != null)
          'priceCents': details!.priceCents,
        if (details?.weightKg != null) 'weightKg': details!.weightKg,
        // What the courier prices on (FRONTEND_HANDOFF 8.1): the packed size in cm, an
        // optional declared value, and the item type, packing and materials when chosen.
        'packageLengthCm': ?details?.packageLengthCm,
        'packageWidthCm': ?details?.packageWidthCm,
        'packageHeightCm': ?details?.packageHeightCm,
        'declaredValueCents': ?details?.declaredValueCents,
        'shippingItemType': ?details?.shippingItemType,
        'shippingPacking': ?details?.shippingPacking,
        if (details != null && details.shippingMaterials.isNotEmpty)
          'shippingMaterials': details.shippingMaterials,
        // The city the piece is in is where it ships from.
        if (draft.location != null && draft.location!.isNotEmpty)
          'shippingRegion': draft.location,
      },
    };
  }

  /// The sale terms a body can carry; the server checks any of them against the piece's
  /// state (refused once it is reserved, sold or bid on).
  static const _saleKeys = ['isForSale', 'listingType', 'priceCents', 'auctionDurationDays', 'reserveCents'];

  /// The `PATCH /api/pieces/:id` body for an edit of [piece] in the posting flow (testing fix
  /// #17): every field from [draft] with its [images]. A field emptied in the flow is sent
  /// empty so it clears; the status is left as it is; the sale terms go only when they changed,
  /// so a title fix on a reserved or auctioned piece isn't refused for them.
  @visibleForTesting
  static Map<String, dynamic> editBody(PieceSummary piece, PostDraft draft, List<Map<String, dynamic>> images) {
    final body = pieceBody(draft, images)..remove('status');
    final sale = {for (final k in _saleKeys) k: ?body.remove(k)};
    final auction = draft.auction;
    final wasAuction = piece.listingType == 'auction';
    final changed = draft.isForSale != piece.isForSale ||
        (draft.isForSale && (auction != null) != wasAuction) ||
        (draft.isForSale && auction == null && sale['priceCents'] != null && sale['priceCents'] != piece.priceCents) ||
        (auction != null &&
            (auction.startingBidCents != piece.startingBidCents || auction.durationDays != piece.auctionDurationDays));
    if (changed) body.addAll(draft.isForSale ? sale : {'isForSale': false});

    // Cleared in the flow → cleared on the piece. (Framing, weight and packing are asked only
    // for a sale, so a piece taken off sale keeps them for next time.)
    void clear(String key, Object? had, Object empty) {
      final hasValue = had is String ? had.trim().isNotEmpty : (had is List ? had.isNotEmpty : had != null);
      if (!body.containsKey(key) && hasValue) body[key] = empty;
    }

    clear('caption', piece.caption, '');
    clear('yearCreated', piece.yearCreated, '');
    clear('dimensions', piece.dimensions, '');
    clear('provenance', piece.provenance, '');
    clear('handlingNotes', piece.handlingNotes, '');
    clear('edition', piece.edition, '');
    clear('materials', piece.materials, const <String>[]);
    clear('styleTags', piece.styleTags, const <String>[]);
    if (!body.containsKey('signed') && piece.signed != null) body['signed'] = null;
    if (body['yearCreated'] == '') body['yearCreated'] = null;
    return body;
  }

  /// Saves an edit of [piece] (testing fix #17): the photos in [draft] in their order (one
  /// that is still a photo of the piece, not reframed, keeps its URL: [kept] maps its file to
  /// it; a new or reframed one is uploaded), every field, the series and Scenes linked.
  Future<PieceSummary> saveEdits(
    PieceSummary piece,
    PostDraft draft, {
    Map<String, Map<String, dynamic>> kept = const {},
  }) async {
    if (draft.imagePaths.isEmpty) throw Exception('No image selected');
    final images = <Map<String, dynamic>>[];
    for (var i = 0; i < draft.imagePaths.length; i++) {
      final path = draft.imagePaths[i];
      final transform = i < draft.transforms.length ? draft.transforms[i] : PostImageTransform();
      final original = kept[path];
      if (original != null && transform.cropRect == null) {
        images.add(original);
        continue;
      }
      final url = await _uploadImage(path, transform, 'piece');
      images.add({'mediaUrl': url, 'mediaType': 'image', 'mediaAspectRatio': _aspect(transform)});
    }
    final saved = await _pieces.update(piece.id, editBody(piece, draft, images));
    await _linkScenes(draft.relatedScenes, piece.id);
    try {
      await _moveToSeries(draft, piece);
    } catch (e) {
      // A new series name refused for its words: say so, and the edit screen stays open to
      // change it (saving again is safe: the piece update is the same). Anything else: the
      // piece is saved; its series can be changed again from Edit.
      if (isRefusedText(e)) rethrow;
    }
    return saved;
  }

  /// The series picked in an edit: out of the one it was in, into the new one.
  Future<void> _moveToSeries(PostDraft draft, PieceSummary piece) async {
    final before = piece.series?.id;
    final newName = draft.newSeriesName?.trim();
    final picked = draft.selectedSeriesId;
    final creating = newName != null && newName.isNotEmpty;
    if (!creating && picked == before) return;
    // A new series takes the piece out of its old one itself (the server moves it), so if the
    // new one is refused the piece is still in its old series. Only a move to an existing
    // series removes it first.
    if (!creating && before != null) await _series.removePiece(before, piece.id);
    await _assignPieceToSeries(draft, piece.id);
  }

  /// Uploads a piece's photos and saves it as a **draft** (with its series), so a failure
  /// after this point loses nothing (`PostError`). [goLive] then publishes it.
  ///
  /// An auction is created **live** instead: the server opens an auction only when its
  /// piece is created live, and a draft auction taken live later never opens
  /// (BACKEND_CHANGES B16).
  ///
  /// Once the piece is created, its scenes and series are best-effort for every piece: a
  /// failure there must not report the piece as unsaved, or a retry would create it twice.
  Future<PieceSummary> saveDraft(PostDraft draft) async {
    if (draft.imagePaths.isEmpty) throw Exception('No image selected');
    final images = <Map<String, dynamic>>[];
    for (var i = 0; i < draft.imagePaths.length; i++) {
      final transform = i < draft.transforms.length ? draft.transforms[i] : PostImageTransform();
      final url = await _uploadImage(draft.imagePaths[i], transform, 'piece');
      images.add({
        'mediaUrl': url,
        'mediaType': 'image',
        'mediaAspectRatio': _aspect(transform),
      });
    }

    final body = pieceBody(draft, images);

    _seriesRefusal = null;
    final piece = await _pieces.create(body);
    // From here the piece exists, so nothing may throw: an error now would tell the artist it
    // wasn't saved, and trying again would create a second copy. Linking scenes and the series
    // are best-effort; either can be redone from Edit.
    await _linkScenes(draft.relatedScenes, piece.id);
    try {
      await _assignPieceToSeries(draft, piece.id);
    } catch (e) {
      debugPrint('Piece ${piece.id} saved, but adding it to its series failed: $e');
      if (isRefusedText(e)) _seriesRefusal = (e as ApiException).message;
    }
    return piece;
  }

  /// One call for the earlier screens (restored from before commit 76f4ef9): a Scene posts
  /// straight to live; a piece is saved as a draft and taken live.
  Future<void> publish(PostDraft draft) async {
    if (draft.postType == 'scene') {
      final scene = await saveSceneDraft(draft);
      await sceneGoLive(scene.id);
      return;
    }
    final piece = await saveDraft(draft);
    if (!piece.isLive || draft.auction == null) await goLive(piece.id);
  }

  /// Draft → live.
  Future<PieceSummary> goLive(String pieceId) => _pieces.update(pieceId, {'status': 'live'});

  /// Posts a Scene (photo or video): saved as a draft once its media is up, then taken live,
  /// so a Scene that fails to go live waits in Drafts (BACKEND_CHANGES B33).
  Future<PostSummary> postScene(PostDraft draft) async {
    final scene = await saveSceneDraft(draft);
    return sceneGoLive(scene.id);
  }

  /// Draft → live, for a Scene.
  Future<PostSummary> sceneGoLive(String postId) => _posts.update(postId, {'status': 'live'});

  /// Uploads the Scene's media and saves it as a draft (`Drafts`), at the details step. A
  /// Scene posts one photo (the one on screen) or one video.
  Future<PostSummary> saveSceneDraft(PostDraft draft) async {
    final linked = {
      if (draft._linkedIds.isNotEmpty) ...{
        'linkedPieceId': draft._linkedIds.first,
        'linkedPieceIds': draft._linkedIds,
      },
    };
    final caption = draft.description.trim();
    final location = draft.location;
    if (draft.isVideo) {
      if (draft.videoPath == null || draft.videoPath!.isEmpty) {
        throw Exception('No video selected');
      }
      final mediaUrl = await _media.uploadFile(
        purpose: 'post',
        file: File(draft.videoPath!),
        // Always declare video — gallery temp paths may lack a .mp4 extension,
        // and contentTypeForPath would otherwise fall back to image/jpeg.
        contentType: 'video/mp4',
      );
      final thumbnailUrl = await _uploadVideoThumbnail(draft.videoThumbnailBytes, 'post');
      return _posts.create({
        'mediaUrl': mediaUrl,
        'mediaType': 'video',
        if (caption.isNotEmpty) 'caption': caption,
        ...linked,
        if (location != null && location.isNotEmpty) 'location': location,
        'thumbnailUrl': ?thumbnailUrl,
        'isProcess': draft.isProcess,
        'status': 'draft',
        'draftStep': 'details',
      });
    }

    if (draft.imagePaths.isEmpty) throw Exception('No image selected');
    final index = draft.previewImageIndex.clamp(0, draft.imagePaths.length - 1);
    final transform = index < draft.transforms.length
        ? draft.transforms[index]
        : PostImageTransform();
    final mediaUrl = await _uploadImage(draft.imagePaths[index], transform, 'post');
    return _posts.create({
      'mediaUrl': mediaUrl,
      'mediaType': 'image',
      if (caption.isNotEmpty) 'caption': caption,
      ...linked,
      if (location != null && location.isNotEmpty) 'location': location,
      'mediaAspectRatio': _aspect(transform),
      'isProcess': draft.isProcess,
      'status': 'draft',
      'draftStep': 'details',
    });
  }

  Future<String> _uploadImage(String path, PostImageTransform transform, String purpose) async {
    final bytes = await PostImageRenderer.render(imagePath: path, transform: transform);
    return _media.uploadBytes(purpose: purpose, bytes: bytes, contentType: PostImageRenderer.contentType);
  }

  /// The nearest of the ratios the feed knows, for the posted media.
  static String _aspect(PostImageTransform t) {
    final v = t.aspectValue;
    var best = CropAspectRatio.ratio3x4;
    for (final r in CropAspectRatio.values) {
      if ((r.value - v).abs() < (best.value - v).abs()) best = r;
    }
    return best.label;
  }

  /// Uploads the poster-frame bytes captured at pick-time (via
  /// `AssetEntity.thumbnailDataWithSize`, the same proven mechanism the
  /// gallery grid itself uses — see `post_page.dart`) as a still image
  /// (same presign/S3 path as any other image), so Explore can show a real
  /// thumbnail instead of trying to decode the video file itself.
  /// Best-effort — a failure here shouldn't block the video post.
  Future<String?> _uploadVideoThumbnail(
    Uint8List? thumbnailBytes,
    String purpose,
  ) async {
    if (thumbnailBytes == null) return null;
    try {
      return await _media.uploadBytes(
        purpose: purpose,
        bytes: thumbnailBytes,
        contentType: 'image/jpeg',
      );
    } catch (_) {
      return null;
    }
  }

  /// Adds [pieceId] to each Scene's linked pieces. Best-effort: a Scene that can't be
  /// updated doesn't stop the piece being saved.
  Future<void> _linkScenes(List<PostSummary> scenes, String pieceId) async {
    for (final scene in scenes) {
      if (scene.linkedPieceIds.contains(pieceId)) continue;
      try {
        await _posts.update(scene.id, {
          'linkedPieceIds': [...scene.linkedPieceIds, pieceId],
        });
      } catch (_) {}
    }
  }

  Future<void> _assignPieceToSeries(PostDraft draft, String pieceId) async {
    final newName = draft.newSeriesName?.trim();
    if (newName != null && newName.isNotEmpty) {
      await _series.create(
        name: newName,
        description: draft.newSeriesDescription,
        pieceIds: [pieceId],
      );
      return;
    }

    final seriesId = draft.selectedSeriesId;
    if (seriesId == null || seriesId.isEmpty) return;

    try {
      await _series.addPiece(seriesId, pieceId);
    } on ApiException catch (e) {
      if (e.statusCode == 400) {
        throw ApiException(
          e.message.isNotEmpty
              ? e.message
              : 'This piece is already in another series.',
        );
      }
      rethrow;
    }
  }
}
