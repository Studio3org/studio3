import 'package:flutter/material.dart';

import '../../models/follow_request.dart';
import '../../models/notification_item.dart';
import '../../models/studio_event.dart';
import '../../screens/event_invites_page.dart';
import '../../screens/follow_requests_page.dart';
import '../../services/auth_session.dart';
import '../../services/chat_socket_service.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_service.dart';
import '../../services/main_nav_service.dart';
import '../../services/notification_service.dart';
import '../../services/order_service.dart';
import '../../services/piece_service.dart';
import '../../services/post_service.dart';
import '../../services/social_service.dart';
import '../../theme/studio_colors.dart';
import '../../theme/studio_type.dart';
import '../../utils/app_destination.dart';
import '../../utils/money_format.dart';
import '../feed_skeleton.dart';
import '../home_feed/home_feed_widgets.dart';
import '../offline_state.dart';
import '../studio/studio_avatar.dart';
import '../studio/studio_empty_state.dart';
import '../../utils/app_clock.dart';
import 'follow_requests_row.dart';

/// The Inbox's Activity tab (`NotifActivity`, with the in-app looks of `NotifCatalog`).
///
/// Grouped Today / This week / Earlier under Mono labels. Each row: a piece (40 × 53) or a
/// person (40 round), the line (unread 500 Ink; read 400 grey with names and titles 500
/// Ink), a status word where the catalog gives one (Outbid / Ending soon red, Now listed
/// green), the time in Mono, and for a like, save or comment the piece on the right.
/// Tapping a row marks it read and opens what it is about ([notificationDestination]).
///
/// Unread rows sit on a faint shade (Surface: a touch darker than the page in light, lighter
/// in dark), as on Instagram. Opening Activity marks what is on screen seen on the server but
/// leaves the shade until the next refresh, so you can still tell what is new.
///
/// Above everything, when people are waiting to follow a private account, the Follow requests
/// row (as on Instagram; the user's call, 2026-11-08): the newest requester's photo with a count
/// bubble, opening the list. There is no Requests tab.
class NotificationsBody extends StatefulWidget {
  const NotificationsBody({
    super.key,
    this.onLiveNotification,
    this.debugItems,
    this.debugRequests,
    this.debugMarkSeen,
  });

  /// Fired when a live `notification:new` arrives (so parent can bump badge).
  final VoidCallback? onLiveNotification;

  /// Rows to show instead of loading them, for tests.
  @visibleForTesting
  final List<NotificationItem>? debugItems;

  /// Follow requests to show instead of loading them, for tests.
  @visibleForTesting
  final List<FollowRequest>? debugRequests;

  /// Stands in for marking Activity seen on the server, for tests.
  @visibleForTesting
  final Future<void> Function(DateTime before)? debugMarkSeen;

  @override
  State<NotificationsBody> createState() => NotificationsBodyState();
}

class NotificationsBodyState extends State<NotificationsBody> {
  final List<NotificationItem> _items = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _nextCursor;
  final _scrollController = ScrollController();

  /// People waiting to follow, newest first (the row at the top).
  List<FollowRequest> _requests = const [];

  /// Event invites and piece requests waiting for an answer (Phase 5, D4): the row under
  /// Follow requests, shown only when there are some.
  List<EventInviteRequest> _eventInvites = const [];
  List<EventPieceRequest> _pieceRequests = const [];

