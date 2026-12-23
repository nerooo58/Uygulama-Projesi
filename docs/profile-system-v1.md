# ENANO Profil Sistemi V1

## Bu sürümde

Profil akışı mevcut doğrulanmış Firebase Authentication oturumunu kullanır. AuthGate yalnızca doğrulanmış e-posta sahibi oturum açmış kullanıcıya ana ekranı açar ve Firebase UID'yi profil katmanına geçirir. Profil ekranları yalnızca bu UID'nin kendi Firestore belgelerine erişir.

- Sol paneldeki profil kartı Firestore'dan gerçek görünen adı, kullanıcı adını ve profil fotoğrafını gösterir; kayıt yoksa sahte kullanıcı üretmeden boş durum sunar. Profil görüntüleme, düzenleme ve hesap/gizlilik ekranları mobil ve tablet boyutlarına uyumludur.
- Görünen ad 1–48 karakter; biyografi en fazla 160 karakterdir. Hesap e-postası `/privateUsers/{uid}` altında kalır; public profile belgesine yazılmaz.
- Görünürlük ilk oluşturulurken `private` olur. Kullanıcı bunu hesap/gizlilik ekranından açıkça herkese açık yapabilir. Firestore ve Storage kuralları, public profil/görsel okumalarını yalnızca doğrulanmış kullanıcılara açar; belge/liste sorguları kapalıdır.
- Profil görselleri Firebase Storage'a `users/{uid}/profile/{avatar|cover}/{assetId}` yolu ile yüklenir. Yalnız JPEG/PNG/WebP kabul edilir; avatar 5 MiB, kapak 8 MiB ile sınırlıdır. Flutter uygulaması kalıcı download URL yerine Storage SDK üzerinden erişim denetimli byte okuması kullanır. Görsel değiştirilirken önce yeni nesne yüklenir ve profil yolu güncellenir; başarısız Firestore güncellemesinde yeni nesne için temizlik denenir.
- Benzersiz kullanıcı adı yalnızca `claimUsername` callable Cloud Function ile alınır/değiştirilir. Sunucu ASCII kullanıcı adını küçük harfe normalize eder, 3–24 karakter ve `[a-z0-9._]` kuralını/reserved adları doğrular, Firestore transaction ile rezervasyon ve profili atomik günceller, 48 saat sınırını sunucu saatinde uygular. Eski ad 48 saat daha rezerve tutulur. Firestore istemci kuralları hem `usernameReservations` koleksiyonunu hem `username`/`usernameChangedAt` profil alanlarını istemci yazımına kapatır. E-posta doğrulanmamış callable çağrısı reddedilir.

Sohbet, arkadaşlık, grup, sunucu, oyun durumu veya oyun entegrasyonu özellikleri bu V1'e eklenmemiştir. Mevcut APK sürümü, paket kimliği, keystore/signing ayarları ve update/release sistemi değiştirilmemiştir; yeni APK release yayımlanmamıştır.

## Veri yolları ve güvenlik

| Yol | Profil V1 kullanımı |
| --- | --- |
| `/publicProfiles/{uid}` | `uid`, `displayName`, `bio`, `avatarPath`, `coverPath`, timestamps; username alanları yalnız Functions Admin SDK tarafından yazılır. |
| `/privateUsers/{uid}` | `uid`, `email`, isteğe bağlı `locale`, `profileVisibility` (`private` varsayılanı veya `public`) ve timestamps; yalnız doğrulanmış sahibi okuyup yazabilir. |
| `/usernameReservations/{normalizedUsername}` | Admin SDK ile tutulan, case-insensitive benzersiz username rezervasyonları; tüm istemci erişimleri reddedilir. |
| `users/{uid}/profile/{avatar|cover}/{assetId}` | Sahip yükler/değiştirir/kaldırır. Public profilde doğrulanmış kullanıcılar okuyabilir; `private` profilde yalnız sahip okuyabilir. Storage listesi reddedilir. |

Firestore rules profil alanlarını allow-list ile sınırlar; UID, e-posta ve server-managed kullanıcı adı alanlarının taklit edilmesini engeller. Mevcut eşleşmeyen yollar deny-all kalır. Storage kuralları `privateUsers/{uid}.profileVisibility` kontrolü için Storage Security Rules içinden Firestore `get()` kullanır.

## Yerel doğrulama

