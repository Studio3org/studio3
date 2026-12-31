import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../models/feed_item.dart';
import '../models/feed_page.dart';
import '../models/feed_preview_item.dart' show FeedAvailabilityFilter;
import '../models/studio_event.dart';
import '../theme/studio_colors.dart';
import '../theme/studio_metrics.dart';
import '../theme/studio_type.dart';
import '../utils/explore_detail_route.dart';
import '../utils/feed_paging.dart';
import '../widgets/feed_load_more_failed.dart';
import '../widgets/feed_skeleton.dart';
import '../widgets/home_feed/home_feed_widgets.dart';
import '../widgets/offline_state.dart';
import '../widgets/studio/studio_empty_state.dart';
import '../services/blocked_authors_store.dart';
import '../services/connectivity_service.dart';
import '../services/feed_service.dart';
import '../services/event_service.dart';
import '../utils/profile_navigation.dart';
import '../widgets/home_feed/feed_event_card.dart';
import 'event_detail_page.dart';
import '../utils/scrolls_to_top_on_double_tap.dart';
import 'reels_page.dart' show routeObserver;

/// Owns the "For You" feed's data/pagination — shared by both the "All" and
/// "Available" tabs of [HomePage] so they read from one fetch instead of
/// each maintaining their own.
class HomeFeedStore extends ChangeNotifier {
  final List<FeedItem> apiItems = [];
  bool loading = true;
  bool loadingMore = false;
  String? nextCursor;
  bool showOfflineState = false;

  /// The first page failed while online and there is nothing to show: Try again.
  bool failed = false;

  /// The last page after the first failed. The feed shows Try again and asks once more on
  /// the next scroll (never in a loop on its own, so a server error doesn't become a flood).
  bool appendFailed = false;

  /// Pages of All loaded since the last full refresh. Past the first, a fresh page 1 is
  /// merged in place instead of replacing the list (testing fix #5).
  int _pages = 0;

  bool _initialized = false;

  /// Every event the server put in the feed (B27; every upcoming one since B57), each after
  /// its post, in the pages loaded.
  final List<FeedEventAnchor> feedEvents = [];

  /// The first of them, if any.
  StudioEvent? get feedEvent => feedEvents.isEmpty ? null : feedEvents.first.event;

  /// Reloads the first page in the same order (B57): back from a piece, so what was just
  /// looked at doesn't move. Null from a server without it.
  String? refreshCursor;

  void _takeFirstPage(FeedPage page) {
    apiItems
      ..clear()
      ..addAll(page.items);
    feedEvents
      ..clear()
      ..addAll(page.events);
    nextCursor = page.nextCursor;
    refreshCursor = page.refreshCursor;
    _pages = 1;
  }

  /// A later page: its posts and events, leaving out any already shown (a ranked page can
  /// repeat a post after a refresh merged a new first page in).
  void _appendPage(FeedPage page) {
    final shown = {for (final item in apiItems) '${item.type.name}:${item.id}'};
    apiItems.addAll(page.items.where((item) => shown.add('${item.type.name}:${item.id}')));
    final events = {for (final e in feedEvents) e.event.id};
    feedEvents.addAll(page.events.where((e) => events.add(e.event.id)));
  }

  // --- Available (BACKEND_CHANGES B29): its own pages from the server's filter --------------

  /// Pages from `?available=1`, once the Available tab has been opened.
  final List<FeedItem> availableApi = [];
  String? availableCursor;
  bool availableStarted = false;
  bool availableLoading = false;
  bool availableLoadingMore = false;
  bool availableFailed = false;
  bool availableAppendFailed = false;

  static bool _collectable(FeedItem item) => item.isAvailableListing || item.isAuctionLive;

  /// What can be collected now: available, or in a live auction. Not `isForSale`, which the
  /// server leaves on after a piece is collected. From the server's filter once Available has
  /// loaded; before that (and to decide whether to offer the tab), from All's pages. Filtered
  /// here as well, so a server without the filter still shows only these.
  List<FeedItem> get availableItems =>
      (availableStarted ? availableApi : apiItems).where(_collectable).toList();

