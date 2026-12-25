import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/auth/auth_error_message.dart';
import 'package:uygulama_projesi/core/auth/auth_service.dart';
import 'package:uygulama_projesi/features/auth/email_verification_page.dart';

void main() {
  testWidgets(
    'shows spam folder note and sends verification with 60s cooldown only on success',
    (tester) async {
      final auth = _FakeAuthService();

      await tester.pumpWidget(
        MaterialApp(
          home: EmailVerificationPage(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(auth.languageCodeCalls, 1);
      expect(
        find.textContaining('Gelen kutusu ve Spam/Gereksiz klasörünü kontrol edin.'),
        findsOneWidget,
      );
      expect(find.text('Tekrar Gönder'), findsOneWidget);

      final resendButton = find.byKey(const Key('resend-verification-button'));
      await tester.ensureVisible(resendButton);
      await tester.pump();
      await tester.tap(resendButton);
      await tester.pumpAndSettle();

      expect(auth.resendCalls, 1);
      expect(find.textContaining('Doğrulama bağlantısı gönderildi'), findsOneWidget);
      expect(find.text('Tekrar Gönder (60 sn)'), findsOneWidget);

      final cooldownButton = tester.widget<OutlinedButton>(resendButton);
      expect(cooldownButton.onPressed, isNull);

      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('Tekrar Gönder'), findsOneWidget);
    },
  );

  testWidgets(
    'never swallows sendEmailVerification error or shows false sent message',
    (tester) async {
      final auth = _FakeAuthService(
        resendError: FirebaseAuthException(code: 'too-many-requests'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmailVerificationPage(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      final resendButton = find.byKey(const Key('resend-verification-button'));
      await tester.ensureVisible(resendButton);
      await tester.pump();
      await tester.tap(resendButton);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('verification-error-box')), findsOneWidget);
      expect(
        find.textContaining('Teşhis kodu: too-many-requests'),
        findsOneWidget,
      );
      expect(find.textContaining('Doğrulama bağlantısı gönderildi'), findsNothing);
      expect(find.text('Tekrar Gönder (60 sn)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 60));
      await tester.pumpAndSettle();
      expect(find.text('Tekrar Gönder'), findsOneWidget);
    },
  );

  testWidgets(
    'surfaces registration sendEmailVerification error without swallowing across AuthGate transition',
    (tester) async {
      final auth = _FakeAuthService(languageFails: true);
      auth.initialVerificationNotifier.value = InitialVerificationState.failed(
        message: authVerificationErrorMessage(
          FirebaseAuthException(code: 'internal-error'),
        ),
        code: 'internal-error',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmailVerificationPage(auth: auth),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('verification-error-box')), findsOneWidget);
      expect(
        find.textContaining('Teşhis kodu: internal-error'),
        findsOneWidget,
      );
      expect(find.text('Tekrar Gönder'), findsOneWidget);
    },
  );
}

class _FakeAuthService implements AuthService {
  _FakeAuthService({
    this.resendError,
    this.languageFails = false,
  });

  final Object? resendError;
  final bool languageFails;
  int languageCodeCalls = 0;
  int resendCalls = 0;

  @override
  final ValueNotifier<InitialVerificationState?> initialVerificationNotifier =
      ValueNotifier<InitialVerificationState?>(null);

  @override
  ValueListenable<InitialVerificationState?> get initialVerificationState =>
      initialVerificationNotifier;

  @override
  Stream<User?> get userChanges => const Stream<User?>.empty();

  @override
  User? get currentUser => null;

  @override
  Future<void> ensureTurkishLanguageCode() async {
    languageCodeCalls += 1;
    if (languageFails) return;
  }

  @override
  Future<void> createAccount({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {}

  @override
  Future<void> sendVerificationEmail() async {
    resendCalls += 1;
    if (resendError != null) {
      throw resendError!;
    }
  }

  @override
  Future<void> refreshCurrentUser() async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> signOut() async {}

  @override
  void dispose() {
    initialVerificationNotifier.dispose();
  }
}
