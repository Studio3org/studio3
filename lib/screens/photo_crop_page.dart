import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/post_image_transform.dart';
import '../utils/crop_cover_math.dart';
import '../utils/post_image_renderer.dart';
import '../widgets/post_crop_preview.dart';
import '../widgets/studio/studio.dart';
import 'post_cover_page.dart' show CoverThirdsGrid;
import 'profile/profile_constants.dart';

/// What the photo is for: the profile photo (square, shown round) or the profile cover (as
/// wide as the profile shows it).
enum PhotoCropShape {
  avatar,
  cover;

  /// Width / height of the crop and of the uploaded image.
  double get aspect => switch (this) {
    PhotoCropShape.avatar => 1,
    // The cover on the 390-wide board: full width, kProfileCoverHeight tall.
    PhotoCropShape.cover => 390 / kProfileCoverHeight,
  };

  String get title => this == PhotoCropShape.avatar ? 'Profile photo' : 'Cover photo';

  /// The uploaded image's longer side: an avatar never shows bigger than a profile.
  double get outputLongSide => this == PhotoCropShape.avatar ? 1080 : PostImageRenderer.maxOutputLongSide;

  static PhotoCropShape forPurpose(String purpose) => purpose == 'cover' ? cover : avatar;
}

/// Crop and adjust a profile photo or cover after picking it (testing fix #22; `NoteEditProfile`:
/// "wide crop, same screen style as other image edits", "square crop, shown round").
///
/// The posting cover step's look and gestures: Ink, the photo in a frame, drag to move and
/// pinch to zoom (`CropCoverMath`), thirds while you frame. The profile photo's frame is
/// round, the cover's as wide as the profile shows it. Cancel (or back) returns null; Done
/// bakes the frame into a JPEG (`PostImageRenderer`) and returns its file.
class PhotoCropPage extends StatefulWidget {
  const PhotoCropPage({super.key, required this.imagePath, required this.shape, this.debugRender});

  final String imagePath;
  final PhotoCropShape shape;

  /// For tests: what Done renders, in place of the real renderer (which needs a real image
  /// codec and an isolate).
  @visibleForTesting
  final Future<Uint8List> Function(PostImageTransform transform)? debugRender;

  /// Opens the crop screen over everything; the cropped file, or null for Cancel.
  static Future<File?> open(BuildContext context, String imagePath, PhotoCropShape shape) {
    return Navigator.of(context, rootNavigator: true).push<File>(
      MaterialPageRoute<File>(
        fullscreenDialog: true,
        builder: (_) => PhotoCropPage(imagePath: imagePath, shape: shape),
      ),
    );
  }

  @override
  State<PhotoCropPage> createState() => _PhotoCropPageState();
}