  /// Loads Available's first page (again with [refresh]) or its next page ([append]). An older
  /// server ignores the filter and sends everything; the screen then keeps asking for pages
  /// until something collectable shows, as before.
  Future<void> loadAvailable({bool append = false, bool refresh = false}) async {
    if (availableLoadingMore || (availableLoading && !refresh)) return;
    if (append && (availableCursor == null || availableCursor!.isEmpty)) return;
    if (!append && availableStarted && !refresh) return;
    availableStarted = true;
    if (append) {
      availableLoadingMore = true;
    } else {
      availableLoading = availableApi.isEmpty;
    }
    notifyListeners();
    try {
      final page = await FeedService.instance.getForYou(
        cursor: append ? availableCursor : null,
        available: true,
      );
      final blocked = BlockedAuthorsStore.instance;
      final items = page.items.where((item) => !blocked.isBlocked(item.authorUsername));
      if (!append) availableApi.clear();
      availableApi.addAll(items);
      availableCursor = page.nextCursor;
      availableFailed = false;
      availableAppendFailed = false;
    } catch (_) {
      if (append) {
        availableAppendFailed = true;
      } else {
        availableFailed = availableApi.isEmpty;
      }
    } finally {
      availableLoading = false;
      availableLoadingMore = false;
      notifyListeners();
    }
  }

  /// The "All" tab never shows video scenes — those live in Explore/Reels
  /// only.
  List<FeedItem> get feedItems => apiItems.where((item) => !item.isVideo).toList();

  /// Paints instantly from whatever's already cached (if anything) instead
  /// of starting from an empty spinner, then kicks off a fetch to silently
  /// refresh in the background. Safe to call from both slides — only runs
  /// once.
  void ensureInitialized() {
    if (_initialized) return;
    _initialized = true;
    final cached = FeedService.instance.peekForYouCached();
    if (cached != null && cached.items.isNotEmpty) {
      _takeFirstPage(cached);
      loading = false;
    }
    ConnectivityService.instance.addReconnectHook(_onReconnected);
    BlockedAuthorsStore.instance.addListener(_onAuthorBlocked);
    loadFeed();
  }

  @override
  void dispose() {
    ConnectivityService.instance.removeReconnectHook(_onReconnected);
    BlockedAuthorsStore.instance.removeListener(_onAuthorBlocked);
    super.dispose();
  }

  /// A block takes the account's work off the feed immediately; the backend
  /// already leaves it out of every later fetch.
  void _onAuthorBlocked() {
    final store = BlockedAuthorsStore.instance;
    final before = apiItems.length + availableApi.length;
    apiItems.removeWhere((item) => store.isBlocked(item.authorUsername));
    availableApi.removeWhere((item) => store.isBlocked(item.authorUsername));
    if (apiItems.length + availableApi.length != before) notifyListeners();
  }

  /// Back online: the loaded posts brought up to date, without dropping what was scrolled
  /// through.
  Future<void> _onReconnected() => refreshInPlace();

  /// The first page again in the same order (back from a piece, back online): likes, saves
  /// and the like update, nothing moves. Without a [refreshCursor] (an older server), a
  /// fresh first page as before.
  Future<void> refreshInPlace() async {
    final cursor = refreshCursor;
    if (cursor == null || cursor.isEmpty) return loadFeed(refresh: true, keepPlace: true);
    if (loading || loadingMore) return;
    try {
      final page = await FeedService.instance.getForYou(cursor: cursor);
      final merged = mergeFreshFirstPage(apiItems, page.items, newOnTop: false);
      apiItems
        ..clear()
        ..addAll(merged);
      final fresh = {for (final e in page.events) e.event.id: e};
      for (final (i, e) in feedEvents.indexed.toList()) {
        final updated = fresh[e.event.id];
        if (updated != null) feedEvents[i] = FeedEventAnchor(afterItemId: e.afterItemId, event: updated.event);
      }
      notifyListeners();
    } catch (_) {
      // What's on screen stays.
    }
  }

  Future<void> refresh() => loadFeed(refresh: true);

  Future<void> loadMore() => loadFeed(append: true);