  bool _showOfflineState = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final debug = widget.debugItems;
    if (debug != null) {
      _items.addAll(debug);
      _requests = _newestFirst(widget.debugRequests ?? const []);
      _loading = false;
      _markSeen();
      return;
    }
    ConnectivityService.instance.addReconnectHook(_onReconnected);
    ChatSocketService.instance.onNotificationNew(_onSocketNotification);
    _load();
    _loadRequests();
    _loadEventInvites();
  }

  /// The Event invites row. Quiet: a failure (or an older server) keeps what was there.
  Future<void> _loadEventInvites() async {
    if (widget.debugItems != null) return;
    final service = EventService.instance;
    try {
      final invites = await service.myEventInvites();
      if (mounted) setState(() => _eventInvites = invites);
    } catch (_) {}
    try {
      final requests = await service.myPieceRequests();
      if (mounted) setState(() => _pieceRequests = requests);
    } catch (_) {}
  }

  Future<void> _openEventInvites() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const EventInvitesPage()));
    await _loadEventInvites();
  }

  Widget? _eventInvitesRow() {
    final count = _eventInvites.length + _pieceRequests.length;
    if (count == 0) return null;
    final titles = [
      for (final i in _eventInvites) i.event.title,
      for (final r in _pieceRequests) r.event.title,
    ];
    final others = count - 1;
    final line = others == 0 ? titles.first : '${titles.first} + $others ${others == 1 ? 'other' : 'others'}';
    final cover = _eventInvites.isNotEmpty ? _eventInvites.first.event.coverMediaUrl : _pieceRequests.first.item.mediaUrl;
    return InboxCountRow(
      rowKey: const Key('inbox-event-invites'),
      title: _eventInvites.isEmpty ? 'Piece requests' : 'Event invites',
      line: line,
      imageUrl: cover,
      count: count,
      onTap: _openEventInvites,
    );
  }

  static List<FollowRequest> _newestFirst(List<FollowRequest> requests) =>
      List.of(requests)..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));

  /// The Follow requests row. Quiet: a failure keeps what was there.
  Future<void> _loadRequests() async {
    if (widget.debugItems != null) return;
    try {
      final requests = await SocialService.instance.listFollowRequests();
      if (mounted) setState(() => _requests = _newestFirst(requests));
    } catch (_) {}
  }

  /// The row opens the list; what was approved or declined there is gone on the way back.
  Future<void> _openRequests() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FollowRequestsPage(debugRequests: widget.debugItems != null ? _requests : null),
      ),
    );
    await _loadRequests();
  }

  Future<void> _refresh() => Future.wait([_load(refresh: true), _loadRequests(), _loadEventInvites()]);

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    if (widget.debugItems == null) {
      ConnectivityService.instance.removeReconnectHook(_onReconnected);
      ChatSocketService.instance.offNotificationNew(_onSocketNotification);
    }
    super.dispose();
  }

  void _onSocketNotification(Map<String, dynamic> json) {
    final item = NotificationItem.fromJson(json);
    if (item.isInquiry || item.isChatMessage) return;
    if (!mounted) return;
    // A bundle that grew (another save or follow today) comes again with the same id: the
    // newer copy replaces it at the top.
    setState(() {
      _items.removeWhere((n) => n.id == item.id);
      _items.insert(0, item);
    });
    widget.onLiveNotification?.call();
    NotificationService.instance.invalidateUnreadCache();
  }

  Future<void> _onReconnected() => _load(refresh: true);

  Future<void> _load({bool append = false, bool refresh = false}) async {
    if (append && (_nextCursor == null || _nextCursor!.isEmpty)) return;
    setState(() {
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
    });
    try {
      final page = append
          ? await NotificationService.instance.list(cursor: _nextCursor)
          : await NotificationService.instance.listCached(forceRefresh: refresh);
      if (!mounted) return;
      // Chat DMs (`message` / legacy `inquiry`) surface as phone push + the Messages tab
      // count — not in Activity.
      final items = page.items.where((n) => !n.isInquiry && !n.isChatMessage);
      setState(() {
        if (append) {
          _items.addAll(items);
        } else {
          _items
            ..clear()
            ..addAll(items);
        }
        _nextCursor = page.nextCursor;
        _loading = false;
        _loadingMore = false;
        _showOfflineState = _items.isEmpty && !ConnectivityService.instance.isOnline;
      });
      if (!append) _markSeen();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (!append) _items.clear();
        _loading = false;
        _loadingMore = false;
        _showOfflineState = _items.isEmpty && !ConnectivityService.instance.isOnline;
      });
    }
  }

  /// Instagram's way: what is on screen counts as seen once Activity shows it. The server marks
  /// it read (up to the newest row, so one that lands meanwhile stays unread) and the inbox
  /// badge clears, but the rows keep their shade until the next refresh.
  void _markSeen() {
    // Rows given by a test reach the server only through its stand-in.
    if (widget.debugItems != null && widget.debugMarkSeen == null) return;
    final unread = _items.where((n) => !n.read);
    if (unread.isEmpty) return;
    final newest = unread.map((n) => n.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
    final mark = widget.debugMarkSeen ?? (before) => NotificationService.instance.markAllRead(before: before);
    mark(newest).catchError((_) {
      // Next time, then.
    });
  }

  void _onScroll() {
    if (_loadingMore) return;
    if (_nextCursor == null || _nextCursor!.isEmpty) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      _load(append: true);
    }
  }

  Future<void> _onTap(NotificationItem item) async {
    if (!item.read) {
      setState(() {
        final index = _items.indexWhere((n) => n.id == item.id);
        if (index != -1) _items[index] = item.copyWith(read: true);
      });
      NotificationService.instance.markRead(item.id).catchError((_) {
        // Keep the optimistic read state even if the request fails.
      });
    }
    await openNotificationTarget(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    if (_showOfflineState) {
      return OfflineState(onRetry: () => _load(refresh: true));
    }
    if (_loading && _items.isEmpty) {
      return const FlatListRowSkeleton();
    }
    final followRow = _requests.isEmpty
        ? null
        : FollowRequestsRow(requests: _requests, onTap: _openRequests);
    final invitesRow = _eventInvitesRow();
    final requestsRow = followRow == null && invitesRow == null
        ? null
        : Column(mainAxisSize: MainAxisSize.min, children: [?invitesRow, ?followRow]);
    if (_items.isEmpty) {
      // `NotifEmptyActivity`: usually a brand-new account. Explore art opens Explore. Follow
      // requests still sit at the top.
      return RefreshIndicator(
        color: c.textPrimary,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(top: requestsRow == null ? 200 : 0, bottom: 40),
          children: [
            if (requestsRow != null) ...[
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: requestsRow),
              const SizedBox(height: 160),
            ],
            StudioEmptyState(
              title: 'Nothing here yet',
              message: 'Follow artists and save pieces. News about them shows up here.',
              actionLabel: 'Explore art',
              onAction: () => MainNavService.instance.goExplore(),
            ),
          ],
        ),
      );
    }

    final now = appNow();
    final groups = <String, List<NotificationItem>>{
      'Today': [],
      'This week': [],
      'Earlier': [],
    };
    for (final item in _items) {
      groups[activityGroup(item.createdAt, now)]!.add(item);
    }

    return RefreshIndicator(
      color: c.textPrimary,
      onRefresh: _refresh,
      child: ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        // Rows run edge to edge so an unread one's shade does; everything else sits 20 in.
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (requestsRow != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: requestsRow),
          for (final entry in groups.entries)
            if (entry.value.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 2),
                child: Text(
                  entry.key.toUpperCase(),
                  style: StudioType.mono(
                    11,
                    weight: StudioType.medium,
                    color: c.textTertiary,
                  ).copyWith(letterSpacing: 0.5),
                ),
              ),
              for (final item in entry.value)
                ActivityRow(item: item, now: now, onTap: () => _onTap(item)),
            ],
          if (_loadingMore)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: c.textSecondary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Today (same calendar day), This week (the last 7 days) or Earlier.
