import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/auth/authState.dart';
import 'package:be_on_top/ui/mainpage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'handwritingText.dart';

const _black = Color(0xFF000000);
const _blue = Color(0xFF018EDE);
const _blueBright = Color(0xFF03A9F4);
const _blueLight = Color(0xFF81D4FA);

const _buttonTextStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);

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

class StartupPage extends StatelessWidget {
  const StartupPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (previous, current) =>
          previous.status != current.status &&
          (current.status == AuthStatus.authenticated ||
              current.status == AuthStatus.guest ||
              current.status == AuthStatus.registrationSuccess ||
              (current.status == AuthStatus.failure && current.isRegistration)),
      listener: (context, state) {
        if (state.status == AuthStatus.authenticated ||
            state.status == AuthStatus.guest) {
          // Login erfolgreich oder "Weiter ohne": bestehende Standardseite öffnen.
          Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => MainPage()),
          );
        } else if (state.status == AuthStatus.registrationSuccess) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(content: Text('Registrierung erfolgreich.')),
            );
        } else if (state.status == AuthStatus.failure) {
          showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Registrierung fehlgeschlagen'),
              content: Text(
                state.errorMessage ?? 'Die Registrierung ist fehlgeschlagen.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      Image.asset(
                        'assets/images/applogo3.png',
                        width: 350,
                        height: 350,
                      ),
                      const SizedBox(height: 24),
                      const HandwritingText(),
                      const Spacer(flex: 4),
                      const _AuthSection(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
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
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: () => bloc.add(const AuthLoginFormOpened()),
            style: FilledButton.styleFrom(
              backgroundColor: _blue,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              textStyle: _buttonTextStyle,
            ),
            child: const Text('Anmelden'),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton(
            onPressed: () => bloc.add(const AuthGuestContinued()),
            style: OutlinedButton.styleFrom(
              foregroundColor: _black,
              side: const BorderSide(color: _black, width: 1.5),
              shape: const StadiumBorder(),
              textStyle: _buttonTextStyle,
            ),
            child: const Text('Weiter ohne anmelden'),
          ),
        ),
      ],
    );
  }
}

class _LoginForm extends StatefulWidget {
  const _LoginForm({super.key});

  @override
  State<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<_LoginForm> {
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
    if (authBloc.state.isRegistration) {
      authBloc.add(
        AuthRegistrationSubmitted(
          username: _username.text.trim(),
          email: _email.text.trim(),
          password: _password.text,
        ),
      );
    } else {
      authBloc.add(
        AuthLoginSubmitted(
          username: _username.text.trim(),
          password: _password.text,
        ),
      );
    }
  }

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
      floatingLabelStyle: const TextStyle(color: _blue),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      border: _border(_blueLight),
      enabledBorder: _border(_blueLight),
      focusedBorder: _border(_blueBright, width: 2),
    );
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Pflichtfeld' : null;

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
              TextFormField(
                controller: _username,
                enabled: !busy,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: _decoration('Benutzername', Icons.person_outline),
                validator: _required,
              ),
              const SizedBox(height: 12),
              if (isRegistration) ...[
                TextFormField(
                  controller: _email,
                  enabled: !busy,
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  decoration: _decoration('E-Mail', Icons.email_outlined),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (email.isEmpty) return 'Pflichtfeld';
                    if (!RegExp(
                      r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                    ).hasMatch(email)) {
                      return 'Bitte eine gültige E-Mail-Adresse eingeben';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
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
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: _required,
              ),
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
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: _blue,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: _blueLight,
                    disabledForegroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: _buttonTextStyle,
                  ),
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
              ),
              if (state.requiresReauthentication) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => context.read<AuthBloc>().add(
                            const AuthGuestContinued(),
                          ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _black,
                      side: const BorderSide(color: _black, width: 1.5),
                      shape: const StadiumBorder(),
                      textStyle: _buttonTextStyle,
                    ),
                    child: const Text('Weiter ohne anmelden'),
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
    final authState = context.select<AuthBloc, AuthState>((bloc) => bloc.state);
    final busy = authState.status == AuthStatus.loading;
    final isRegistration = authState.isRegistration;

    const textStyle = TextStyle(fontSize: 13);

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!requiresReauthentication)
          TextButton(
            onPressed: busy
                ? null
                : () => context.read<AuthBloc>().add(
                    isRegistration
                        ? const AuthLoginFormOpened()
                        : const AuthRegisterFormOpened(),
                  ),
            style: TextButton.styleFrom(
              foregroundColor: _blue,
              textStyle: textStyle,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(isRegistration ? 'Anmelden' : 'Registrieren'),
          ),
        if (showBack && !requiresReauthentication) ...[
          const Text('·', style: TextStyle(color: Colors.black38)),
          TextButton(
            onPressed: busy
                ? null
                : () =>
                      context.read<AuthBloc>().add(const AuthLoginFormClosed()),
            style: TextButton.styleFrom(
              foregroundColor: _black,
              textStyle: textStyle,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Zurück'),
          ),
        ],
      ],
    );
  }
}
