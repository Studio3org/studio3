import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/order.dart';
import '../../services/api_exception.dart';
import '../../services/media_service.dart';
import '../../utils/app_clock.dart';
import '../studio/studio.dart';

/// What the buyer sends with "Report an issue" (FRONTEND_HANDOFF, 11 Dec).
class ReportIssueResult {
  const ReportIssueResult({required this.kind, required this.reason, this.photoUrls = const []});

  /// `damaged`, `not_arrived` or `other` ([DisputeKind]).
  final String kind;
  final String reason;

  /// Uploaded with purpose `dispute`; at least one for `damaged`.
  final List<String> photoUrls;
}

/// For tests: the photos the picker returns, given how many more can be added.
@visibleForTesting
Future<List<XFile>> Function(int max)? debugPickDisputePhotos;

/// The longest side a report photo is sent at: damage still shows plainly, and up to ten
/// photos upload at once as a few MB rather than a phone camera's 40 or more.
const _reportPhotoMaxSide = 2400.0;

/// Photos from the system picker (no photo access needed), up to [max].
Future<List<XFile>> _pickPhotos(int max) async {
  final debug = debugPickDisputePhotos;
  if (debug != null) return debug(max);
  final picker = ImagePicker();
  // The multi picker's limit must be at least 2.
  if (max < 2) {
    final one = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: _reportPhotoMaxSide,
      maxHeight: _reportPhotoMaxSide,
    );
    return one == null ? const [] : [one];
  }
  return picker.pickMultiImage(
    imageQuality: 85,
    maxWidth: _reportPhotoMaxSide,
    maxHeight: _reportPhotoMaxSide,
    limit: max,
  );
}

/// A photo picked for the report: uploading, uploaded ([url]) or failed.
class _Photo {
  _Photo(this.path);

  final String path;
  String? url;
  bool uploading = true;
  String? error;
}

/// "Report an issue": a title 22, what happens 14 Graphite, then "What happened?" (Damaged in
/// shipping / Didn't arrive / Something else as select rows), photos (up to 10, required for
/// Damaged: Convelio's insurance needs the damage and the packaging, inside and out, within 48
/// hours of delivery), the description, Send and Cancel.
class ReportIssueSheet extends StatefulWidget {
  const ReportIssueSheet({super.key, this.deliveredAt});

  /// When the courier delivered it; null leaves out the 48-hour line.
  final DateTime? deliveredAt;

  static const maxPhotos = 10;

  @override
  State<ReportIssueSheet> createState() => _ReportIssueSheetState();
}

class _ReportIssueSheetState extends State<ReportIssueSheet> {
  final _text = TextEditingController();
  /// Something else until the buyer picks (the server's default too).
  String _kind = DisputeKind.other;
  final _photos = <_Photo>[];
  bool _picking = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _damaged => _kind == DisputeKind.damaged;
  bool get _uploading => _photos.any((p) => p.uploading);
  List<String> get _urls => [for (final p in _photos) ?p.url];

  bool get _canSend =>
      _text.text.trim().isNotEmpty &&
      !_uploading &&
      !_photos.any((p) => p.error != null) &&
      (!_damaged || _urls.isNotEmpty);

  Future<void> _addPhotos() async {
    final room = ReportIssueSheet.maxPhotos - _photos.length;
    if (room <= 0 || _picking) return;
    setState(() => _picking = true);
    List<XFile> picked;
    try {
      picked = await _pickPhotos(room);
    } catch (_) {
      picked = const [];
    }
    if (!mounted) return;
    final added = [for (final file in picked.take(room)) _Photo(file.path)];
    setState(() {
      _picking = false;
      _photos.addAll(added);
    });
    await Future.wait(added.map(_upload));
  }

  Future<void> _upload(_Photo photo) async {
    setState(() {
      photo.uploading = true;
      photo.error = null;
    });
    try {
      final url = await MediaService.instance.uploadFile(purpose: MediaPurpose.dispute, file: File(photo.path));
      if (!mounted) return;
      setState(() {
        photo.url = url;
        photo.uploading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        photo.uploading = false;
        photo.error = e is ApiException && e.message.isNotEmpty ? e.message : "Couldn't upload this photo.";
      });
    }
  }

  void _remove(_Photo photo) => setState(() => _photos.remove(photo));

