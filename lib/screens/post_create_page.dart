import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/piece_terms.dart';
import '../data/post_location_options.dart';
import '../data/post_material_options.dart';
import '../data/post_picker_options.dart';
import '../models/feed_item.dart';
import '../models/auction.dart';
import '../models/feed_preview_item.dart';
import '../models/piece_summary.dart';
import '../models/post_image_transform.dart';
import '../models/post_summary.dart';
import '../models/user_profile.dart' show CommissionQuote;
import '../services/api_exception.dart';
import '../services/auth_session.dart';
import '../services/drafts_service.dart';
import '../services/piece_service.dart';
import '../services/post_publish_service.dart';
import '../services/user_service.dart';
import '../theme/studio_colors.dart';
import '../utils/explore_detail_route.dart';
import '../utils/payout_setup.dart';
import '../widgets/choose_location_sheet.dart';
import '../widgets/create_flow/link_piece_sheet.dart';
import '../widgets/create_flow/listing_details_form.dart';
import '../widgets/create_flow/post_availability_step.dart';
import '../widgets/create_flow/post_flow_widgets.dart';
import '../widgets/create_flow/post_result_views.dart';
import '../widgets/create_flow/post_review_step.dart';
import '../widgets/create_flow/scene_details_step.dart';
import '../widgets/create_flow/series_picker_sheet.dart';
import '../widgets/create_flow/term_request_link.dart';
import '../utils/system_share.dart';
import '../widgets/post_create_option_sheet.dart';
import '../widgets/post_crop_preview.dart';
import '../widgets/selling/pickup_address.dart';
import '../widgets/studio/studio_toast.dart';
import 'add_materials_page.dart';
import 'related_scenes_page.dart';
import 'seller/seller_setup_flow.dart';

/// Steps after the photos. Pieces: availability (`PostAvailFixed`) → details
/// (`PostDetailsForSale`) → review (`PostReview`) → published (`PostSuccess`) or failed
/// (`PostError`). Scenes: details (`ScenePhotoDetails`) → posted (`ScenePhotoPosted`) or
/// failed — no review (Flow 5).
enum _CreateStep { availability, details, review, done, failed }

/// Opens the posting flow on a Scene already linked to a piece ("Add a Scene from the
/// studio" on the published screen).
class ScenePostArgs {
  const ScenePostArgs({required this.pieceId, required this.pieceTitle, this.pieceImageUrl});

  final String pieceId;
  final String pieceTitle;
  final String? pieceImageUrl;
}

/// The calls the posting flow makes to save and publish.
class PostPublisher {
  const PostPublisher({
    required this.saveDraft,
    required this.goLive,
    required this.postScene,
    this.sceneGoLive,
    this.saveEdits,
  });

  /// A Scene is saved as a draft by [postScene], then [sceneGoLive] takes it live, so one
  /// that fails to go live waits in Drafts (BACKEND_CHANGES B33).
  ///
  /// Editing, [kept] maps a photo file to the piece image it was downloaded from (the edit
  /// flow keeps it current), so an untouched photo keeps its URL.
  factory PostPublisher.api({Map<String, Map<String, dynamic>> kept = const {}}) {
    final s = PostPublishService.instance;
    return PostPublisher(
      saveDraft: s.saveDraft,
      goLive: s.goLive,
      postScene: s.saveSceneDraft,
      sceneGoLive: s.sceneGoLive,
      saveEdits: (piece, draft) => s.saveEdits(piece, draft, kept: kept),
    );
  }

  /// Saves an edit of a piece (testing fix #17).
  final Future<PieceSummary> Function(PieceSummary piece, PostDraft draft)? saveEdits;

  final Future<PieceSummary> Function(PostDraft draft) saveDraft;
  final Future<PieceSummary> Function(String pieceId) goLive;

  /// Saves the Scene; with no [sceneGoLive] what it returns is taken as posted.
  final Future<PostSummary> Function(PostDraft draft) postScene;
  final Future<PostSummary> Function(String postId)? sceneGoLive;
}

/// Details, review and result steps of posting (D11: the board's steps).
///
/// The editing steps stay mounted (off stage when not shown) so what was entered survives
/// going back. Back moves one step at a time; from the first step it returns to the photo
/// step ([onEdit]).
class PostCreatePage extends StatefulWidget {
  const PostCreatePage({
    super.key,
    required this.postType,
    required this.imagePaths,
    required this.transforms,
    required this.previewImageIndex,
    required this.onClose,
    this.onEdit,
    this.mediaKind = 'image',
    this.videoPath,
    this.videoThumbnailBytes,
    this.videoLength,
    this.initialLinkedPiece,
    this.commissionQuote,
    this.pickupReady,
    this.payoutReady,
    this.publisher,
    this.active = true,
    this.debugLocation,
    this.debugMediumIds = const [],
    this.editPiece,
    this.onSaved,
  });

