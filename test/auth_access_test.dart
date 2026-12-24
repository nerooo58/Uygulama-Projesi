import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/auth/auth_access.dart';

void main() {
  group('authAccessFor', () {
    test('signed-out users are sent to sign in', () {
      expect(
        authAccessFor(isSignedIn: false, emailVerified: false),
        AuthAccess.signIn,
      );
      expect(
        authAccessFor(isSignedIn: false, emailVerified: true),
        AuthAccess.signIn,
      );
    });

    test('signed-in unverified users cannot reach the application', () {
      expect(
        authAccessFor(isSignedIn: true, emailVerified: false),
        AuthAccess.verifyEmail,
      );
    });

    test('only signed-in verified users reach the application', () {
      expect(
        authAccessFor(isSignedIn: true, emailVerified: true),
        AuthAccess.application,
      );
    });
  });
}
