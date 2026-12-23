# Uygulama Projesi — Android APK ve Firebase Auth altyapısı

Bu depo, yalnızca Android telefon ve tabletler için Flutter/Dart altyapısı sağlar. Paket kimliği sabittir: **`com.nerooo58.mobileapp`**. Sürüm/güncelleme akışına ek olarak e-posta/parola ile Firebase Authentication, e-posta doğrulama ve doğrulanmış hesap erişim kapısı bulunur.

## Neler var?

- Modüler Flutter başlangıcı (`lib/core`, `lib/features`).
- Firebase e-posta/parola kayıt ve giriş, doğrulama kapısı, parola sıfırlama ve çıkış.
- `main` dalında GitHub Actions statik analiz, birim testleri ve dağıtım için olmayan debug APK derlemesi yapar.
- `v*` etiketi, gerekli release imzalama Secrets değerleri varsa aynı anahtarla imzalı APK oluşturur ve GitHub Release’e `app-release.apk` olarak ekler.
- Release APK için SHA-256 hesaplanır ve GitHub Pages’e `latest.json` manifesti yayımlanır.
- Uygulama açılışta manifesti kontrol eder. Sunucuya erişemezse geçişe izin vermek yerine **Yeniden dene** ekranı gösterir. Yeni sürüm varsa `minimumSupportedVersionCode` eşiğinin altındaki kurulumlarda atlanamayan güncelleme ekranı gösterilir.
- APK indirilirken 250 MB sınırı uygulanır ve dosya kuruluma açılmadan önce SHA-256 doğrulanır. Kurulum Android sistem paket yükleyicisine devredilir; kullanıcı onayı gerekir ve sessiz kurulum yapılmaz.

## İlk kez kurulum: yalnızca Android telefon/tablet

Bilgisayar gerekmiyor; kaynak kodu düzenleme, Actions ve Release işlemleri GitHub Android uygulaması veya mobil tarayıcıdan yapılabilir. Anahtar üretmek için ücretsiz Termux kullanılabilir (F-Droid veya Termux’un resmî GitHub sürümü). Termux eklentilerini yalnızca güvenilir/resmî kaynaktan kurun.

### 1. Bir defalık imzalama anahtarı oluşturun

Termux’ta:

```sh
pkg update
pkg install openjdk-17 coreutils
mkdir -p ~/mobileapp-signing && cd ~/mobileapp-signing
keytool -genkeypair -v -keystore release-key.jks -alias mobileapp -keyalg RSA -keysize 2048 -validity 10000
keytool -exportcert -alias mobileapp -keystore release-key.jks | sha256sum
base64 -w 0 release-key.jks > release-key.base64
```

`keytool` sizden keystore parolası, anahtar parolası ve kimlik bilgileri ister. Bu anahtar/parolalar güncellemelerin tümü için kalıcıdır. Keystore’u ve parolaları güvenli, çevrimdışı bir yedekte saklayın; yalnızca GitHub Secrets’a güvenmeyin. Anahtar kaybolur veya değişirse Android mevcut kuruluma güncelleme yüklemez. Bu dosyayı hiçbir zaman depoya, Issue’a, sohbet mesajına veya Release varlığına koymayın.

Sertifika parmak izi komutu parolayı sorar ve 64 karakterlik SHA-256 değerini üretir. Bu değeri küçük harfe çevirip GitHub mobil uygulamasında `release/signing-cert.sha256` dosyasındaki yer tutucunun yerine yazın ve `main` dalına commit edin. Release workflow’u hem Secret keystore sertifikasını hem oluşturduğu APK sertifikasını bu depoda sabitlenmiş parmak iziyle karşılaştırır; eşleşme yoksa imzalama/release durdurulur. Parmak izini key rotation yapmak için değiştirmeyin: Android’in kurulu uygulama güncelleme zinciri bu anahtara bağlıdır.

