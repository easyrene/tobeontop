import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/auth/authEvent.dart';
import 'package:be_on_top/state/auth/authState.dart';
import 'package:be_on_top/ui/common/constants.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/main/mainpage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'handwritingText.dart';

// ---------------------------------------------------------------------------
// Konstanten
// ---------------------------------------------------------------------------

const _guestLabel = 'Weiter ohne anmelden';
const _animationDuration = Duration(milliseconds: 250);
// ---------------------------------------------------------------------------
// Auth-State-Hilfen
// ---------------------------------------------------------------------------

/// Formular statt Buttons, solange Login läuft, fehlgeschlagen ist oder
/// gerade erfolgreich war.
bool _isFormVisible(AuthState s) => switch (s.status) {
  AuthStatus.formVisible ||
  AuthStatus.loading ||
  AuthStatus.failure ||
  AuthStatus.registrationSuccess ||
  AuthStatus.authenticated => true,
  _ => false,
};

/// Nur auf Statuswechsel reagieren, die Navigation oder Feedback auslösen.
bool _shouldHandleAuthChange(AuthState previous, AuthState current) =>
    previous.status != current.status &&
        (current.status == AuthStatus.authenticated ||
            current.status == AuthStatus.guest ||
            current.status == AuthStatus.registrationSuccess ||
            (current.status == AuthStatus.failure && current.isRegistration));

void _handleAuthChange(BuildContext context, AuthState state) {
  switch (state.status) {
    case AuthStatus.authenticated:
    case AuthStatus.guest:
    // Login erfolgreich oder "Weiter ohne": bestehende Standardseite öffnen.
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute<void>(builder: (_) => MainPage()));
    case AuthStatus.registrationSuccess:
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Registrierung erfolgreich.')),
        );
      context.read<AuthBloc>().add(const AuthLoginFormOpened());
    case AuthStatus.failure:
      _showRegistrationFailedDialog(context, state.errorMessage);
    default:
      break;
  }
}

void _showRegistrationFailedDialog(BuildContext context, String? message) {
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Registrierung fehlgeschlagen'),
      content: Text(message ?? 'Die Registrierung ist fehlgeschlagen.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Seite
// ---------------------------------------------------------------------------

class StartupPage extends StatelessWidget {
  const StartupPage({super.key});

  @override
  Widget build(BuildContext context) {

    //final hasStoredUser = context.read<AuthBloc>().state.user != null;
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: _shouldHandleAuthChange,
      listener: _handleAuthChange,
      child: BlocBuilder<AuthBloc, AuthState>(
        builder: (context, state) {
          if (state.status == AuthStatus.initial) {

          }
      return Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                24,
                0,
                24,
                MediaQuery.viewInsetsOf(context).bottom + 10,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Image.asset(
                      'assets/images/applogo3.png',
                      width: 350,
                      height: 350,
                    ),
                    const SizedBox(height: 24),
                    const HandwritingText(),
                    const SizedBox(height: 24),
                    state.status == AuthStatus.initial
                        ? autoLogon(context)
                        : const _AuthSection(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );},)
    );
  }

  Widget autoLogon(BuildContext context) {
    context.read<AuthBloc>().add(const AuthAutoLogon());
    return  WidgetFactory.createLoadingWidget();
  }

}

// ---------------------------------------------------------------------------
// Unterer Bereich: Buttons / Formular / Links
// ---------------------------------------------------------------------------

/// Unterer Bereich: zwei Buttons oder Login-Formular, plus kleine Links.
class _AuthSection extends StatelessWidget {
  const _AuthSection();

  @override
  Widget build(BuildContext context) {
    final showForm = context.select<AuthBloc, bool>(
          (bloc) => _isFormVisible(bloc.state),
    );
    final requiresReauthentication = context.select<AuthBloc, bool>(
          (bloc) => bloc.state.requiresReauthentication,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: _animationDuration,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: _animationDuration,
            child: showForm
                ? const _LoginForm(key: ValueKey('form'))
                : const _ChoiceButtons(key: ValueKey('choice')),
          ),
        ),
        const SizedBox(height: 8),
        _SecondaryLinks(
          showBack: showForm && !requiresReauthentication,
          requiresReauthentication: requiresReauthentication,
        ),
      ],
    );
  }
}

class _ChoiceButtons extends StatelessWidget {
  const _ChoiceButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<AuthBloc>();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PrimaryButton(
          onPressed: () => bloc.add(const AuthLoginFormOpened()),
          child: const Text('Anmelden'),
        ),
        const SizedBox(height: 12),
        _GuestButton(onPressed: () => bloc.add(const AuthGuestContinued())),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Wiederverwendbare Buttons
// ---------------------------------------------------------------------------

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.onPressed, required this.child});

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: kblue,
          foregroundColor: Colors.white,
          disabledBackgroundColor: kblueLight,
          disabledForegroundColor: Colors.white,
          shape: const StadiumBorder(),
          textStyle: kbuttonTextStyle,
        ),
        child: child,
      ),
    );
  }
}

