import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Minimal identity data exposed to the UI; no profile/database writes happen here.
class AuthIdentity {
  const AuthIdentity({required this.uid, this.email, this.displayName});

  final String uid;
  final String? email;
  final String? displayName;
}

abstract interface class AuthGateway {
  AuthIdentity? get currentUser;
  Stream<AuthIdentity?> get userChanges;
  Future<void> signInWithEmail(String email, String password);
  Future<void> createAccountWithEmail({required String displayName, required String email, required String password});
  Future<void> sendPasswordResetEmail(String email);
  Future<void> signInWithGoogle();
  Future<void> signOut();
}

class SignInCancelled implements Exception {
  const SignInCancelled();
}

class AuthFlowException implements Exception {
  const AuthFlowException(this.code);
  final String code;
}

/// Firebase Authentication adapter used by the production app.
class FirebaseAuthGateway implements AuthGateway {
  FirebaseAuthGateway({FirebaseAuth? auth, GoogleSignIn? googleSignIn})
      : _auth = auth ?? FirebaseAuth.instance,
        _googleSignIn = googleSignIn ?? GoogleSignIn(scopes: const ['email']);

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;

  AuthIdentity? _identity(User? user) => user == null
      ? null
      : AuthIdentity(uid: user.uid, email: user.email, displayName: user.displayName);

  @override
  AuthIdentity? get currentUser => _identity(_auth.currentUser);

  @override
  Stream<AuthIdentity?> get userChanges => _auth.userChanges().map(_identity);

  @override
  Future<void> signInWithEmail(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
  }

  @override
  Future<void> createAccountWithEmail({required String displayName, required String email, required String password}) async {
    final credential = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    await credential.user?.updateDisplayName(displayName.trim());
    await credential.user?.reload();
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  @override
  Future<void> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    if (account == null) throw const SignInCancelled();
    final tokens = await account.authentication;
    if ((tokens.idToken == null || tokens.idToken!.isEmpty) && (tokens.accessToken == null || tokens.accessToken!.isEmpty)) {
      throw const AuthFlowException('google_tokens_missing');
    }
    final credential = GoogleAuthProvider.credential(accessToken: tokens.accessToken, idToken: tokens.idToken);
    await _auth.signInWithCredential(credential);
  }

  @override
  Future<void> signOut() async {
    try {
      await _googleSignIn.signOut();
    } finally {
      await _auth.signOut();
    }
  }
}
