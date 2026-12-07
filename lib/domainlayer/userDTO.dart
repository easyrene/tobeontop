import 'package:be_on_top/domainlayer/user.dart';
import 'package:equatable/equatable.dart';

/// Benutzer, wie ihn der Login-Service zurückgibt.
///
/// Erwartetes JSON (Felder bei Bedarf an deinen Service anpassen):
/// ```json
/// { "id": 42, "username": "max", "email": "max@example.com", "token": "..." }
/// ```
class UserDTO extends Equatable {
  const UserDTO({
    required this.id,
    required this.username,
    this.email,
    this.token,
  });

  final String id;
  final String username;
  final String? email;
  final String? token;

  factory UserDTO.fromJson(Map<String, dynamic> json) {
    return UserDTO(
      id: json['id'].toString(),
      username: json['username'] as String,
      email: json['email'] as String?,
      token: json['token'] as String?,
    );
  }

  User convertUserDTOtoUser() {
    User user = User();
    user.email = email;
    user.token = token;
    user.username = username;
    return user;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    if (email != null) 'email': email,
    if (token != null) 'token': token,
  };

  @override
  List<Object?> get props => [id, username, email, token];
}