import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_link_config.dart';

import '../models/piece_summary.dart';
import '../models/post_summary.dart';
import '../models/user_profile.dart';
import '../services/auth_session.dart';
import '../services/chat_socket_service.dart';
import '../services/main_nav_service.dart';
import '../services/piece_service.dart';
import '../services/post_service.dart';
import '../services/report_service.dart';
import '../services/series_service.dart';
import '../services/social_service.dart';
import '../services/user_service.dart';
import '../theme/studio_colors.dart';
import 'conversation_thread_page.dart';
import 'follow_list_page.dart';
import '../widgets/content_actions_sheet.dart';
import '../widgets/delete_confirmation_dialog.dart';
import '../widgets/piece_detail/hide_from_collection.dart';
import '../widgets/profile_avatar_preview_sheet.dart';
import '../widgets/studio/studio_action_row.dart';
import '../widgets/studio/studio_icon.dart';
import '../widgets/studio/studio_sheet.dart';
import 'profile/models/profile_series_data.dart';
import 'profile/new_series_page.dart';
import 'profile/profile_all_series_page.dart';
import 'series_view_page.dart';
import 'profile/profile_constants.dart';
import '../widgets/follow_button.dart';
import 'profile/widgets/profile_header.dart';
import 'profile/widgets/profile_hero.dart';
import 'profile/widgets/profile_locked_placeholder.dart';
import 'profile/widgets/profile_tab_content.dart';
import 'profile/widgets/profile_tabs.dart';
import 'profile/widgets/profile_viewer_mode_capsule.dart';
import 'reels_page.dart' show routeObserver;
import 'seller_analytics_page.dart';
import '../utils/require_login.dart';
import '../utils/scrolls_to_top_on_double_tap.dart';
import '../utils/system_share.dart';