class _GuestButton extends StatelessWidget {
  const _GuestButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: kblack,
          side: const BorderSide(color: kblack, width: 1.5),
          shape: const StadiumBorder(),
          textStyle: kbuttonTextStyle,
        ),
        child: const Text(_guestLabel),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Login-/Registrierungsformular
// ---------------------------------------------------------------------------

class _LoginForm extends StatefulWidget {
  const _LoginForm({super.key});

  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _username.text = context.read<AuthBloc>().state.username ?? '';
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final authBloc = context.read<AuthBloc>();
    final username = _username.text.trim();
    authBloc.add(
      authBloc.state.isRegistration
          ? AuthRegistrationSubmitted(
        username: username,
        email: _email.text.trim(),
        password: _password.text,
      )
          : AuthLoginSubmitted(username: username, password: _password.text),
    );
  }

  // --- Dekoration & Validierung -------------------------------------------

  OutlineInputBorder _border(Color color, {double width = 1.5}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide(color: color, width: width),
      );

  InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: suffix,
      floatingLabelStyle: const TextStyle(color: kblue),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      border: _border(kblueLight),
      enabledBorder: _border(kblueLight),
      focusedBorder: _border(kblueBright, width: 2),
    );
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Pflichtfeld' : null;

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Pflichtfeld';
    if (!_emailPattern.hasMatch(email)) {
      return 'Bitte eine gültige E-Mail-Adresse eingeben';
    }
    return null;
  }

  // --- Felder ---------------------------------------------------------------

  Widget _usernameField({required bool busy}) => TextFormField(
    controller: _username,
    enabled: !busy,
    autocorrect: false,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.username],
    decoration: _decoration('Benutzername', Icons.person_outline),
    validator: _required,
  );

  Widget _emailField({required bool busy}) => TextFormField(
    controller: _email,
    enabled: !busy,
    autocorrect: false,
    keyboardType: TextInputType.emailAddress,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.email],
    decoration: _decoration('E-Mail', Icons.email_outlined),
    validator: _validateEmail,
  );

  Widget _passwordField({required bool busy}) => TextFormField(
    controller: _password,
    enabled: !busy,
    obscureText: _obscure,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.done,
    autofillHints: const [AutofillHints.password],
    onFieldSubmitted: (_) => _submit(),
    decoration: _decoration(
      'Passwort',
      Icons.lock_outline,
      suffix: IconButton(
        tooltip: _obscure ? 'Anzeigen' : 'Verbergen',
        icon: Icon(
          _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => _obscure = !_obscure),
      ),
    ),
    validator: _required,
  );

  // --- Build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        final busy =
            state.status == AuthStatus.loading ||
                state.status == AuthStatus.authenticated;
        final isRegistration = state.isRegistration;
        final errorMessage = state.errorMessage;

        return Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _usernameField(busy: busy),
              const SizedBox(height: 12),
              if (isRegistration) ...[
                _emailField(busy: busy),
                const SizedBox(height: 12),
              ],
              _passwordField(busy: busy),
              if (errorMessage != null && !isRegistration)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    errorMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              _PrimaryButton(
                onPressed: busy ? null : _submit,
                child: busy
                    ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
                    : Text(isRegistration ? 'Registrieren' : 'Anmelden'),
              ),
              if (state.requiresReauthentication) ...[
                const SizedBox(height: 12),
                _GuestButton(
                  onPressed: busy
                      ? null
                      : () => context.read<AuthBloc>().add(
                    const AuthGuestContinued(),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Sekundäre Links
// ---------------------------------------------------------------------------

/// Kleine Links unter den Buttons: "Registrieren" und (im Formular) "Zurück".
class _SecondaryLinks extends StatelessWidget {
  const _SecondaryLinks({
    required this.showBack,
    required this.requiresReauthentication,
  });

  final bool showBack;
  final bool requiresReauthentication;

  @override
  Widget build(BuildContext context) {
    final busy = context.select<AuthBloc, bool>(
          (bloc) => bloc.state.status == AuthStatus.loading,
    );
    final isRegistration = context.select<AuthBloc, bool>(
          (bloc) => bloc.state.isRegistration,
    );
    final bloc = context.read<AuthBloc>();

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!requiresReauthentication)
          _LinkButton(
            label: isRegistration ? 'Anmelden' : 'Registrieren',
            color: kblue,
            onPressed: busy
                ? null
                : () => bloc.add(
              isRegistration
                  ? const AuthLoginFormOpened()
                  : const AuthRegisterFormOpened(),
            ),
          ),
        if (showBack && !requiresReauthentication) ...[
          const Text('·', style: TextStyle(color: Colors.black38)),
          _LinkButton(
            label: 'Zurück',
            color: kblack,
            onPressed: busy
                ? null
                : () => bloc.add(const AuthLoginFormClosed()),
          ),
        ],
      ],
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        textStyle: klinkTextStyle,
        visualDensity: VisualDensity.compact,
      ),
      child: Text(label),
    );
  }
}