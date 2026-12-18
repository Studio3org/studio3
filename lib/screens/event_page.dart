import 'dart:async';

import 'package:flutter/material.dart';

import '../models/studio_event.dart';
import '../services/api_exception.dart';
import '../services/auth_session.dart';
import '../services/event_service.dart';
import '../services/saved_content_store.dart';
import '../utils/known_position.dart';
import '../utils/require_login.dart';
import '../utils/scrolls_to_top_on_double_tap.dart';
import '../widgets/save_flow.dart';
import '../widgets/events/event_tab_widgets.dart';
import '../widgets/post_picker_search_field.dart';
import '../widgets/studio/studio.dart';
import 'event_detail_page.dart';
import 'event_list_page.dart';
import 'host/host_event_page.dart';
import 'my_events_page.dart';

/// The Events tab (`EvTab`): + to host, "Near me ▾", the ticket for Your events; search;
/// the filters icon with Home / Today / This week / This month (they filter everything below);
/// Featured; the range's list; From artists you follow, Workshops and classes, Exhibitions
/// as sideways rows; Browse by category.
///
/// Home (testing fix #21): the tab opens on it. Everything coming up, in the server's order
/// for this viewer (BACKEND_CHANGES B47: artists they follow, mediums they saved, what brought
/// them, distance; by date with none of those). Its list is For you, and the stand-in
/// Featured is the best fit, not the soonest. The other ranges stay by date.
///
/// My events (testing fix #6, no board; plan 0.3): for someone who hosts or co-hosts, a
/// sideways row of their own events above Featured, upcoming first, then drafts marked
/// Draft; See all opens the whole list. It is theirs, so the range, place and search leave it
/// alone. A failed request says so with Try again.
///
/// The range, place and search go to the server (BACKEND_CHANGES B23): browse comes back
/// narrowed, with the team's Featured pick, and Near me lists the server's cities. The same
/// rules also run here over what came back, so the cached tab paints right before the
/// narrowed one arrives; with no Featured pick in range, the soonest event that starts today
/// or later stands in.
class EventPage extends StatefulWidget {
  const EventPage({
    super.key,
    this.debugBrowse,
    this.debugNow,
    this.debugRefine,
    this.debugCities,
    this.debugLoadHosting,
  });

  /// For tests: the browse response and the clock.
  @visibleForTesting
  final EventBrowse? debugBrowse;
  @visibleForTesting
  final DateTime? debugNow;

  /// For tests: the narrowed browse for a range, place and search, and the cities.
  @visibleForTesting
  final Future<EventBrowse> Function(DateTime from, DateTime? to, String? city, String? q)?
  debugRefine;
  @visibleForTesting
  final Future<List<String>> Function()? debugCities;

  /// How old the tab's answer may be before coming back to the tab loads it again.
  @visibleForTesting
  static Duration staleAfter = const Duration(minutes: 5);

  /// For tests: My events (the viewer's hosted events), as if signed in.
  @visibleForTesting
  final Future<List<StudioEvent>> Function()? debugLoadHosting;

  @override
  State<EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<EventPage> with ScrollsToTopOnDoubleTap<EventPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _store = SavedContentStore.instance;

  EventBrowse? _browse;

  /// Browse narrowed on the server to the range, place and search shown (B23), and the view
  /// it was asked for ([_viewKey] when it was asked). It is only used while that view is still
  /// the one on screen; otherwise [_browse], narrowed here by the same rules, stands in, so a
  /// range or place change never shows another range's list (which blanked the page).
  EventBrowse? _refined;
  String? _refinedFor;
  Timer? _searchDebounce;
  int _refineCalls = 0;
  bool _loading = true;

  /// When the server last answered for this tab ([onTabShown] reloads it when that is old).
  DateTime? _loadedAt;

  String? _error;

  /// Home: everything coming up, however far ahead, in the order that fits the viewer.
  EventRange _range = EventRange.home;
  EventFilters _filters = const EventFilters();
  String _place = 'Near me';

  /// My events: the viewer's hosted and co-hosted events (null until known), and whether the
  /// last request for them failed.
  List<StudioEvent>? _hosting;
  bool _hostingFailed = false;

