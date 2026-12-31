import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'screens/event_page.dart';
import 'screens/my_events_page.dart';
import 'screens/my_reports_page.dart';
import 'screens/payout_setup_page.dart';
import 'services/push_router_service.dart';
import 'utils/open_at_top_observer.dart';
import 'utils/startup_step.dart';
import 'utils/system_share.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';

import 'services/stripe_setup.dart';
import 'services/auth_session.dart';
import 'services/cache_service.dart';
import 'services/connectivity_service.dart';
import 'services/chat_service.dart';
import 'services/chat_socket_service.dart';
import 'services/deep_link_service.dart';
import 'services/device_service.dart';
import 'services/permission_service.dart';
import 'services/main_nav_service.dart';
import 'services/reels_tab_service.dart';
import 'services/saved_content_store.dart';
import 'services/theme_service.dart';
import 'services/user_service.dart';
import 'utils/app_routes.dart';
import 'utils/app_state_store.dart';
import 'utils/profile_navigation.dart';
import 'theme/app_theme.dart';
import 'widgets/welcome_back.dart';
import 'widgets/dismiss_keyboard_on_tap.dart';
import 'widgets/bottom_nav.dart' show BottomNav, BottomNavIndex;
import 'screens/login_page.dart';
import 'screens/signup_page.dart';
import 'screens/forgot_password_page.dart';
import 'screens/welcome_page.dart';
import 'screens/profile_settings_page.dart';
import 'screens/home_feed_page.dart';
import 'screens/explore_page.dart';
import 'screens/reels_page.dart';
import 'screens/saved_page.dart';
import 'screens/profile_page.dart';
import 'screens/post_page.dart';
import 'screens/drafts_page.dart';
import 'widgets/post_share_type_sheet.dart';
import 'screens/inbox_page.dart';
import 'screens/onboarding/onboarding_page.dart';
import 'screens/edit_profile_page.dart';
import 'screens/address_list_page.dart';
import 'screens/my_orders_page.dart';
import 'screens/my_sales_page.dart';
import 'screens/change_password_page.dart';
import 'screens/change_email_page.dart';
import 'screens/notification_preferences_page.dart';
import 'screens/blocked_users_page.dart';
import 'screens/privacy_settings_page.dart';
import 'screens/terms_page.dart';
import 'screens/debug/studio_gallery_page.dart';
import 'models/auth_user.dart';
import 'models/feed_item.dart';
import 'theme/home_feed_tokens.dart';
import 'utils/scrolls_to_top_on_double_tap.dart';
import 'utils/shell_back.dart';
import 'utils/snappy_page_physics.dart';
import 'utils/require_login.dart';
import 'widgets/keep_alive_tab.dart';
import 'widgets/terms_acceptance_dialog.dart';
import 'widgets/wide_screen_column.dart';
import 'screens/edit_piece_flow.dart';
import 'services/piece_service.dart';

Future<void> main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  // Share anchors the iPad popover on the button just tapped (testing fix #20).
  SystemShare.trackTaps();
  // Keeps the native/web launch splash on screen through the async setup below — without
  // this the generated splash never gets its removal signal on web.
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  // Every step below runs while the splash is held, so one that throws would leave the app on
  // the splash for good (Play rejected a build for "doesn't open or load", 1 Dec 2026). Each one
  // is guarded: a failed step costs that feature, never the launch.
  await runStartupStep('env', () async {
    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {
      // Release builds take the API address from code (ApiConfig); an empty env keeps
      // dotenv.env readable instead of throwing NotInitializedError later.
      dotenv.loadFromString(envString: '', isOptional: true);
      rethrow;
    }
  });
  await runStartupStep('orientation', () => SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]));
  await runStartupStep('session', AuthSession.instance.initialize);
  await runStartupStep('theme', ThemeService.instance.initialize);
  await runStartupStep('cache', CacheService.instance.init);
  await runStartupStep('app state', AppStateStore.instance.initialize);
  await runStartupStep('saved', SavedContentStore.instance.load);
  await runStartupStep('connectivity', ConnectivityService.instance.init,
      timeout: const Duration(seconds: 5));
  await runStartupStep('stripe', StripeSetup.init, timeout: const Duration(seconds: 8));
  await runStartupStep('firebase', Firebase.initializeApp, timeout: const Duration(seconds: 8));
  await runStartupStep('fonts', _loadBundledFonts, timeout: const Duration(seconds: 8));
  FlutterNativeSplash.remove();
  runApp(const Studio3App());
}

