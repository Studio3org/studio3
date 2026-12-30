import 'dart:async';

import 'package:flutter/material.dart';

import '../models/feed_preview_item.dart';
import '../screens/inbox_page.dart' show InboxTab;
import '../screens/event_detail_page.dart';
import '../screens/order_detail_page.dart';
import '../screens/reels_page.dart';
import '../screens/seller/seller_setup_flow.dart';
import '../models/feed_item.dart';
import '../screens/series_view_page.dart';
import '../screens/auction_flow.dart' show openAuctionOutcome;
import '../screens/conversation_thread_page.dart';
import '../screens/follow_list_page.dart';
import '../screens/follow_requests_page.dart';
import '../services/auth_session.dart';
import '../services/chat_service.dart';
import '../widgets/inbox/notifications_body.dart' show kAuctionOutcomeTypes;
import '../services/piece_service.dart';
import '../services/post_service.dart';
import '../widgets/piece_detail/piece_comment_sheet.dart';
import '../widgets/piece_detail/shipping_quote_ready.dart';
import 'explore_detail_route.dart';
import 'piece_page_route.dart';
import 'profile_navigation.dart';
import 'reels_route.dart';

/// Where a tap should land, whatever produced it.
///
/// Three things can ask to open something in this app, and before this they each did it
/// their own way — or, in two cases, not at all:
///
/// * a **deep link** (`https://host/piece/:id`, `studio3://piece/:id`), which parses a URI;
/// * a **push notification**, which carries `targetType` / `targetId` in its data payload;
/// * a row in the **in-app notification list**, which has the same two fields already loaded.
///
/// They share a resolver so a destination added for one is reachable from all three. The QR
/// codes in the event flow arrive as deep links and land here too, which is the reason this
/// is keyed on a type and an id rather than on a URL: a notification has no URL to give.
enum AppDestinationType {
  piece,
  scene,
  series,
  order,
  event,
  profile,
  conversation,
  payoutSetup,
  activity,

  /// Follow requests (Instagram's: a request opens the list to approve it, not the person).
  followRequests,

  /// The followers of [AppDestination.id] (a username): a bundled "… and 4 others followed you".
  followers,
  unknown,
}

class AppDestination {
  const AppDestination(this.type, [this.id, this.asSeller = false]);

  final AppDestinationType type;
  final String? id;

  /// An order opened as its artist (a `sale` push, or one with `side` seller), so Order
  /// details shows the artist's actions rather than the buyer's.
  final bool asSeller;

  bool get isKnown => type != AppDestinationType.unknown && (id != null || !_needsId);

  bool get _needsId =>
      type != AppDestinationType.payoutSetup &&
      type != AppDestinationType.activity &&
      type != AppDestinationType.followRequests;

  /// `shipping_quote_ready` (FRONTEND_HANDOFF 8.3): the quote to reopen checkout on; the piece
  /// is [id]. Null for everything else.
  String? get quoteId => null;

  /// An auction result push (`auction_won`, `auction_payment_failed`, …): opens the result
  /// screen, as the inbox row does, rather than the bare piece. Null for everything else.
  String? get auctionOutcomeType => null;

  /// A comment on a piece or Scene: open it with the comments over it, as Instagram does.
  bool get openComments => false;