Emulator testleri yalnızca `demo-mobileapp` sahte proje kimliğini kullanır; üretim Firebase projesi seçilmez.

```sh
npm ci --ignore-scripts
npm ci --prefix functions --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only auth,firestore,storage,functions "npm test"
/tmp/flutter-install/flutter/bin/flutter analyze --no-fatal-infos
/tmp/flutter-install/flutter/bin/flutter test
/tmp/flutter-install/flutter/bin/flutter build apk --debug
```

Mevcut `.github/workflows/android.yml` aynı workflow içinde root ve Functions bağımlılıklarını kurar, Auth/Firestore/Storage/Functions Emulator testlerini (callable'ın anonim, e-postası doğrulanmamış ve doğrulanmış oturumları dahil), Flutter analizini ve testlerini ve yalnız debug APK derlemesini çalıştırır. Yeni workflow veya APK release akışı eklenmedi.

## Üretim için kullanıcı işlemleri — henüz yapılmadı

Bu değişiklik sırasında Firebase Console, üretim kuralları, Storage bucket, Cloud Functions, veriler veya faturalandırma planı değiştirilmedi. Üretim kullanımı öncesinde proje sahibi aşağıdakileri ayrıca yapmalıdır:

1. **Planı ve maliyeti gözden geçirin.** Cloud Storage for Firebase ve Cloud Functions üretime dağıtımı için Blaze (kullandıkça öde) planı gereklidir. Ücretsiz kullanım/ücret limitlerini ve bütçe uyarılarını proje sahibi incelemelidir.
2. **Doğru varsayılan Storage bucket'ını doğrulayın/oluşturun.** Uygulama yapılandırmasındaki bucket `uygulamaproje.firebasestorage.app` değeridir; bu görev sırasında etkin olduğu doğrulanmadı. Firebase Console'da aynı proje ve uygun bölge için varsayılan bucket oluşturulmalı/seçilmelidir.
3. **Storage Rules'ın Firestore erişimine izin verin.** Storage Security Rules içinden Firestore'a erişim için Console'daki izin etkinleştirme istemini onaylayın. Kurallar yalnızca Firestore'un `(default)` veritabanına erişir ve bir evaluation başına en çok iki Firestore belge erişimi kullanmalıdır.
4. **Kod ve hedef projeyi gözden geçirdikten sonra rules/değişikliklerini dağıtın.** Uygun proje ID'sini açıkça seçip Firestore rules, Storage rules ve gereken indexes yapılandırmasını ayrı bir kontrollü işlem olarak dağıtın. Bu V1 değişikliğinin production Firestore/Storage kuralları dağıtılmadı.
5. **Callable Functions'ı ayrıca dağıtın ve doğrulayın.** Firebase CLI ile doğru proje seçilerek `claimUsername` function'ı dağıtılmalı, region/Node runtime ve verified-email davranışı Console/Functions loglarında kontrol edilmelidir. Functions Emulator kodu yerelde sınanabilir; production deploy için Blaze gerekir.
6. **Gerçek cihazda uçtan uca test yapın.** Doğrulanmış test hesabıyla profil kaydetme, kullanıcı adı çakışması ve 48 saat sınırı, avatar/kapak ekleme-değiştirme-kaldırma ve public/private erişimini Android telefon ve tablette doğrulayın. Bu görevde gerçek cihaz testi yapılmadı.

Aşağıdaki resmi belgeler plan, bucket, Rules ve Functions koşullarını açıklar:

- Storage Rules içinden Firestore erişimi, iki belge erişimi sınırı ve izin açma notu: https://firebase.google.com/docs/storage/security/rules-conditions
- Cloud Storage for Firebase kullanımı ve varsayılan bucket/Blaze koşulları: https://firebase.google.com/docs/storage/web/start
- Cloud Functions Emulator ve production deploy için Blaze gereksinimi: https://firebase.google.com/docs/functions/get-started

## Uygulama sınırları

- Bu teslim yalnızca yerel kaynak kod, kurallar, belgeler, Emulator testleri ve mevcut GitHub Actions CI içindir.
- Firebase Console'a giriş/ayar değişikliği, Firebase production deploy, production data migration, yeni APK release veya GitHub Release işlemi yapılmamıştır.
- Gerçek cihazda image picker/Storage/Functions bağlantısı deneysel olarak doğrulanmamıştır; dağıtım ve Console önkoşulları tamamlandıktan sonra cihaz testi gerekir.