  DateTime get _now => widget.debugNow ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStore);
    if (_hostingLoader != null && widget.debugLoadHosting == null) {
      // Last time's list paints at once, so the row doesn't push Featured down later.
      _hosting = EventService.instance.peekHostingCached();
    }
    _loadHosting();
    final given = widget.debugBrowse;
    if (given != null) {
      _browse = given;
      _loading = false;
      _refine();
      return;
    }
    _browse = EventService.instance.peekBrowseCached();
    if (_browse != null) _loading = false;
    // Today's narrowed view as it was last seen, so the first paint already matches what
    // the server will send (the Featured pick, the categories) instead of changing under the
    // user a moment later.
    _adoptKeptView(rebuild: false);
    _open();
  }

  /// One request on open (B54). The tab opens on Home / Near me with no search, whose
  /// narrowed answer is everything coming up: it also stands in for the whole tab, which used
  /// to be asked for separately at the same moment (7 queries a time on the server, twice).
  /// Only if it fails does the whole tab ask on its own, for its error and Try again.
  Future<void> _open() async {
    if (widget.debugRefine != null) {
      // Tests that answer the narrowed view themselves keep the whole tab's own request.
      _load();
      _refine();
      return;
    }
    if (!await _refine() && mounted) _load();
  }

  /// The view on screen: range, place and search.
  String get _viewKey => '${_range.name}|$_place|${_search.text.trim()}';

  /// Where that view is kept between visits: Near me or a place, without a search.
  String? get _cacheKey => _search.text.trim().isNotEmpty
      ? null
      : EventService.browseViewKey(_range.name, _place == 'Near me' ? null : _place);

  /// The narrowed browse, when it belongs to the view on screen.
  EventBrowse? get _refinedHere => _refinedFor == _viewKey ? _refined : null;

  /// Ask the server for the range, place and search shown (B23). A later call wins; a
  /// failure keeps what is on screen, which the same rules already narrow here. Today's kept
  /// copy of the view, if any, paints first.
  ///
  /// True when the answer also filled in the whole tab (Home / Near me, no search: [_open]).
  Future<bool> _refine() async {
    final debug = widget.debugRefine;
    if (debug == null && widget.debugBrowse != null) return false;
    _adoptKeptView();
    final call = ++_refineCalls;
    final q = _search.text.trim();
    final view = _viewKey;
    final from = _now;
    final to = _range.endFrom(_now);
    final city = _place == 'Near me' ? null : _place;
    final cacheAs = _cacheKey;
    // Home / Near me without a search is the whole tab (see [_open]).
    final wholeTab = debug == null && _range == EventRange.home && city == null && q.isEmpty;
    final requestedAt = DateTime.now();
    try {
      final next = debug != null
          ? await debug(from, to, city, q.isEmpty ? null : q)
          : await EventService.instance.browse(
              from: from,
              to: to,
              city: city,
              q: q.isEmpty ? null : q,
              limit: 50,
              cacheAs: cacheAs,
              keepAsWholeTab: wholeTab,
              near: await KnownPosition.get(),
            );
      if (debug == null) _absorbSaved(next, requestedAt);
      if (!mounted) return wholeTab;
      _loadedAt = DateTime.now();
      setState(() {
        if (wholeTab) {
          // Everything coming up, whichever view is on screen by now.
          _browse = next;
          _loading = false;
          _error = null;
        }
        if (call == _refineCalls) {
          _refined = next;
          _refinedFor = view;
        }
      });
      return wholeTab;
    } catch (_) {
      // Keep the cached tab.
      return false;
    }
  }

  /// Puts today's kept copy of the view on screen while its fresh copy loads, when the
  /// narrowed browse on screen is for another view. [rebuild] is false from initState.
  void _adoptKeptView({bool rebuild = true}) {
    if (widget.debugBrowse != null || widget.debugRefine != null) return;
    if (_refinedFor == _viewKey) return;
    final key = _cacheKey;
    final kept = key == null ? null : EventService.instance.peekBrowseView(key, now: _now);
    if (kept == null) return;
    void adopt() {
      _refined = kept;
      _refinedFor = _viewKey;
    }

    if (rebuild && mounted) {
      setState(adopt);
    } else {
      adopt();
    }
  }

  void _onSearch(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), _refine);
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    _searchDebounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(() {});
  }

  /// How My events loads: only for someone signed in.
  Future<List<StudioEvent>> Function()? get _hostingLoader {
    if (widget.debugLoadHosting != null) return widget.debugLoadHosting;
    if (widget.debugBrowse != null || !AuthSession.instance.isLoggedIn) return null;
    return EventService.instance.hosting;
  }

  /// A failure keeps the list on screen, if there is one; with none, the row says so.
  Future<void> _loadHosting() async {
    final load = _hostingLoader;
    if (load == null) return;
    try {
      final events = await load();
      if (!mounted) return;
      setState(() {
        _hosting = events;
        _hostingFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _hostingFailed = true);
    }
  }

  /// My events on the tab: upcoming soonest first, then drafts. Past and cancelled ones are
  /// under See all.
  List<StudioEvent> get _myEvents {
    final all = _hosting ?? const <StudioEvent>[];
    int bySoonest(StudioEvent a, StudioEvent b) => a.startsAt.compareTo(b.startsAt);
    return [
      ...all.where((e) => e.isPublished && e.endsAt.isAfter(_now)).toList()..sort(bySoonest),
      ...all.where((e) => e.isDraft).toList()..sort(bySoonest),
    ];
  }

  Future<void> _openHostedEvent(StudioEvent event) async {
    await HostedEventsPage.openEvent(context, event);
    _loadHosting();
  }

  Future<void> _openMyEvents() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HostedEventsPage(debugEvents: widget.debugLoadHosting != null ? _hosting : null),
      ),
    );
    _loadHosting();
  }

  List<Widget> _myEventsSection() {
    final mine = _myEvents;
    if (mine.isNotEmpty) {
      return [
        EventSectionTitle(title: 'My events', onSeeAll: _openMyEvents),
        EventCardRow(
          children: [
            for (final e in mine.take(10))
              EventPosterCard(
                key: ValueKey('my-event-${e.id}'),
                event: e,
                saved: false,
                onTap: () => _openHostedEvent(e),
                onSave: null,
                now: _now,
                detail: hostedEventLine(e),
              ),
          ],
        ),
        const SizedBox(height: 18),
      ];
    }
    if (_hostingFailed && _hosting == null) {
      return [
        const EventSectionTitle(title: 'My events'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  "Your events didn't load.",
                  style: StudioType.body14(color: context.studio.textSecondary),
                ),
              ),
              StudioButton(
                label: 'Try again',
                variant: StudioButtonVariant.outline,
                expand: false,
                height: 36,
                onPressed: _loadHosting,
              ),
            ],
          ),
        ),
      ];
    }
    return const [];
  }

  /// The events' `saved` flags, from a server answer, into Saved (SavedContentStore).
  void _absorbSaved(EventBrowse browse, DateTime requestedAt) {
    _store.absorbServerEvents(
      [?browse.featured, ...browse.home, ...browse.today, ...browse.following, ...browse.upcoming],
      requestedAt: requestedAt,
    );
  }

  /// The whole tab: from the cache with a check behind it, or [fresh] from the server.
  Future<void> _load({bool fresh = false}) async {
    if (widget.debugBrowse != null) return;
    final requestedAt = DateTime.now();
    final fromServer = fresh || !EventService.instance.hasBrowseCache;
    try {
      final browse = fresh
          ? await EventService.instance.browse()
          : await EventService.instance.browseCached(
              onBackgroundUpdate: (next) {
                // Fresh from the server: its saved flags put events in or out of Saved.
                _absorbSaved(next, requestedAt);
                _loadedAt = DateTime.now();
                if (mounted) setState(() => _browse = next);
              },
            );
      if (fromServer) {
        _absorbSaved(browse, requestedAt);
        _loadedAt = DateTime.now();
      }
      if (!mounted) return;
      setState(() {
        _browse = browse;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load events.';
      });
    }
  }

  /// Pull to refresh, Try again, a double tap on the tab, and back from hosting.
  ///
  /// Home / Near me with no search is one request: its narrowed answer is the whole tab too
  /// (see [_open]). It used to ask for the whole tab, wait, then ask for the view: two round
  /// trips one after the other. Any other view still needs both, so they go together. If the
  /// one request fails, the whole tab asks on its own, for its error and Try again.
  Future<void> _refresh() async {
    _loadHosting();
    if (widget.debugBrowse != null) return;
    final wholeTab = widget.debugRefine == null &&
        _range == EventRange.home &&
        _place == 'Near me' &&
        _search.text.trim().isEmpty;
    if (wholeTab) {
      if (!await _refine() && mounted) await _load(fresh: true);
      return;
    }
    await Future.wait([_load(fresh: true), _refine()]);
  }

  /// Back on the tab after a while: the tab stays built once opened, so without this it
  /// showed what it loaded when first opened (an event since cancelled, a full one that has
  /// places again) until pulled. Quietly, with what is on screen kept meanwhile.
  @override
  void onTabShown() {
    final at = _loadedAt;
    if (at == null || DateTime.now().difference(at) < EventPage.staleAfter) return;
    _refresh();
  }

  @override
  void scrollToTopAndRefresh() {
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: StudioMotion.quick, curve: Curves.easeOut);
    }
    _refresh();
  }

  Future<void> _toggleSaved(StudioEvent event) async {
    if (!await requireLogin(
      context,
      title: 'Sign in to save events',
      message: 'Log in or create a free account to save events.',
    )) {
      return;
    }
    final wasSaved = _store.isSaved(event.id);
    try {
      // The bookmark flips at once; a refusal puts it back (SavedContentStore).
      final ran = await _store.toggleEventOptimistic(
        event,
        send: (saved) => EventService.instance.setSaved(event.id, saved: saved),
      );
      if (!ran || !mounted) return;
      announceEventSave(context, event, saved: !wasSaved);
    } on ApiException catch (e) {
      if (mounted) showStudioToast(context, e.message, icon: null);
    } catch (_) {
      if (mounted) showStudioToast(context, 'Could not save that event.', icon: null);
    }
  }

  Future<void> _host() async {
    if (!await requireLogin(
      context,
      title: 'Sign in to host an event',
      message: 'Log in or create a free account to host events.',
    )) {
      return;
    }
    if (!mounted) return;
    await HostEventPage.open(context);
    // A newly published event (or a saved draft) belongs on the tab straight away.
    if (mounted) _refresh();
  }

  Future<void> _yourEvents() async {
    if (!await requireLogin(
      context,
      title: 'Sign in to see your events',
      message: 'Log in to see the events you host, save and go to.',
    )) {
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const MyEventsPage()));
    _loadHosting();
  }

  List<StudioEvent> get _all {
    final browse = _refinedHere ?? _browse;
    if (browse == null) return const [];
    final seen = <String>{};
    return [
      for (final e in [...browse.home, ...browse.today, ...browse.upcoming, ...browse.following])
        if (seen.add(e.id)) e,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// Home's order (B47): the server's ranked list first, in its order, then anything it left
  /// out (past its size, or only in the cached tab) by date. By date when there is none (an
  /// older server).
  List<StudioEvent> _ranked(List<StudioEvent> events, EventBrowse? browse) {
    final rank = {for (final (i, e) in (browse?.home ?? const <StudioEvent>[]).indexed) e.id: i};
    if (rank.isEmpty) return events;
    final ranked = events.where((e) => rank.containsKey(e.id)).toList()
      ..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
    return [...ranked, ...events.where((e) => !rank.containsKey(e.id))];
  }

  /// The next event after the chosen range, to point at when the range is empty.
  StudioEvent? get _nextAfterRange {
    for (final e in _all) {
      if (!e.isCancelled && e.endsAt.isAfter(_now) && !_range.includes(e, _now)) return e;
    }
    return null;
  }

  List<String> get _cities {
    final cities = <String>{};
    for (final e in _all) {
      final city = eventCity(e);
      if (city != null) cities.add(city);
    }
    return cities.toList()..sort();
  }

  /// The range, place, search and filters, in that order.
  bool _shows(StudioEvent e) {
    if (e.isCancelled || !_range.includes(e, _now)) return false;
    if (_place != 'Near me' && eventCity(e) != _place) return false;
    if (!_filters.matches(e)) return false;
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      e.title,
      e.venue,
      e.hostName ?? '',
      e.hostUsername ?? '',
      e.kicker,
    ].any((field) => field.toLowerCase().contains(q));
  }

  /// Near me: the server's cities with something coming up (B23), else the ones found here.
  Future<void> _pickPlace() async {
    var cities = _cities;
    final load =
        widget.debugCities ?? (widget.debugBrowse != null ? null : EventService.instance.cities);
    try {
      final fromServer = load == null ? const <String>[] : await load();
      if (fromServer.isNotEmpty) cities = fromServer;
    } catch (_) {
      // The cities found in what browse returned.
    }
    if (!mounted) return;
    final next = await showEventPlaceSheet(context, current: _place, cities: cities);
    if (next != null && next != _place && mounted) {
      setState(() => _place = next);
      _refine();
    }
  }

  Future<void> _openFilters() async {
    final next = await EventFiltersSheet.show(context, _filters);
    if (next != null && mounted) setState(() => _filters = next);
  }

  void _seeAll(String title, Future<List<StudioEvent>> Function() load) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EventListPage(title: title, load: load),
      ),
    );
  }

  Widget _poster(StudioEvent e) => EventPosterCard(
    event: e,
    saved: _store.isSaved(e.id),
    onTap: () => openEventDetail(context, e),
    onSave: () => _toggleSaved(e),
    now: _now,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final browse = _refinedHere ?? _browse;
    final home = _range == EventRange.home;
    final byDate = _all.where(_shows).toList();
    final shown = home ? _ranked(byDate, browse) : byDate;
    // The team's pick in this range and place (B23); else the soonest event that starts from
    // today on (a run that is already open is not "featured" news), or any event in range.
    final dayStart = DateTime(_now.year, _now.month, _now.day);
    final picked = _refinedHere?.featured;
    final featured = picked != null && _shows(picked)
        ? picked
        : shown.isEmpty
        ? null
        : shown.firstWhere((e) => !e.startsAt.isBefore(dayStart), orElse: () => shown.first);
    // Same rule for the range's list: what starts in range first, then runs already open. Home
    // keeps its own order: an open run by an artist you follow is worth seeing.
    bool starts(StudioEvent e) => !e.startsAt.isBefore(dayStart);
    final listed = (home
            ? shown.where((e) => e != featured)
            : [
                ...shown.where((e) => e != featured && starts(e)),
                ...shown.where((e) => e != featured && !starts(e)),
              ])
        .take(3)
        .toList();
    final following = (browse?.following ?? const <StudioEvent>[]).where(_shows).toList();
    final workshops = shown.where((e) => e.category == 'workshop').toList();
    final exhibitions = shown.where((e) => e.category == 'exhibition').toList();
    // The server's categories are for the view on screen only once its narrowed answer is in;
    // until then they're for everything, so keep the ones with an event on screen. Otherwise
    // the row showed and then vanished when the answer came (1 Dec 2026, "appears and goes
    // blank in a blink").
    final onScreen = {for (final e in shown) e.category};
    final categories = (browse?.categories ?? const <EventCategoryCount>[])
        .where((cat) => cat.upcomingCount > 0)
        .where((cat) => _refinedHere != null || onScreen.contains(cat.id))
        .toList();
    final filtering = _search.text.trim().isNotEmpty || _filters.isActive || _place != 'Near me';

    final service = EventService.instance;
    final body = <Widget>[];
    if (_loading && browse == null) {
      body.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: AspectRatio(
            aspectRatio: 390 / 470,
            child: ColoredBox(color: c.surface),
          ),
        ),
      );
    } else if (_error != null && browse == null) {
      body.add(
        Padding(
          padding: const EdgeInsets.only(top: 120),
          child: StudioEmptyState(
            title: "Events didn't load",
            message: _error,
            actionLabel: 'Try again',
            onAction: _refresh,
          ),
        ),
      );
    } else if ((_browse?.isEmpty ?? true) && _all.isEmpty) {
      body.add(
        Padding(
          padding: const EdgeInsets.only(top: 120),
          child: StudioEmptyState(
            title: 'No events yet',
            message: 'When someone near you hosts an event, it shows up here.',
            actionLabel: 'Host an event',
            onAction: _host,
          ),
        ),
      );
    } else {
      if (featured != null) {
        body.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FeaturedEventCard(
              event: featured,
              onTap: () => openEventDetail(context, featured),
            ),
          ),
        );
      } else {
        final next = filtering ? null : _nextAfterRange;
        final rangeName = _range == EventRange.today ? 'today' : _range.label.toLowerCase();
        // The shortest wider range that would show the next event (All always does).
        final showRange = next == null
            ? null
            : (EventRange.values
                      .where((r) => r.reach > _range.reach && r.includes(next, _now))
                      .toList()
                    ..sort((a, b) => a.reach.compareTo(b.reach)))
                  .firstOrNull;
        body.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 8),
            child: Column(
              children: [
                Text(
                  filtering
                      ? 'No events match. Try another place, search or filter.'
                      : home
                      ? 'Nothing coming up yet.'
                      : next == null
                      ? 'Nothing on $rangeName.'
                      : 'Nothing on $rangeName. Next up: ${next.title}, ${next.scheduleLine}.',
                  textAlign: TextAlign.center,
                  style: StudioType.body15(height: 1.5, color: c.textSecondary),
                ),
                if (next != null) ...[
                  const SizedBox(height: 12),
                  StudioButton(
                    key: const ValueKey('events-next-up'),
                    label: showRange != null ? 'Show ${showRange.label.toLowerCase()}' : 'See it',
                    variant: StudioButtonVariant.outline,
                    height: 40,
                    onPressed: () {
                      if (showRange == null) {
                        openEventDetail(context, next);
                        return;
                      }
                      setState(() => _range = showRange);
                      _refine();
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      }
      if (listed.isNotEmpty) {
        final listTitle = home ? 'For you' : _range.label;
        body.add(
          EventSectionTitle(
            title: listTitle,
            onSeeAll: () => _seeAll(
              listTitle,
              () async => (await service.list(
                scope: switch (_range) {
                  EventRange.home => 'home',
                  EventRange.today => 'today',
                  _ => 'upcoming',
                },
                from: _now,
                to: _range.endFrom(_now),
                city: _place == 'Near me' ? null : _place,
                q: _search.text,
                limit: 50,
                near: home ? await KnownPosition.get() : null,
              )).where((e) => _range.includes(e, _now)).toList(),
            ),
          ),
        );
        for (var i = 0; i < listed.length; i++) {
          if (i > 0) body.add(const SizedBox(height: 14));
          final e = listed[i];
          body.add(
            EventListRow(
              event: e,
              saved: _store.isSaved(e.id),
              onTap: () => openEventDetail(context, e),
              onSave: () => _toggleSaved(e),
              now: _now,
            ),
          );
        }
      }
      void row(String title, List<StudioEvent> events, Future<List<StudioEvent>> Function() load) {
        if (events.isEmpty) return;
        body.add(EventSectionTitle(title: title, onSeeAll: () => _seeAll(title, load)));
        body.add(EventCardRow(children: [for (final e in events.take(10)) _poster(e)]));
      }

      row('From artists you follow', following, () => service.list(scope: 'following'));
      row('Workshops and classes', workshops, () => service.list(category: 'workshop'));
      row('Exhibitions', exhibitions, () => service.list(category: 'exhibition'));
      if (categories.isNotEmpty) {
        body.add(const EventSectionTitle(title: 'Browse by category'));
        body.add(
          EventCardRow(
            bottom: 40,
            children: [
              for (final cat in categories)
                EventCategoryCard(
                  category: cat,
                  onTap: () => _seeAll(
                    EventCategoryCard.nameOf(cat.id),
                    () => service.list(category: cat.id),
                  ),
                ),
            ],
          ),
        );
      }
    }

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: c.textPrimary,
          onRefresh: _refresh,
          child: ListView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 100),
            children: [
              EventsTabHeader(
                place: _place,
                onHost: _host,
                onPlace: _pickPlace,
                onYourEvents: _yourEvents,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: PostPickerSearchField(
                  controller: _search,
                  hintText: 'Search events',
                  height: 44,
                  onChanged: _onSearch,
                ),
              ),
              EventRangeTabs(
                range: _range,
                onRange: (r) {
                  setState(() => _range = r);
                  _refine();
                },
                onFilters: _openFilters,
                filtersActive: _filters.isActive,
              ),
              ..._myEventsSection(),
              ...body,
            ],
          ),
        ),
      ),
    );
  }
}
