import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_access.dart';
import '../../core/auth/auth_service.dart';
import '../home/home_page.dart';
import 'email_verification_page.dart';
import 'sign_in_page.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  final AuthService _auth = AuthService();
  late Stream<User?> _userChanges;

  @override
  void initState() {
    super.initState();
    _userChanges = _auth.userChanges;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshUser());
    }
  }

  Future<void> _refreshUser() async {
    final currentUser = _auth.currentUser;
    if (currentUser == null || currentUser.emailVerified) return;
    try {
      await _auth.refreshCurrentUser();
    } on FirebaseAuthException {
      // Keep the cached session gated; the verification page also offers a
      // visible retry if the device is offline or Firebase is unavailable.
    }
  }

  void _retryStream() {
    setState(() => _userChanges = _auth.userChanges);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: _userChanges,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Oturum bilgisi doğrulanamadı. Güvenliğiniz için erişim kapalı.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _retryStream,
                    child: const Text('Yeniden dene'),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final user = snapshot.data;
      return switch (authAccessFor(
        isSignedIn: user != null,
        emailVerified: user?.emailVerified ?? false,
      )) {
        AuthAccess.signIn => SignInPage(auth: _auth),
        AuthAccess.verifyEmail => EmailVerificationPage(auth: _auth),
        AuthAccess.application => HomePage(
          uid: user!.uid,
          version: _versionFromContext(context),
          email: user.email ?? '',
          onSignOut: _auth.signOut,
        ),
      };
    },
  );

  String _versionFromContext(BuildContext context) =>
      StartupVersionScope.of(context) ?? 'bilinmiyor';
}

class StartupVersionScope extends InheritedWidget {
  const StartupVersionScope({
    required this.version,
    required super.child,
    super.key,
  });

  final String version;

  static String? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<StartupVersionScope>()
      ?.version;

  @override
  bool updateShouldNotify(StartupVersionScope oldWidget) =>
      version != oldWidget.version;
}
