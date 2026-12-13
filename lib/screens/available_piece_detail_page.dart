import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/auction.dart' show AuctionBidHistory;
import '../models/chat_message.dart' show ChatPiece;
import '../models/collect_checkout.dart';
import '../models/feed_preview_item.dart';
import '../models/order.dart';
import '../models/shipping_quote.dart';
import '../services/address_service.dart';
import '../services/api_exception.dart';
import '../services/auction_service.dart';
import '../services/auth_session.dart';
import '../services/bid_service.dart';
import '../services/order_service.dart';
import '../services/piece_service.dart';
import '../services/report_service.dart';
import '../utils/money_format.dart' show formatMoney;
import '../theme/studio_colors.dart';
import '../utils/content_detail_loader.dart';
import '../utils/require_login.dart';
import 'auction_flow.dart';
import 'conversation_thread_page.dart';
import 'edit_piece_flow.dart';
import 'list_piece_flow.dart' show startListingLater, startRelistAuction;
import 'piece_detail_page.dart';
import 'order_detail_page.dart';
import 'series_view_page.dart';
import '../widgets/auction/artist_auction.dart';
import '../widgets/auction/auction_widgets.dart';
import '../widgets/content_actions_sheet.dart';
import '../widgets/studio/studio.dart'
    show StudioActionRow, StudioIcons, StudioSheet, StudioType, showStudioSheet, showStudioToast;
import '../widgets/piece_detail/ask_about_piece_sheet.dart';
import '../widgets/piece_detail/available_collect_bar.dart';
import '../widgets/piece_detail/collect_artist_row.dart';
import '../widgets/piece_detail/hide_from_collection.dart';
import '../widgets/piece_detail/collect_piece_sheet.dart';
import '../widgets/piece_detail/collected_bar.dart';
import '../widgets/piece_detail/manage_auction_sheet.dart';
import '../widgets/piece_detail/detail_follow_state.dart';
import '../widgets/piece_detail/detail_hero_image.dart';
import '../widgets/piece_detail/detail_save_state.dart';
import '../widgets/piece_detail/detail_scroll_handoff.dart';
import '../widgets/piece_detail/piece_action_bar.dart';
import '../widgets/piece_detail/piece_comment_sheet.dart';
import '../widgets/piece_detail/piece_double_tap_like.dart';
import '../widgets/piece_detail/piece_related_scenes_row.dart';
import '../utils/system_share.dart';
import '../widgets/piece_detail/piece_page_sections.dart';
import '../widgets/piece_detail/piece_series_row.dart';

/// Piece page for a fixed-price piece (`BuyPiece`, `BuyPieceFull`): image with white top
/// icons, artist row, title block, description, Made with, The story behind this piece,
/// Details, series card, and the fixed Price / Collect bar. An auction piece
/// (`BuyPieceScrolled`, `BidLeading`, `BidOutbid`) has the auction bar instead.
///
/// Sold (`PieceCollected*`): no price and no Details; the Collected bar with the message
/// button, or, while it is on its way, the delivery card for the collector (no Save) and the
/// artist ("Your work").
class AvailablePieceDetailPage extends StatefulWidget {
  const AvailablePieceDetailPage({
    super.key,
    required this.item,
    this.initialImageIndex = 0,
    this.tappedIndex = 0,
    this.filter = FeedAvailabilityFilter.all,
    this.onWillAdvance,
    this.initialCheckout,
  });

  final FeedPreviewItem item;

  /// Opens checkout on this once the piece has loaded: a shipping quote that came back
  /// priced by hand (`shipping_quote_ready`, FRONTEND_HANDOFF 8.3).
  final CollectShippingSelection? initialCheckout;
  final int initialImageIndex;
  final int tappedIndex;
  final FeedAvailabilityFilter filter;
  final void Function(int nextIndex)? onWillAdvance;

  @override
  State<AvailablePieceDetailPage> createState() => _AvailablePieceDetailPageState();
}