  /// From a notification's `targetType` / `targetId`, as the server sends them.
  ///
  /// [actorUsername] exists because a `user` target is the one case where `targetId` is not
  /// routable: the server sends a UUID, while the profile screen is addressed by username.
  /// The actor of a follow notification *is* the profile worth opening, and the actor block
  /// carries their username — so that is what a user target resolves to, and without it the
  /// tap stays inert rather than opening the wrong person.
  ///
  /// `inquiry` deliberately resolves to nothing: inquiries were deferred to v2 and the
  /// blueprint is unregistered, so routing to a screen that cannot load would be worse than
  /// doing nothing.
  factory AppDestination.fromTarget(
    String? targetType,
    String? targetId, {
    String? actorUsername,
    bool asSeller = false,
    String? type,
    String? quoteId,
  }) {
    if (type == 'shipping_quote_ready' &&
        targetType == 'piece' &&
        (targetId ?? '').isNotEmpty &&
        (quoteId ?? '').isNotEmpty) {
      return ShippingQuoteDestination(targetId!, quoteId!);
    }
    if (type != null && kAuctionOutcomeTypes.contains(type) && targetType == 'piece' && (targetId ?? '').isNotEmpty) {
      return AuctionOutcomeDestination(targetId!, type);
    }
    if (type == 'follow_request') return const AppDestination(AppDestinationType.followRequests);
    if (type == 'comment' && (targetId ?? '').isNotEmpty) {
      if (targetType == 'piece') return CommentsDestination(AppDestinationType.piece, targetId!);
      if (targetType == 'post' || targetType == 'scene')
        return CommentsDestination(AppDestinationType.scene, targetId!);
    }
    if (targetType == 'user') {
      final handle = actorUsername?.trim();
      if (handle == null || handle.isEmpty) {
        return const AppDestination(AppDestinationType.unknown);
      }
      return AppDestination(AppDestinationType.profile, handle);
    }
    if (targetId == null || targetId.isEmpty) {
      return const AppDestination(AppDestinationType.unknown);
    }
    switch (targetType) {
      case 'piece':
        return AppDestination(AppDestinationType.piece, targetId);
      // A Scene: its share link is /share/post/<id> (BACKEND_CHANGES B33), and a
      // notification about one names it `post`.
      case 'post':
      case 'scene':
        return AppDestination(AppDestinationType.scene, targetId);
      case 'series':
        return AppDestination(AppDestinationType.series, targetId);
      case 'order':
        return AppDestination(AppDestinationType.order, targetId, asSeller);
      case 'event':
        return AppDestination(AppDestinationType.event, targetId);
      default:
        return const AppDestination(AppDestinationType.unknown);
    }
  }

  /// From an incoming link's already-normalized path segments.
  ///
  /// Both URI shapes reduce to the same list before they get here: `https://host/piece/abc`
  /// yields `["piece", "abc"]` from [Uri.pathSegments], while `studio3://piece/abc` puts
  /// `piece` in [Uri.host] and leaves only `["abc"]` behind.
  factory AppDestination.fromSegments(List<String> segments) {
    if (segments.length >= 2 && segments[0] == 'connect') {
      final action = segments[1];
      if (action == 'return' || action == 'refresh') {
        return const AppDestination(AppDestinationType.payoutSetup);
      }
    }
    if (segments.length < 2 || segments[1].isEmpty) {
      return const AppDestination(AppDestinationType.unknown);
    }
    // A link to a profile addresses it by username, which is what the route wants — so it is
    // passed as the actor rather than as an id.
    if (segments[0] == 'profile' || segments[0] == 'u') {
      return AppDestination.fromTarget('user', null, actorUsername: segments[1]);
    }
    return AppDestination.fromTarget(segments[0], segments[1]);
  }
}

/// A piece whose hand-priced shipping quote is ready: the piece, then checkout on the quote.
class ShippingQuoteDestination extends AppDestination {
  const ShippingQuoteDestination(String pieceId, this._quoteId) : super(AppDestinationType.piece, pieceId);

  final String _quoteId;

  @override
  String get quoteId => _quoteId;
}

/// A comment notification: the piece or Scene, then its comments.
class CommentsDestination extends AppDestination {
  const CommentsDestination(super.type, String super.id);

  @override
  bool get openComments => true;
}

class AuctionOutcomeDestination extends AppDestination {
  const AuctionOutcomeDestination(String pieceId, this._type) : super(AppDestinationType.piece, pieceId);

  final String _type;

  @override
  String? get auctionOutcomeType => _type;
}

/// Navigate to [destination]. Safe to call with anything — an unknown target does nothing.
///
/// Never throws. A tap arriving from a push may reference a piece that has since been
/// delisted or an order the viewer can no longer see, and the correct behaviour there is to
/// leave them where they are rather than to crash the app they just opened.
Future<void> openDestination(BuildContext context, AppDestination destination) async {
  switch (destination.type) {
    case AppDestinationType.piece when destination.quoteId != null:
      await openShippingQuoteReady(context, pieceId: destination.id!, quoteId: destination.quoteId!);
    case AppDestinationType.piece when destination.auctionOutcomeType != null:
      await openAuctionOutcome(context, pieceId: destination.id!, type: destination.auctionOutcomeType!);
    case AppDestinationType.piece:
      await _openPiece(context, destination.id!, comments: destination.openComments);
    case AppDestinationType.scene:
      await _openScene(context, destination.id!, comments: destination.openComments);
    case AppDestinationType.series:
      Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => SeriesViewPage(seriesId: destination.id!)));
    case AppDestinationType.order:
      Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => OrderDetailPage(orderId: destination.id!, isSeller: destination.asSeller)));
    case AppDestinationType.event:
      await _openEvent(context, destination.id!);
    case AppDestinationType.profile:
      openUserProfile(context, destination.id!);
    case AppDestinationType.conversation:
      await _openConversation(context, destination.id!);
    case AppDestinationType.payoutSetup:
      // Stripe's return link: back into seller setup (or the open one checks again).
      if (AuthSession.instance.sellerEnabled) {
        SellerSetupPage.resume(context);
      }
    case AppDestinationType.activity:
      // The daily saves-and-follows summary (BACKEND_CHANGES B7): the Activity list.
      Navigator.pushNamed(context, '/inbox', arguments: InboxTab.notifications);
    case AppDestinationType.followRequests:
      await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => const FollowRequestsPage()));
    case AppDestinationType.followers:
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => FollowListPage(username: destination.id!)),
      );
    case AppDestinationType.unknown:
      break;
  }
}

