import 'feed_item.dart';
import 'studio_event.dart';

/// An event in the home feed and the post it follows (the server puts one after every fifth
/// post, never first; 28 Dec 2026). Anchored to that post, not to a row number, so the event
/// stays with it when a video Scene is left out of All or an artist is blocked.
class FeedEventAnchor {
  const FeedEventAnchor({required this.afterItemId, required this.event});

  /// The id of the post (piece or Scene) the event comes after.
  final String afterItemId;
  final StudioEvent event;
}

/// Cursor-paginated feed response from `/api/feed/*`.
class FeedPage {
  const FeedPage({
    required this.items,
    this.nextCursor,
    this.refreshCursor,
    this.stub = false,
    this.events = const [],
    this.upcomingShows = const [],
  });

  final List<FeedItem> items;
  final String? nextCursor;

  /// Reloads this feed's first page in the same order (a ranked feed, BACKEND_CHANGES B57):
  /// for coming back from a piece, where a new order would move what was just looked at.
  /// Null from a server without it.
  final String? refreshCursor;

  /// The events on this page (`{"type": "event"}` items, BACKEND_CHANGES B27/B57), each after
  /// its post. Kept out of [items].
  final List<FeedEventAnchor> events;

  /// The first event on the page, if any.
  StudioEvent? get event => events.isEmpty ? null : events.first.event;

  /// Explore's Upcoming shows (B27): soonest first, each with the pieces on its bill as its
  /// [StudioEvent.lineup]. First page of the whole Explore grid only.
  final List<StudioEvent> upcomingShows;

  /// True when `/api/feed/for-you` is still an explore clone (not personalized).
  final bool stub;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}
