# ENANO Profil Sistemi V1 — Spark uyumlu

## Kapsam

Profil ekranları mevcut Firebase Authentication oturumunu ve doğrulanmış e-posta kapısını kullanır. Oturum açmış kullanıcının Firebase UID'si profil belgesi ve özel ayar belge yolu olarak kullanılır. Bu değişiklik yeni sohbet özelliği veya başka ürün işlevi eklemez.

- Profil görüntüleme/düzenleme; görünen ad, kullanıcı adı ve biyografi alanlarını korur. Görünen ad 1–48, biyografi 0–160 karakterle sınırlıdır.
- Profil fotoğrafı ve kapak dosyası yükleme kaldırıldı. Galeride izinli karakter, arka plan rengi, desen ve rozet/simge kombinasyonları bulunur. Seçimler yalnızca küçük metin anahtarları olarak `/publicProfiles/{uid}` belgesinde saklanır; görsel dosyası veya URL saklanmaz.
- Avatar anahtarları `ProfileAvatarCatalog` içinde tanımlıdır. Yeni profil varsayılanları: `astronaut`, `violet`, `solid`, `none`. Firestore Rules aynı allow-list'i doğrular; istemci özel URL/anahtar yazarak avatar sağlayamaz.
- E-posta `/privateUsers/{uid}` altında kalır; public profil belgesine alınmaz. Profil görünürlüğü ilk oluşturulurken özeldir; değişiklik yalnız kullanıcının özel belgesinde tutulur.

## Kullanıcı adı güvenliği

Kullanıcı adı küçük harfe normalize edilir ve 3–24 karakterlik `^[a-z0-9][a-z0-9._]{1,22}[a-z0-9]$` biçimine ve ayrılmış ad listesine uymalıdır. Benzersizlik, aynı Firestore batch/atomic commit içinde profil ile `/usernameReservations/{username}` belgesinin yazılmasıyla sağlanır. Firestore Security Rules `getAfter()` ile iki yazımı karşılıklı doğrular; eksik/eşleşmeyen çift, başkasının rezervasyonu veya bozuk/ayrılmış ad reddedilir. Kullanıcı adı rezervasyonları istemcilerce okunamaz.

Yeni kullanıcı adı edinildiğinde ve her değişiklikte `usernameChangedAt` yalnız `request.time` ile eşleşen sunucu zaman damgası olabilir. Var olan kullanıcı adı ancak önceki değişiklikten en az 48 saat sonra değiştirilebilir. Eski adın rezervasyonuna `releasedAt` eklenir; başkası bu adı ancak 48 saat dolduktan sonra alabilir. Bu koşullar istemci koduna değil Firestore Rules'a dayanır; eski uygulama/elle oluşturulmuş istekler de kural denetiminden geçer.

Geçiş uyumu için eski callable şemasındaki `reusableAt` alanı tanınır: gelecekteki `reusableAt` zamanı olan eski rezervasyonlar kullanım süresi dolana dek başkasına verilemez; geçmişte kalan zaman uygunluğu gösterir. Yeni kayıtlar `releasedAt`/`reusableAt` alanlarını içerir ve `reusableAt` null kalır. Mevcut rezervasyonlar silinmez veya migrate edilmez.

## Veri yolları ve Rules

| Yol | Kullanım |
| --- | --- |
| `/publicProfiles/{uid}` | UID, görünen ad, biyografi, allow-list avatar anahtarları, zaman damgaları ve isteğe bağlı kullanıcı adı alanları. Sahibi okuyabilir; diğer doğrulanmış kullanıcılar yalnız profil herkese açıksa okuyabilir. Listeleme ve silme kapalıdır. |
| `/privateUsers/{uid}` | E-posta, isteğe bağlı dil ve profil görünürlüğü. Yalnız doğrulanmış sahibi okuyup güncelleyebilir. |
| `/usernameReservations/{normalizedUsername}` | Küçük harfli benzersiz kullanıcı adı rezervasyonu; uygulama müşterileri için okuma kapalı, yazma yalnız karşılıklı doğrulanan atomik claim/release akışında açık. |

Önceden yazılmış belgelerde `avatarPath`/`coverPath` gibi legacy alanlar bulunabilir. Yeni uygulama bunları kullanmaz ve Rules mevcut bir belgedeki bu alanları değiştirmeye izin vermez. Üretim belgeleri veya Storage nesneleri bu görevde silinmez/değiştirilmez. `firestore.rules` dışındaki, tanımlanmamış yollar deny-all kalır.

## Yerel doğrulama

Testler yalnızca yoklama/fixture amacıyla `demo-mobileapp` Emulator projesini kullanır; üretim Firebase projesine bağlanmaz.

```sh
npm ci --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only auth,firestore "npm test"
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

Firestore Emulator senaryoları benzersizlik ve yarış, atomik profil/rezervasyon çifti, bozuk/büyük-küçük harfli/ayrılmış kullanıcı adı, 48 saatten önce ret ve sonrasında kabul, eski adın tutulması, eski `reusableAt` uyumu, avatar allow-list'i ve eski dosya yolu alanlarının değiştirilememesini kapsar. Flutter widget testi avatar seçimini, önizlemeyi ve profil alanlarının tek save çağrısında taşınmasını doğrular.

## Firebase Console ve dağıtım sınırı

Firebase Console'a, üretim Rules'a, veritabanına veya kullanıcı verilerine bu görevde dokunulmadı. Üretime geçmeden önce proje sahibi **doğru Firebase projesinde Firestore Security Rules dosyasının (`firestore.rules`) güncel sürümünü yayımlamalıdır**. Bu profil değişikliği için Firestore index veya Auth sağlayıcı ayarı değişikliği gerekmiyor. Uygulamanın profil özelliği kod düzeyinde Cloud Functions ve Firebase Storage SDK bağımlılığı kullanmaz; Firebase Spark üzerinde çalışacak şekilde tasarlanmıştır.

Daha önce üretime dağıtılmış olabilecek Cloud Function'lar, Storage bucket'ı veya Storage nesneleri otomatik silinmedi/kapatılmadı. Bu görevde üretim verisini korumak için bu kaynaklara müdahale edilmedi. Kullanıcı profilleri, Authentication, mevcut Firestore verileri ve imzalama anahtarı değiştirilmedi.

## Cihaz testi ve teslim sınırları

GitHub Actions, Flutter/Rules doğrulamasından sonra `main` dalı push'unda mevcut release sertifikasıyla imzalı bir test APK artifact'i üretir. Bu artifact GitHub Release oluşturmaz ve Pages manifesti yayımlamaz. Sürüm `0.1.4+5`, paket kimliği `com.nerooo58.mobileapp` olarak doğrulanır; aynı keystore ile `versionCode` 5, önceki 4 sürümünün üzerine kurulabilir.

APK'nın gerçek Android telefon/tablete indirilmesi, kurulması ve canlı Firebase hesabıyla profil akışının denenmesi bu çalışma ortamında yapılamaz. APK imza/paket/sürüm kontrollerinin başarılı olması Android cihazda uçtan uca test edildiği anlamına gelmez; cihaz testi ayrıca yapılmalıdır.