`release-key.base64` içeriği keystore’un base64 biçimidir. Android’de dosya yöneticisi/metin görüntüleyiciyle açıp içeriğin tamamını panoya kopyalayın; dosya uzun olabilir. Panoya alırken/Secrets’a yapıştırırken baştaki veya sondaki boşluk/satır eklenmediğini kontrol edin.

### 2. GitHub Actions Secrets ekleyin

Mobil tarayıcıda depoda **Settings → Secrets and variables → Actions → New repository secret** yolunu izleyin. Aşağıdaki dört secret’ı ekleyin:

| Secret adı | Değer |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `release-key.base64` dosyasının eksiksiz içeriği |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore parolası |
| `ANDROID_KEY_ALIAS` | Yukarıdaki örnekte `mobileapp` |
| `ANDROID_KEY_PASSWORD` | Anahtar parolası |

Secrets değerlerini daha sonra görüntüleyemezsiniz. Yanlış/eksik değerler tag derlemesini durdurur; debug CI bu Secrets’ları kullanmaz. Workflow anahtarı yalnızca runner’ın geçici dizinine çıkarır, depo dosyalarına yazmaz.

### 3. GitHub Pages’i bir kez etkinleştirin

Depoda **Settings → Pages → Build and deployment → Source → GitHub Actions** seçin ve kaydedin. Release workflow’u etiketli derleme sonrasında `latest.json` dosyasını yayımlar. Uygulama şu sabit adresi okur:

`https://nerooo58.github.io/Uygulama-Projesi/latest.json`

İlk Pages yayını öncesinde adres 404 dönebilir; yayımlama tamamlandıktan sonra `latest.json` bu adreste sunulur. v0.1.1 yayınıyla birlikte Pages deploy workflow'u `main` dalı ve `v*` sürüm etiketleri için yetkilidir.

### 4. İlk release’i başlatın

`v0.1.0` etiketi ve boş GitHub Release korunur. İlk imzalı APK, mevcut Release kontrolünde versionCode artışını korumak için `0.1.1+2` sürümünde yayımlandı. `v0.1.1` Release'i `app-release.apk` dosyasını ve GitHub Pages'te `latest.json` manifestini içerir. APK’yı Releases sayfasından Android cihaza indirin, dosyayı açın ve Android’in gösterdiği kurulum/onay adımlarını tamamlayın. Android 8 ve üzeri cihazlarda istenirse bu uygulamaya “bilinmeyen uygulamaları yükle” izni verin. Bu izin yalnızca kullanıcının başlattığı kurulum için kullanılır.

Sonraki release’lerde tag’i yayımladıktan sonra **Actions** sekmesinden `Android build and release` akışını izleyin; başarılı build release asset'ini ve Pages manifestini otomatik günceller.

## Firebase Authentication

`android/app/google-services.json`, bu uygulamaya ait Android Firebase istemci yapılandırmasıdır ve paket kimliği `com.nerooo58.mobileapp` ile eşleşir. Bu dosya Firebase istemci tanımlayıcılarını içerir; service-account JSON'u, özel anahtar veya parola değildir. Android yapılandırması `firebase_core`/`firebase_auth` ile kullanılır. Firebase SDK'sı oturumu Android'de yerel olarak yönetir; uygulama parolayı veya token'ı kendi dosyalarına yazmaz.

Kayıt e-posta/parola ile hesap açar ve doğrulama e-postası gönderir. Kullanıcı giriş yapabilir ancak e-posta doğrulanana kadar güncelleme kontrolünü geçen uygulama özelliklerine alınmaz. Doğrulama ekranında e-posta yeniden gönderilebilir, hesap durumu sunucudan yenilenebilir veya çıkış yapılabilir. Uygulama öne döndüğünde kullanıcı bilgisi ve ID token yenilenir. Parola sıfırlama isteği, hesap varlığını açığa çıkarmamak için genel başarı mesajı gösterir.

### Kullanıcının Firebase Console'da tamamlaması gerekenler

