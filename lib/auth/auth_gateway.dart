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
  Future<String?> getIdToken({bool forceRefresh = false});
  Future<void> signInWithEmail(String email, String password);
  Future<void> signInWithGoogle();
  Future<void> signOut();
}

class SignInCancelled implements Exception {
  const SignInCancelled();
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
  Stream<AuthIdentity?> get userChanges => _auth.authStateChanges().map(_identity);

  /// Returns a short-lived Firebase ID token for authenticated API requests.
  /// The token is never exposed in AuthIdentity or persisted by this gateway.
  @override
  Future<String?> getIdToken({bool forceRefresh = false}) async =>
      _auth.currentUser?.getIdToken(forceRefresh);

  @override
  Future<void> signInWithEmail(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
  }

  @override
  Future<void> signInWithGoogle() async {
    final account = await _googleSignIn.signIn();
    if (account == null) throw const SignInCancelled();
    final tokens = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: tokens.accessToken,
      idToken: tokens.idToken,
    );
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
