import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/constants.dart';
import '../l10n/l10n.dart';
import '../models/user_model.dart';
import 'firestore_service.dart';

class AuthService {
  AuthService(this._auth, this._firestore);

  final FirebaseAuth _auth;
  final FirestoreService _firestore;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<UserModel?> getCurrentUserProfile() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    return _firestore.getUser(user.uid);
  }

  Future<UserModel> signInWithEmail(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _ensureProfile(cred.user!);
  }

  /// Without a profile the app cannot create or join a family, so everyone who
  /// signs in gets one.
  Future<UserModel> _ensureProfile(User user) async {
    final existing = await _firestore.getUser(user.uid);
    if (existing != null) return existing;
    final profile = UserModel(
      uid: user.uid,
      displayName: user.displayName ?? 'Family Member',
      phone: user.phoneNumber ?? '',
      email: user.email ?? '',
      photoURL: user.photoURL ?? '',
      role: UserRole.member,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _firestore.createUser(profile);
    return profile;
  }

  /// Only call this once the person has agreed to the terms.
  Future<UserModel> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String phone = '',
    String dateOfBirth = '',
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    await cred.user!.updateDisplayName(displayName.trim());
    final user = UserModel(
      uid: cred.user!.uid,
      displayName: displayName.trim(),
      phone: phone.trim(),
      email: email.trim(),
      photoURL: '',
      role: UserRole.member,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      dateOfBirth: dateOfBirth.trim().isEmpty ? null : dateOfBirth.trim(),
      isMinor: dateOfBirth.trim().isEmpty
          ? false
          : dateOfBirthIsMinor(dateOfBirth.trim()),
      acceptedTerms: termsVersion,
    );
    await _firestore.createUser(user);
    return user;
  }

  Future<void> sendPasswordReset(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> startPhoneVerification(String phoneNumber) async {
    await _auth.verifyPhoneNumber(
      phoneNumber: phoneNumber,
      verificationCompleted: (_) {},
      verificationFailed: (_) {},
      codeSent: (_, __) {},
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  Future<UserModel> verifyPhoneOtp({
    required String verificationId,
    required String smsCode,
  }) async {
    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );
    final cred = await _auth.signInWithCredential(credential);
    return _ensureProfile(cred.user!);
  }

  Future<UserModel> signInWithGoogle() async {
    final googleUser = await GoogleSignIn().signIn();
    if (googleUser == null) {
      throw FirebaseAuthException(
        code: 'google-cancelled',
        message: l10n.googleSignInWasCancelled,
      );
    }
    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    final cred = await _auth.signInWithCredential(credential);
    return _ensureProfile(cred.user!);
  }

  /// Whether [deleteAccount] needs the person's password.
  bool get hasPassword =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;

  /// Deletes the sign-in for good. That starts `eraseDeletedAccount` in
  /// `functions/`, which removes everything stored about the person.
  ///
  /// Firebase only allows this soon after signing in. Without a password to
  /// prove it, `requires-recent-login` means signing in again first.
  Future<void> deleteAccount({String? password}) async {
    final user = _auth.currentUser;
    if (user == null) return;
    if (password != null && user.email != null) {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
    }
    await _unlistPhoneNumber(user.uid);
    await user.delete();
  }

  /// The server also does this, but nobody should reach a deleted account in
  /// the meantime. It must not keep anyone from deleting theirs.
  Future<void> _unlistPhoneNumber(String uid) async {
    try {
      final profile = await _firestore.getUser(uid).timeout(const Duration(seconds: 5));
      if (profile == null) return;
      await _firestore.listPhoneNumber(profile, null).timeout(const Duration(seconds: 5));
    } catch (e) {
      // ignore: avoid_print
      print('[Auth] could not unlist the phone number: $e');
    }
  }

  Future<void> signOut() async {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {
      // Only matters to people who used Google. It must not keep anyone signed in.
    }
    await _auth.signOut();
  }
}

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(
    FirebaseAuth.instance,
    ref.watch(firestoreServiceProvider),
  );
});

final authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(authServiceProvider).authStateChanges();
});

final currentUserProfileProvider = StreamProvider<UserModel?>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    data: (user) {
      if (user == null) return Stream.value(null);
      return ref.watch(firestoreServiceProvider).watchUser(user.uid);
    },
    loading: () => Stream.value(null),
    error: (_, __) => Stream.value(null),
  );
});
