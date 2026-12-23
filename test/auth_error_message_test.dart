import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/core/auth/auth_error_message.dart';

void main() {
  group('authErrorMessage', () {
    test('avoids account enumeration for invalid credentials', () {
      expect(
        authErrorMessage('invalid-credential'),
        'E-posta veya parola hatalı.',
      );
      expect(authErrorMessage('wrong-password'), 'E-posta veya parola hatalı.');
    });

    test('explains when the password provider is disabled', () {
      expect(
        authErrorMessage('operation-not-allowed'),
        contains('Firebase Console'),
      );
    });

    test('returns a safe generic message for unknown codes', () {
      expect(
        authErrorMessage('unknown-private-error'),
        'İşlem tamamlanamadı. Bilgileri kontrol edip yeniden deneyin.',
      );
    });
  });
}
