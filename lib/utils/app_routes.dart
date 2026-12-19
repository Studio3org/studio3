import '../services/auth_session.dart';

/// Resolves the initial route after app startup or auth.
/// Whether an account is required before anything else. False: App Review rejected the
/// sign-in wall under guideline 5.1.1(v) (9 Oct 2026), so a signed-out launch opens sign-in
/// with "Look around first", guests browse everything public, and account-only actions ask
/// them to log in ([requireLogin]). True brings the wall back (`HandoffAccount`).
const bool kAccountRequired = false;

String resolveInitialRoute() {
  final session = AuthSession.instance;
  // First screen is sign-in (email first).
  if (!session.isLoggedIn) return '/login';
  if (!session.isOnboarded) return '/onboarding';
  return '/';
}

/// After login/signup navigation target.
String resolvePostAuthRoute() {
  final session = AuthSession.instance;
  if (!session.isOnboarded) return '/onboarding';
  return '/';
}
