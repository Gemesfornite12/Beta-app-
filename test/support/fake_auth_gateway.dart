import 'dart:async';

import 'package:omnistudio_flutter_prototype/auth/auth_gateway.dart';

/// In-memory test double. Tests never initialize Firebase or contact services.
class FakeAuthGateway implements AuthGateway {
  FakeAuthGateway({AuthIdentity? initialUser}) : _user = initialUser;

  AuthIdentity? _user;
  final StreamController<AuthIdentity?> _changes =
      StreamController<AuthIdentity?>.broadcast(sync: true);
  int emailSignInCalls = 0;
  int googleSignInCalls = 0;
  int createAccountCalls = 0;
  int passwordResetCalls = 0;
  int signOutCalls = 0;
  String? lastEmail;
  String? lastPassword;
  String? lastDisplayName;
  String? lastResetEmail;
  bool rejectSignIn = false;

  @override
  AuthIdentity? get currentUser => _user;

  @override
  Stream<AuthIdentity?> get userChanges => Stream<AuthIdentity?>.multi((controller) {
        controller.add(_user);
        final subscription = _changes.stream.listen(controller.add);
        controller.onCancel = subscription.cancel;
      });

  @override
  Future<void> signInWithEmail(String email, String password) async {
    emailSignInCalls++;
    lastEmail = email.trim();
    lastPassword = password;
    if (rejectSignIn) throw StateError('mock sign-in rejected');
    _setUser(AuthIdentity(uid: 'mock-email-user', email: lastEmail));
  }

  @override
  Future<void> createAccountWithEmail({required String displayName, required String email, required String password}) async {
    createAccountCalls++;
    lastDisplayName = displayName.trim();
    lastEmail = email.trim();
    lastPassword = password;
    if (rejectSignIn) throw StateError('mock account creation rejected');
    _setUser(AuthIdentity(uid: 'mock-created-user', email: lastEmail, displayName: lastDisplayName));
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    passwordResetCalls++;
    lastResetEmail = email.trim();
    if (rejectSignIn) throw StateError('mock password reset rejected');
  }

  @override
  Future<void> signInWithGoogle() async {
    googleSignInCalls++;
    if (rejectSignIn) throw StateError('mock sign-in rejected');
    _setUser(const AuthIdentity(uid: 'mock-google-user', email: 'mock@example.test'));
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _setUser(null);
  }

  void _setUser(AuthIdentity? next) {
    _user = next;
    _changes.add(next);
  }

  Future<void> dispose() => _changes.close();
}