Bu görev Console'a veya uzak Firebase yapılandırmasına dokunmaz. Uygulamayı kullanmadan önce Firebase Console'da **Authentication → Sign-in method → Email/Password** sağlayıcısını etkinleştirip kaydedin. **Authentication → Templates** bölümündeki doğrulama ve parola sıfırlama e-posta şablonlarını/gönderen adını kontrol edin. Console'daki Android uygulama kaydının paket kimliği `com.nerooo58.mobileapp` olmalıdır. Sağlayıcı etkin değilse uygulama bunu kullanıcıya bildirir (`operation-not-allowed`).

### Güvenlik kuralları ve test

Firestore için UID tabanlı koleksiyon/path sözleşmesi `docs/firestore-data-model.md` içinde, uygulama tarafındaki path sabitleri `lib/core/firestore/firestore_paths.dart` içindedir. Public profiller özel kullanıcı bilgilerinden ayrıdır; DM'ler sadece iki katılımcıya, grup ve sunucu verileri ise üyelik/rol izinlerine açılır. Arkadaşlık, grup, sunucu, kanal, rapor, engelleme ve Android bildirim tokenı kayıtları da aynı UID sahiplik sınırlarını izler. Firebase Auth ve e-posta doğrulama kapısı değiştirilmemiştir.

`firestore.rules` doğrulanmış Firebase Auth UID'si, alan allow-list'leri ve her path için sahiplik/katılımcı/üyelik/rol kontrollerini uygular; tanımsız yollar varsayılan olarak reddedilir. `firestore.indexes.json` arkadaşlık listesi ve birebir konuşma sorgularının composite index'lerini tanımlar ve `firebase.json` üzerinden eşlenir. İleti tarihine göre sıralama gibi tek alanlı sorgular Firestore'un varsayılan tek alan index'lerini kullanır.

Emulator testleri anonim, doğrulanmamış, sahip, katılımcı, üye, yetkili ve ilgisiz kullanıcı bağlamlarında olumlu/olumsuz erişimleri sınar: profiller, özel veriler, arkadaşlık geçişleri, DM'ler ve engelleme, grup/sunucu üyeliği ve roller, kanallar, davetler, raporlar, bildirim tokenları, sorgular ve varsayılan ret. Storage indirme/yükleme testleri korunmuş, `storage.rules` değiştirilmemiştir. Fixture kayıtları yalnızca `demo-mobileapp` adlı yerel Emulator projesinde ve test admin bağlamında oluşturulur; uygulama veya uzak projeye sahte veri eklenmez. Yerelde Node.js 24+ ve Java 21+ gerekir:

```sh
npm ci --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only firestore,storage "npm test"
```

Mevcut `.github/workflows/android.yml` aynı doğrulama akışında Emulator testlerini, Flutter analiz/testlerini ve debug APK derlemesini çalıştırır. Firebase Console'a, gerçek Firestore projesine veya uzak rules/index dağıtımına dokunulmamıştır. Gelecekte üretime geçmeden önce yetkili proje sahibi Firestore veritabanını etkinleştirmeli/oluşturmalı, kuralları ve index'leri hedef Firebase projesine gözden geçirip dağıtmalı ve Auth ile test etmelidir; bu görevde bu işlemler istenmiyor veya yapılmıyor. Davet kabulü ve rapor moderasyonu için istemcilere açılmadan önce güvenilir sunucu tarafı akış gerekir.

Cloud Firestore Flutter SDK'sı `cloud_firestore` ile bağımlılık ağacına eklidir. Android `minSdk`, `versionCode`, release imza ayarları ve zorunlu güncelleme mekanizması bu görevde değiştirilmemiştir.

## Sonraki sürümler ve zorunlu güncelleme eşiği