/// Artist profile — own tab or pushed public profile by [username].
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.username, this.viewerMode = false, this.visible});

  /// When null, loads the signed-in user's profile (bottom-nav tab).
  final String? username;

  /// The own Profile tab: whether it is showing (the shell keeps it mounted while hidden).
  /// Each time it comes back into view its counts are fetched again. Null: always showing.
  final ValueListenable<bool>? visible;

  /// When true, loads public profile data and hides owner-only actions.
  final bool viewerMode;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with RouteAware, ScrollsToTopOnDoubleTap<ProfilePage> {
  final _scrollController = ScrollController();
  String _tab = 'pieces';
  UserProfile? _profile;
  List<PieceSummary> _pieces = [];
  List<PostSummary> _scenes = [];
  /// The Collection tab: what they've bought (BACKEND_CHANGES B37).
  List<PieceSummary> _collection = [];
  List<ProfileSeriesData> _series = [];
  bool _tabContentLoading = false;
  bool? _lastKnownSeller;
  bool _piecesLoaded = false;
  bool _scenesLoaded = false;
  bool _collectionLoaded = false;
  bool _seriesLoaded = false;

  /// Tabs (and `series`) that have come back from the server at least once. Unlike the
  /// flags above it isn't cleared by a refresh, so an empty tab keeps its empty state while
  /// it reloads instead of flashing the skeleton.
  final Set<String> _loadedOnce = {};

  /// Set once someone picks a tab, so a reload never moves them (a collector with no pieces
  /// opens on Collection, `ProfileCollector`).
  bool _tabPicked = false;
  bool _followBusy = false;
  int _profileLoadAttempts = 0;

  bool get _isTabContext => widget.username == null;

  bool get _isOwnProfile {
    if (_isTabContext) return true;
    final sessionUser = AuthSession.instance.user?.username;
    return sessionUser != null && sessionUser == widget.username;
  }

  bool get _isPushedRoute => widget.username != null;

  @override
  void initState() {
    super.initState();
    _lastKnownSeller = AuthSession.instance.sellerEnabled;
    if (_isTabContext) {
      AuthSession.instance.addListener(_onSessionChanged);
    }
    _seedContentFromCache();
    _loadProfileShell();
    PieceService.instance.collectionRevision.addListener(_onCollectionChanged);
    if (_isTabContext) {
      widget.visible?.addListener(_onVisibilityChanged);
      UserService.instance.meRevision.addListener(_onMeChanged);
      ChatSocketService.instance.onNotificationNew(_onLiveNotification);
    }
  }

  bool get _isVisible => widget.visible?.value ?? true;

  /// A page was closed while this tab was hidden: reload everything when it shows.
  bool _reloadOnShow = false;

  /// The own counts changed while hidden: fetch the profile when it shows.
  bool _shellDirty = false;
  DateTime? _shellFetchedAt;
  bool _shellRefreshing = false;
  Timer? _shellDebounce;

  void _onVisibilityChanged() {
    if (!mounted || !_isVisible) return;
    if (_reloadOnShow) {
      _reloadOnShow = false;
      _shellDirty = false;
      _reloadAfterReturn();
      return;
    }
    // Tapping Profile again and again doesn't fetch each time: a fetch within the last few
    // seconds (and nothing new since) is enough.
    final last = _shellFetchedAt;
    if (!_shellDirty && last != null && DateTime.now().difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _refreshOwnShell();
  }

  /// This account followed or unfollowed someone (anywhere in the app).
  void _onMeChanged() => _refreshOwnShell();

  /// Someone followed this account (or asked to): the follower count moved.
  void _onLiveNotification(Map<String, dynamic> json) {
    final type = json['type'] as String?;
    if (type == 'follow' || type == 'follow_request') _refreshOwnShell();
  }

  /// The own profile's header (counts), fetched from the server without a spinner. Hidden:
  /// left for when it shows. A burst of triggers makes one request; one already running
  /// isn't doubled.
  void _refreshOwnShell() {
    if (!mounted || !_isTabContext) return;
    if (!_isVisible) {
      _shellDirty = true;
      return;
    }
    _shellDebounce?.cancel();
    _shellDebounce = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      if (_shellRefreshing) {
        _shellDirty = true;
        return;
      }
      _shellRefreshing = true;
      _shellDirty = false;
      try {
        await _loadProfileShell(silent: true, force: true);
      } finally {
        _shellRefreshing = false;
      }
      if (mounted && _shellDirty && _isVisible) _refreshOwnShell();
    });
  }

  /// Their own Collection (not viewer mode) shows the pieces they hid, dimmed, with Unhide
  /// (B32, decision D1). Visitors and viewer mode never get them.
  bool get _showsHiddenCollection => _isOwnProfile && !widget.viewerMode;

  /// A piece was hidden or brought back somewhere (a piece page's ⋯, Undo): reload their own
  /// Collection next time it shows, or now if it is showing.
  void _onCollectionChanged() {
    if (!mounted || !_showsHiddenCollection) return;
    _collectionLoaded = false;
    if (_tab == 'collection') _loadActiveTab(force: true);
  }

  Future<void> _unhide(PieceSummary piece) async {
    await unhideFromMyCollection(context, piece.id);
  }

  /// Paints Profile's tabs instantly from whatever's already cached (if
  /// anything) instead of an empty/skeleton state on cold app start — the
  /// cached service calls in `_loadActiveTab` still run once `_profile`
  /// resolves to confirm/silently refresh this. Deliberately doesn't set
  /// the `*Loaded` flags: that's what lets `_loadActiveTab` still run for
  /// real, which is what actually wires up the background refresh.
  void _seedContentFromCache() {
    final username = widget.username ?? AuthSession.instance.user?.username;
    if (username == null) return;
    final pieces = PieceService.instance.peekUserPiecesCached(username);
    if (pieces != null) _pieces = pieces;
    final scenes = PostService.instance.peekUserPostsCached(username);
    if (scenes != null) _scenes = scenes;
    final series = SeriesService.instance.peekUserSeriesCached(username);
    if (series != null) {
      _series = series.map(ProfileSeriesData.fromSeries).toList();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isTabContext) {
      routeObserver.subscribe(this, ModalRoute.of(context) as PageRoute);
    }
  }

  @override
  void dispose() {
    PieceService.instance.collectionRevision.removeListener(_onCollectionChanged);
    if (_isTabContext) {
      AuthSession.instance.removeListener(_onSessionChanged);
      routeObserver.unsubscribe(this);
      widget.visible?.removeListener(_onVisibilityChanged);
      UserService.instance.meRevision.removeListener(_onMeChanged);
      ChatSocketService.instance.offNotificationNew(_onLiveNotification);
    }
    _shellDebounce?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void scrollToTopAndRefresh() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
    _loadProfile();
  }

  @override
  void didPopNext() {
    // The own tab, hidden behind another tab: nothing to refresh on screen now; it reloads
    // when it shows (the page closed may have been opened from anywhere).
    if (_isTabContext && !_isVisible) {
      _reloadOnShow = true;
      return;
    }
    _reloadAfterReturn();
  }

  void _reloadAfterReturn() {
    _resetTabCache();
    _loadProfileShell(silent: true, force: _isTabContext);
    _loadActiveTab(force: true);
  }

  void _onSessionChanged() {
    if (!_isTabContext) return;
    final seller = AuthSession.instance.sellerEnabled;
    if (seller == _lastKnownSeller) return;
    _lastKnownSeller = seller;
    if (!mounted) return;
    _resetTabCache();
    _loadProfileShell(silent: true);
    _loadActiveTab(force: true);
  }

  void _resetTabCache() {
    _piecesLoaded = false;
    _scenesLoaded = false;
    _collectionLoaded = false;
    _seriesLoaded = false;
  }

  /// [force]: the own profile from the server, not the cache (its counts may have moved).
  Future<void> _loadProfileShell({bool silent = false, bool force = false}) async {
    try {
      final UserProfile profile;
      if (_isTabContext || (_isOwnProfile && !widget.viewerMode)) {
        if (_isTabContext) _shellFetchedAt = DateTime.now();
        profile = await UserService.instance.getMeCached(
          forceRefresh: force,
          onBackgroundUpdate: (fresh) {
            if (!mounted) return;
            setState(() {
              _profile = fresh;
              _lastKnownSeller = fresh.sellerEnabled;
            });
          },
        );
      } else {
        profile = await UserService.instance.getPublicProfile(widget.username!);
      }
      if (!mounted) return;
      _profileLoadAttempts = 0;
      setState(() {
        _profile = profile;
        _lastKnownSeller = profile.sellerEnabled;
        // `ProfileCollector`: "No pieces or Scenes, so it opens on Collection."
        if (!_tabPicked &&
            !profile.isLocked &&
            !profile.sellerEnabled &&
            profile.role == 'collector' &&
            profile.piecesCount == 0) {
          _tab = 'collection';
        }
      });
      // Locked (private, not-yet-approved) profiles never fetch tab content
      // — the backend gates those endpoints the same way, so there's
      // nothing to show and no point firing the requests.
      if (!silent && !profile.isLocked) _loadActiveTab();
    } catch (_) {
      // Keep session-backed shell visible when profile cannot be loaded, but
      // don't get stuck there forever — a cold backend or a momentary
      // network blip is common on the very first load, and nothing else
      // (short of a manual pull-to-refresh) would otherwise retry it.
      if (_profile == null && mounted && _profileLoadAttempts < 3) {
        _profileLoadAttempts++;
        final attempt = _profileLoadAttempts;
        Future.delayed(Duration(seconds: 2 * attempt), () {
          if (mounted && _profile == null) _loadProfileShell(silent: silent);
        });
      }
    }
  }

  Future<void> _loadProfile() async {
    _resetTabCache();
    await _loadProfileShell();
    if (_profile?.isLocked != true) {
      await _loadActiveTab(force: true);
    }
  }

  Future<void> _loadActiveTab({bool force = false}) async {
    // [_loadProfile] awaits the shell first: the page may be gone by then (store check,
    // 19 Dec 2026: setState after dispose when leaving a profile mid-refresh).
    if (!mounted) return;
    final profile = _profile;
    if (profile == null) return;

    final tab = _tab;
    if (tab == 'pieces' && (_piecesLoaded && !force)) return;
    if (tab == 'scenes' && (_scenesLoaded && !force)) return;
    if (tab == 'collection' && (_collectionLoaded && !force)) return;

    // Only show the loading flag when this tab is truly empty — if a cache
    // peek (or a prior load) already put content on screen, the cached
    // fetch below resolves near-instantly and refreshes silently, so a
    // spinner would just be a flash for nothing.
    final hasVisibleData = switch (tab) {
      'pieces' => _pieces.isNotEmpty,
      'scenes' => _scenes.isNotEmpty,
      'collection' => _collection.isNotEmpty,
      _ => false,
    };
    if (!hasVisibleData) setState(() => _tabContentLoading = true);

    // The Series shelf sits at the top of Pieces (no Series tab), so its series come with it.
    if (tab == 'pieces') _loadSeries(profile, force: force);

    try {
      if (tab == 'pieces') {
        final pieces = await PieceService.instance.getUserPiecesCached(
          profile.username,
          forceRefresh: force,
          onBackgroundUpdate: (fresh) {
            if (!mounted) return;
            setState(() => _pieces = fresh);
          },
        );
        if (!mounted) return;
        setState(() {
          _pieces = pieces;
          _piecesLoaded = true;
          _loadedOnce.add('pieces');
          _tabContentLoading = false;
        });
      } else if (tab == 'scenes') {
        final scenes = await PostService.instance.getUserPostsCached(
          profile.username,
          forceRefresh: force,
          onBackgroundUpdate: (fresh) {
            if (!mounted) return;
            setState(() => _scenes = fresh);
          },
        );
        if (!mounted) return;
        setState(() {
          _scenes = scenes;
          _scenesLoaded = true;
          _loadedOnce.add('scenes');
          _tabContentLoading = false;
        });
      } else if (tab == 'collection') {
        final collection = await PieceService.instance.getUserCollection(
          profile.username,
          includeHidden: _showsHiddenCollection,
        );
        if (!mounted) return;
        setState(() {
          _collection = collection;
          _collectionLoaded = true;
          _loadedOnce.add('collection');
          _tabContentLoading = false;
        });
      } else {
        if (mounted) setState(() => _tabContentLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _tabContentLoading = false);
    }
  }

  /// The profile's series for the shelf on Pieces. Quiet: a failure leaves the shelf off.
  Future<void> _loadSeries(UserProfile profile, {bool force = false}) async {
    if (_seriesLoaded && !force) return;
    try {
      final series = await SeriesService.instance.getUserSeriesCached(
        profile.username,
        forceRefresh: force,
        onBackgroundUpdate: (fresh) {
          if (!mounted) return;
          setState(() => _series = fresh.map(ProfileSeriesData.fromSeries).toList());
        },
      );
      if (!mounted) return;
      setState(() {
        _series = series.map(ProfileSeriesData.fromSeries).toList();
        _seriesLoaded = true;
        _loadedOnce.add('series');
      });
    } catch (_) {
      // No shelf, but Pieces can still say it's empty.
      if (mounted) setState(() => _loadedOnce.add('series'));
    }
  }

  /// See all on the Series shelf: every series on this profile (+ New series on your own).
  void _openAllSeries(UserProfile? profile, {required bool own}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileAllSeriesPage(
          series: _series,
          onSeriesTap: (series) => _openSeries(series, profile),
          onNewSeries: !own || profile == null
              ? null
              : () async => await _newSeries(profile) ? _series : null,
        ),
      ),
    );
  }

  /// + New series (testing fix #19): pick pieces, name it; the shelf reloads. True once made.
  Future<bool> _newSeries(UserProfile profile) async {
    final made = await NewSeriesPage.open(context, _pieces);
    if (made == null || !mounted) return false;
    await _loadSeries(profile, force: true);
    // Pieces carry their series (B45); refresh so the next pick shows the move.
    if (_tab == 'pieces') _loadActiveTab(force: true);
    return true;
  }

  void _onTabChanged(String tab) {
    setState(() {
      _tab = tab;
      _tabPicked = true;
    });
    _loadActiveTab();
  }

  FollowState get _followState {
    final profile = _profile;
    if (profile == null) return FollowState.none;
    if (profile.isFollowing) return FollowState.following;
    if (profile.followRequestPending) return FollowState.pending;
    return FollowState.none;
  }

  /// Optimistic: the button and the follower count move at once, the server is asked,
  /// and its answer settles it — a private account answers "requested" (Requested, no new
  /// follower). A failure puts both back and says so.
  Future<void> _toggleFollow() async {
    final before = _profile;
    if (before == null || _followBusy) return;
    final wasFollowing = before.isFollowing;
    final wasFollowingOrPending = wasFollowing || before.followRequestPending;
    setState(() {
      _followBusy = true;
      _profile = wasFollowingOrPending
          ? before.copyWith(
              isFollowing: false,
              followRequestPending: false,
              followersCount: wasFollowing ? (before.followersCount - 1).clamp(0, 1 << 30) : null,
            )
          // A private account's answer is a request: the guess is Following until then.
          : before.copyWith(isFollowing: true, followersCount: before.followersCount + 1);
    });
    try {
      if (wasFollowingOrPending) {
        // Unfollow also cancels a still-pending request — same endpoint.
        await SocialService.instance.unfollow(before.username);
      } else {
        final result = await SocialService.instance.follow(before.username);
        if (!mounted) return;
        final current = _profile ?? before;
        setState(() {
          _profile = current.copyWith(
            isFollowing: result.following,
            followRequestPending: result.requested,
            followersCount: result.following ? before.followersCount + 1 : before.followersCount,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      final current = _profile ?? before;
      setState(() {
        _profile = current.copyWith(
          isFollowing: before.isFollowing,
          followRequestPending: before.followRequestPending,
          followersCount: before.followersCount,
        );
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Something went wrong: $e')));
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  void _onAvatarTap(String? avatarUrl) {
    showProfileAvatarPreview(
      context,
      avatarUrl: avatarUrl,
      allowChange: _isOwnProfile && !widget.viewerMode,
      onChanged: () async {
        _resetTabCache();
        await _loadProfileShell(silent: true);
      },
    );
  }

  void _onTapFollowStat(FollowListTab tab) {
    final username =
        _profile?.username ??
        widget.username ??
        AuthSession.instance.user?.username;
    if (username == null || username.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FollowListPage(username: username, initialTab: tab),
      ),
    );
  }

  Future<void> _onMessageTap() async {
    if (widget.viewerMode) {
      _showViewerModePreviewSnackBar();
      return;
    }
    final target = _profile;
    if (target == null) return;
    if (!await requireLogin(
      context,
      title: 'Sign in to message',
      message: 'Log in or create a free account to message artists.',
    )) {
      return;
    }
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ConversationThreadPage(
          otherPartyUsername: target.username,
          otherPartyName: target.name,
          otherPartyAvatarUrl: target.profilePhotoUrl,
        ),
      ),
    );
  }

  Future<void> _onEditProfileTap() async {
    // The same screen Settings opens; reload afterwards as the ⋯ path does.
    await Navigator.pushNamed(context, '/edit-profile');
    if (!mounted) return;
    _resetTabCache();
    await _loadProfileShell(silent: true);
  }

  /// The gear on your own profile (`ProfileOwn`): Settings, then reload as before.
  Future<void> _openSettings() async {
    await Navigator.pushNamed(context, '/profile-settings');
    if (mounted) {
      _resetTabCache();
      await _loadProfileShell(silent: true);
      await _loadActiveTab(force: true);
    }
  }

  /// The chart on your own seller profile: the Insights page Settings › Insights opens, with
  /// the all-time counts (the `Insights` board itself waits on BACKEND_CHANGES; plan 0.3).
  Future<void> _openInsights() async {
    SellerAnalytics? analytics;
    try {
      analytics = await UserService.instance.getSellerAnalytics();
    } catch (_) {
      // Opened anyway; the counts show as dashes.
    }
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SellerAnalyticsPage(
          savesCount: analytics?.savesCount,
          likesCount: analytics?.likesCount,
          inquiriesCount: analytics?.inquiriesCount,
          salesCount: analytics?.salesCount,
        ),
      ),
    );
  }

  Future<void> _onShareProfileTap(BuildContext buttonContext) async {
    final profile = _profile;
    final username = profile?.username ?? AuthSession.instance.user?.username;
    if (username == null || username.isEmpty) return;
    final name = (profile?.name ?? AuthSession.instance.user?.name ?? '').trim();
    // The backend's profile page (B46): opens the app, or shows the profile in a preview.
    final url = AppLinkConfig.profileUrl(username);
    await SystemShare.text(buttonContext, '${name.isEmpty ? '@$username' : name} on Studio 3\n\n$url');
  }

  Future<void> _onFollowTap() async {
    if (widget.viewerMode) {
      _showViewerModePreviewSnackBar();
      return;
    }
    if (!await requireLogin(
      context,
      title: 'Sign in to follow',
      message: 'Log in or create a free account to follow artists.',
    )) {
      return;
    }
    if (mounted) _toggleFollow();
  }

  Future<void> _deletePiece(PieceSummary piece) async {
    final confirmed = await showDeleteConfirmationDialog(
      context,
      itemLabel: 'piece',
    );
    if (confirmed != true || !mounted) return;

    // Optimistic: remove immediately (same pattern as
    // detail_save_state.dart's like/save toggles), roll back on failure
    // instead of waiting on the network before the UI reflects the delete.
    final pieceIndex = _pieces.indexWhere((p) => p.id == piece.id);
    setState(() {
      if (pieceIndex != -1) _pieces = List.of(_pieces)..removeAt(pieceIndex);
    });
    try {
      await PieceService.instance.delete(piece.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (pieceIndex != -1) {
          _pieces = List.of(_pieces)
            ..insert(pieceIndex.clamp(0, _pieces.length), piece);
        }
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to delete piece: $e')));
    }
  }

  Future<void> _deleteScene(PostSummary post) async {
    final confirmed = await showDeleteConfirmationDialog(
      context,
      itemLabel: 'scene',
    );
    if (confirmed != true || !mounted) return;

    final index = _scenes.indexWhere((p) => p.id == post.id);
    setState(() {
      if (index != -1) _scenes = List.of(_scenes)..removeAt(index);
    });
    try {
      await PostService.instance.delete(post.id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (index != -1) {
          _scenes = List.of(_scenes)
            ..insert(index.clamp(0, _scenes.length), post);
        }
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to delete scene: $e')));
    }
  }

  Future<void> _publishPiece(PieceSummary piece) async {
    try {
      final updated = await PieceService.instance.update(piece.id, {
        'status': 'live',
      });
      if (!mounted) return;
      setState(() {
        final index = _pieces.indexWhere((p) => p.id == piece.id);
        if (index != -1) _pieces = List.of(_pieces)..[index] = updated;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to publish piece: $e')));
    }
  }

  Future<void> _publishScene(PostSummary post) async {
    try {
      final updated = await PostService.instance.update(post.id, {
        'status': 'live',
      });
      if (!mounted) return;
      setState(() {
        final index = _scenes.indexWhere((p) => p.id == post.id);
        if (index != -1) _scenes = List.of(_scenes)..[index] = updated;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to publish scene: $e')));
    }
  }

  /// No board of its own: built as `ConvMenu` (person header, then Block and Report as
  /// Ink rows with outline icons; no red outside status).
  void _showProfileActionsSheet(UserProfile? profile) {
    if (profile == null) return;
    final name = profile.name.trim().isEmpty ? profile.handle : profile.name;
    showStudioSheet<void>(
      context: context,
      builder: (sheetContext) => StudioSheet(
        horizontalPadding: 24,
        gap: 6,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: StudioActionSheetPerson(
              name: name,
              handle: profile.handle,
              avatarUrl: profile.profilePhotoUrl,
            ),
          ),
          StudioActionRow(
            icon: StudioIcons.block,
            title: 'Block $name',
            onTap: () {
              Navigator.pop(sheetContext);
              confirmBlockUser(
                context,
                username: profile.username,
                onBlocked: () {
                  if (mounted) Navigator.pop(context);
                },
              );
            },
          ),
          StudioActionRow(
            icon: StudioIcons.report,
            title: 'Report',
            onTap: () {
              Navigator.pop(sheetContext);
              showReportSheet(
                context,
                target: ReportTarget.user(profile.username),
              );
            },
          ),
        ],
      ),
    );
  }


  /// The series page (restored from before commit 76f4ef9).
  void _openSeries(ProfileSeriesData series, UserProfile? profile) {
    final id = series.id;
    if (id == null || id.isEmpty) return;
    final own = AuthSession.instance.user?.username == profile?.username && !widget.viewerMode;
    Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SeriesViewPage(
          seriesId: id,
          initialName: series.name,
          initialPieceCount: series.pieceCount,
          initialCoverUrl: series.stackUrls.isNotEmpty ? series.stackUrls.first : null,
          authorName: profile?.name,
          authorUsername: profile?.username,
          isOwner: own,
        ),
      ),
    ).then((deleted) {
      // The series was deleted from its page (BACKEND_CHANGES B15): its pieces are ungrouped.
      if (deleted == true && mounted) _loadProfile();
    });
  }

  void _onBackToHome() {
    if (MainNavService.instance.goHome()) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _showViewerModePreviewSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This is a preview of your public profile')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final bottomPad =
        (_isPushedRoute ? safeBottom + 24 : safeBottom + 100) +
        (widget.viewerMode ? 56 : 0);
    final profile = _profile;
    final sessionUser = AuthSession.instance.user;
    final isOwnProfile = _isOwnProfile;
    final showPublicActions = widget.viewerMode || !isOwnProfile;
    // Only borrow the viewer's own session data while `_profile` is still
    // loading for their own profile — otherwise viewing another artist's
    // profile flashes the viewer's own name/handle/seller state first.
    final sellerEnabled =
        profile?.sellerEnabled ??
        (isOwnProfile ? AuthSession.instance.sellerEnabled : false);

    // `ProfileCollector`: someone who signed up to collect and has not turned on
    // seller mode.
    final collectorMode = !sellerEnabled && profile?.role == 'collector';

    // `ProfilePrivate` / `ProfileRequested`: someone private the viewer doesn't follow.
    final locked = profile != null && profile.isLocked && !isOwnProfile;

    final name =
        profile?.name ?? (isOwnProfile ? sessionUser?.name : null) ?? '';
    final handle =
        profile?.handle ??
        (isOwnProfile && sessionUser != null ? '@${sessionUser.username}' : '');
    final coverUrl = profile?.coverPhotoUrl;
    final avatarUrl = profile?.profilePhotoUrl;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: context.studio.background,
        body: Stack(
          children: [
            RefreshIndicator(
              onRefresh: _loadProfile,
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: ProfileHero(
                      width: width,
                      coverUrl: coverUrl,
                      avatarUrl: avatarUrl,
                      showDefaultCover: profile != null,
                      onBack: _onBackToHome,
                      // `ProfileOwn`: the gear (Settings) in place of More, and the chart
                      // (Insights) beside it for a seller.
                      onSettings: isOwnProfile && _isTabContext ? _openSettings : null,
                      onInsights: isOwnProfile && _isTabContext && !widget.viewerMode && sellerEnabled
                          ? _openInsights
                          : null,
                      onMore: !isOwnProfile && !widget.viewerMode && _isPushedRoute
                          ? () => _showProfileActionsSheet(profile)
                          : null,
                      onAvatarTap: () => _onAvatarTap(avatarUrl),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: ProfileHeader(
                      name: name,
                      handle: handle,
                      followingCount: profile?.followingCount ?? 0,
                      followersCount: profile?.followersCount ?? 0,
                      bio: profile?.bio ?? '',
                      piecesCount: profile?.piecesCount ?? _pieces.length,
                      scenesCount: _scenes.length,
                      savesCount: profile?.savesCount,
                      collectedCount: profile?.collectedCount,
                      sellerMode: sellerEnabled,
                      // A private account is never a seller: its stats are a collector's.
                      collectorMode: collectorMode || locked,
                      isOwnProfile: !showPublicActions,
                      followState: _followState,
                      // Optimistic follow: the new label shows at once, not a spinner;
                      // _toggleFollow ignores taps while the request is out.
                      followBusy: false,
                      onFollow: showPublicActions
                          ? _onFollowTap
                          : null,
                      onMessage: showPublicActions ? _onMessageTap : null,
                      onEditProfile: showPublicActions ? null : _onEditProfileTap,
                      onShare: showPublicActions
                          ? null
                          : () => _onShareProfileTap(context),
                      onTapFollowing: () =>
                          _onTapFollowStat(FollowListTab.following),
                      onTapFollowers: () =>
                          _onTapFollowStat(FollowListTab.followers),
                      locked: locked,
                      // Under the username for a seller who has posted (`NoteProfileSeller`).
                      mediums: sellerEnabled && (profile?.piecesCount ?? 0) > 0
                          ? profile!.profileMediums
                          : const [],
                      artistsCount: profile?.artistsCount,
                      showFollowing: profile?.followingKnown ?? true,
                      showStats: profile?.statsKnown ?? true,
                      showMessage: !locked || profile.messagePermission == 'everyone',
                    ),
                  ),
                  if (locked)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        kProfileHorizontalPad,
                        0,
                        kProfileHorizontalPad,
                        bottomPad,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: ProfileLockedPlaceholder(
                          requested: profile.followRequestPending,
                          firstName: name.trim().split(RegExp(r'\s+')).first,
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: ProfileTabs(
                        currentTab: _tab,
                        onTabChanged: _onTabChanged,
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        kProfileHorizontalPad,
                        // Pieces and Collection set their own gaps under the tabs.
                        _tab == 'scenes' ? kProfileGridTopGap : 0,
                        kProfileHorizontalPad,
                        bottomPad,
                      ),
                      sliver: ProfileTabContent(
                        currentTab: _tab,
                        seriesItems: _series,
                        pieces: _pieces,
                        scenes: _scenes,
                        // Hidden pieces only ever come back on their own Collection.
                        collection: _showsHiddenCollection
                            ? _collection
                            : _collection.where((p) => !p.hidden).toList(),
                        onUnhideCollectionPiece: _showsHiddenCollection ? _unhide : null,
                        loading: _tabContentLoading,
                        loadedOnce: _tab == 'pieces'
                            ? _loadedOnce.containsAll(const ['pieces', 'series'])
                            : _loadedOnce.contains(_tab),
                        isOwnProfile: isOwnProfile && !widget.viewerMode,
                        onDeletePiece: _deletePiece,
                        onDeleteScene: _deleteScene,
                        onPublishPiece: _publishPiece,
                        onPublishScene: _publishScene,
                        onSeeAllSeries: () =>
                            _openAllSeries(profile, own: isOwnProfile && !widget.viewerMode),
                        onSeriesTap: (series) => _openSeries(series, profile),
                        onNewSeries: isOwnProfile && !widget.viewerMode && profile != null
                            ? () => _newSeries(profile)
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.viewerMode)
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, safeBottom + 16),
                  child: const ProfileViewerModeCapsule(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
