import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/piece_summary.dart';
import '../models/post_image_transform.dart';
import '../utils/app_state_store.dart';
import '../widgets/post_gallery/post_gallery_picker.dart';
import '../widgets/studio/studio.dart';
import '../widgets/studio_loading.dart' show StudioLoadingBody;
import 'post_cover_page.dart';
import 'post_create_page.dart';
import 'post_page.dart' show PostPickerHeader;

enum _EditStep { loading, failed, cover, gallery, details }

/// Edit on a piece (testing fix #17): the posting flow, started from the piece. Its photos
/// are fetched to files and open on "Edit photos" (the cover step: reframe, reorder, remove,
/// add from the gallery up to 4), then availability, details and review, every step filled
/// from the piece. The last button is "Save changes" ("Publish" for a draft).
///
/// A photo that is still a photo of the piece and wasn't reframed keeps its URL; a new or
/// reframed one is uploaded. Pops `true` once saved.
class EditPieceFlow extends StatefulWidget {
  const EditPieceFlow({
    super.key,
    required this.piece,
    this.loadPiece,
    this.fetchImage,
    this.publisher,
  });

  final PieceSummary piece;

  /// Loads the whole piece first (Drafts has only the list's copy); null uses [piece].
  final Future<PieceSummary> Function(String id)? loadPiece;

  /// A photo's URL to a local file; defaults to the image cache. Tests pass their own.
  @visibleForTesting
  final Future<String> Function(String url)? fetchImage;

  /// Saving; defaults to the API. Tests pass their own.
  @visibleForTesting
  final PostPublisher? publisher;

  /// Opens the flow; true once the piece was saved.
  static Future<bool> open(
    BuildContext context,
    PieceSummary piece, {
    Future<PieceSummary> Function(String id)? loadPiece,
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => EditPieceFlow(piece: piece, loadPiece: loadPiece)),
    );
    return saved == true;
  }

  @override
  State<EditPieceFlow> createState() => _EditPieceFlowState();
}

class _EditPieceFlowState extends State<EditPieceFlow> {
  static const _maxPhotos = 4;

  _EditStep _step = _EditStep.loading;
  late PieceSummary _piece = widget.piece;

  /// A fetched photo's file → the piece image it is (sent back as is when untouched). The
  /// publisher reads this same map.
  final Map<String, Map<String, dynamic>> _kept = {};
  late final PostPublisher _publisher = widget.publisher ?? PostPublisher.api(kept: _kept);

  List<String> _paths = [];
  final Map<String, PostImageTransform> _transforms = {};
  int _previewIndex = 0;

  /// The details steps were opened: they stay mounted so going back to the photos keeps
  /// what was changed.
  bool _detailsOpened = false;
  List<String> _detailPaths = [];
  List<PostImageTransform> _detailTransforms = [];