  final String postType;

  /// Editing (testing fix #17): the piece every step starts from. The last button is "Save
  /// changes" ("Publish" for a draft, which saves and then goes live).
  final PieceSummary? editPiece;

  /// Editing: called with the saved piece; the flow closes there.
  final ValueChanged<PieceSummary>? onSaved;

  /// Pieces: every photo in order (the first is the cover). Scenes: the photo at
  /// [previewImageIndex] is posted.
  final List<String> imagePaths;
  final List<PostImageTransform> transforms;
  final int previewImageIndex;
  final VoidCallback onClose;
  final VoidCallback? onEdit;
  final String mediaKind;
  final String? videoPath;
  final Uint8List? videoThumbnailBytes;
  final Duration? videoLength;
  final ScenePostArgs? initialLinkedPiece;

  /// False while the photo steps are on screen: the page stays mounted (keeping what was
  /// typed) but leaves the back button to them.
  final bool active;

  /// Seller's earnings for a price; defaults to the API. Tests pass their own.
  @visibleForTesting
  final Future<CommissionQuote?> Function(int priceCents)? commissionQuote;

  /// Whether the artist's pickup address is set (asking for it if not); defaults to
  /// [ensurePickupAddress]. Tests pass their own.
  @visibleForTesting
  final Future<bool> Function(BuildContext context)? pickupReady;

  /// Whether Stripe can pay the artist (offering to finish payouts, or to post it as not for
  /// sale, if not); defaults to [ensurePayoutsReady]. Tests pass their own.
  @visibleForTesting
  final Future<PayoutCheck> Function(BuildContext context)? payoutReady;

  /// Saving and publishing; defaults to [PostPublishService]. Tests pass their own.
  @visibleForTesting
  final PostPublisher? publisher;

  /// Starting location and mediums, for tests (the pickers need the network).
  @visibleForTesting
  final PostLocationOption? debugLocation;
  @visibleForTesting
  final List<String> debugMediumIds;

  @override
  State<PostCreatePage> createState() => _PostCreatePageState();
}

class _PostCreatePageState extends State<PostCreatePage> {
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _startingBidController = TextEditingController();
  final _reserveController = TextEditingController();
  int _auctionDays = AuctionTerms.defaultDays;
  final _detailsKey = GlobalKey<PieceDetailsStepState>();
  late final PostPublisher _publisher = widget.publisher ?? PostPublisher.api();

  late _CreateStep _step;
  SaleMode _mode = SaleMode.notForSale;

  /// The artist picked a sale option themselves: nothing switches it for them after that.
  bool _modeChosen = false;
  late bool _wasSeller = AuthSession.instance.sellerEnabled;
  bool _publishing = false;
  late PostLocationOption? _location = widget.debugLocation;
  late final List<String> _mediumIds = List.of(widget.debugMediumIds);
  final Set<String> _styleIds = {};
  final List<PostMaterialOption> _materials = [];
  String? _seriesId;
  String? _newSeriesName;
  String? _newSeriesDescription;
  String? _seriesLabel;
  final List<SceneLinkedPiece> _linkedPieces = [];
  final List<PostSummary> _relatedScenes = [];
  CommissionQuote? _reviewQuote;

  /// The piece once saved as a draft; publishing again only takes it live.
  PieceSummary? _draftPiece;

  /// The Scene once saved as a draft; posting again only takes it live (B33).
  PostSummary? _draftScene;
  DateTime? _savedAt;
  PieceSummary? _publishedPiece;
  PostSummary? _postedScene;

  bool get _isPiece => widget.postType == 'piece';
  bool get _listForSale => _mode != SaleMode.notForSale;
  bool get _editing => widget.editPiece != null;

  /// A draft being edited is published at the end, like a new piece.
  bool get _editingDraft => widget.editPiece?.status == 'draft';

  /// An auction's terms can't be changed from Edit: its availability step is skipped.
  bool get _termsLocked => widget.editPiece?.isAuction ?? false;
  double? get _price => PostAvailabilityStep.parsePrice(_priceController.text);

