import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/auth_session.dart';
import '../utils/app_routes.dart';
import '../utils/auth_validators.dart';
import '../widgets/auth_ui.dart';
import '../widgets/studio/studio.dart';
import 'login_password_page.dart';
import 'signup_page.dart';

/// The first screen (`SignInFirst` / `SignInFirstDark`): the haze, the large logo, and at the
/// bottom an "Email or username" field (placeholder you@email.com) and Continue, grey until it
/// holds an email or a username. The board says Email; a username works too, as it did before
/// the new sign-in and as the server's password log-in still allows (Play review, 2 Dec 2026).
/// Below Continue, "Look around first" lets a guest browse without an account (App Store
/// guideline 5.1.1(v), rejection of 9 Oct 2026), unless [kAccountRequired]. The Terms agreement
/// happens in profile setup, before the account is created.
///
/// Continue checks the email (BACKEND_CHANGES B30): a new one goes to the code and profile steps,
/// a known one to Welcome back. When the server can't say (one without the check, or it
/// couldn't be reached), Welcome back opens and links to creating an account. A username goes
/// straight to Welcome back for its password: the emailed code needs an email.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _identifierController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final remembered = AuthSession.instance.rememberedLoginIdentifier;
    if (remembered != null && _validIdentifier(remembered)) {
      _identifierController.text = remembered;
    }
  }

  @override
  void dispose() {
    _identifierController.dispose();
    super.dispose();
  }

  /// What was typed, as the server takes it: an email, or a username without a leading @.
  static String _identifierOf(String text) {
    final value = text.trim();
    return value.startsWith('@') && !value.substring(1).contains('@') ? value.substring(1) : value;
  }

  static final _usernameShape = RegExp(r'^[a-zA-Z0-9_.]{3,}$');

  static bool _validIdentifier(String text) {
    final identifier = _identifierOf(text);
    return identifier.contains('@')
        ? AuthValidators.email(identifier) == null
        : _usernameShape.hasMatch(identifier);
  }

  bool get _valid => _validIdentifier(_identifierController.text);

  bool _checking = false;

  Future<void> _continue() async {
    if (!_valid || _checking) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final identifier = _identifierOf(_identifierController.text);
    if (!identifier.contains('@')) {
      await LoginPasswordPage.open(context, identifier);
      return;
    }
    final email = identifier;
    setState(() => _checking = true);
    final exists = await AuthService.instance.emailExists(email);
    if (!mounted) return;
    setState(() => _checking = false);
    if (exists == false) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => SignUpPage(initialEmail: email, startAtCode: true)),
      );
    } else {
      await LoginPasswordPage.open(context, email, accountKnown: exists == true);
    }
  }

  /// Guests browse everything public (App Store guideline 5.1.1(v)); an account-only action
  /// asks them to log in then ([requireLogin]).
  void _lookAround() {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final canPop = Navigator.of(context).canPop();
    return SignInLaunchScaffold(
      showBackButton: canPop,
      form: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StudioUnderlineField(
            label: 'Email or username',
            controller: _identifierController,
            hint: 'you@email.com',
            valueSize: 16,
            labelColor: c.textTertiary,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email, AutofillHints.username],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _continue(),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          AuthPrimaryButton(label: 'Continue', enabled: _valid, loading: _checking, onPressed: _continue),
          // Only as the first screen: opened from a guest's "Sign in to continue", back
          // already returns to browsing.
          if (!kAccountRequired && !canPop) ...[
            const SizedBox(height: 4),
            AuthGhostButton(label: 'Look around first', onPressed: _lookAround),
          ],
        ],
      ),
    );
  }
}