  /// [keepPlace]: a fresh first page is merged into a list that has paged past it, instead of
  /// replacing it ([mergeFreshFirstPage]). Pull-to-refresh, at the top, replaces.
  Future<void> loadFeed({bool append = false, bool refresh = false, bool keepPlace = false}) async {
    if (loadingMore) return;
    if (append && (nextCursor == null || nextCursor!.isEmpty)) return;

    if (append) {
      loadingMore = true;
      notifyListeners();
    } else if (apiItems.isEmpty) {
      // Only block with a spinner when there's truly nothing to show yet
      // — a refresh with existing (cached or previously-loaded) content
      // already on screen updates silently in place instead.
      loading = true;
      notifyListeners();
    }
    try {
      final page = append
          ? await FeedService.instance.getForYou(cursor: nextCursor)
          : await FeedService.instance.getForYouCached(
              forceRefresh: refresh,
              // Stale cache paints immediately (see ensureInitialized);
              // this silently merges the background-refreshed page in
              // place once it lands, with no spinner or flicker.
              onBackgroundUpdate: _mergeBackgroundPage,
            );
      if (append) {
        _appendPage(page);
        nextCursor = page.nextCursor;
        _pages++;
      } else if (keepPlace && _pages > 1) {
        _mergeFirstPage(page);
      } else {
        _takeFirstPage(page);
      }
      loading = false;
      loadingMore = false;
      failed = false;
      appendFailed = false;
      showOfflineState = apiItems.isEmpty && !ConnectivityService.instance.isOnline;
      notifyListeners();
    } catch (_) {
      // Keep whatever's already showing (cached or previously-loaded) on
      // a failed refresh — a silent background failure shouldn't blank a
      // screen that already has content, only a genuinely empty one
      // falls through to the offline state (or, online, to Try again).
      loading = false;
      loadingMore = false;
      if (append) appendFailed = true;
      showOfflineState = apiItems.isEmpty && !ConnectivityService.instance.isOnline;
      failed = apiItems.isEmpty && !showOfflineState;
      notifyListeners();
    }
  }

  /// Applies a page fetched silently in the background (see
  /// [CacheService.fetchWithCache]'s `onBackgroundUpdate`), without a spinner. With only the
  /// first page loaded it replaces it; with more loaded below, it is merged in place so the
  /// list neither shrinks nor jumps (testing fix #5).
  void _mergeBackgroundPage(FeedPage page) {
    if (_pages > 1) {
      _mergeFirstPage(page);
    } else {
      _takeFirstPage(page);
    }
    showOfflineState = apiItems.isEmpty && !ConnectivityService.instance.isOnline;
    notifyListeners();
  }

  /// New posts on top, the loaded ones refreshed in place; the cursor still points past the
  /// last page loaded, and the events stay (new ones join).
  void _mergeFirstPage(FeedPage page) {
    final merged = mergeFreshFirstPage(apiItems, page.items);
    apiItems
      ..clear()
      ..addAll(merged);
    final events = {for (final e in feedEvents) e.event.id};
    feedEvents.addAll(page.events.where((e) => events.add(e.event.id)));
  }
}