  /// The auction's terms when posting one (`PostAvailAuction`).
  AuctionTerms? get _auction {
    if (_mode != SaleMode.auction) return null;
    final start = PostAvailabilityStep.parseCents(_startingBidController.text);
    if (start == null) return null;
    return AuctionTerms(
      startingBidCents: start,
      durationDays: _auctionDays,
      reserveCents: PostAvailabilityStep.parseCents(_reserveController.text),
    );
  }

  @override
  void initState() {
    super.initState();
    _step = _isPiece ? _CreateStep.availability : _CreateStep.details;
    // Sellers start on Fixed price, unless we already know Stripe can't pay them yet (then the
    // piece would only be refused at Publish).
    final session = AuthSession.instance;
    if (_isPiece && session.sellerEnabled && session.canListForSale != false) _mode = SaleMode.fixed;
    final piece = widget.editPiece;
    if (piece != null) _fillFrom(piece);
    // The medium, style and materials lists, so the pickers open at once (a failure shows when
    // one is opened).
    if (_isPiece) PieceTermsService.instance.load().ignore();
    final linked = widget.initialLinkedPiece;
    if (linked != null) {
      _linkedPieces.add(SceneLinkedPiece(id: linked.pieceId, title: linked.pieceTitle, imageUrl: linked.pieceImageUrl));
    }
    AuthSession.instance.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    AuthSession.instance.removeListener(_onSessionChanged);
    _titleController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _startingBidController.dispose();
    _reserveController.dispose();
    super.dispose();
  }

  static String _amount(int cents) =>
      cents % 100 == 0 ? '${cents ~/ 100}' : (cents / 100).toStringAsFixed(2);

  /// Every step from the piece being edited.
  void _fillFrom(PieceSummary piece) {
    _titleController.text = piece.title;
    _descriptionController.text = piece.caption ?? '';
    _mode = piece.isAuction
        ? SaleMode.auction
        : piece.isForSale
        ? SaleMode.fixed
        : SaleMode.notForSale;
    if (piece.isAuction) {
      _step = _CreateStep.details;
      final start = piece.startingBidCents ?? piece.priceCents;
      if (start != null) _startingBidController.text = _amount(start);
      _auctionDays = piece.auctionDurationDays ?? _auctionDays;
    } else if (piece.priceCents != null) {
      _priceController.text = _amount(piece.priceCents!);
    }
    final place = piece.location?.trim();
    if (place != null && place.isNotEmpty) {
      final city = place.split(',').first.trim();
      _location = PostLocationOption(id: place, name: city, subtitle: '', displayName: place);
    }
    // One medium (the server names it as the list does, old pieces too).
    final medium = [?piece.medium?.trim(), ...piece.mediums].where((m) => m.isNotEmpty).firstOrNull;
    _mediumIds
      ..clear()
      ..addAll([?medium]);
    _styleIds.addAll(piece.styleTags);
    final terms = PieceTermsService.instance.current;
    _materials.addAll([for (final name in piece.materials) PostMaterialOptions.fromName(name, terms)]);
    final series = piece.series;
    if (series != null) {
      _seriesId = series.id;
      _seriesLabel = series.name;
    }
  }

  /// Seller mode just turned on (elsewhere) and the artist hasn't picked yet: start on Fixed
  /// price, as a new piece would. Any other session update (a profile refresh) leaves their
  /// choice alone; before 18 Dec 2026 it flipped Not for sale back to Fixed price.
  void _onSessionChanged() {
    final seller = AuthSession.instance.sellerEnabled;
    final turnedOn = seller && !_wasSeller;
    _wasSeller = seller;
    if (!mounted || _editing || _modeChosen || !turnedOn) return;
    if (_isPiece && !_listForSale) setState(() => _mode = SaleMode.fixed);
  }

  /// Selling (fixed price or auction) needs seller mode; Not for sale never does.
  Future<void> _onModeChanged(SaleMode mode) async {
    _modeChosen = true;
    if (mode == SaleMode.notForSale || AuthSession.instance.sellerEnabled) {
      // What was typed stays in case they switch back; it is only sent for that mode.
      setState(() => _mode = mode);
      return;
    }
    // Turn on selling first (`SellerPrompt`): the setup keeps this draft open underneath; the
    // other choice posts it as not for sale.
    final choice = await showSellerPrompt(context);
    if (!mounted || choice == null) return;
    if (choice == SellerPromptChoice.notForSale) {
      setState(() => _mode = SaleMode.notForSale);
      return;
    }
    await SellerSetupPage.start(context, returnLabel: 'Back to your draft');
    if (mounted && AuthSession.instance.sellerEnabled) {
      setState(() => _mode = mode);
    }
  }

