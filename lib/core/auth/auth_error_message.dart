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
  _ => 'İşlem tamamlanamadı. Bilgileri kontrol edip yeniden deneyin.',
};