Sonraki sürümlerde `pubspec.yaml` sürümünü hem semver adı hem artan build code ile güncelleyin. Örnek: `0.1.1+2` → `0.1.2+3`; release etiketi `v0.1.2` olur. `versionCode` (artı işaretinden sonraki sayı) her Release’te kesinlikle artmalıdır; workflow, yayımlanan hedef etiketi hariç önceki Release'i denetler ve mevcut Release yeniden denendiğinde kendisiyle karşılaştırmaz. Etiket, sürüm adı ve imzalı APK uyumsuzsa Release başarısız olur.

Eski uygulama sürümlerini artık desteklememek ve zorunlu güncelleme istemek için `release/update-policy.json` içindeki `minimumSupportedVersionCode` değerini yükseltin. Değer, yayımlanan sürümün `versionCode` değerini aşamaz. Örneğin `2` değeri, `versionCode` 2’den eski istemcileri zorunlu güncelleme ekranına alır. Manifest alınamazsa uygulama güvenli tarafta kalıp tekrar deneme ister; ilk Pages kurulumu veya uzun kesintide açılış bu nedenle bloklanabilir.

Android normal bir APK güncellemesinde uygulama verisini korur; bunun için paket kimliği aynı kalmalı, `versionCode` artmalı ve APK aynı imza anahtarıyla imzalanmış olmalıdır. Kullanıcı uygulamayı kaldırırsa/uygulama verisini silerse veri korunması garanti edilmez. Farklı imzalı APK mevcut kurulumun üzerine yüklenemez. CI tarafından üretilen **debug APK**, farklı debug anahtarıyla imzalandığından release APK’sının yerine dağıtılmamalı veya kurulu release’in üzerine yüklenmemelidir.

## Klasör yapısı

```text
lib/app.dart                    Uygulama kabuğu ve açılış kontrolü
lib/core/auth/                  Firebase Auth servisleri ve erişim politikası
lib/features/auth/              Kayıt/giriş, doğrulama ve oturum kapısı
lib/core/update/                 Manifest modeli, sürüm/indirme servisi
lib/core/firestore/              Firestore koleksiyon ve path sözleşmeleri
lib/features/update/             Güncelleme ekranı ve yeniden deneme
lib/features/home/               İşlevsiz başlangıç ekranı
android/                         Paket kimliği, FileProvider ve installer köprüsü
android/app/google-services.json Android Firebase client config
firestore.rules                  UID/üyelik/rol tabanlı Firestore kuralları
firestore.indexes.json           Arkadaşlık ve DM composite index'leri
storage.rules                    Değiştirilmeden kapalı Storage kuralları
docs/firestore-data-model.md     Koleksiyon şeması ve sorgu sözleşmesi
release/update-policy.json       Minimum desteklenen sürüm politikası
.github/workflows/android.yml    CI, imzalı Release ve Pages manifesti
```

## Doğrulama ve bilinen sınırlar

GitHub Actions’ta `main` dalı debug APK’yı analiz/test eder ve build artifact olarak saklar; bu imzalı dağıtım APK’sı değildir. Sürüm yayımlama akışı gerçek Android cihaz doğrulaması değildir. SHA-256 yalnızca indirilen dosyanın manifestteki baytlarla aynı olduğunu doğrular; manifest ve APK aynı Release/hesap yetkilerine bağlı olduğundan bağımsız güven kökü veya kötü amaçlı GitHub hesabına karşı imza doğrulama yerine geçmez. Android yükleyicisinin davranışı üretici/Android sürümüne göre değişebilir.

Bu depoda henüz gerçek telefonda/tablette APK kurulumu, mevcut uygulamanın üzerine güncelleme, veri koruma, bilinmeyen kaynak izni, offline/yeniden deneme, Pages URL’si veya SHA-256 uçtan uca akışı **test edilmemiştir**. İlk Release/Pages yayını da gerekli Secrets ve Pages ayarı tamamlanana kadar çalışmaz. Bu adımlar tamamlandığında cihazda test edip sonucu ayrıca kaydetmek gerekir.