/// The Home ("For You") page — a single page with one header and one
/// `Scaffold`, whose "All"/"Available" tabs switch by *tapping* only (no
/// swipe): both are just two views over the same [HomeFeedStore], toggled
/// with local state, rather than separate pages in the shell's outer
/// Home/Explore/Events/Profile swipe sequence (`MainShell`, `lib/main.dart`).
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store, this.debugFeedEvent, this.visible});

  final HomeFeedStore store;

  /// Whether Home is the tab on screen (the shell keeps every tab mounted). Null: always.
  final ValueListenable<bool>? visible;

  /// For tests: one event card after the third post, instead of the feed's events.
  @visibleForTesting
  final StudioEvent? debugFeedEvent;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with RouteAware, ScrollsToTopOnDoubleTap<HomePage>, SingleTickerProviderStateMixin {
  static const double _loadMoreThreshold = 200;

  /// How far the feed moves one way before the top bar hides or comes back, so a small
  /// wobble of the thumb doesn't flick it.
  static const double _headerScrollSlop = 12;

  final ScrollController _scrollController = ScrollController();

  /// The top bar (the user's call, 2026-11-08): scrolling down slides it up and folds it
  /// away; scrolling up slides it back down. 1 is shown, 0 hidden.
  late final AnimationController _header = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 200),
    value: 1,
  );
  late final Animation<double> _headerSize = CurvedAnimation(
    parent: _header,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  double _lastOffset = 0;
  double _headerTravel = 0;

  /// While the app itself takes the feed to the top (Home tapped again, the phone's back), the
  /// bar stays shown whatever the list does on the way.
  bool _scrollingToTop = false;

  /// The feed's pull-to-refresh, so the phone's back and a second tap on Home show the same
  /// spinner a pull does (only one of the feed's states is on screen at a time).
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  bool _showAvailable = false;

  /// Event details already fetched (the feed's card has no lineup; the detail says whether
  /// to show "Showing work"), by id; each event is asked for once, when its card is built.
  final Map<String, StudioEvent> _eventDetails = {};
  final Set<String> _eventsAsked = {};

  @override
  void initState() {
    super.initState();
    widget.store.ensureInitialized();
    widget.store.addListener(_onStoreChanged);
    _scrollController.addListener(_onScroll);
    _scrollController.addListener(_onScrollHeader);
  }

  /// The card's event with its lineup once the detail is in; asks for it the first time.
  StudioEvent _eventWithLineup(StudioEvent event) {
    final full = _eventDetails[event.id];
    if (full != null) return full;
    if (_eventsAsked.add(event.id)) {
      EventService.instance.getById(event.id).then((detail) {
        if (!mounted) return;
        // A detail without the time it went up (an older cached copy) keeps the card's.
        setState(() => _eventDetails[event.id] = detail.copyWith(publishedAt: detail.publishedAt ?? event.publishedAt));
      }, onError: (Object _) {
        // The card shows without the artists.
      });
    }
    return event;
  }

  Future<void> _refresh() async {
    if (_showAvailable) {
      await widget.store.loadAvailable(refresh: true);
      return;
    }
    _eventDetails.clear();
    _eventsAsked.clear();
    await widget.store.refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context) as PageRoute);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    widget.store.removeListener(_onStoreChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.removeListener(_onScrollHeader);
    _scrollController.dispose();
    _header.dispose();
    super.dispose();
  }

  /// Back from a piece or profile: refresh only near the top. Further down, a refresh would
  /// swap the pages already scrolled through for the first one and move the list.
  @override
  void didPopNext() {
    // The page closed was opened from another tab: Home isn't showing, so no refresh.
    if (widget.visible?.value == false) return;
    final offset = _scrollController.hasClients ? _scrollController.offset : 0.0;
    // The same order, brought up to date: what was just looked at stays where it was.
    if (offset < _loadMoreThreshold) {
      widget.store.refreshInPlace();
      if (_showAvailable) widget.store.loadAvailable(refresh: true);
    }
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  /// A short list (few Available pieces, or a page of videos Home leaves out) can't be
  /// scrolled to its end, so it asks for the next page itself until the screen is full.
  void _fillScreen() {
    final store = widget.store;
    if (!mounted || !_canLoadMore) return;
    if (_showAvailable ? store.availableLoading : store.loading) return;
    final shown = _showAvailable ? store.availableItems : store.feedItems;
    final short = shown.isEmpty ||
        (_scrollController.hasClients &&
            _scrollController.position.hasContentDimensions &&
            _scrollController.position.maxScrollExtent <= _loadMoreThreshold);
    if (short) _loadMore();
  }

  /// The tab on screen has another page and isn't fetching or stopped on a failure.
  bool get _canLoadMore {
    final store = widget.store;
    if (_showAvailable) {
      if (store.availableLoadingMore || (store.availableAppendFailed && !_retryArmed)) return false;
      return store.availableCursor?.isNotEmpty == true;
    }
    if (store.loadingMore || (store.appendFailed && !_retryArmed)) return false;
    return store.nextCursor?.isNotEmpty == true;
  }

  /// After a failed page, the next scroll the person starts may ask once more (testing fix
  /// #5); a failure in between needs another scroll, so nothing loops on its own.
  bool _retryArmed = false;

  bool get _moreFailed => _showAvailable ? widget.store.availableAppendFailed : widget.store.appendFailed;

  void _loadMore() {
    _retryArmed = false;
    _showAvailable ? widget.store.loadAvailable(append: true) : widget.store.loadMore();
  }

  bool _onScrollStart(ScrollStartNotification notification) {
    if (notification.dragDetails != null && _moreFailed) {
      _retryArmed = true;
      // Already at the end, a drag may not move the list (no bounce on Android): ask now.
      _onScroll();
    }
    return false;
  }

  /// The next posts' photos, fetched while this one is on screen.
  final _prefetch = FeedImagePrefetch();

  void _onScroll() {
    if (!_canLoadMore) return;
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasPixels || !pos.hasViewportDimension) return;
    if (pos.pixels >= pos.maxScrollExtent - _loadMoreThreshold) {
      _loadMore();
    }
  }

  /// Hides the top bar once the feed has gone [_headerScrollSlop] down, shows it once it has
  /// gone that far up, and always at the top. Pull-to-refresh and the bounce past either end
  /// don't count. A screen reader keeps it in place.
  void _onScrollHeader() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return;
    final offset = pos.pixels.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    final delta = offset - _lastOffset;
    _lastOffset = offset;
    if (_scrollingToTop) {
      _headerTravel = 0;
      return;
    }
    if (offset <= pos.minScrollExtent || MediaQuery.accessibleNavigationOf(context)) {
      _headerTravel = 0;
      _showHeader();
      return;
    }
    if (delta == 0) return;
    // Start counting again when the direction changes.
    if ((delta > 0) != (_headerTravel > 0)) _headerTravel = 0;
    _headerTravel += delta;
    // A feed barely taller than the screen would grow back under a hidden bar and bounce.
    if (_headerTravel > _headerScrollSlop && pos.maxScrollExtent > _loadMoreThreshold) {
      _hideHeader();
    } else if (_headerTravel < -_headerScrollSlop) {
      _showHeader();
    }
  }

  void _showHeader() {
    // By direction, not value: a fold that has only just started still reads 1.
    if (_header.status == AnimationStatus.completed || _header.status == AnimationStatus.forward) return;
    _header.duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220);
    _header.forward();
  }

  void _hideHeader() {
    if (_header.status == AnimationStatus.dismissed || _header.status == AnimationStatus.reverse) return;
    _header.reverseDuration =
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200);
    _header.reverse();
  }

  void _openApiItem(FeedItem item) {
    openExploreDetail(context, item);
  }

  /// Tapping "All"/"Available" only ever swaps which items this single page
  /// shows — no swipe/PageView is involved. Also snaps back to the top of
  /// the list, matching how switching tabs behaves elsewhere in the app.
  void _onFilterTap(FeedAvailabilityFilter filter) {
    final showAvailable = filter == FeedAvailabilityFilter.available;
    if (showAvailable == _showAvailable) return;
    setState(() => _showAvailable = showAvailable);
    _showHeader();
    // Available asks the server for its own pages the first time (B29).
    if (showAvailable) widget.store.loadAvailable();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  bool get isScrolledToTop => !_scrollController.hasClients || _scrollController.offset <= 1;

  /// The phone's back on Home and a second tap on Home: to the very top, then the
  /// pull-to-refresh spinner while the feed reloads, as a pull would (as on Instagram).
  @override
  void scrollToTopAndRefresh() {
    _showHeader();
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollingToTop = true;
      _scrollController
          .animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut)
          .whenComplete(() {
            _scrollingToTop = false;
            _showRefresh();
          });
    } else {
      _showRefresh();
    }
  }

  void _showRefresh() {
    if (!mounted) return;
    final indicator = _refreshKey.currentState;
    if (indicator == null) {
      // Offline or still loading: nothing to pull, refresh quietly.
      _refreshShown();
      return;
    }
    indicator.show();
  }

  /// Refreshes the tab on screen without a spinner.
  void _refreshShown() {
    widget.store.refresh();
    if (_showAvailable) widget.store.loadAvailable(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom + 64 + 28 + 20;
    final store = widget.store;
    final items = _showAvailable ? store.availableItems : store.feedItems;
    final filter = _showAvailable ? FeedAvailabilityFilter.available : FeedAvailabilityFilter.all;
    WidgetsBinding.instance.addPostFrameCallback((_) => _fillScreen());

    return Scaffold(
      backgroundColor: context.studio.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Folds from the top, so the bar slides up out of view and back down into it.
            SizeTransition(
              key: const ValueKey('home-header'),
              sizeFactor: _headerSize,
              alignment: Alignment.bottomCenter,
              child: FeedHomeHeader(
                filter: filter,
                onFilterChanged: _onFilterTap,
                hasAvailableItems: store.availableItems.isNotEmpty,
              ),
            ),
            Expanded(
              child: _buildFeed(
                bottomInset,
                items: items,
                emptyMessage: _showAvailable ? 'No available pieces yet' : 'No feed items yet',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeed(double bottomInset, {required List<FeedItem> items, required String emptyMessage}) {
    final store = widget.store;
    if (store.showOfflineState) {
      return OfflineState(onRetry: () => store.refresh());
    }
    if (_showAvailable && store.availableLoading && store.availableApi.isEmpty) {
      return const FeedListSkeleton();
    }
    if (store.loading && store.apiItems.isEmpty) {
      // First-load only — a revisit (cache hit) never reaches this branch
      // since loading is seeded false whenever peekForYouCached() finds
      // something in ensureInitialized().
      return const FeedListSkeleton();
    }
    if (store.failed || (_showAvailable && store.availableFailed)) {
      return RefreshIndicator(
        key: _refreshKey,
        color: context.studio.textPrimary,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.22),
            StudioEmptyState(
              title: "Couldn't load your feed",
              message: 'Check your connection and try again.',
              actionLabel: 'Try again',
              onAction: _refresh,
            ),
          ],
        ),
      );
    }
    // Nothing on this filter yet, but more pages to look through (see [_fillScreen]).
    final fetching = _showAvailable ? store.availableLoadingMore : store.loadingMore;
    if (items.isEmpty && (fetching || _canLoadMore)) {
      return Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(strokeWidth: 2, color: context.studio.textPrimary),
        ),
      );
    }

    if (items.isEmpty) {
      return RefreshIndicator(
        key: _refreshKey,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.35),
            Center(
              child: Text(emptyMessage, style: StudioType.body14(color: context.studio.textSecondary)),
            ),
          ],
        ),
      );
    }

    final rows = <Widget>[];
    // The feed position of each row's post (null for a series row or an event card), and
    // each post's cover, for fetching the next ones ahead.
    final rowItem = <int?>[];
    final covers = [for (final item in items) item.imageUrls.isEmpty ? null : item.imageUrls.first];

    // Every event after the post the server put it after (B57: one after every fifth post);
    // one whose post isn't shown here (a video Scene, a blocked artist) goes after the shown
    // post before it. None on Available.
    final debugEvent = widget.debugFeedEvent;
    final anchors = _showAvailable
        ? const <FeedEventAnchor>[]
        : debugEvent != null
            ? [if (items.isNotEmpty) FeedEventAnchor(afterItemId: items[items.length < 3 ? items.length - 1 : 2].id, event: debugEvent)]
            : store.feedEvents;
    final eventsAfter = feedEventsByPost(store.apiItems, items, anchors);

    // The feed opens on a piece or a Scene (the user's call, 28 Dec 2026): a series shelf
    // comes after the first post's card, not above it, and an event is never first. An event
    // never sits next to a series shelf either (`NoteMain`): it waits for the next post.
    final pending = <StudioEvent>[];
    void flushEvents({bool force = false}) {
      if (rows.isEmpty || (rows.last is FeedSeriesRow && !force)) return;
      for (final event in pending) {
        rows.add(
          FeedEventCard(
            key: ValueKey('feed-event-${event.id}'),
            event: _eventWithLineup(event),
            onOpen: () => openEventDetail(context, event),
            onGetTickets: () => openEventDetail(context, event, openTickets: true),
            onArtist: (artist) => openUserProfile(context, artist.username),
          ),
        );
        rowItem.add(null);
      }
      pending.clear();
    }

    final seenSeries = <String>{};
    for (final (index, item) in items.indexed) {
      final series = item.piece?.series;
      final shelf = series != null && series.previewPieces.isNotEmpty && seenSeries.add(series.id)
          ? FeedSeriesRow(
              series: series,
              artistName: item.authorName?.trim().isNotEmpty == true ? item.authorName!.trim() : 'Artist',
              artistUsername: item.authorUsername,
            )
          : null;
      if (shelf == null) flushEvents();
      final shelfAbove = shelf != null && rows.isNotEmpty;
      if (shelfAbove) {
        rows.add(shelf);
        rowItem.add(null);
      }
      rows.add(FeedPieceCard(item: item, onTap: () => _openApiItem(item)));
      rowItem.add(index);
      if (shelf != null && !shelfAbove) {
        rows.add(shelf);
        rowItem.add(null);
      }
      pending.addAll(eventsAfter[item.id] ?? const []);
    }
    // The ones after the last post (next to a shelf only when a shelf ends the feed).
    flushEvents(force: true);

    final failedMore = !fetching && _moreFailed;
    final cardWidth = MediaQuery.sizeOf(context).width - 2 * StudioSpace.marginFeed;
    return RefreshIndicator(
      key: _refreshKey,
      color: context.studio.textPrimary,
      onRefresh: _refresh,
      child: NotificationListener<ScrollStartNotification>(
        onNotification: _onScrollStart,
        child: ListView.separated(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottomInset),
          itemCount: rows.length + (fetching || failedMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: StudioSpace.homePostGap),
          itemBuilder: (context, index) {
            if (index >= rows.length && failedMore) {
              return FeedLoadMoreFailed(onRetry: _loadMore);
            }
            if (index >= rows.length) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2, color: context.studio.textPrimary),
                  ),
                ),
              );
            }
            final at = rowItem[index];
            if (at != null) _prefetch.after(context, covers, at, width: cardWidth);
            return rows[index];
          },
        ),
      ),
    );
  }
}