Future<void> _openPiece(BuildContext context, String id, {bool comments = false}) async {
  try {
    final piece = await PieceService.instance.getById(id);
    if (!context.mounted) return;
    final preview = FeedPreviewItem.fromPieceSummary(piece);
    if (!comments) return await openPieceDetailPreview(context, preview);
    await _pushWithComments(
      context,
      PiecePageRoute<void>(page: pieceDetailPageFor(preview)),
      contentId: id,
      isScene: false,
      commentCount: piece.commentCount,
      artistUsername: piece.authorUsername,
    );
  } catch (_) {
    // Deleted, delisted, or unreachable. Ignore rather than crash navigation from a stale
    // link or a notification about a piece that has since gone.
  }
}

Future<void> _openScene(BuildContext context, String id, {bool comments = false}) async {
  try {
    final post = await PostService.instance.getById(id);
    if (!context.mounted) return;
    if (!comments) return await openScenes(context, FeedItem.post(post));
    // Just this Scene, as Instagram opens the one post a comment is on.
    await _pushWithComments(
      context,
      MaterialPageRoute<void>(builder: (_) => ReelsPage(initialIndex: 0, initialItems: [FeedItem.post(post)])),
      contentId: id,
      isScene: true,
      commentCount: post.commentCount,
      artistUsername: post.authorUsername,
      commentsOff: post.commentsOff,
    );
  } catch (_) {
    // Deleted or unreachable: stay put, as for a piece.
  }
}

/// Pushes [route] and, once it has slid in, the comments sheet over it (a comment
/// notification). Done when the page is closed.
Future<void> _pushWithComments(
  BuildContext context,
  ModalRoute<void> route, {
  required String contentId,
  required bool isScene,
  int? commentCount,
  String? artistUsername,
  bool commentsOff = false,
}) async {
  final closed = Navigator.of(context).push(route);
  await _shown(route);
  final over = route.subtreeContext;
  if (route.isCurrent && over != null && over.mounted) {
    unawaited(
      PieceCommentSheet.show(
        over,
        contentId: contentId,
        isScene: isScene,
        commentCount: commentCount,
        artistUsername: artistUsername,
        commentsOff: commentsOff,
        overMedia: isScene,
      ),
    );
  }
  await closed;
}

/// When [route]'s entrance animation has finished (or it was taken away first).
Future<void> _shown(ModalRoute<void> route) {
  final animation = route.animation;
  if (animation == null || animation.status == AnimationStatus.completed) return Future.value();
  final done = Completer<void>();
  void listen(AnimationStatus status) {
    if (status == AnimationStatus.completed || status == AnimationStatus.dismissed) {
      animation.removeStatusListener(listen);
      if (!done.isCompleted) done.complete();
    }
  }

  animation.addStatusListener(listen);
  return done.future;
}

/// A chat push carries only the conversation id: load the thread for the other person's
/// name and photo, then open it. If that fails, the Messages tab.
Future<void> _openConversation(BuildContext context, String id) async {
  try {
    final thread = await ChatService.instance.getThread(id);
    if (!context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ConversationThreadPage(
          conversationId: thread.id,
          otherPartyId: thread.otherPartyId,
          otherPartyUsername: thread.otherPartyUsername ?? '',
          otherPartyName: thread.otherPartyName ?? '',
          otherPartyAvatarUrl: thread.otherPartyAvatarUrl,
          initialStatus: thread.status,
        ),
      ),
    );
  } catch (_) {
    if (context.mounted) Navigator.pushNamed(context, '/inbox', arguments: InboxTab.chats);
  }
}

/// The page opens at once and loads the event itself (one request). It used to be fetched
/// here first, with nothing on screen, then again by the page; and a network error did
/// nothing at all. A removed event (`event_cancelled` "removed by its host") or one no longer
/// shared says so on the page.
Future<void> _openEvent(BuildContext context, String id) => openEventById(context, id);