class _AvailablePieceDetailPageState extends State<AvailablePieceDetailPage>
    with DetailSaveState, DetailLikeState, DetailFollowState {
  late FeedPreviewItem _item;

  @override
  FeedPreviewItem get saveItem => _item;

  @override
  double get saveToastBottomMargin => _barHeight + 16;

  /// The bar's height, for the scroll padding and the save toast.
  double get _barHeight {
    if (_sold) return PieceCollectedBar.totalHeight(context, withCard: _delivery != null);
    final artist = _artistView;
    if (artist != null) {
      return ArtistAuctionBar.totalHeight(context, artist, item.auction?.bidCount ?? 0);
    }
    final base = AvailableCollectBar.totalHeight(
      context,
      hasInfo: item.isAuction || _priceDisplay != null,
    );
    final reserveNote = item.auction?.hasReserve == true && item.auction?.reserveMet == false;
    return base + (item.isAuction && reserveNote ? 21 : 0);
  }

  /// The artist's own auction (`ArtistAuction*`), or null.
  ArtistAuctionView? get _artistView => artistAuctionView(item, isOwner: _isOwner);

  /// The bids on the artist's own auction (BACKEND_CHANGES B38).
  AuctionBidHistory? _bids;

  /// Bids were asked for from the piece the page opened with (before its detail came).
  bool _bidsAskedEarly = false;
  bool _detailLoadedOnce = false;

  Future<void> _loadBids({bool early = false}) async {
    final view = _artistView;
    if (view != ArtistAuctionView.live && view != ArtistAuctionView.paymentFailed) return;
    if (early) _bidsAskedEarly = true;
    try {
      final bids = await AuctionService.instance.bidHistory(item.id);
      if (mounted) setState(() => _bids = bids);
    } catch (_) {
      // The page stands without the list.
    }
  }

  void _shareAuction() => SystemShare.item(context, item);

  /// `ArtistAuctionEnd`: ending early cancels it; nobody wins or is charged, and the piece goes
  /// back to not for sale (`NoteArtistAuctionEnd`). The server's cancel leaves it delisted, so
  /// the not-for-sale step follows.
  Future<void> _endAuctionEarly() async {
    if (!await confirmEndAuction(context, bidderCount: _bids?.bidderCount)) return;
    try {
      await AuctionService.instance.cancel(item.id);
      if (!mounted) return;
      showStudioToast(context, 'Auction ended. Bidders were told.');
      if (!await _backToNotForSale()) await _loadDetail();
    } catch (e) {
      if (!mounted) return;
      showStudioToast(
        context,
        e is ApiException && e.message.isNotEmpty ? e.message : "Couldn't end the auction. Try again.",
        icon: null,
      );
    }
  }

  /// Before the first bid, Edit and Cancel are in More (`NoteArtistAuctionLive`).
  void _onOwnerAuctionMore() {
    final noBids = (item.auction?.bidCount ?? 0) == 0;
    showStudioSheet<void>(
      context: context,
      builder: (sheetContext) => StudioSheet(
        horizontalPadding: 24,
        gap: 6,
        children: [
          StudioActionRow(
            icon: StudioIcons.edit,
            title: 'Edit piece',
            onTap: () {
              Navigator.pop(sheetContext);
              _onEdit();
            },
          ),
          if (noBids)
            StudioActionRow(
              icon: StudioIcons.close,
              title: 'Cancel auction',
              onTap: () {
                Navigator.pop(sheetContext);
                _endAuctionEarly();
              },
            ),
        ],
      ),
    );
  }

  /// `ArtistAuctionPayment`: there is no support inbox yet, so an email (as Settings' Help).
  Future<void> _messageSupport() async {
    try {
      final launched = await launchUrl(
        Uri.parse('mailto:support@studio-3.co?subject=${Uri.encodeComponent('Auction: ${item.title}')}'),
      );
      if (!launched && mounted) showStudioToast(context, 'Email support@studio-3.co', icon: null);
    } catch (_) {
      if (mounted) showStudioToast(context, 'Email support@studio-3.co', icon: null);
    }
  }

  Future<void> _relistAuction() async {
    final last = item.lastAuction;
    if (last == null) return;
    await startRelistAuction(context, pieceId: item.id, last: last, onListed: _loadDetail);
  }

  Future<void> _sellAtFixedPrice() =>
      startListingLater(context, pieceId: item.id, onListed: _loadDetail);

  /// "Keep it as not for sale": back on the profile with no price, as the not-for-sale page.
  Future<void> _keepNotForSale() async {
    if (await _backToNotForSale() || !mounted) return;
    showStudioToast(context, "Couldn't save that. Try again.", icon: null);
  }

  /// Takes the price off and puts the piece back up, then shows it as the not-for-sale page.
  /// False when the server refused.
  Future<bool> _backToNotForSale() async {
    try {
      final piece = await PieceService.instance.update(item.id, {'isForSale': false, 'status': 'live'});
      if (!mounted) return true;
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => PieceDetailPage(item: FeedPreviewItem.fromPieceSummary(piece)),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The viewer's own top bid here, from this phone (`BidStore`); the server's
  /// `myTopBidCents` comes first (BACKEND_CHANGES B18).
  int? _myTopBid;

  bool get _sold => item.status == 'sold';

  /// On a sold piece: the viewer's purchase, or as the artist their sale.
  Order? _order;

  PieceDelivery? get _delivery => _order == null
      ? null
      : PieceDelivery.fromOrder(
          _order!,
          forArtist: _isOwner,
          artistName: item.displayName,
        );

  /// The viewer collected this piece.
  bool get _isCollector => _order != null && !_isOwner;

  /// The piece's own `viewerOrder` (FRONTEND_HANDOFF 8.4) first; Orders or Sales otherwise.
  Future<void> _loadOrder({bool refresh = false}) async {
    if (!_sold || !AuthSession.instance.isLoggedIn) return;
    final viewerOrder = item.viewerOrder;
    if (viewerOrder != null && !refresh) {
      setState(() => _order = viewerOrder.toOrder());
      return;
    }
    if (viewerOrder != null) {
      // Back from the order: the piece carries it, so read the piece again.
      await _loadDetail();
      if (!mounted) return;
      final fresh = item.viewerOrder;
      if (fresh != null) {
        setState(() => _order = fresh.toOrder());
        return;
      }
    }
    final order = await findViewerOrder(item.id, asSeller: _isOwner, refresh: refresh);
    if (mounted) setState(() => _order = order);
  }

  /// The piece page's shipping range (FRONTEND_HANDOFF 8.2), for a buyer on a live listing.
  ShippingEstimate? _estimate;
  bool _estimateAsked = false;

  Future<void> _loadEstimate() async {
    if (_estimateAsked || _isOwner || _sold || !item.isLive || !item.isAvailable || item.isScene) return;
    _estimateAsked = true;
    try {
      String? zip;
      String? state;
      if (AuthSession.instance.isLoggedIn) {
        try {
          final addresses = await AddressService.instance.getAddressesCached();
          final home = addresses.where((a) => a.isDefault).firstOrNull ??
              (addresses.isEmpty ? null : addresses.first);
          zip = home?.zip;
          state = home?.state;
        } catch (_) {
          // Without the address: the range for anywhere.
        }
      }
      final estimate = await OrderService.instance.getShippingEstimate(item.id, zip: zip, state: state);
      if (mounted && estimate.showable) setState(() => _estimate = estimate);
    } catch (_) {
      // No Shipping row.
    }
  }

  /// "About $250–$600".
  String? get _estimateLine {
    final e = _estimate;
    if (e == null || !e.showable) return null;
    return 'About ${formatMoney(e.lowCents!)}–${formatMoney(e.highCents!)}';
  }

  bool _initialCheckoutShown = false;

  /// `shipping_quote_ready`: checkout on the quote, once.
  void _maybeOpenInitialCheckout() {
    final checkout = widget.initialCheckout;
    if (checkout == null || _initialCheckoutShown || !item.isLive) return;
    _initialCheckoutShown = true;
    CollectPieceSheet.show(context, item: item, initialShipping: checkout, onMessageArtist: _messageArtist);
  }

  Future<void> _messageArtist() async {
    if (!await requireLogin(
      context,
      title: 'Sign in to message',
      message: 'Log in or create a free account to message artists.',
    )) {
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ConversationThreadPage(
          otherPartyUsername: _authorHandle,
          otherPartyName: item.displayName,
          otherPartyAvatarUrl: item.authorAvatarUrl,
          // A new chat starts about this piece (BACKEND_CHANGES B9). It is sold: no price.
          aboutPiece: ChatPiece(
            id: item.id,
            title: item.title,
            imageUrl: item.heroImageUrl,
            artistUsername: _authorHandle,
          ),
        ),
      ),
    );
  }

  /// The card's arrow and See shipping steps: the order, with its tracking.
  Future<void> _openOrder() async {
    final order = _order;
    if (order == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailPage(orderId: order.id, isSeller: _isOwner, arrivalWindow: order.arrivalWindow),
      ),
    );
    if (mounted) _loadOrder(refresh: true);
  }

  AuctionBarState get _auctionState => auctionBarState(
    auction: item.auction,
    isOwner: _isOwner,
    myTopBidCents: item.myTopBidCents ?? _myTopBid,
    myBidStatus: item.myBidStatus,
  );

  Future<void> _onAuctionAction() async {
    final auction = item.auction;
    if (auction == null) return;
    switch (_auctionState) {
      case AuctionBarState.open:
      case AuctionBarState.leading:
      case AuctionBarState.outbid:
        final after = await startBidding(
          context,
          pieceId: item.id,
          auction: auction,
          myBidStatus: item.myBidStatus,
        );
        if (after != null && mounted) {
          setState(() => _myTopBid = BidStore.instance.topBidNow(item.id));
          await _loadDetail();
        }
      case AuctionBarState.won:
        await CollectPieceSheet.show(context, item: item, auction: auction, onMessageArtist: _messageArtist);
        if (mounted) _loadDetail();
      case AuctionBarState.paymentFailed:
        await openAuctionOutcome(context, pieceId: item.id, type: 'auction_payment_failed', fromPiece: true);
        if (mounted) _loadDetail();
      case AuctionBarState.secondChance:
        await openAuctionOutcome(context, pieceId: item.id, type: 'auction_second_chance', fromPiece: true);
        if (mounted) _loadDetail();
      case AuctionBarState.owner:
        // The seller's controls (restored from before commit 76f4ef9).
        final changed = await ManageAuctionSheet.show(context, pieceId: item.id, auction: auction);
        if (changed && mounted) _loadDetail();
      case AuctionBarState.shippingPending:
      case AuctionBarState.ended:
        break;
    }
  }

  String? get _priceDisplay => item.priceCents == null ? null : formatMoney(item.priceCents!);

  @override
  FeedPreviewItem get likeItem => _item;

  FeedPreviewItem get item => _item;

  String get _authorHandle => item.handle.startsWith('@') ? item.handle.substring(1) : item.handle;

  @override
  String get followUsername => _authorHandle;

  @override
  void initState() {
    _item = engagementStore.applyToPreview(widget.item);
    super.initState();
    liked = _item.isLiked;
    likeCount = _item.likeCount;
    applyFollowState(_item);
    _loadDetail();
    // Bids and the shipping estimate don't wait for the detail when the piece it opened
    // with already says what they need (each checks the piece's state itself).
    _loadBids(early: true);
    _loadEstimate();
    BidStore.instance.topBid(_item.id).then((top) {
      if (mounted && top != null) setState(() => _myTopBid = top);
    });
  }

  Future<void> _loadDetail() async {
    final loaded = await ContentDetailLoader.loadPiece(_item, onUpdate: _applyLoaded);
    if (!mounted) return;
    _applyLoaded(loaded);
    // Independent of each other: started together, none waits for another.
    if (_order == null) unawaited(_loadOrder());
    // The first detail doesn't ask for the bids again when they were already asked for.
    final bidsAsked = !_detailLoadedOnce && _bidsAskedEarly;
    _detailLoadedOnce = true;
    if (!bidsAsked) unawaited(_loadBids());
    unawaited(_loadEstimate());
    _maybeOpenInitialCheckout();
  }

  /// The detail, then anything that comes after it (related Scenes, the fresh copy of a
  /// cached piece).
  void _applyLoaded(FeedPreviewItem loaded) {
    if (!mounted) return;
    setState(() => _item = loaded);
    applySaveItem(loaded);
    applyLikeItem(loaded);
    applyFollowState(loaded);
  }

  Future<void> _onCollect() async {
    if (!await requireLogin(
      context,
      title: 'Sign in to collect this piece',
      message: 'Log in or create a free account to collect this piece.',
    )) {
      return;
    }
    if (!mounted) return;
    CollectPieceSheet.show(context, item: item, onMessageArtist: _messageArtist);
  }

  /// Report the piece/scene or block its artist (App Store guideline 1.2).
  void _onMore() {
    showContentActionsSheet(
      context,
      target: item.isScene ? ReportTarget.post(item.id) : ReportTarget.piece(item.id),
      authorUsername: _authorHandle,
      // Everything from this artist is hidden now, including this page.
      onBlocked: () {
        if (mounted) Navigator.of(context).maybePop();
      },
      onHideFromCollection: _isCollector && !item.isScene ? () => hideFromMyCollection(context, item.id) : null,
    );
  }

  bool get _isOwner {
    final viewerUsername = AuthSession.instance.user?.username;
    if (viewerUsername == null || viewerUsername.isEmpty) return false;
    return viewerUsername.toLowerCase() == _authorHandle.toLowerCase();
  }

  bool get _canAskAboutPiece {
    final viewerUsername = AuthSession.instance.user?.username;
    if (viewerUsername == null || viewerUsername.isEmpty) return false;
    return viewerUsername.toLowerCase() != _authorHandle.toLowerCase();
  }

  Future<void> _onEdit() async {
    try {
      final piece = await PieceService.instance.getById(item.id);
      if (!mounted) return;
      if (await EditPieceFlow.open(context, piece)) _loadDetail();
    } catch (e) {
      if (!mounted) return;
      final message = e is ApiException ? e.message : 'Could not load for editing';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _onAskAboutPiece() async {
    final sent = await AskAboutPieceSheet.show(context, pieceId: item.id);
    if (sent == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Message sent to the artist')));
    }
  }

  /// Word on the disabled bar button. Sold shows the Collected chip instead: "Collected
  /// for sold, never Sold" (`HandoffRules`).
  String _statusLabel(String? status) {
    switch (status) {
      case 'reserved':
        return 'Reserved';
      case 'delisted':
        return 'Not for sale';
      default:
        return 'Unavailable';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final price = _priceDisplay;
    final collectBarHeight = _barHeight;
    final isLive = item.isLive;
    final sold = _sold;
    // A sold page is about the art: no price, no Details (`PieceCollected`).
    final estimate = _estimateLine;
    final details = sold
        ? const <(String, String)>[]
        : [...PieceDetailsSection.rowsFor(item), if (estimate != null) ('Shipping', estimate)];
    // What the artist still has to add before it can ship (FRONTEND_HANDOFF 8.1).
    final toShip = _isOwner && !sold ? item.shippingReady?.line : null;

    final sections = <Widget>[
      _padded(PieceTitleBlock(item: item)),
      if (toShip != null) _padded(Text(toShip, style: StudioType.label13(color: c.textSecondary))),
      if (_artistView != null)
        _padded(ArtistAuctionSection(view: _artistView!, item: item, history: _bids)),
      if (item.story.trim().isNotEmpty) _padded(PieceDescription(item.story)),
      if (item.materials.isNotEmpty) _padded(PieceMadeWith(materials: item.materials)),
      if (item.relatedScenes.isNotEmpty) PieceRelatedScenesRow(scenes: item.relatedScenes),
      if (details.isNotEmpty) _padded(PieceDetailsSection(rows: details)),
      // Kept on a sold piece: where it was shown stays part of its story (Phase 5.4).
      if (item.exhibitions.isNotEmpty) _padded(PieceExhibited(exhibitions: item.exhibitions)),
      if (item.seriesName.isNotEmpty &&
          (item.seriesThumbUrls.isNotEmpty || item.seriesThumbs.isNotEmpty))
        _padded(
          PieceSeriesRow(
            seriesName: item.seriesName,
            thumbSeeds: item.seriesThumbs,
            thumbUrls: item.seriesThumbUrls,
            pieceCount: item.seriesPieceCount,
            onTap: item.seriesId == null
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => SeriesViewPage(
                        seriesId: item.seriesId!,
                        initialName: item.seriesName,
                        initialPieceCount: item.seriesPieceCount,
                        authorName: item.authorName,
                        authorUsername: item.authorUsername,
                        isOwner: _isOwner,
                      ),
                    ),
                  ),
          ),
        ),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White status bar icons over the image, like the top icons.
      value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: c.background,
        body: Stack(
          children: [
            DetailScrollHandoff(
              tappedIndex: widget.tappedIndex,
              filter: widget.filter,
              onWillAdvance: widget.onWillAdvance,
              collectBarHeight: collectBarHeight,
              slivers: [
                SliverToBoxAdapter(
                  child: Stack(
                    children: [
                      AspectRatio(
                        aspectRatio: item.aspectRatioValue,
                        // A piece: no Like button; double tap the image (hint on each visit).
                        child: item.isScene
                            ? DetailHeroImage(item: item, initialImageIndex: widget.initialImageIndex)
                            : PieceDoubleTapLike(
                                liked: liked,
                                onToggle: toggleLike,
                                child: DetailHeroImage(
                                  item: item,
                                  initialImageIndex: widget.initialImageIndex,
                                ),
                              ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: PieceTopIcons(
                          isOwner: _isOwner,
                          ownerMore: _artistView == ArtistAuctionView.live,
                          showSave: !_isCollector,
                          saved: saved,
                          onBack: () => Navigator.pop(context),
                          onSave: toggleSave,
                          onShare: () => SystemShare.item(context, item),
                          onMore: _artistView == ArtistAuctionView.live ? _onOwnerAuctionMore : _onMore,
                          onEdit: _onEdit,
                        ),
                      ),
                    ],
                  ),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CollectArtistRow(
                        item: item,
                        followState: followState,
                        followBusy: followBusy,
                        onFollowToggle: toggleFollow,
                        isOwner: _isOwner,
                        ownerLabel: sold ? 'Your work' : 'Your piece',
                      ),
                      // A piece has no Like or Comment row (no comments on pieces; a double
                      // tap likes it). A Scene keeps its row as before. Save and Share are in
                      // the top icons.
                      if (item.isScene)
                      PieceActionBar(
                        liked: liked,
                        saved: saved,
                        onLike: toggleLike,
                        onComment: () => PieceCommentSheet.show(
                          context,
                          contentId: item.id,
                          isScene: item.isScene,
                        ),
                        onShare: () {},
                        onSave: toggleSave,
                        showSave: false,
                      ),
                      // "Ask about this piece" (piece-anchored inquiries) is deferred to v2
                      // in favor of general-purpose chat; _onAskAboutPiece stays for then.
                      const SizedBox(height: 8),
                      for (var i = 0; i < sections.length; i++) ...[
                        if (i > 0) const SizedBox(height: 26),
                        sections[i],
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (sold)
              PieceCollectedBar(
                onMessage: _isOwner ? null : _messageArtist,
                delivery: _delivery,
                onLink: _openOrder,
              )
            else if (_artistView != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ArtistAuctionBar(
                  view: _artistView!,
                  bidCount: item.auction?.bidCount ?? 0,
                  onShare: _shareAuction,
                  onEndEarly: _endAuctionEarly,
                  onSupport: _messageSupport,
                  onRelist: _relistAuction,
                  onFixedPrice: _sellAtFixedPrice,
                  onKeep: _keepNotForSale,
                ),
              )
            else if (item.isAuction)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: AuctionBar(
                  auction: item.auction,
                  state: _auctionState,
                  onPrimary: _onAuctionAction,
                ),
              )
            else
              AvailableCollectBar(
                priceDisplay: price,
                onCollect: isLive ? _onCollect : null,
                statusLabel: isLive ? null : _statusLabel(item.status),
              ),
          ],
        ),
      ),
    );
  }

  Widget _padded(Widget child) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: child);
}