  // ---------------------------------------------------------------- pickers

  void _openLocationPicker() {
    ChooseLocationSheet.show(
      context,
      selected: _location,
      subtitle: _isPiece ? 'Where the piece is now.' : 'Optional. Only a city is ever shown.',
      onLocationSelected: (location) => setState(() => _location = location),
    );
  }

  /// The lists from the server (`PieceTermsService`), or null with a toast when they can't
  /// be had.
  Future<PieceTerms?> _terms() async {
    try {
      return await PieceTermsService.instance.load();
    } catch (_) {
      if (mounted) showStudioToast(context, "Couldn't load the list. Check your connection.", icon: null);
      return null;
    }
  }

  static List<PostPickerOption> _options(List<String> names) =>
      [for (final name in names) PostPickerOption(id: name, name: name)];

  /// One medium from the list (the lists doc): no typing, no "Other"; "Can't find it? Let us
  /// know." under the list tells the team.
  Future<void> _openMediumPicker() async {
    final terms = await _terms();
    if (terms == null || !mounted) return;
    await PostCreateOptionSheet.show(
      context,
      title: 'Medium',
      searchHint: 'Search mediums',
      options: _options(terms.mediums),
      selectedIds: {..._mediumIds},
      mode: PostPickerSelectionMode.singleRadio,
      footer: const TermRequestLink(list: PieceTermList.medium),
      onSelectionChanged: (ids) => setState(() {
        _mediumIds
          ..clear()
          ..addAll(ids.take(1));
      }),
    );
  }

  /// Up to 3 styles from the list, with the same link.
  Future<void> _openStylePicker() async {
    final terms = await _terms();
    if (terms == null || !mounted) return;
    await PostCreateOptionSheet.show(
      context,
      title: 'Style',
      searchHint: 'Search styles',
      options: _options(terms.styles),
      selectedIds: {..._styleIds},
      mode: PostPickerSelectionMode.multiCheckbox,
      maxSelections: terms.maxStyles,
      footer: const TermRequestLink(list: PieceTermList.style),
      onSelectionChanged: (ids) => setState(() {
        _styleIds
          ..clear()
          ..addAll(ids);
      }),
    );
  }