  /// Convelio's 48 hours from delivery: the time left, or that it's late. Null without a
  /// delivery time.
  String? get _windowLine {
    final delivered = widget.deliveredAt;
    if (delivered == null) return null;
    final left = delivered.add(Order.damageReportWindow).difference(appNow());
    if (left <= Duration.zero) {
      return "Reported after 48 hours; Convelio may not cover it. We'll still look into it.";
    }
    final hours = (left.inMinutes / 60).ceil().clamp(1, 48);
    return 'You have $hours ${hours == 1 ? 'hour' : 'hours'} left to report damage.';
  }

  /// Why Send is off for Damaged, or what the photos are for.
  String? get _photoHelper {
    if (_photos.any((p) => p.error != null)) return 'Remove or retry the photos that failed.';
    if (_uploading) return 'Uploading photos…';
    if (_damaged && _urls.isEmpty) {
      return 'Add at least one photo to send: the damage, and the packaging inside and out.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final windowLine = _windowLine;
    final helper = _photoHelper;
    return StudioSheet(
      horizontalPadding: StudioSpace.marginForm,
      gap: 14,
      scrollable: true,
      children: [
        Text('Report an issue', style: StudioType.title22(color: c.textPrimary)),
        Text(
          "Tell us what's wrong. We'll hold the artist's payment while we sort it out.",
          style: StudioType.body14(color: c.textSecondary),
        ),
        if (windowLine != null) Text(windowLine, style: StudioType.body14(color: c.textPrimary)),
        Text('What happened?', style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary)),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < DisputeKind.all.length; i++)
              StudioSelectRow(
                title: DisputeKind.label(DisputeKind.all[i]),
                selected: _kind == DisputeKind.all[i],
                titleSize: 17,
                titleLetterSpacing: 0,
                verticalPadding: 14,
                ruleInset: 14,
                divider: i < DisputeKind.all.length - 1,
                onTap: () => setState(() => _kind = DisputeKind.all[i]),
              ),
          ],
        ),
        Text(
          _damaged ? 'Photos' : 'Photos (optional)',
          style: StudioType.sans(15, weight: StudioType.medium, color: c.textPrimary),
        ),
        if (_damaged)
          Text(
            'Photos of the damage and of the packaging, inside and out. Our courier needs them '
            'for the insurance claim.',
            style: StudioType.body14(color: c.textSecondary),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final photo in _photos) _PhotoTile(photo: photo, onRemove: () => _remove(photo), onRetry: () => _upload(photo)),
            if (_photos.length < ReportIssueSheet.maxPhotos)
              Semantics(
                button: true,
                label: 'Add photos',
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: _picking ? null : _addPhotos,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      border: Border.all(color: c.line),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(child: StudioIcon(StudioIcons.plus, size: 22, color: c.textPrimary)),
                  ),
                ),
              ),
          ],
        ),
        Text(
          '${_photos.length} of ${ReportIssueSheet.maxPhotos} photos',
          style: StudioType.caption12(color: c.textSecondary),
        ),
        if (helper != null)
          // Ink, never red (`HandoffRules`).
          Text(helper, style: StudioType.body14(color: c.textPrimary)),
        StudioUnderlineField(
          label: 'What went wrong',
          controller: _text,
          maxLines: 5,
          minLines: 1,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 4),
        StudioButton(
          label: 'Send',
          onPressed: _canSend
              ? () => Navigator.pop(
                    context,
                    ReportIssueResult(kind: _kind, reason: _text.text.trim(), photoUrls: _urls),
                  )
              : null,
        ),
        StudioButton(label: 'Cancel', variant: StudioButtonVariant.text, onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

/// A picked photo, 72 square: a spinner while it uploads, Retry when it failed, and × to
/// remove it.
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({required this.photo, required this.onRemove, required this.onRetry});

  final _Photo photo;
  final VoidCallback onRemove;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final failed = photo.error != null;
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.file(
              File(photo.path),
              fit: BoxFit.cover,
              // Decoded near the tile's size (twice its width, so a landscape photo still
              // covers it): ten full-size camera photos held whole are hundreds of MB.
              cacheWidth: (72 * 2 * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, _, _) => ColoredBox(color: c.surface),
            ),
          ),
          if (photo.uploading)
            const ColoredBox(
              color: Color(0x59000000),
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFFFFFFF)),
                ),
              ),
            )
          else if (failed)
            Semantics(
              button: true,
              label: 'Retry upload',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: onRetry,
                child: ColoredBox(
                  color: const Color(0x99000000),
                  child: Center(
                    child: Text('Retry', style: StudioType.caption12(color: const Color(0xFFFFFFFF))),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 2,
            right: 2,
            child: Semantics(
              button: true,
              label: 'Remove photo',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                  child: const Center(child: StudioIcon(StudioIcons.close, size: 12, color: Color(0xFFFFFFFF))),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
