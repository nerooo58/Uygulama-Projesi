import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../../features/friends/friends_repository.dart';
import 'auth_error_message.dart';

enum InitialVerificationPhase { sending, sent, failed }

class InitialVerificationState {
  const InitialVerificationState._({
    required this.phase,
    this.sentAt,
    this.errorMessage,
    this.errorCode,
  });

  const InitialVerificationState.sending()
    : this._(phase: InitialVerificationPhase.sending);

  const InitialVerificationState.sent(DateTime sentAt)
    : this._(phase: InitialVerificationPhase.sent, sentAt: sentAt);

  const InitialVerificationState.failed({
    required String message,
    String? code,
  }) : this._(
         phase: InitialVerificationPhase.failed,
         errorMessage: message,
         errorCode: code,
       );

  final InitialVerificationPhase phase;
  final DateTime? sentAt;
  final String? errorMessage;
  final String? errorCode;
}

class AuthService {
  AuthService([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  bool _languageApplied = false;

  final ValueNotifier<InitialVerificationState?> initialVerificationNotifier =
      ValueNotifier<InitialVerificationState?>(null);

  Stream<User?> get userChanges => _auth.userChanges();

  User? get currentUser => _auth.currentUser;

  ValueListenable<InitialVerificationState?> get initialVerificationState =>
      initialVerificationNotifier;

  Future<void> ensureTurkishLanguageCode() async {
    if (_languageApplied) return;
    try {
      await _auth.setLanguageCode('tr');
      _languageApplied = true;
    } catch (_) {
      // Language preference is best-effort and must never block verification.
    }
  }

  Future<void> createAccount({
    required String email,
    required String password,
  }) async {
    await ensureTurkishLanguageCode();
    initialVerificationNotifier.value = null;

    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user;
    if (user != null && !user.emailVerified) {
      initialVerificationNotifier.value =
          const InitialVerificationState.sending();
      try {
        await user.sendEmailVerification();
        initialVerificationNotifier.value = InitialVerificationState.sent(
          DateTime.now(),
        );
      } on FirebaseAuthException catch (exception) {
        initialVerificationNotifier.value = InitialVerificationState.failed(
          message: authVerificationErrorMessage(exception),
          code: exception.code,
        );
        rethrow;
      } catch (error) {
        initialVerificationNotifier.value = InitialVerificationState.failed(
          message:
              'Doğrulama e-postası gönderilemedi (Teşhis kodu: ${error.runtimeType}).',
          code: error.runtimeType.toString(),
        );
        rethrow;
      }
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    await ensureTurkishLanguageCode();
    initialVerificationNotifier.value = null;
    await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  Future<void> sendVerificationEmail() async {
    await ensureTurkishLanguageCode();
    final user = _auth.currentUser;
    if (user == null) {
      throw StateError('Doğrulama e-postası için oturum açılması gerekir.');
    }
    if (!user.emailVerified) {
      await user.sendEmailVerification();
    }
  }

  Future<void> refreshCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await user.reload();
    await _auth.currentUser?.getIdToken(true);
  }

  Future<void> sendPasswordResetEmail(String email) async {
    await ensureTurkishLanguageCode();
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> signOut() async {
    initialVerificationNotifier.value = null;
    FriendsRepository.clearSharedCache();
    await _auth.signOut();
  }

  void dispose() {
    initialVerificationNotifier.dispose();
  }
}
