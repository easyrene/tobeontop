import 'package:equatable/equatable.dart';

sealed class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => const [];
}

/// "Anmelden" wurde gedrückt: Button-Bereich wird zum Login-Formular.
final class AuthLoginFormOpened extends AuthEvent {
  const AuthLoginFormOpened();
}

/// "Zurück" wurde gedrückt: zurück zu den zwei Buttons.
final class AuthLoginFormClosed extends AuthEvent {
  const AuthLoginFormClosed();
}

/// "Registrieren" wurde gedrückt: Registrierungsformular öffnen.
final class AuthRegisterFormOpened extends AuthEvent {
  const AuthRegisterFormOpened();
}

final class AuthAutoLogon extends AuthEvent {
  const AuthAutoLogon();
}

final class AuthCheckAutoLogon extends AuthEvent {
  const AuthCheckAutoLogon();
}

/// "Abschicken" wurde gedrückt.
final class AuthLoginSubmitted extends AuthEvent {
  const AuthLoginSubmitted({required this.username, required this.password});

  final String username;
  final String password;

  @override
  List<Object?> get props => [username, password];
}

final class AuthRegistrationSubmitted extends AuthEvent {
  const AuthRegistrationSubmitted({
    required this.username,
    required this.email,
    required this.password,
  });

  final String username;
  final String email;
  final String password;

  @override
  List<Object?> get props => [username, email, password];
}

final class AuthSessionExpired extends AuthEvent {
  const AuthSessionExpired(this.username);

  final String username;

  @override
  List<Object?> get props => [username];
}

/// "Weiter ohne" wurde gedrückt.
final class AuthGuestContinued extends AuthEvent {
  const AuthGuestContinued();
}

/// Abmelden (z. B. aus dem Drawer): zurück in den Ausgangszustand.
final class AuthLoggedOut extends AuthEvent {
  const AuthLoggedOut();
}