  // Gallery (adding photos).
  final ValueNotifier<bool> _albumMenuOpen = ValueNotifier(false);
  String _albumName = 'Recents';
  List<AssetEntity> _picked = [];
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _albumMenuOpen.dispose();
    super.dispose();
  }

  Future<String> _fetch(String url) async =>
      (await (widget.fetchImage?.call(url) ?? DefaultCacheManager().getSingleFile(url).then((f) => f.path)));

  Future<void> _load() async {
    setState(() => _step = _EditStep.loading);
    try {
      final load = widget.loadPiece;
      if (load != null) {
        try {
          _piece = await load(widget.piece.id);
        } catch (_) {
          // The copy we were given is enough to edit from.
        }
      }
      final images = _piece.images.isNotEmpty
          ? ([..._piece.images]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)))
          : [
              if (_piece.mediaUrl?.isNotEmpty ?? false)
                PieceImage(mediaUrl: _piece.mediaUrl!, mediaType: 'image', mediaAspectRatio: _piece.mediaAspectRatio),
            ];
      final paths = await Future.wait(images.take(_maxPhotos).map((i) => _fetch(i.mediaUrl)));
      if (!mounted) return;
      _kept.clear();
      for (final (i, path) in paths.indexed) {
        final image = images[i];
        _kept[path] = {
          'mediaUrl': image.mediaUrl,
          'mediaType': image.mediaType ?? 'image',
          'mediaAspectRatio': ?image.mediaAspectRatio,
        };
      }
      setState(() {
        _paths = paths;
        _step = paths.isEmpty ? _EditStep.failed : _EditStep.cover;
      });
    } catch (_) {
      if (mounted) setState(() => _step = _EditStep.failed);
    }
  }

  Future<void> _leave() async {
    final discard = await showStudioConfirm(
      context,
      title: 'Discard your changes?',
      message: 'The piece stays as it was.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
    );
    if (discard && mounted) Navigator.of(context).pop(false);
  }

  void _keep(List<String> paths, List<PostImageTransform> transforms) {
    _paths = paths;
    for (final (i, p) in paths.indexed) {
      _transforms[p] = transforms[i];
    }
  }

  void _toGallery(List<String> paths, List<PostImageTransform> transforms) {
    setState(() {
      _keep(paths, transforms);
      _picked = [];
      _step = _EditStep.gallery;
    });
  }

  /// Gallery → Next: the picked photos join the end.
  Future<void> _addPicked() async {
    if (_adding || _picked.isEmpty) return;
    _adding = true;
    final added = <String>[];
    for (final asset in _picked) {
      final file = await asset.file;
      if (file != null && !_paths.contains(file.path)) added.add(file.path);
    }
    _adding = false;
    if (!mounted) return;
    setState(() {
      _paths = [..._paths, ...added].take(_maxPhotos).toList();
      _step = _EditStep.cover;
    });
  }

  void _toDetails(List<String> paths, List<PostImageTransform> transforms, int preview) {
    setState(() {
      _keep(paths, transforms);
      _detailPaths = paths;
      _detailTransforms = transforms;
      _previewIndex = preview;
      _step = _EditStep.details;
    });
  }

  void _saved(PieceSummary piece) {
    showStudioToast(context, 'Changes saved', icon: null);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        switch (_step) {
          case _EditStep.loading:
          case _EditStep.failed:
            Navigator.of(context).pop(false);
          case _EditStep.gallery:
            setState(() => _step = _EditStep.cover);
          case _EditStep.cover:
          case _EditStep.details:
            // Both step back on their own.
            break;
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_detailsOpened || _step == _EditStep.details)
            Offstage(
              offstage: _step != _EditStep.details,
              child: TickerMode(enabled: _step == _EditStep.details, child: _buildDetails()),
            ),
          if (_step != _EditStep.details) _buildStep(),
        ],
      ),
    );
  }

  Widget _buildStep() {
    final c = context.studio;
    switch (_step) {
      case _EditStep.loading:
        return const Scaffold(
          backgroundColor: StudioColors.ink,
          body: StudioLoadingBody(color: StudioColors.galleryWhite),
        );
      case _EditStep.failed:
        return Scaffold(
          backgroundColor: c.background,
          body: SafeArea(
            child: StudioEmptyState(
              title: "Couldn't load the piece's photos",
              message: 'Check your connection and try again.',
              actionLabel: 'Try again',
              onAction: _load,
            ),
          ),
        );
      case _EditStep.cover:
        return PostCoverPage(
          key: ValueKey('edit-cover-${_paths.join(",")}'),
          title: 'Edit photos',
          imagePaths: _paths,
          initialImageIndex: _previewIndex.clamp(0, _paths.length - 1),
          initialTransforms: [for (final p in _paths) _transforms[p] ?? PostImageTransform()],
          maxPhotos: _maxPhotos,
          canRemove: true,
          onBack: (paths, transforms) {
            _keep(paths, transforms);
            if (_detailsOpened) {
              // Back from photos returns to the steps already open.
              _toDetails(paths, transforms, 0);
            } else {
              _leave();
            }
          },
          onAddPhotos: _toGallery,
          onNext: _toDetails,
        );
      case _EditStep.gallery:
        final room = _maxPhotos - _paths.length;
        return Scaffold(
          backgroundColor: c.background,
          body: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PostPickerHeader(
                  title: 'Add photos',
                  albumName: _albumName,
                  onClose: () => setState(() => _step = _EditStep.cover),
                  onNext: _picked.isEmpty ? null : _addPicked,
                  onAlbum: () => _albumMenuOpen.value = !_albumMenuOpen.value,
                  albumOpen: _albumMenuOpen,
                  countLabel: '${_picked.length} of $room selected',
                ),
                Expanded(
                  child: PostGalleryPicker(
                    openNotifier: _albumMenuOpen,
                    maxSelection: room,
                    onAlbumChanged: (name) => setState(() => _albumName = name),
                    onSelectionChanged: (assets) => setState(() => _picked = assets),
                    // Back from Settings after a restart: this piece's edit, not a new post.
                    onOpenSettings: () => AppStateStore.instance.noteReturnToPost('piece', editPieceId: widget.piece.id),
                  ),
                ),
              ],
            ),
          ),
        );
      case _EditStep.details:
        return const SizedBox.shrink();
    }
  }

  Widget _buildDetails() {
    _detailsOpened = true;
    return PostCreatePage(
      key: const ValueKey('edit-details'),
      active: _step == _EditStep.details,
      postType: 'piece',
      imagePaths: _detailPaths,
      transforms: _detailTransforms,
      previewImageIndex: _previewIndex,
      editPiece: _piece,
      publisher: _publisher,
      onSaved: _saved,
      onClose: () => Navigator.of(context).pop(true),
      onEdit: () => setState(() => _step = _EditStep.cover),
    );
  }
}