/// Loads every Inter/Geist weight the app uses from the asset bundle
/// (`assets/google_fonts/`) before the first frame paints, so no text waits on the network
/// and a first use of a weight never paints in a fallback font with different metrics.
/// Runtime fetching is off so a weight that isn't bundled shows up in debug instead of
/// quietly going back to downloading (restored from before commit 76f4ef9).
Future<void> _loadBundledFonts() async {
  GoogleFonts.config.allowRuntimeFetching = false;
  try {
    for (final weight in const [
      FontWeight.w300,
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
      FontWeight.w800,
    ]) {
      GoogleFonts.inter(fontWeight: weight);
      GoogleFonts.geist(fontWeight: weight);
    }
    await GoogleFonts.pendingFonts();
  } catch (e) {
    debugPrint('Bundled font load failed: $e');
  }
}



class Studio3App extends StatelessWidget {
  const Studio3App({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeService.instance,
      builder: (context, _) {
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: ThemeService.instance.overlay,
          child: MaterialApp(
            title: 'Studio 3 Discover',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            darkTheme: AppTheme.dark,
            themeMode: ThemeService.instance.mode,
            initialRoute: resolveInitialRoute(),
            navigatorObservers: [routeObserver, OpenAtTopObserver()],
            // An emoji fallback for any Text with no style of its own (AppTheme.emojiFallback).
            // System text size follows the phone up to 2.0 and stops there: every screen wraps
            // without clipping up to 2.0 (section 19.1, decided 2026-10-28).
            // On an iPad (or any wide window) the app keeps to a centred, phone-width column
            // (WideScreenColumn; launch checklist 1.5).
            // A tap anywhere but a text field closes the keyboard (DismissKeyboardOnTap).
            builder: (context, child) => DismissKeyboardOnTap(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 2.0,
                child: WideScreenColumn(
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontFamilyFallback: AppTheme.emojiFallback),
                    child: child!,
                  ),
                ),
              ),
            ),
            routes: {
              '/': (context) => const AuthGate(
                    child: MainShell(),
                  ),
              '/login': (context) => const LoginPage(),
              '/signup': (context) {
                final args = ModalRoute.of(context)?.settings.arguments;
                return SignUpPage(initialEmail: args is String ? args : null);
              },
              '/forgot-password': (context) => const ForgotPasswordPage(),
              '/onboarding': (context) => const OnboardingPage(),
              '/welcome': (context) {
                final user = ModalRoute.of(context)?.settings.arguments as AuthUser?;
                return WelcomePage(
                  user: user ?? const AuthUser(username: '', name: 'Artist', email: ''),
                );
              },
              '/profile-settings': (context) => const ProfileSettingsPage(),
              '/edit-profile': (context) => const EditProfilePage(),
              '/addresses': (context) => const AddressListPage(),
              '/orders': (context) => const MyOrdersPage(),
              '/sales': (context) => const MySalesPage(),
              '/change-password': (context) => const ChangePasswordPage(),
              '/change-email': (context) => const ChangeEmailPage(),
              '/notification-preferences': (context) => const NotificationPreferencesPage(),
              '/privacy-settings': (context) => const PrivacySettingsPage(),
              '/blocked-users': (context) => const BlockedUsersPage(),
              '/terms': (context) => const TermsPage(),
              '/payout-setup': (context) => const PayoutSetupPage(),
              '/my-reports': (context) => const MyReportsPage(),
              '/my-events': (context) => const MyEventsPage(),
              '/profile': (context) {
                final args = parseProfileRouteArgs(
                  ModalRoute.of(context)?.settings.arguments,
                );
                if (args == null) return const ProfilePage();
                return ProfilePage(
                  username: args.username,
                  viewerMode: args.viewerMode,
                );
              },
              '/post': (context) => const PostPage(),
              '/drafts': (context) => const DraftsPage(),
              // Inquiries deferred to v2 — legacy /chat route redirects to Conversations inbox.
              '/chat': (context) => const InboxPage(initialTab: InboxTab.chats),
              '/inbox': (context) {
                final tab = ModalRoute.of(context)?.settings.arguments as InboxTab?;
                return InboxPage(initialTab: tab ?? InboxTab.notifications);
              },
              // New-UI component gallery; debug builds only.
              if (kDebugMode)
                StudioGalleryPage.routeName: (context) => const StudioGalleryPage(),
            },
            // A signed-out launch is sign-in alone, with no feed built under it: otherwise it
            // has a back arrow instead of "Look around first", and that hidden feed's gate
            // reacts to the log-in too. Other launches are as Flutter builds them by default.
            onGenerateInitialRoutes: (initial) => [
              if (initial != '/login')
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/'),
                  builder: (_) => const AuthGate(child: MainShell()),
                ),
              if (initial == '/login')
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/login'),
                  builder: (_) => const LoginPage(),
                ),
              if (initial == '/onboarding')
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: '/onboarding'),
                  builder: (_) => const OnboardingPage(),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Sends anyone signed out to sign-in ([kAccountRequired]; without it, guests browse and only a
/// session that just ended goes back to /login), routes non-onboarded accounts to onboarding,
/// and makes accounts agree to the current Terms of Use.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _deviceRegistered = false;
  Timer? _chatWarmDebounce;

  /// A message arrived live: refresh the kept chat list so Messages opens on it (debounced, so
  /// a burst of messages is one refresh).
  void _onMessageForWarmUp(String conversationId, Object message) {
    _chatWarmDebounce?.cancel();
    _chatWarmDebounce = Timer(const Duration(seconds: 2), () {
      unawaited(ChatService.instance.warmUp(force: true));
    });
  }
  late bool _wasLoggedIn = AuthSession.instance.isLoggedIn;
  bool _termsPromptOpen = false;

  @override
  void initState() {
    super.initState();
    AuthSession.instance.addListener(_onSessionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAuth();
      DeepLinkService.instance.start(context);
    });
  }

  @override
  void dispose() {
    _chatWarmDebounce?.cancel();
    AuthSession.instance.removeListener(_onSessionChanged);
    DeepLinkService.instance.dispose();
    PushRouterService.instance.dispose();
    super.dispose();
  }

  void _onSessionChanged() => _checkAuth();

  static Future<void> _ensureSocket() => ChatSocketService.instance.ensureConnected();

  Future<void> _startPush() async {
    await PermissionService.instance.requestNotifications().catchError((_) => false);
    if (!mounted) return;
    await PushRouterService.instance.start(context);
    await DeviceService.instance.registerCurrentDevice();
  }

  void _checkAuth() {
    if (!mounted) return;
    final session = AuthSession.instance;
    // A guest's feed, hidden under sign-in (the launch builds '/' beneath '/login', and a guest
    // opens sign-in over the feed): a log-in or sign-up there replaces it with a fresh shell,
    // whose own gate shows the Terms pop-up or onboarding. Reacting here too would do it twice.
    if (session.isLoggedIn && !_wasLoggedIn && !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    if (session.isLoggedIn && !_deviceRegistered) {
      _deviceRegistered = true;
      // Permission first, registration second — on iOS, asking APNs for a token before
      // the user allows notifications returns null, so the device stayed unregistered
      // until the second launch. Firebase's own permission call (in PushRouterService.start)
      // is the one that registers with APNs, so registration waits for it too.
      _startPush();
      ChatSocketService.instance.connect();
      // Messages ready before it is opened (Instagram-style): the list, requests and recent
      // chats are fetched now, and the list again whenever a message arrives.
      ChatSocketService.instance.onNewMessage(_onMessageForWarmUp);
      unawaited(ChatService.instance.warmUp());
      // One hook for the app's life (it used to be added again on every sign-in). Network
      // back: make sure the socket is up with a current token.
      ConnectivityService.instance.removeReconnectHook(_ensureSocket);
      ConnectivityService.instance.addReconnectHook(_ensureSocket);
    }
    if (!session.isLoggedIn) {
      _deviceRegistered = false;
      _chatWarmDebounce?.cancel();
      ChatService.instance.resetWarmUp();
      ChatSocketService.instance.disconnect();
      // Starting signed out is a guest browsing ([kAccountRequired] is off), and only a
      // session that ends while the app is open (logout, revoked refresh token, account
      // deletion) goes back to sign-in.
      if (kAccountRequired || _wasLoggedIn) {
        _wasLoggedIn = false;
        Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
      }
      return;
    }
    _wasLoggedIn = true;
    if (session.isOnboarded &&
        (session.user?.needsTermsAcceptance ?? false) &&
        !_termsPromptOpen) {
      _termsPromptOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showTermsAcceptanceDialog(context);
        _termsPromptOpen = false;
      });
    }
    if (!session.isOnboarded) {
      if (kDebugMode) {
        final u = session.user;
        debugPrint(
          '[AuthGate] Redirecting to /onboarding — '
          'user.onboardingComplete=${u?.onboardingComplete}, '
          'username=${u?.username}, isLoggedIn=${session.isLoggedIn}',
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red.shade900,
              duration: const Duration(seconds: 6),
              content: Text(
                'DEBUG: bounced to onboarding — '
                'onboardingComplete=${u?.onboardingComplete} '
                'for ${u?.username}',
              ),
            ),
          );
        });
      }
      Navigator.pushNamedAndRemoveUntil(context, '/onboarding', (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  // Page indices for the swipeable sequence, in the bottom bar's order (the user's call,
  // 31 Dec 2026): Home, Explore, Events, then Profile for a signed-in account. Home is one page
  // (its "All"/"Available" tabs switch by tapping only, see `HomePage`). Reels and Saved are not
  // in the sequence: they open over it (`_overlay`) from a video or the Saved button, and a
  // swipe never lands on them.
  static const _kHomePage = 0;
  static const _kDiscoverPage = 1;
  static const _kEventPage = 2;
  static const _kProfilePage = 3;

  // How long after a nav-icon tap a second tap on the same (already active)
  // icon still counts as a double-tap → scroll-to-top-and-refresh.
  static const _kDoubleTapWindow = Duration(milliseconds: 350);

  // Always start on the For You/Home tab, regardless of which tab was last
  // open — matching Instagram's "always opens to the main feed" behavior.
  // A ValueNotifier (rather than a plain int + setState) so nav-index
  // changes only rebuild the BottomNav subtree below, instead of the whole
  // MainShell (which would otherwise also re-run on every avatar reload /
  // auth-session change via the shared setState scope).
  final ValueNotifier<int> _selectedNavIndex =
      ValueNotifier(BottomNavIndex.home);
  late final ValueNotifier<bool> _reelsActive = ValueNotifier(false);

  /// Profile is the page on screen (and nothing over it): it fetches as it comes into view.
  final ValueNotifier<bool> _showProfile = ValueNotifier(false);

  /// Reels or Saved, open over the tabs; the tab under them stays where it was.
  final ValueNotifier<_ShellOverlay> _overlay = ValueNotifier(_ShellOverlay.none);

  /// Saved is built the first time it's opened, then kept (as the tabs are).
  bool _savedOpened = false;

  /// Home is the tab on screen, so only it refreshes when a page over the shell closes.
  final ValueNotifier<bool> _homeVisible = ValueNotifier(true);
  final ValueNotifier<ReelsJumpRequest?> _reelsJumpRequest = ValueNotifier(
    null,
  );

  late final PageController _pageController = PageController(
    initialPage: _kHomePage,
  );
  final HomeFeedStore _homeFeedStore = HomeFeedStore();
  int _currentPage = _kHomePage;

  /// The page a bottom-nav tap is sliding to. Pages passed on the way are not visited:
  /// _onPageChanged ignores them, so Reels never starts playing and the nav highlight
  /// doesn't flicker through tabs the user didn't pick.
  int? _navTarget;

  int? _lastNavTapIndex;
  DateTime? _lastNavTapAt;

  /// The phone's back on the tabs (as on Instagram): other tabs go Home; on Home the first
  /// back goes to the top and refreshes, the next closes the app.
  final ShellBack _back = ShellBack();

  // GlobalKeys so a double-tap on a bottom-nav icon can reach into the
  // already-built page and ask it to scroll to top + refresh
  // (`ScrollsToTopOnDoubleTap`), without rebuilding the page itself.
  final GlobalKey<State<StatefulWidget>> _homeKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _exploreKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _reelsKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _savedKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _eventKey = GlobalKey();
  final GlobalKey<State<StatefulWidget>> _profileKey = GlobalKey();

  // Built once — every page widget is `const` where possible so this list
  // never needs to be reconstructed.
  //
  // Each tab loads the first time it's opened, not before (the PageView only builds the page
  // on screen), and then stays as it was (KeepAliveTab), as on Instagram: coming back shows
  // it at once instead of rebuilding it and loading it again, which flashed the old content
  // away. Guests have no own profile (tapping the avatar asks them to log in instead), and
  // signing in or out replaces this whole shell, so the list is decided once.
  late final List<Widget> _pages = [
    KeepAliveTab(child: HomePage(key: _homeKey, store: _homeFeedStore, visible: _homeVisible)),
    KeepAliveTab(child: ExplorePage(key: _exploreKey)),
    KeepAliveTab(child: EventPage(key: _eventKey)),
    if (AuthSession.instance.isLoggedIn)
      KeepAliveTab(child: ProfilePage(key: _profileKey, visible: _showProfile)),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AuthSession.instance.addListener(_onSessionChanged);
    _selectedNavIndex.addListener(_onNavIndexChanged);
    ReelsTabService.instance.register(_openReelsTab);
    MainNavService.instance.register(
      goHome: _goHome,
      goSaved: _goSaved,
      goExplore: _goExplore,
      goProfile: _goProfile,
      goEvents: _goEvents,
    );
    _loadProfilePhoto();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resumePosting();
      if (mounted && AuthSession.instance.isLoggedIn) showWelcomeBack(context);
    });
  }

  /// Testing fix #2 (2 Dec 2026): iPhone ends the app when photo access is changed in
  /// Settings, and it used to come back on Home. The picker's Settings link left a note;
  /// reopen posting on the tab the person was on.
  void _resumePosting() {
    final back = AppStateStore.instance.takeReturnToPost();
    if (back == null || !mounted || !AuthSession.instance.isLoggedIn) return;
    const tabs = {BottomNavIndex.home, BottomNavIndex.explore, BottomNavIndex.events, BottomNavIndex.profile};
    if (tabs.contains(back.navIndex) && back.navIndex != _selectedNavIndex.value) {
      _onNavTap(back.navIndex);
    }
    final editId = back.editPieceId;
    if (editId != null) {
      _resumeEditing(editId);
      return;
    }
    Navigator.of(context).pushNamed('/post', arguments: back.postType);
  }

  /// The piece that was being edited, fetched again (the edit's unsaved changes went with the
  /// restart). A piece that can't be loaded (deleted, offline) just leaves the tab showing.
  Future<void> _resumeEditing(String pieceId) async {
    try {
      final piece = await PieceService.instance.getById(pieceId, auth: true);
      if (!mounted) return;
      await EditPieceFlow.open(context, piece, loadPiece: PieceService.instance.getById);
    } catch (e) {
      debugPrint('Resume editing $pieceId: $e');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AuthSession.instance.removeListener(_onSessionChanged);
    _selectedNavIndex.removeListener(_onNavIndexChanged);
    ReelsTabService.instance.unregister();
    MainNavService.instance.unregister();
    _selectedNavIndex.dispose();
    _reelsActive.dispose();
    _showProfile.dispose();
    _overlay.dispose();
    _homeVisible.dispose();
    _reelsJumpRequest.dispose();
    _pageController.dispose();
    _homeFeedStore.dispose();
    super.dispose();
  }

  /// Bridges "open this video" call sites (see `lib/utils/reels_route.dart`)
  /// to this shell's own Reels tab, so a video opens by switching tabs in
  /// place — keeping the bottom nav bar visible — instead of covering it
  /// with a full-screen pushed route.
  void _openReelsTab(List<FeedItem> items, int index) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _reelsJumpRequest.value = ReelsJumpRequest(items: items, index: index);
    _showReelsPage();
  }

  void _showReelsPage() => _openOverlay(_ShellOverlay.reels);

  /// Reels' back arrow: the tab it opened over.
  void _leaveReels() => _closeOverlay();

  /// Reels or Saved over the tabs; no tab is highlighted while it shows.
  void _openOverlay(_ShellOverlay overlay) {
    FocusManager.instance.primaryFocus?.unfocus();
    _back.reset();
    if (overlay == _ShellOverlay.saved) _savedOpened = true;
    _overlay.value = overlay;
    _reelsActive.value = overlay == _ShellOverlay.reels;
    _selectedNavIndex.value = BottomNavIndex.none;
  }

  /// Back to the tab under Reels or Saved, as it was.
  void _closeOverlay() {
    if (_overlay.value == _ShellOverlay.none) return;
    _overlay.value = _ShellOverlay.none;
    _reelsActive.value = false;
    final navIndex = _navIndexForPage(_currentPage);
    _selectedNavIndex.value = navIndex;
    AppStateStore.instance.saveNavIndex(navIndex);
  }

  void _goHome() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _onNavTap(BottomNavIndex.home);
  }

  void _goExplore() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _onNavTap(BottomNavIndex.explore);
  }

  void _goProfile() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _onNavTap(BottomNavIndex.profile);
  }

  void _goEvents() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _onNavTap(BottomNavIndex.events);
  }

  void _goSaved() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _openOverlay(_ShellOverlay.saved);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      AppStateStore.instance.saveNavIndex(_selectedNavIndex.value);
    }
    if (state == AppLifecycleState.resumed && AuthSession.instance.isLoggedIn) {
      // Back from the background: the socket's token has likely expired (15 minutes) and
      // the connection may have dropped. Refresh and reconnect as needed.
      unawaited(ChatSocketService.instance.ensureConnected());
      // Messages may have arrived while away: have the list ready before Messages opens.
      unawaited(ChatService.instance.warmUp());
    }
  }

  void _onNavIndexChanged() {
    final nav = _selectedNavIndex.value;
    _homeVisible.value = nav == BottomNavIndex.home;
    _showProfile.value = nav == BottomNavIndex.profile;
    _reelsActive.value = _overlay.value == _ShellOverlay.reels;
  }

  void _onSessionChanged() {
    // Only the avatar (read directly by BottomNav's ValueListenableBuilder
    // below) needs to react to session changes — no setState here avoids
    // rebuilding the whole shell (and therefore every const-canonicalized
    // page reference) for an avatar URL update.
    if (mounted) setState(() {});
  }

  /// The avatar in the bottom bar comes from the session; the cached profile (fetched again
  /// in the background when old) keeps the session's photo current. No uncached request.
  Future<void> _loadProfilePhoto() async {
    if (!AuthSession.instance.isLoggedIn) return;
    try {
      await UserService.instance.getMeCached();
    } catch (_) {
      // Keep placeholder avatar when profile cannot be loaded.
    } finally {
      if (mounted) setState(() {});
    }
  }

  int _navIndexForPage(int page) {
    switch (page) {
      case _kHomePage:
        return BottomNavIndex.home;
      case _kDiscoverPage:
        return BottomNavIndex.explore;
      case _kEventPage:
        return BottomNavIndex.events;
      case _kProfilePage:
        return BottomNavIndex.profile;
      default:
        return BottomNavIndex.none;
    }
  }

  /// The phone's back with only the tabs showing (`ShellBack`).
  void _onSystemBack() {
    // Reels or Saved: back to the tab under it.
    if (_overlay.value != _ShellOverlay.none) {
      _closeOverlay();
      return;
    }
    final onHome = _currentPage == _kHomePage;
    final home = _homeKey.currentState as ScrollsToTopOnDoubleTap?;
    switch (_back.onBack(onHome: onHome, homeAtTop: home?.isScrolledToTop ?? true)) {
      case ShellBackAction.goHome:
        _onNavTap(BottomNavIndex.home);
      case ShellBackAction.refreshHome:
        home?.scrollToTopAndRefresh();
      case ShellBackAction.exit:
        SystemNavigator.pop();
    }
  }

  void _onPageChanged(int page) {
    if (_navTarget != null && page != _navTarget) return; // passing through on a nav tap
    // Covers swipe-to-switch too, not just bottom-nav taps (see _onNavTap).
    FocusManager.instance.primaryFocus?.unfocus();
    if (page != _kHomePage) _back.reset();
    final shown = page != _currentPage;
    _currentPage = page;
    if (shown) {
      final key = switch (page) {
        _kHomePage => _homeKey,
        _kDiscoverPage => _exploreKey,
        _kEventPage => _eventKey,
        _kProfilePage => _profileKey,
        _ => null,
      };
      final state = key?.currentState;
      if (state is ScrollsToTopOnDoubleTap) state.onTabShown();
    }
    final navIndex = _navIndexForPage(page);
    _selectedNavIndex.value = navIndex;
    AppStateStore.instance.saveNavIndex(navIndex);
  }

  Future<void> _openPost() async {
    if (!await requireLogin(
      context,
      title: 'Sign in to post',
      message: 'Enter your email to join. Log in if you already have an account.',
    )) {
      return;
    }
    // "What are you sharing?" (`PostCreate`): Piece, Scene, or Drafts.
    if (mounted) await PostShareTypeSheet.showAndOpenPost(context);
  }

  /// Single tap switches to the tapped section (if not already there).
  /// A second tap on the icon for the section that's *already active*,
  /// within [_kDoubleTapWindow], scrolls that page to top and refreshes it
  /// — matching Instagram's bottom-nav double-tap convention.
  void _onNavTap(int navIndex) {
    // Every tab stays mounted in the PageView/Offstage rather than being
    // disposed on switch, so a field focused on one tab (e.g. the Explore
    // search bar) keeps the keyboard open even after navigating away —
    // dismiss it on every tab switch so no tab ever inherits it.
    FocusManager.instance.primaryFocus?.unfocus();
    final now = DateTime.now();
    final isDoubleTap = _selectedNavIndex.value == navIndex &&
        _lastNavTapIndex == navIndex &&
        _lastNavTapAt != null &&
        now.difference(_lastNavTapAt!) <= _kDoubleTapWindow;
    _lastNavTapIndex = navIndex;
    _lastNavTapAt = now;
    if (navIndex != BottomNavIndex.home) _back.reset();
    // A tab tap closes Reels or Saved over the tabs.
    if (navIndex != BottomNavIndex.post) {
      _overlay.value = _ShellOverlay.none;
      _reelsActive.value = false;
    }

    if (isDoubleTap) {
      _lastNavTapAt = null; // avoid a third tap re-triggering immediately
      _scrollToTopAndRefresh(navIndex);
      return;
    }

    if (navIndex == BottomNavIndex.post) {
      _openPost();
      return;
    }

    if (navIndex == BottomNavIndex.profile && !AuthSession.instance.isLoggedIn) {
      requireLogin(
        context,
        title: 'Sign in to set up your profile',
        message: 'Enter your email to join. Log in if you already have an account.',
      );
      return;
    }
    // The Profile tab fetches its own profile as it comes into view (which also updates the
    // session's photo for the avatar), so no extra request here.
    final targetPage = switch (navIndex) {
      BottomNavIndex.home => _kHomePage,
      BottomNavIndex.explore => _kDiscoverPage,
      BottomNavIndex.events => _kEventPage,
      BottomNavIndex.profile => _kProfilePage,
      _ => _currentPage,
    };
    _selectedNavIndex.value = navIndex;
    AppStateStore.instance.saveNavIndex(navIndex);
    if (targetPage != _currentPage) _slideTo(targetPage);
  }

  /// A tab next door (Home and Explore) slides in. A tab further away (Home to Events passes
  /// Explore) opens at once, as on Instagram: sliding through the pages between meant building
  /// and drawing each one mid-slide, which stuttered, and showing the neighbour first looked
  /// like the wrong page loading.
  void _slideTo(int targetPage) {
    final from = _currentPage;
    _navTarget = targetPage;
    if ((targetPage - from).abs() > 1) {
      _pageController.jumpToPage(targetPage);
      _navTarget = null;
      if (_currentPage != targetPage) _onPageChanged(targetPage);
      return;
    }
    _pageController
        .animateToPage(targetPage, duration: const Duration(milliseconds: 250), curve: Curves.easeOut)
        .whenComplete(() {
          if (_navTarget != targetPage) return;
          _navTarget = null;
          // A swipe that interrupted the slide: settle on wherever the user left it.
          final landed = _pageController.hasClients ? _pageController.page?.round() : null;
          if (landed != null && landed != _currentPage && mounted) _onPageChanged(landed);
        });
  }

  void _scrollToTopAndRefresh(int navIndex) {
    final key = switch (navIndex) {
      BottomNavIndex.home => _homeKey,
      BottomNavIndex.explore => _exploreKey,
      BottomNavIndex.events => _eventKey,
      BottomNavIndex.profile => _profileKey,
      _ => null,
    };
    (key?.currentState as ScrollsToTopOnDoubleTap?)?.scrollToTopAndRefresh();
  }

  @override
  Widget build(BuildContext context) {
    // The phone's back never closes the app from another tab or mid-feed (`ShellBack`).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    return Scaffold(
      backgroundColor: HomeFeedTokens.background,
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView(
            controller: _pageController,
            physics: const SnappyPageScrollPhysics(),
            onPageChanged: _onPageChanged,
            children: _pages,
          ),
          // Reels and Saved over the tabs. Saved is built on its first visit, then kept in an
          // Offstage so its data and scroll position survive; Reels is built only while it
          // shows, so its video player is let go when you leave it.
          Positioned.fill(
            child: ValueListenableBuilder<_ShellOverlay>(
              valueListenable: _overlay,
              builder: (context, overlay, _) => Stack(
                fit: StackFit.expand,
                children: [
                  if (_savedOpened)
                    Offstage(
                      offstage: overlay != _ShellOverlay.saved,
                      child: SavedPage(key: _savedKey, onBack: _closeOverlay),
                    ),
                  if (overlay == _ShellOverlay.reels)
                    ReelsPage(
                      key: _reelsKey,
                      // The video it was opened on (later ones arrive as jump requests).
                      initialItems: _reelsJumpRequest.value?.items,
                      initialIndex: _reelsJumpRequest.value == null || _reelsJumpRequest.value!.items.isEmpty
                          ? 0
                          : _reelsJumpRequest.value!.index.clamp(0, _reelsJumpRequest.value!.items.length - 1),
                      activeListenable: _reelsActive,
                      jumpRequests: _reelsJumpRequest,
                      onBack: _leaveReels,
                    ),
                ],
              ),
            ),
          ),
          ValueListenableBuilder<int>(
            valueListenable: _selectedNavIndex,
            builder: (context, index, _) => BottomNav(
              selectedNavIndex: index,
              onNavTap: _onNavTap,
              avatarUrl: AuthSession.instance.user?.profilePhotoUrl,
            ),
          ),
        ],
      ),
    );
  }
}

/// What is open over the shell's tabs.
enum _ShellOverlay { none, reels, saved }
