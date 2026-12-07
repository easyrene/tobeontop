import 'package:be_on_top/domainlayer/user.dart';
import 'package:equatable/equatable.dart';

enum AuthStatus {
  initial,
  formVisible,
  loading,
  authenticated,
  registrationSuccess,
  guest,
  failure,
}

class AuthState extends Equatable {
  const AuthState({
    this.status = AuthStatus.initial,
    this.user,
    this.errorMessage,
    this.isRegistration = false,
    this.username,
    this.requiresReauthentication = false,
  });

  final AuthStatus status;
  final User? user;
  final String? errorMessage;
  final bool isRegistration;
  final String? username;
  final bool requiresReauthentication;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  @override
  List<Object?> get props => [
    status,
    user,
    errorMessage,
    isRegistration,
    username,
    requiresReauthentication,
  ];
}
