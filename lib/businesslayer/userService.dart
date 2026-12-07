import 'package:be_on_top/domainlayer/user.dart';

import 'businessRepository.dart';

class UserService {
  UserService._internal();
  static final UserService _instance = UserService._internal();
  factory UserService() => _instance;

  Future<User?> getUser() async {
    return await BusinessRepository.get().getUser();
  }

}