  Future<void> _openMaterialsPage() async {
    final result = await Navigator.push<List<PostMaterialOption>>(
      context,
      MaterialPageRoute<List<PostMaterialOption>>(
        builder: (_) => AddMaterialsPage(initialMaterials: List<PostMaterialOption>.from(_materials)),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _materials
          ..clear()
          ..addAll(result);
      });
    }
  }

  Future<void> _openSeriesPicker() async {
    final result = await SeriesPickerSheet.show(
      context,
      selectedSeriesId: _seriesId,
      newSeriesName: _newSeriesName,
      newSeriesDescription: _newSeriesDescription,
    );
    if (result == null || !mounted) return;
    setState(() {
      if (!result.hasSelection) {
        _seriesId = null;
        _newSeriesName = null;
        _newSeriesDescription = null;
        _seriesLabel = null;
      } else {
        _seriesId = result.selectedSeriesId;
        _newSeriesName = result.newSeriesName;
        _newSeriesDescription = result.newSeriesDescription;
        _seriesLabel = result.displayLabel;
      }
    });
  }

  Future<void> _openRelatedScenes() async {
    final picked = await RelatedScenesPage.open(context, selected: _relatedScenes);
    if (picked == null || !mounted) return;
    setState(() {
      _relatedScenes
        ..clear()
        ..addAll(picked);
    });
  }

  Future<void> _openLinkPieces() async {
    final username = AuthSession.instance.user?.username;
    if (username == null || username.isEmpty) return;
    List<PieceSummary> pieces;
    try {
      pieces = await PieceService.instance.getUserPieces(username);
    } catch (_) {
      if (mounted) showStudioToast(context, 'Could not load your pieces', icon: null);
      return;
    }
    if (!mounted) return;
    final picked = await LinkPieceSheet.show(
      context,
      pieces: pieces,
      selectedIds: _linkedPieces.map((p) => p.id).toList(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _linkedPieces
        ..clear()
        ..addAll(picked.map((p) => SceneLinkedPiece(id: p.id, title: p.title, imageUrl: p.mediaUrl)));
    });
  }

  // ---------------------------------------------------------------- labels

  /// Pieces: the cover is the first photo. Scenes: the photo being posted.
  int get _coverIndex =>
      _isPiece ? 0 : widget.previewImageIndex.clamp(0, widget.imagePaths.isEmpty ? 0 : widget.imagePaths.length - 1);

  /// Medium and style are kept by name, as the lists write them.
  String? get _mediumLabel => _mediumIds.firstOrNull;

  String? get _styleLabel => _styleIds.isEmpty ? null : _styleIds.join(', ');

  String get _titleText {
    final t = _titleController.text.trim();
    return t.isEmpty ? 'Your piece' : t;
  }

  /// Width / height of [_cover]: the photo's crop, or 9:16 for a video's frame.
  double get _coverAspect {
    if (widget.mediaKind == 'video' || widget.imagePaths.isEmpty) return 9 / 16;
    return widget.transforms[_coverIndex].aspectRatio.value;
  }

  Widget _cover() {
    if (widget.mediaKind == 'video' || widget.imagePaths.isEmpty) {
      final bytes = widget.videoThumbnailBytes;
      return bytes == null ? ColoredBox(color: context.studio.surface) : Image.memory(bytes, fit: BoxFit.cover);
    }
    return PostCropPreview(imagePath: widget.imagePaths[_coverIndex], transform: widget.transforms[_coverIndex]);
  }

  PostDraft _buildDraft() {
    final details = _isPiece
        ? _detailsKey.currentState?.buildListingDetails(priceUsd: _mode == SaleMode.fixed ? _price : null)
        : null;
    return PostDraft(
      postType: widget.postType,
      imagePaths: widget.imagePaths,
      mediaKind: widget.mediaKind,
      videoPath: widget.videoPath,
      videoThumbnailBytes: widget.videoThumbnailBytes,
      title: _titleController.text,
      description: _descriptionController.text,
      mediumIds: List.of(_mediumIds),
      styleTags: _styleIds.toList(),
      location: _location?.displayName,
      materials: List.of(_materials),
      listingDetails: details,
      selectedSeriesId: _seriesId,
      newSeriesName: _newSeriesName,
      newSeriesDescription: _newSeriesDescription,
      transforms: widget.transforms,
      previewImageIndex: widget.previewImageIndex,
      aiDisclosed: _detailsKey.currentState?.aiDisclosed ?? false,
      linkedPieceIds: _linkedPieces.map((p) => p.id).toList(),
      isForSale: _isPiece && _listForSale,
      auction: _isPiece ? _auction : null,
      relatedScenes: _isPiece ? List.of(_relatedScenes) : const [],
    );
  }

  // ---------------------------------------------------------------- navigation

  void _goBack() {
    switch (_step) {
      case _CreateStep.review:
        setState(() => _step = _CreateStep.details);
      case _CreateStep.details when _isPiece && !_termsLocked:
        setState(() => _step = _CreateStep.availability);
      case _CreateStep.details:
      case _CreateStep.availability:
        widget.onEdit?.call();
      case _CreateStep.done:
      case _CreateStep.failed:
        widget.onClose();
    }
  }

  Future<CommissionQuote?> _quote(int priceCents) =>
      (widget.commissionQuote ?? UserService.instance.getCommissionQuote)(priceCents);

  bool _checkingPickup = false;

  /// Details → review. A piece going up for sale needs payouts set up and the artist's pickup
  /// address first (FRONTEND_HANDOFF 8.1), asked for here rather than refused at Publish.
  Future<void> _toReview() async {
    if (_checkingPickup) return;
    if (_isPiece && _listForSale) {
      _checkingPickup = true;
      try {
        final payouts = await (widget.payoutReady ?? ensurePayoutsReady)(context);
        if (!mounted || payouts == PayoutCheck.stay) return;
        if (payouts == PayoutCheck.notForSale) {
          _modeChosen = true;
          setState(() => _mode = SaleMode.notForSale);
        } else {
          final ready = await (widget.pickupReady ?? ensurePickupAddress)(context);
          if (!ready || !mounted) return;
        }
      } finally {
        _checkingPickup = false;
      }
    }
    setState(() => _step = _CreateStep.review);
    final price = _price;
    if (_mode == SaleMode.fixed && price != null) {
      _quote((price * 100).round()).then((q) {
        if (mounted) setState(() => _reviewQuote = q);
      }, onError: (Object _) {});
    }
  }

  // ---------------------------------------------------------------- publishing

  /// The server answered and said no (4xx with a reason): show that reason, not a network
  /// error.
  static bool _refused(ApiException e) {
    final code = e.statusCode;
    return code != null && code >= 400 && code < 500 && e.message.trim().isNotEmpty;
  }

  /// Edit → Save changes: saves every step on the piece; a draft then goes live.
  Future<void> _saveEdits() async {
    final piece = widget.editPiece!;
    final save = _publisher.saveEdits;
    if (save == null) return;
    setState(() => _publishing = true);
    try {
      var saved = _draftPiece ?? await save(piece, _buildDraft());
      if (!_editingDraft) {
        widget.onSaved?.call(saved);
        return;
      }
      _draftPiece = saved;
      _savedAt = DateTime.now();
      saved = await _publisher.goLive(piece.id);
      DraftsService.instance.clearFailed(piece.id);
      if (!mounted) return;
      setState(() {
        _publishedPiece = saved;
        _step = _CreateStep.done;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_draftPiece != null) {
        // Saved, but it couldn't go live: it waits in Drafts.
        DraftsService.instance.publishFailed(piece.id);
        setState(() => _step = _CreateStep.failed);
      }
      if (_refused(e)) {
        showListingError(context, e.message);
      } else if (_draftPiece == null) {
        showStudioToast(context, "Couldn't save your changes. Try again.", icon: null);
      }
    } catch (_) {
      if (!mounted) return;
      if (_draftPiece != null) {
        DraftsService.instance.publishFailed(piece.id);
        setState(() => _step = _CreateStep.failed);
      } else {
        showStudioToast(context, "Couldn't save your changes. Try again.", icon: null);
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _publishPiece() async {
    if (_editing) return _saveEdits();
    setState(() => _publishing = true);
    try {
      var piece = _draftPiece;
      if (piece == null) {
        piece = await _publisher.saveDraft(_buildDraft());
        _draftPiece = piece;
        _savedAt = DateTime.now();
      }
      // An auction is created live (its clock starts then), so there is no draft to publish.
      final live = piece.isLive && _mode == SaleMode.auction ? piece : await _publisher.goLive(piece.id);
      DraftsService.instance.clearFailed(piece.id);
      if (!mounted) return;
      setState(() {
        _publishedPiece = live;
        _step = _CreateStep.done;
      });
      // The piece is up, but its new series' name was refused (guideline 1.2): say why, so
      // the series can be made again from Edit with another name.
      final seriesRefusal = PostPublishService.instance.takeSeriesRefusal();
      if (seriesRefusal != null) {
        showStudioToast(context, "Your piece is up, but the series wasn't made. $seriesRefusal", icon: null);
      }
    } on ApiException catch (e) {
      // A listing the server refuses (FRONTEND_HANDOFF 8.1: packed size, weight, pickup
      // address, medium…) stays on this step with its message; the pickup address can be set
      // from the toast. A draft that saved but couldn't go live waits in Drafts as before.
      // Any refusal (400, 403 for payouts, …) shows its own words: before 18 Dec 2026 only a
      // 400 did, and a 403 fell through to "the connection dropped".
      final saved = _draftPiece;
      if (saved == null && _refused(e)) {
        if (mounted) showListingError(context, e.message);
      } else {
        if (saved != null) DraftsService.instance.publishFailed(saved.id);
        if (mounted) {
          setState(() => _step = _CreateStep.failed);
          if (_refused(e)) showListingError(context, e.message);
        }
      }
    } catch (_) {
      // Saved but not live: Drafts says "Didn't publish. Tap to try again." (here, and on
      // their other devices when the server hears it, B33).
      final saved = _draftPiece;
      if (saved != null) DraftsService.instance.publishFailed(saved.id);
      if (mounted) setState(() => _step = _CreateStep.failed);
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _postScene() async {
    setState(() => _publishing = true);
    try {
      var scene = _draftScene;
      if (scene == null) {
        scene = await _publisher.postScene(_buildDraft());
        _draftScene = scene;
        if (_publisher.sceneGoLive != null) _savedAt = DateTime.now();
      }
      final goLive = _publisher.sceneGoLive;
      final post = goLive != null && scene.status == 'draft' ? await goLive(scene.id) : scene;
      DraftsService.instance.clearFailed(scene.id);
      if (!mounted) return;
      setState(() {
        _postedScene = post;
        _step = _CreateStep.done;
      });
    } on ApiException catch (e) {
      // Refused before anything was saved (the text filter, guideline 1.2, or any other 4xx):
      // stay on this step with the caption as typed and say why, as a piece does.
      final saved = _draftScene;
      if (saved == null && _refused(e)) {
        if (mounted) showStudioToast(context, e.message, icon: null);
      } else {
        if (saved != null) DraftsService.instance.publishFailed(saved.id, scene: true);
        if (mounted) {
          setState(() => _step = _CreateStep.failed);
          if (_refused(e)) showStudioToast(context, e.message, icon: null);
        }
      }
    } catch (_) {
      // Saved but not live: it waits in Drafts with "Didn't publish. Tap to try again."
      final saved = _draftScene;
      if (saved != null) DraftsService.instance.publishFailed(saved.id, scene: true);
      if (mounted) setState(() => _step = _CreateStep.failed);
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  /// Leaves the flow, then runs [then] with a context that outlives it.
  void _closeThen(void Function(BuildContext context) then) {
    final navigator = Navigator.of(context);
    widget.onClose();
    then(navigator.context);
  }

  void _addSceneForPiece(PieceSummary piece) {
    _closeThen(
      (context) => Navigator.of(context).pushNamed(
        '/post',
        arguments: ScenePostArgs(pieceId: piece.id, pieceTitle: piece.title, pieceImageUrl: piece.mediaUrl),
      ),
    );
  }

  /// Could not publish → Go to drafts (`PostError`, `Drafts`).
  void _goToDrafts() {
    _closeThen((context) => Navigator.of(context).pushNamed('/drafts'));
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final finished = _step == _CreateStep.done || _step == _CreateStep.failed;
    final steps = !_isPiece
        ? const [_CreateStep.details]
        : _termsLocked
        ? const [_CreateStep.details, _CreateStep.review]
        : const [_CreateStep.availability, _CreateStep.details, _CreateStep.review];
    return PopScope(
      canPop: !widget.active,
      onPopInvokedWithResult: (didPop, _) {
        if (widget.active && !didPop && !_publishing) _goBack();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final step in steps)
            Offstage(
              offstage: _step != step,
              child: TickerMode(enabled: _step == step, child: _buildStep(step)),
            ),
          if (finished) _buildResult(),
        ],
      ),
    );
  }

  Widget _buildStep(_CreateStep step) {
    switch (step) {
      case _CreateStep.availability:
        return PostAvailabilityStep(
          cover: _cover(),
          photoCount: widget.imagePaths.length,
          mode: _mode,
          onModeChanged: _onModeChanged,
          priceController: _priceController,
          startingBidController: _startingBidController,
          reserveController: _reserveController,
          durationDays: _auctionDays,
          onDurationChanged: (days) => setState(() => _auctionDays = days),
          onBack: _goBack,
          onEdit: () => widget.onEdit?.call(),
          onContinue: () => setState(() => _step = _CreateStep.details),
          quote: _quote,
          // Edit keeps to the terms the old edit form had: a price or not for sale. An
          // auction starts only from a new post.
          modes: _editing ? const [SaleMode.fixed, SaleMode.notForSale] : SaleMode.values,
        );
      case _CreateStep.details when _isPiece:
        return PieceDetailsStep(
          key: _detailsKey,
          forSale: _listForSale,
          titleController: _titleController,
          descriptionController: _descriptionController,
          location: _location?.name,
          medium: _mediumLabel,
          style: _styleLabel,
          materialsCount: _materials.length,
          series: _seriesLabel,
          onLocation: _openLocationPicker,
          onMedium: _openMediumPicker,
          onStyle: _openStylePicker,
          onMaterials: _openMaterialsPage,
          onSeries: _openSeriesPicker,
          relatedScenesCount: _relatedScenes.length,
          onRelatedScenes: _openRelatedScenes,
          onBack: _goBack,
          onContinue: _toReview,
          initial: widget.editPiece,
        );
      case _CreateStep.details:
        final length = widget.videoLength;
        return SceneDetailsStep(
          preview: _cover(),
          previewAspect: _coverAspect,
          videoLength: length == null
              ? null
              : '${length.inMinutes}:${(length.inSeconds % 60).toString().padLeft(2, '0')}',
          captionController: _descriptionController,
          linkedPieces: _linkedPieces,
          location: _location?.name,
          onBack: _goBack,
          onLinkPiece: _openLinkPieces,
          onUnlink: (p) => setState(() => _linkedPieces.removeWhere((l) => l.id == p.id)),
          onLocation: _openLocationPicker,
          onPost: _postScene,
          posting: _publishing,
        );
      case _CreateStep.review:
        return _buildReview();
      case _CreateStep.done:
      case _CreateStep.failed:
        return const SizedBox.shrink();
    }
  }

  Widget _buildReview() {
    final details = _detailsKey.currentState?.buildListingDetails(priceUsd: _mode == SaleMode.fixed ? _price : null);
    final price = _price;
    final quote = _reviewQuote;
    final auction = _auction;
    return PostReviewStep(
      cover: _cover(),
      title: _titleText,
      photoCount: widget.imagePaths.length,
      forSale: _listForSale,
      auction: auction != null,
      availabilityRows: [
        PostReviewRow('Selling', switch (_mode) {
          SaleMode.fixed => 'Fixed price',
          SaleMode.auction => 'Auction',
          SaleMode.notForSale => 'Not for sale',
        }),
        if (_mode == SaleMode.fixed && price != null)
          PostReviewRow('Price', formatUsd((price * 100).round()), small: true),
        if (_mode == SaleMode.fixed && quote != null)
          PostReviewRow('You receive', formatUsd(quote.netCents), small: true),
        if (auction != null) ...[
          PostReviewRow('Starting bid', formatUsd(auction.startingBidCents), small: true),
          PostReviewRow('Duration', '${auction.durationDays} days', mono: true),
          if (auction.reserveCents != null)
            PostReviewRow('Reserve', '${formatUsd(auction.reserveCents!)} · private', small: true),
        ],
      ],
      detailRows: PostReviewRows.details(
        details: details,
        forSale: _listForSale,
        description: _descriptionController.text,
        location: _location?.name,
        medium: _mediumLabel,
        style: _styleLabel,
        materials: _materials,
        series: _seriesLabel,
        relatedScenes: _relatedScenes.length,
        madeWithAi: _detailsKey.currentState?.aiDisclosed ?? false,
      ),
      shippingRows: PostReviewRows.shipping(details, forSale: _listForSale),
      onBack: _goBack,
      onEditPhotos: () => widget.onEdit?.call(),
      onEditAvailability: _termsLocked ? null : () => setState(() => _step = _CreateStep.availability),
      onEditDetails: () => setState(() => _step = _CreateStep.details),
      onPublish: _publishPiece,
      publishing: _publishing,
      actionLabel: _editing && !_editingDraft ? 'Save changes' : 'Publish',
      subtitle: !_editing || _editingDraft
          ? null
          : _termsLocked
          ? "The auction's terms stay as they are. Everything else changes when you save."
          : 'Your changes show on the piece when you save.',
    );
  }

  Widget _buildResult() {
    final user = AuthSession.instance.user;
    final authorName = (user?.name.trim().isNotEmpty ?? false) ? user!.name : (user?.username ?? '');
    if (_step == _CreateStep.failed) {
      return PostErrorView(
        isScene: !_isPiece,
        // A Scene saved as a draft before it failed says so too (B33).
        savedAt: _isPiece || _draftScene != null ? _savedAt : null,
        retrying: _publishing,
        onClose: widget.onClose,
        onRetry: _isPiece ? _publishPiece : _postScene,
        onDrafts: _goToDrafts,
      );
    }
    final piece = _publishedPiece;
    if (piece != null) {
      final item = FeedPreviewItem.fromPieceSummary(piece);
      final price = _price;
      return PostPublishedView(
        title: piece.title,
        cover: _cover(),
        coverAspect: _coverAspect,
        photos: [
          for (final (i, path) in widget.imagePaths.indexed)
            PostCropPreview(imagePath: path, transform: widget.transforms[i]),
        ],
        photoCount: widget.imagePaths.length,
        authorName: authorName,
        avatarUrl: user?.profilePhotoUrl,
        priceLabel: switch (_mode) {
          SaleMode.fixed when price != null => formatUsd((price * 100).round()),
          SaleMode.auction when _auction != null => formatUsd(_auction!.startingBidCents),
          _ => null,
        },
        onClose: widget.onClose,
        onAddScene: () => _addSceneForPiece(piece),
        onShare: () => SystemShare.item(context, item),
        onView: () => _closeThen((context) => openPieceDetailPreview(context, item)),
      );
    }
    final scene = _postedScene!;
    return SceneLiveView(
      preview: _cover(),
      previewAspect: _coverAspect,
      isVideo: widget.mediaKind == 'video',
      authorName: authorName,
      avatarUrl: user?.profilePhotoUrl,
      linkedPieces: [for (final p in _linkedPieces) LinkedPieceThumb(title: p.title, imageUrl: p.imageUrl)],
      onClose: widget.onClose,
      onShare: () => SystemShare.item(context, FeedPreviewItem.fromFeedItem(FeedItem.post(scene))),
      onView: () => _closeThen((context) => openExploreDetail(context, FeedItem.post(scene))),
    );
  }
}
