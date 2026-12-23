# ENANO — Android uygulaması

ENANO, Flutter/Dart ile geliştirilen Android telefon/tablet uygulamasıdır. Paket kimliği **`com.nerooo58.mobileapp`** ve mevcut release imzası sabittir. Mevcut Firebase Authentication, e-posta doğrulaması ve açılıştaki güncelleme altyapısı korunur.

## Bu sürüm

- Profil görüntüleme/düzenleme: görünen ad, kullanıcı adı, biyografi ve hazır avatar galerisi.
- Fotoğraf/kapak yükleme yoktur. Avatar karakteri, renk, desen ve simge allow-list anahtarları Firestore'da saklanır.
- Benzersiz kullanıcı adı ve 48 saat değişiklik/yeniden kullanım beklemesi Firestore Security Rules ile sunucu zamanına göre korunur.
- Firebase Storage ve Cloud Functions Flutter bağımlılığı veya uygulama içi çağrı yoktur; amaç Spark planında çalışmaktır.
- `pubspec.yaml` sürümü **`0.1.4+5`** (`versionName=0.1.4`, `versionCode=5`).

## Android test APK — GitHub Actions

`.github/workflows/android.yml` her PR'da ve `main` push'unda Firebase Emulator, Flutter analyze/test ve debug build kontrollerini yapar. PR validation job'u imza secret'larını kullanmaz. Başarılı `main` push'undan sonra ayrı job mevcut release keystore ile **release-imzalı** `android-test-apk` Actions artifact'ini üretir ve paket kimliği, sürüm, sertifika parmak izi ve APK SHA-256 değerini doğrular.

- `android-test-apk` mevcut sürümün üzerine kurulmaya yönelik test artifact'idir; aynı imza korunur ve `versionCode` 4'ten 5'e çıkar.
- Artifact bir ZIP olarak indirilir. Android telefonda ZIP'i çıkarın; içindeki `enano-0.1.4+5-release-signed.apk` dosyasını açın ve Android sistem paket yükleyicisinin adımlarını onaylayın. Gerekirse bu indirme uygulaması için “bilinmeyen uygulamaları yükle” izni verin. Sessiz kurulum yoktur.
- ZIP içindeki `SHA256SUMS.txt`, APK'nın SHA-256 değeridir.
- Debug APK farklı debug anahtarıyla imzalanır ve mevcut release APK'nın üzerine yüklenemez; telefonda test için **yalnız `android-test-apk`** artifact'ini kullanın.
- Workflow hiçbir GitHub Release oluşturmaz ve Pages `latest.json` dosyasını yayımlamaz.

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
