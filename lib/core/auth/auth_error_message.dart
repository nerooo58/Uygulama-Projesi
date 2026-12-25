import 'package:firebase_auth/firebase_auth.dart';

String authErrorMessage(String code) => switch (code) {
  'invalid-email' => 'Geçerli bir e-posta adresi girin.',
  'email-already-in-use' => 'Bu e-posta adresiyle zaten bir hesap var.',
  'weak-password' => 'Daha güçlü bir parola seçin.',
  'invalid-credential' ||
  'wrong-password' ||
  'user-not-found' => 'E-posta veya parola hatalı.',
  'user-disabled' => 'Bu hesap devre dışı bırakılmış.',
  'too-many-requests' =>
    'Çok fazla deneme yapıldı. Bir süre sonra yeniden deneyin.',
  'network-request-failed' =>
    'Ağa bağlanılamadı. İnternet bağlantınızı kontrol edin.',
  'operation-not-allowed' =>
    'E-posta/parola girişi Firebase Console’da etkinleştirilmelidir.',
  'requires-recent-login' =>
    'Güvenlik nedeniyle yeniden giriş yapmanız gerekiyor.',
  'internal-error' =>
    'Doğrulama servisinde geçici bir sunucu hatası oluştu. Biraz sonra tekrar deneyin.',
  'quota-exceeded' =>
    'Doğrulama e-postası gönderim kotası geçici olarak doldu.',
  'unauthorized-domain' ||
  'invalid-continue-uri' ||
  'missing-continue-uri' =>
    'Doğrulama bağlantısı yapılandırması Firebase ayarlarıyla uyuşmuyor.',
  'user-token-expired' =>
    'Oturum süreniz doldu. Çıkış yapıp yeniden giriş yapın.',
  _ => 'İşlem tamamlanamadı. Bilgileri kontrol edip yeniden deneyin.',
};

String authVerificationErrorMessage(FirebaseAuthException exception) {
  final code = exception.code.trim().isEmpty
      ? 'unknown'
      : exception.code.trim();
  final base = switch (code) {
    'too-many-requests' =>
      'Çok fazla doğrulama isteği gönderildi. Güvenlik nedeniyle kısa süre beklemeniz gerekiyor.',
    'network-request-failed' =>
      'Ağ bağlantısı kurulamadı. İnternetinizi kontrol edip tekrar deneyin.',
    'invalid-email' =>
      'Hesaptaki e-posta adresi geçersiz görünüyor. Adresi kontrol edin.',
    'user-disabled' => 'Bu hesap devre dışı bırakıldığı için e-posta gönderilemiyor.',
    'internal-error' =>
      'Firebase doğrulama e-postasını gönderemedi (sunucu iç hatası). Birkaç dakika sonra tekrar deneyin.',
    'user-not-found' || 'user-token-expired' =>
      'Oturum bilgisi güncellenemedi. Çıkış yapıp yeniden giriş yapın.',
    _ => authErrorMessage(code),
  };
  return '$base (Teşhis kodu: $code)';
}
