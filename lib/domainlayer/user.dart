import 'package:be_on_top/domainlayer/tokenSession.dart';
import 'package:objectbox/objectbox.dart';

@Entity()
class User {
  @Id()
  int id = 0;
  String? username;
  String? email;
  String? token;
  String? refreshToken;
  String? tokenType;
  DateTime? expiresAt;

  TokenSession? getTokenSession() {
    if (token == null ||
        token!.isEmpty ||
        refreshToken == null ||
        refreshToken!.isEmpty ||
        tokenType == null ||
        tokenType!.isEmpty ||
        expiresAt == null) {
      return null;
    }
    return TokenSession(
      accessToken: token!,
      refreshToken: refreshToken!,
      tokenType: tokenType!,
      expiresAt: expiresAt!,
    );
  }
}
