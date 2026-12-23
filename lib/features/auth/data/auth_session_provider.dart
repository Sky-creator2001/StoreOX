import 'package:flutter_riverpod/flutter_riverpod.dart';

final authSessionProvider = NotifierProvider<AuthSessionController, bool>(
  AuthSessionController.new,
);

class AuthSessionController extends Notifier<bool> {
  @override
  bool build() => false;

  void signIn() => state = true;

  void signOut() => state = false;
}
