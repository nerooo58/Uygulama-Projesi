export function authErrorMessage(code: string): string {
  const normalized = code.replace(/^auth\//, '');
  switch (normalized) {
    case 'invalid-email':
      return 'Geçerli bir e-posta adresi girin.';
    case 'email-already-in-use':
      return 'Bu e-posta adresiyle zaten bir hesap var.';
    case 'weak-password':
      return 'Daha güçlü bir parola seçin.';
    case 'invalid-credential':
    case 'wrong-password':
    case 'user-not-found':
      return 'E-posta veya parola hatalı.';
    case 'user-disabled':
      return 'Bu hesap devre dışı bırakılmış.';
    case 'too-many-requests':
      return 'Çok fazla deneme yapıldı. Bir süre sonra yeniden deneyin.';
    case 'network-request-failed':
      return 'Ağa bağlanılamadı. İnternet bağlantınızı kontrol edin.';
    case 'operation-not-allowed':
      return 'E-posta/parola girişi Firebase Console’da etkinleştirilmelidir.';
    case 'requires-recent-login':
      return 'Güvenlik nedeniyle yeniden giriş yapmanız gerekiyor.';
    default:
      return 'İşlem tamamlanamadı. Bilgileri kontrol edip yeniden deneyin.';
  }
}

export function isFirebaseAuthError(error: unknown): error is { code: string; message?: string } {
  return (
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    typeof (error as { code: unknown }).code === 'string'
  );
}