class _PhotoCropPageState extends State<PhotoCropPage> {
  late final PostImageTransform _transform = PostImageTransform(originalAspect: widget.shape.aspect);
  double? _imageAspect;
  bool _failed = false;
  bool _saving = false;
  Rect? _startBox;
  Offset _startFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _loadAspect();
  }

  Future<void> _loadAspect() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      final aspect = image.height == 0 ? 1.0 : image.width / image.height;
      image.dispose();
      if (mounted) setState(() => _imageAspect = aspect);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    final aspect = _imageAspect;
    if (aspect == null) return;
    _startBox = _transform.resolvedCropRect(aspect);
    _startFocal = details.localFocalPoint;
  }

  /// Drag moves, pinch zooms; both from the gesture's start, so nothing drifts (as
  /// `PostCoverPage`).
  void _onScaleUpdate(ScaleUpdateDetails details, Size frame) {
    final start = _startBox;
    final aspect = _imageAspect;
    if (start == null || aspect == null) return;
    final delta = details.localFocalPoint - _startFocal;
    final moved = CropCoverMath.translateBox(
      box: start,
      deltaNorm: -Offset(
        frame.width == 0 ? 0 : delta.dx / frame.width * start.width,
        frame.height == 0 ? 0 : delta.dy / frame.height * start.height,
      ),
    );
    final scaled = CropCoverMath.scaleBox(
      box: moved,
      scaleFactor: details.scale,
      cropAspect: widget.shape.aspect,
      imageAspect: aspect,
    );
    // Zooming about the middle can push the box past an edge: back inside.
    setState(() => _transform.cropRect = CropCoverMath.translateBox(box: scaled, deltaNorm: Offset.zero));
  }

  Future<void> _done() async {
    if (_saving || _imageAspect == null) return;
    setState(() => _saving = true);
    try {
      final render = widget.debugRender;
      final bytes = render != null
          ? await render(_transform)
          : await PostImageRenderer.render(
              imagePath: widget.imagePath,
              transform: _transform,
              maxLongSide: widget.shape.outputLongSide,
            );
      final file = File(
        '${Directory.systemTemp.path}/studio3-${widget.shape.name}-${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes, flush: true);
      if (mounted) Navigator.of(context).pop(file);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      showStudioToast(context, "Couldn't crop that photo. Try again.", icon: null);
    }
  }

  void _cancel() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final width = mq.size.width - 48;
    final frame = Size(width, width / widget.shape.aspect);
    final aspect = _imageAspect;
    final round = widget.shape == PhotoCropShape.avatar;

    Widget body;
    if (_failed) {
      body = Text(
        "This photo can't be opened.",
        textAlign: TextAlign.center,
        style: StudioType.body15(color: StudioColors.galleryWhite),
      );
    } else if (aspect == null) {
      body = SizedBox.fromSize(size: frame, child: const Center(child: _Spinner(size: 24)));
    } else {
      body = Semantics(
        label: round ? 'Profile photo crop. Drag to move, pinch to zoom.' : 'Cover photo crop. Drag to move, pinch to zoom.',
        child: ClipRRect(
          key: const ValueKey('photo-crop-frame'),
          borderRadius: BorderRadius.circular(round ? 0 : 6),
          child: SizedBox.fromSize(
            size: frame,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: (d) => _onScaleUpdate(d, frame),
                  onScaleEnd: (_) => _startBox = null,
                  child: PostCropPreview.buildTransformedContent(
                    imagePath: widget.imagePath,
                    transform: _transform,
                    imageAspect: aspect,
                  ),
                ),
                const IgnorePointer(child: CoverThirdsGrid()),
                // The profile photo shows round: what's outside the circle is kept but dimmed.
                if (round) const IgnorePointer(child: CustomPaint(painter: _RoundMask())),
              ],
            ),
          ),
        ),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: PopScope(
        canPop: !_saving,
        child: Scaffold(
          backgroundColor: StudioColors.ink,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        _HeaderAction(label: 'Cancel', onTap: _saving ? null : _cancel, bold: false),
                        Expanded(
                          child: Text(
                            widget.shape.title,
                            textAlign: TextAlign.center,
                            style: StudioType.sans(16, weight: StudioType.medium, color: StudioColors.galleryWhite),
                          ),
                        ),
                        _saving
                            ? const SizedBox(
                                width: 64,
                                child: Center(child: _Spinner(size: 18)),
                              )
                            : _HeaderAction(
                                label: 'Done',
                                onTap: aspect == null ? null : _done,
                                bold: true,
                              ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          body,
                          if (aspect != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Drag to move. Pinch to zoom.',
                              textAlign: TextAlign.center,
                              style: StudioType.sans(13, color: StudioColors.galleryWhite.withValues(alpha: 0.6)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.label, required this.onTap, required this.bold});

  final String label;
  final VoidCallback? onTap;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              child: Text(
                label,
                style: StudioType.sans(
                  15,
                  weight: bold ? StudioType.medium : StudioType.regular,
                  color: StudioColors.galleryWhite.withValues(alpha: onTap == null ? 0.4 : 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dims the corners outside the round frame and draws its edge.
class _RoundMask extends CustomPainter {
  const _RoundMask();

  @override
  void paint(Canvas canvas, Size size) {
    final circle = Path()..addOval(Offset.zero & size);
    final outside = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), circle);
    canvas.drawPath(outside, Paint()..color = const Color(0x99111111));
    canvas.drawPath(
      circle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x80FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_RoundMask oldDelegate) => false;
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CircularProgressIndicator(strokeWidth: 2, color: StudioColors.galleryWhite),
  );
}
