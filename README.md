# ENANO — Android uygulaması

ENANO, Flutter/Dart ile geliştirilen Android telefon/tablet uygulamasıdır. Paket kimliği **`com.nerooo58.mobileapp`** ve mevcut release imzası sabittir. Mevcut Firebase Authentication, e-posta doğrulaması ve açılıştaki güncelleme altyapısı korunur.

## Bu sürüm

- Profil görüntüleme/düzenleme: görünen ad, kullanıcı adı, biyografi ve hazır avatar galerisi.
- Fotoğraf/kapak yükleme yoktur. Avatar karakteri, renk, desen ve simge allow-list anahtarları Firestore'da saklanır.
- Benzersiz kullanıcı adı ve 48 saat değişiklik/yeniden kullanım beklemesi Firestore Security Rules ile sunucu zamanına göre korunur.
- Firebase Storage ve Cloud Functions Flutter bağımlılığı veya uygulama içi çağrı yoktur; amaç Spark planında çalışmaktır.
- `pubspec.yaml` sürümü **`0.1.4+5`** (`versionName=0.1.4`, `versionCode=5`).

## Android sürümü ve uygulama içi güncelleme

`v0.1.4` GitHub Release'i mevcut release imzasıyla yayımlanır. Uygulama açılışta herkese açık GitHub Pages `latest.json` manifestini kontrol eder. Manifest bu sürüm için `versionCode=5`, `minimumSupportedVersionCode=2`, herkese açık Release APK URL'si ve APK SHA-256 değerini taşır. v0.1.3 (`versionCode=4`) kullananlar uygulama içinden yeni sürümü görebilir; indirme hash ile doğrulanır ve kurulum Android'in kullanıcı onaylı paket yükleyicisinde tamamlanır.

- `.github/workflows/android.yml` her PR'da ve `main` push'unda Firebase Emulator, Flutter analyze/test ve debug build kontrollerini yapar. Başarılı `main` push'undan sonra mevcut release keystore ile imzalı `android-test-apk` artifact'i üretir; paket kimliği, sürüm, imza ve APK SHA-256 değerini doğrular.
- `android-test-apk` ZIP'i içindeki `enano-0.1.4+5-release-signed.apk` doğrudan kurulabilir; `SHA256SUMS.txt` APK hash'ini içerir. Bu Actions artifact'i tekrar test içindir, public sürüm kanalı değildir.
- `.github/workflows/pages.yml`, yalnız root `latest.json` değiştiğinde bu manifesti GitHub Pages'e dağıtır. Uygulama güncellemesi için yeni APK'yı Release asset'ine ekleyin ve manifestteki URL/hash'i eşleştirin.
- Debug APK farklı debug anahtarıyla imzalanır ve mevcut release APK'nın üzerine yüklenemez. Sessiz kurulum yoktur; Android gerekirse bu indirme kaynağı için “bilinmeyen uygulamaları yükle” iznini ister.

Release imzalı artifact işi yalnızca `main` push'unda mevcut dört repository secret'ını kullanır: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Bu değerler GitHub **Settings → Secrets and variables → Actions** içinde tutulmalıdır; keystore/parolaları repoya, issue'lara veya sohbetlere koymayın. `release/signing-cert.sha256` mevcut release sertifikasının sabit parmak izidir. Secret'ların mevcut/erişilebilir olması repoyu yöneten kişinin kontrolündedir.

## Firebase ve profil güvenliği

Firestore veri şeması `docs/firestore-data-model.md`, profil davranışı `docs/profile-system-v1.md`, istemci yolları `lib/core/firestore/firestore_paths.dart` içinde belgelenmiştir. Kullanıcı profili `/publicProfiles/{uid}` altındadır; e-posta `/privateUsers/{uid}` içinde kalır. Username profile + `/usernameReservations/{username}` eşleşmesi aynı batch'te yapılır ve Rules tarafından `getAfter()` ile doğrulanır. Public/private profil okuma sınırları ve avatar allow-list'i `firestore.rules` içindedir.

### Bu görev sonrası Firebase Console'da gereken işlem

Üretim kuralları yayımlanmadı. Uygulamayı bu profil akışıyla kullanmadan önce yetkili proje sahibi Firebase Console veya Firebase CLI üzerinden **doğru Firebase projesine güncellenmiş `firestore.rules` dosyasını yayımlamalıdır**. Mevcut Authentication e-posta/parola ve doğrulama ayarları korunur. Bu değişiklik için yeni Firestore index gerekmez. Storage bucket, üretim Cloud Functions, kullanıcı verisi, eski profil dokümanları ve Storage nesneleri bu görevde silinmedi/değiştirilmedi.

## Yerel doğrulama

Node.js 24+ ve Flutter 3.50.4/Dart 3.14.4 ile:

```sh
npm ci --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only auth,firestore "npm test"
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Android APK derlemesi GitHub Actions Ubuntu runner'ında yapılır. `demo-mobileapp` yalnız yerel/CI Emulator proje kimliğidir; testler üretim projesine bağlanmaz ve sahte kayıtları üretim verisine yazmaz.

## Önemli test sınırı

Actions imza/paket/sürüm doğrulaması Android'in gerçek telefon/tabletinde kurulum testi yerine geçmez. Artifact indirildikten sonra gerçek cihazda mevcut uygulamanın üzerine kurulum, giriş ve profil düzenleme/avatar seçme ayrıca doğrulanmalıdır. Bu görev ortamında cihaz testi yapılamaz.