String activityGroup(DateTime at, DateTime now) {
  final local = at.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  if (!local.isBefore(today)) return 'Today';
  if (now.difference(local) < const Duration(days: 7)) return 'This week';
  return 'Earlier';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "now", "12m", "4h" today; the weekday this week; "Oct 12" before that.
String activityTime(DateTime at, DateTime now) {
  final local = at.toLocal();
  switch (activityGroup(at, now)) {
    case 'Today':
      final diff = now.difference(local);
      if (diff.inMinutes < 1) return 'now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m';
      return '${diff.inHours}h';
    case 'This week':
      return _weekdays[local.weekday - 1];
    default:
      return '${_months[local.month - 1]} ${local.day}';
  }
}

/// How a notification looks in the app (`NotifCatalog` "How it looks inside the app").
enum _Lead { piece, person, people }

class _Look {
  const _Look({required this.lead, this.status, this.trailingPiece = false});

  final _Lead lead;
  final String? status;
  final bool trailingPiece;
}

_Look _lookFor(NotificationItem n) {
  switch (n.type) {
    case 'follow':
      return _Look(lead: n.count > 1 ? _Lead.people : _Lead.person);
    case 'follow_request':
      return const _Look(lead: _Lead.person);
    case 'like':
    case 'save':
    case 'comment':
      // A bundle leads with its faces and, as on the board, has no picture on the right.
      return _Look(
        lead: n.count > 1 ? _Lead.people : _Lead.person,
        trailingPiece: n.targetId != null && n.count <= 1,
      );
    case 'outbid':
    case 'bid_hold_expired':
      return const _Look(lead: _Lead.piece, status: 'Outbid');
    case 'auction_ending_soon':
    case 'ending_soon':
      return const _Look(lead: _Lead.piece, status: 'Ending soon');
    case 'now_listed':
    case 'saved_piece_listed':
      return const _Look(lead: _Lead.piece, status: 'Now listed');
    // A piece you saved: a new price, or going to auction (BACKEND_CHANGES B12).
    case 'saved_piece_price':
    case 'saved_piece_auction':
      return const _Look(lead: _Lead.piece);
    // An artist you follow posted (B12): their face, the newest work on the right.
    case 'followed_artist_post':
      return _Look(lead: _Lead.person, trailingPiece: n.targetId != null);
    default:
      // Purchases, orders and auctions are about a piece; anything else about a person.
      final pieceLed = n.targetType == 'piece' || n.targetType == 'order';
      return _Look(lead: pieceLed ? _Lead.piece : _Lead.person);
  }
}

/// The line, as spans: names and titles are the bold parts.
List<(String, bool)> activityLine(NotificationItem n) {
  final name = n.actorDisplayName;
  final scene = n.targetType == 'post';
  final what = scene ? 'Scene' : 'piece';
  // On a Scene, `pieceTitle` is its linked piece's (BACKEND_CHANGES B6), not the Scene's name.
  final title = scene ? null : n.payload['pieceTitle'] as String?;
  switch (n.type) {
    case 'follow':
      if (n.payload['accepted'] == true) return [(name, true), (' accepted your follow request.', false)];
      // Bundled (B7): "Cedric Okafor and 4 others followed you."
      final others = n.count - 1;
      return others > 0
          ? [(name, true), (' and $others ${others == 1 ? 'other' : 'others'} followed you.', false)]
          : [(name, true), (' followed you.', false)];
    case 'follow_request':
      return [(name, true), (' asked to follow you.', false)];
    case 'like':
    case 'save':
      final verb = n.type == 'like' ? 'liked' : 'saved';
      // Bundled saves (B7) lead with how many: "12 people saved your piece Portrait Dream."
      final who = n.count > 1 ? '${n.count} people' : name;
      // The title comes with the notification (BACKEND_CHANGES B6).
      return title == null
          ? [(who, true), (' $verb your $what.', false)]
          : [(who, true), (' $verb your $what ', false), (title, true), ('.', false)];
    case 'comment':
      final preview = (n.payload['commentPreview'] as String?)?.trim();
      return preview == null || preview.isEmpty
          ? [(name, true), (' commented on your $what.', false)]
          : [(name, true), (' commented: “$preview”', false)];
    case 'saved_piece_listed':
    case 'saved_piece_price':
    case 'saved_piece_auction':
      return savedPieceLine(n) ?? _messageLine(n);
    case 'followed_artist_post':
      // "Amara Osei posted 3 new pieces." (`NotifActivity`)
      final pieces = (n.payload['pieces'] as num?)?.toInt() ?? 0;
      final scenes = (n.payload['scenes'] as num?)?.toInt() ?? 0;
      if (pieces + scenes == 0) return _messageLine(n);
      String count(int c, String noun) => c == 1 ? 'a new $noun' : '$c new ${noun}s';
      final what = [if (pieces > 0) count(pieces, 'piece'), if (scenes > 0) count(scenes, 'Scene')];
      return [(name, true), (' posted ${what.join(' and ')}.', false)];
    // The seller's copy is `sale` (BACKEND_CHANGES B14); older ones were `purchase` with a total.
    case 'sale':
      return title == null
          ? [(name, true), (' collected a piece of yours.', false)]
          : [(name, true), (' collected ', false), (title, true), ('.', false)];
    case 'purchase':
      if (n.payload.containsKey('totalCents')) {
        return title == null
            ? [(name, true), (' collected a piece of yours.', false)]
            : [(name, true), (' collected ', false), (title, true), ('.', false)];
      }
      return title == null
          ? [('Your order is confirmed.', false)]
          : [('Your order ', false), (title, true), (' is confirmed.', false)];
    // "Someone bid $1,200 on Tide. Bid $1,300 to take it back." (`NotifActivity`, B61): never
    // who, bidders don't see each other.
    case 'outbid':
      final amount = (n.payload['amountCents'] as num?)?.toInt();
      final next = (n.payload['minNextBidCents'] as num?)?.toInt();
      if (title == null || amount == null) return _messageLine(n);
      return [
        ('Someone bid ${formatMoney(amount)} on ', false),
        (title, true),
        (next == null ? '.' : '. Bid ${formatMoney(next)} to take it back.', false),
      ];
    // "Tide closes in 1 hour. You're the top bidder at $1,200." (B61)
    case 'auction_ending_soon':
      return _ledBy(title, n) ?? _messageLine(n);
    // The buyer's: "Your order Tide has shipped." The server knows no arrival date to add.
    case 'order_shipped':
      if (n.payload['side'] == 'seller' || title == null) return _messageLine(n);
      return [('Your order ', false), (title, true), (' has shipped.', false)];
    // "Night Market is tomorrow at 7 PM at Cedars Union. Your ticket is in Events."
    case 'event_reminder':
      final line = _ledBy(n.payload['eventTitle'] as String?, n);
      return line == null ? _messageLine(n) : [...line, (' Your ticket is in Events.', false)];
    default:
      return _messageLine(n);
  }
}

/// The server's message with [lead] (a title it starts with) in bold; null when it doesn't.
List<(String, bool)>? _ledBy(String? lead, NotificationItem n) {
  final text = n.message?.trim();
  final title = lead?.trim();
  if (text == null || title == null || title.isEmpty || !text.startsWith(title)) return null;
  return [(title, true), (text.substring(title.length), false)];
}

List<(String, bool)> _messageLine(NotificationItem n) {
  final text = n.message?.trim();
  return [(text == null || text.isEmpty ? 'You have a new update.' : text, false)];
}

/// A piece you saved (BACKEND_CHANGES B12), its title bold: "Paper Planes III, which you saved,
/// is now available for $950." Null without a title or price, to fall back on the message.
List<(String, bool)>? savedPieceLine(NotificationItem n) {
  final title = (n.payload['pieceTitle'] as String?)?.trim();
  final price = (n.payload['priceCents'] as num?)?.toInt();
  if (title == null || title.isEmpty || price == null) return null;
  final String rest;
  switch (n.type) {
    case 'saved_piece_listed':
      rest = 'is now available for ${formatMoney(price)}.';
    case 'saved_piece_price':
      final was = (n.payload['wasPriceCents'] as num?)?.toInt();
      rest = was == null || was == price
          ? 'is now ${formatMoney(price)}.'
          : 'is now ${formatMoney(price)} (was ${formatMoney(was)}).';
    default:
      rest = n.payload['biddingOpen'] == true
          ? 'is up for auction. Bidding starts at ${formatMoney(price)}.'
          : 'is going to auction. Bidding starts at ${formatMoney(price)}.';
  }
  return [(title, true), (', which you saved, $rest', false)];
}

/// Opens what a notification is about: the piece or Scene, the person, or the order (as the
/// artist for a seller notice). Event reminders have nowhere to go yet (no events in the app).
/// Notifications that open an auction result (`BidWon`, `BidLost`, `BidReserveNotMet`,
/// `BidPaymentFailed`, `BidSecondChance`) instead of the piece.
const kAuctionOutcomeTypes = {
  'auction_won',
  'auction_lost',
  'auction_no_sale',
  'auction_payment_failed',
  // A second-chance offer (FRONTEND_HANDOFF 7a.4): its page while it stands, else the piece.
  'auction_second_chance',
};

/// Whether an order notification is the seller's, to open My sales rather than My orders: a
/// `sale`, or a shipping update with `side` seller (BACKEND_CHANGES B14); older ones by their
/// total or wording.
bool isSellerOrderNotice(NotificationItem n) =>
    n.type == 'sale' ||
    n.payload['side'] == 'seller' ||
    n.payload.containsKey('totalCents') ||
    (n.message ?? '').contains('your sale') ||
    n.payload.containsKey('reason');

/// Where an Activity row goes, as Instagram routes them: a follow opens the person (several
/// new followers, your followers list); a follow request, Follow requests; a like or save, the
/// piece or Scene; a comment, the piece or Scene with its comments open; an order, an event or
/// a series, that page. Push taps go the same way ([AppDestination.fromTarget]).
AppDestination notificationDestination(NotificationItem n, {String? myUsername}) {
  final me = myUsername ?? AuthSession.instance.user?.username;
  if (n.type == 'follow' && n.count > 1 && n.payload['accepted'] != true && me != null && me.isNotEmpty) {
    return AppDestination(AppDestinationType.followers, me);
  }
  final destination = AppDestination.fromTarget(
    n.targetType,
    n.targetId,
    actorUsername: n.actorUsername,
    asSeller: isSellerOrderNotice(n),
    type: n.type,
    quoteId: n.payload['quoteId'] as String?,
  );
  if (!destination.isKnown && n.type == 'follow') {
    return AppDestination.fromTarget('user', null, actorUsername: n.actorUsername);
  }
  return destination;
}

Future<void> openNotificationTarget(BuildContext context, NotificationItem n) async {
  try {
    // An order notice without an order: the list, as its side sees it.
    if (n.targetType == 'order' && (n.targetId ?? '').isEmpty) {
      await Navigator.of(context).pushNamed(isSellerOrderNotice(n) ? '/sales' : '/orders');
      return;
    }
    final destination = notificationDestination(n);
    if (destination.isKnown) await openDestination(context, destination);
  } catch (_) {
    // The piece or Scene may be gone; the row stays read.
  }
}

/// Resolves the picture for a row's piece: the piece itself, a Scene's media, or an order's
/// first piece. Cached for the session; null when there is none.
abstract final class ActivityThumbs {
  static final Map<String, Future<String?>> _cache = {};

  static Future<String?> forItem(NotificationItem n) {
    // Sent with the notification (BACKEND_CHANGES B6). A Scene's row shows the Scene, not the
    // piece linked to it.
    final given = (n.targetType == 'post'
        ? n.payload['postImageUrl']
        : n.payload['pieceImageUrl'] ?? n.payload['postImageUrl']) as String?;
    if (given != null && given.isNotEmpty) return Future.value(given);
    final id = n.targetId;
    final type = n.targetType;
    if (id == null || type == null) return Future.value(null);
    return _cache.putIfAbsent('$type:$id', () => _resolve(type, id));
  }

  static Future<String?> _resolve(String type, String id) async {
    try {
      switch (type) {
        case 'piece':
          return (await PieceService.instance.getByIdCached(id)).mediaUrl;
        case 'post':
          final post = await PostService.instance.getById(id);
          return post.thumbnailUrl ?? post.mediaUrl;
        case 'order':
          final order = await OrderService.instance.getOrder(id);
          if (order.items.isEmpty) return null;
          return (await PieceService.instance.getByIdCached(order.items.first.pieceId)).mediaUrl;
      }
    } catch (_) {}
    return null;
  }
}

/// One Activity row: 12 vertical padding, 12 gap, 1 px Line under, 20 in from the edges.
/// Unread, the whole width sits on Surface.
class ActivityRow extends StatelessWidget {
  const ActivityRow({super.key, required this.item, required this.now, required this.onTap});

  final NotificationItem item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final look = _lookFor(item);
    final unread = !item.read;
    final base = StudioType.body14(
      height: 1.4,
      weight: unread ? StudioType.medium : StudioType.regular,
      color: unread ? c.textPrimary : c.textSecondary,
    );
    final bold = TextStyle(fontWeight: StudioType.medium, color: c.textPrimary);
    final status = look.status;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ColoredBox(
          key: unread ? const ValueKey('activity-unread') : null,
          color: unread ? c.surface : Colors.transparent,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 20),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            ),
            child: Row(
              children: [
                if (look.lead == _Lead.piece)
                  _PieceThumb(item: item, width: 40, height: 53)
                else if (look.lead == _Lead.people)
                  _AvatarStack(item: item)
                else
                  StudioAvatar(url: item.actorAvatarUrl, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (status != null) ...[
                        Text(
                          status,
                          style: StudioType.caption12(
                            color: status == 'Now listed' ? c.positive : c.alert,
                          ).copyWith(fontWeight: StudioType.medium),
                        ),
                        const SizedBox(height: 3),
                      ],
                      Text.rich(
                        TextSpan(
                          children: [
                            for (final (text, strong) in activityLine(item))
                              TextSpan(text: text, style: strong ? bold : null),
                          ],
                        ),
                        style: base,
                      ),
                      const SizedBox(height: 3),
                      Text(activityTime(item.createdAt, now), style: StudioType.mono11(color: c.textTertiary)),
                    ],
                  ),
                ),
                if (look.trailingPiece) ...[const SizedBox(width: 12), _PieceThumb(item: item, width: 34, height: 45)],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The row's piece, radius 6, Surface until (or unless) its picture is known.
/// A bundle's lead (`NotifActivity` "12 people saved…"): up to three 28 photos with a 2 px
/// page-colored edge, each 12 to the right of the last, the middle one 12 lower, in 48 × 40.
class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.item});

  final NotificationItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final actors = item.bundleActors;
    final urls = actors.isEmpty ? [item.actorAvatarUrl] : [for (final a in actors.take(3)) a.avatarUrl];
    return SizedBox(
      width: 48,
      height: 40,
      child: Stack(
        children: [
          for (var i = 0; i < urls.length; i++)
            Positioned(
              left: 12.0 * i,
              top: i.isOdd ? 12 : 0,
              child: StudioAvatar(
                url: urls[i],
                size: 28,
                ringWidth: 2,
                ringColor: c.background,
                ringInside: true,
              ),
            ),
        ],
      ),
    );
  }
}

class _PieceThumb extends StatelessWidget {
  const _PieceThumb({required this.item, required this.width, required this.height});

  final NotificationItem item;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: width,
        height: height,
        child: FutureBuilder<String?>(
          future: ActivityThumbs.forItem(item),
          builder: (context, snap) {
            final url = snap.data;
            if (url == null || url.isEmpty) return ColoredBox(color: c.surface);
            return FeedPicsumImage(url: url);
          },
        ),
      ),
    );
  }
}
