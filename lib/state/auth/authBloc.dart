import 'dart:async';

import 'package:be_on_top/datalayer/authRepository.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'authState.dart';

// ───────────────────────── Events ─────────────────────────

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

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc(this._repository) : super(const AuthState()) {
    on<AuthLoginFormOpened>(
      (event, emit) => emit(const AuthState(status: AuthStatus.formVisible)),
    );
    on<AuthRegisterFormOpened>(
      (event, emit) => emit(
        const AuthState(status: AuthStatus.formVisible, isRegistration: true),
      ),
    );
    on<AuthLoginFormClosed>((event, emit) => emit(const AuthState()));
    on<AuthGuestContinued>(
      (event, emit) => emit(const AuthState(status: AuthStatus.guest)),
    );
    on<AuthLoggedOut>((event, emit) => emit(const AuthState()));
    on<AuthSessionExpired>(
      (event, emit) => emit(
        AuthState(
          status: AuthStatus.formVisible,
          username: event.username,
          errorMessage: 'Die Sitzung ist abgelaufen. Bitte erneut anmelden.',
          requiresReauthentication: true,
        ),
      ),
    );
    on<AuthLoginSubmitted>(_onSubmitted);
    on<AuthRegistrationSubmitted>(_onRegistrationSubmitted);
    _sessionExpiredSubscription = _repository.sessionExpired.listen(
      (username) => add(AuthSessionExpired(username)),
    );
  }

  final AuthRepository _repository;
  late final StreamSubscription<String> _sessionExpiredSubscription;

  @override
  Future<void> close() {
    _sessionExpiredSubscription.cancel();
    return super.close();
  }

  Future<void> _onSubmitted(
    AuthLoginSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    // Doppelte Klicks während des Requests ignorieren.
    if (state.status == AuthStatus.loading) return;

    final requiresReauthentication = state.requiresReauthentication;
    emit(
      AuthState(
        status: AuthStatus.loading,
        username: event.username,
        requiresReauthentication: requiresReauthentication,
      ),
    );
    try {
      final user = await _repository.login(
        username: event.username,
        password: event.password,
      );
      emit(
        AuthState(
          status: AuthStatus.authenticated,
          user: user,
          username: event.username,
          requiresReauthentication: requiresReauthentication,
        ),
      );
    } on AuthException catch (e) {
      emit(
        AuthState(
          status: AuthStatus.failure,
          errorMessage: e.message,
          username: event.username,
          requiresReauthentication: requiresReauthentication,
        ),
      );
    }
  }

  Future<void> _onRegistrationSubmitted(
    AuthRegistrationSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    if (state.status == AuthStatus.loading) return;

    emit(const AuthState(status: AuthStatus.loading, isRegistration: true));
    try {
      await _repository.register(
        username: event.username,
        email: event.email,
        password: event.password,
      );
      emit(
        const AuthState(
          status: AuthStatus.registrationSuccess,
          isRegistration: true,
        ),
      );
    } on AuthException catch (e) {
      emit(
        AuthState(
          status: AuthStatus.failure,
          errorMessage: e.message,
          isRegistration: true,
        ),
      );
    }
  }
}
