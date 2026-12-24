# ENANO — React Web Uygulaması

ENANO, `uygulama_projesi` Flutter/Android uygulamasından React + TypeScript + Vite + Tailwind CSS'e taşınmış web uygulamasıdır. Mevcut Firebase Authentication, e-posta doğrulaması ve Profil Sistemi V1 veri modeli/güvenlik sözleşmesi korunmuştur.

## Taşınan özellikler

- **Kimlik doğrulama ve erişim kapısı**: E-posta/parola ile giriş ve kayıt, e-posta doğrulaması zorunluluğu (`signIn` / `verifyEmail` / `application`), parola sıfırlama e-postası, sekme odağında oturum yenileme ve Türkçe hata mesajları.
- **Ana çalışma alanı**: Geniş ekranlarda sabit yan menü, dar ekranlarda açılır çekmece, `ENANO` üst çubuğu, canlı profil özeti ve ayarlar kısayolu.
- **Profil Sistemi V1**:
  - Hazır avatar galerisi: 6 karakter, 6 arka plan rengi, 4 desen ve 6 profil simgesi (SVG/CSS olarak çizilir; dosya/fotoğraf yükleme yoktur).
  - Profil görüntüleme ve düzenleme: görünen ad (1–48 karakter), normalize edilen kullanıcı adı (3–24 karakter, ayrılmış ad denetimi, 48 saat değişiklik bekleme bildirimi) ve biyografi (0–160 karakter).
  - Firestore `/publicProfiles/{uid}` ve `/usernameReservations/{normalizedUsername}` belgeleri için atomik `writeBatch` kaydı ve eski rezervasyonun `releasedAt` ile bırakılması.
  - Hesap ve gizlilik ayarları: `/privateUsers/{uid}` üzerinde profil görünürlüğü (`private` / `public`) anahtarı, Firebase UID ve e-posta gösterimi, oturum kapatma.
- **Sözleşmeler ve modeller**: `FirestorePaths` kanonik yol yardımcıları ve `UpdateManifest` şema doğrulama mantığı.

## Platform sınırları ve ertelenen öğeler

- **Android uygulama içi APK güncelleme akışı**: `UpdateService` dosya indirme/SHA-256 doğrulama ve `MethodChannel` tabanlı Android paket yükleyicisi web tarayıcısında çalışmadığı için başlangıç engelleyicisi olarak çalıştırılmaz; sürüm manifest doğrulama modeli `src/core/update/updateManifest.ts` içinde korunmuştur.
- **Arkadaş ekle / Grup oluştur / Sunucu oluştur**: Orijinal Flutter sürümündeki gibi devre dışı arayüz öğeleridir; yeni sohbet/sunucu özelliği eklenmemiştir.
- **Firebase Web yapılandırması**: `src/lib/firebase.ts`, isteğe bağlı `VITE_FIREBASE_*` ortam değişkenlerini okur ve tanımlanmadığında repodan gelen `uygulamaproje` istemci kimliklerine geri döner. Web üzerinde kimlik doğrulama kullanmak için Firebase Console'da e-posta/parola sağlayıcısının ve yetkili alan adının etkinleştirilmiş olması gerekir.

## Geliştirme ve doğrulama

```sh
npm install
npm run dev
npm run lint
npm run build
```

Mevcut Firestore güvenlik kuralları testleri (`test/firebase_rules.test.mjs`) korunmuştur:

```sh
npm run test:emulators
```
