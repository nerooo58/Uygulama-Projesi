# ENANO Firestore veri sözleşmesi

Bu belge uygulamanın Firestore koleksiyonlarını ve güvenlik sınırlarını tanımlar. Firebase Authentication ve e-posta doğrulama kapısı korunur. Emulator verileri yalnızca silinebilir `demo-mobileapp` projesinde kullanılır; üretim verisi veya uzak yapılandırma bu görevde değiştirilmez.

## Kimlik ve ortak kurallar

Kullanıcıya ait her belge Firebase Authentication UID'sine bağlanır. İstemci erişimleri oturum ve doğrulanmış e-posta gerektirir. Kurallar sahipliği token UID'si ile belge yolu/veri alanı üzerinden denetler; eşleşmeyen tüm yollar varsayılan olarak reddedilir. Oluşturma/değişiklik zamanları sunucu zaman damgası olmalıdır. E-posta, bildirim tokenı ve özel moderasyon bilgileri herkese açık profilde tutulmaz.

## Koleksiyonlar

| Yol | Amaç ve istemci erişimi |
| --- | --- |
| `/publicProfiles/{uid}` | Profil alanları: `uid`, `displayName` (1–48), isteğe bağlı `bio` (0–160), `avatarCharacter`, `avatarBackground`, `avatarPattern`, `profileBadge`, zaman damgaları ve isteğe bağlı `username`/`usernameChangedAt`. Avatar alanları yalnız Rules allow-list'indeki küçük sabit anahtarlardır. Sahibi okuyabilir; diğer doğrulanmış kullanıcılar yalnız `privateUsers/{uid}.profileVisibility == public` ise okuyabilir. Listeleme/silme kapalıdır. |
| `/privateUsers/{uid}` | E-posta, isteğe bağlı `locale` ve `profileVisibility` (`public`/`private`). Yalnız doğrulanmış sahibi okuyup yazabilir; e-posta Auth token'ındaki e-posta ile eşleşmelidir. Varsayılan görünürlük özeldir. |
| `/usernameReservations/{normalizedUsername}` | `uid`, `claimedAt`, `releasedAt`, `reusableAt` alanlarını içeren kullanıcı adı claim'i. İstemci okuması kapalıdır. Uygun create/update yalnız profil belgesiyle aynı atomic batch'te, Security Rules karşılıklı `getAfter()` denetiminden geçerse kabul edilir. |
| `/friendships/{firstUid}/relationships/{secondUid}` | UID çiftinin kanonik tek ilişkisi; `firstUid < secondUid`, `memberUids == [firstUid, secondUid]`. Katılımcılar okuyabilir; istek sahibi `pending` oluşturur, alıcı kabul/red, gönderen iptal eder. |
| `/directConversations/{firstUid}/threads/{secondUid}` | UID çifti başına kanonik iki kişilik sohbet (`memberUids`, `createdByUid`, `createdAt`, `updatedAt`, isteğe bağlı `lastMessageText`, `lastMessageSenderUid`, `lastMessageAt`, `lastReadAt.{uid}`). Yalnız kabul edilmiş arkadaşlar arası ve engelsiz oluşturulabilir/önizleme güncellenebilir; katılımcılar okuyabilir ve yalnız kendi `lastReadAt` anahtarını güncelleyebilir. |
| `/directConversations/{firstUid}/threads/{secondUid}/typing/{uid}` | Sohbet katılımcılarının canlı yazma durumu (`isTyping`, `updatedAt`). Yalnız sohbetin iki katılımcısı okuyabilir; her kullanıcı yalnız kendi belgesini yazabilir/silebilir. |
| `/directConversations/{firstUid}/threads/{secondUid}/messages/{messageId}` | Yalnız katılımcıların okuyabildiği metin mesajı. Oluşturma kabul edilmiş arkadaşlık ve engelsizlik gerektirir; gönderen kendi mesajını düzenleyip silebilir. |
| `/presence/{uid}` | Kullanıcı çevrimiçi ve son görülme durumu (`uid`, `isOnline`, `lastSeenAt`). Yalnız doğrulanmış kullanıcılar tekil okuyabilir (`list` kapalı); yalnız sahibi (`self(uid)`) yazabilir. |
| `/groups/{groupId}` | Üye erişimli grup meta verisi ve sahip UID. Oluşturma sahip üye kaydıyla aynı atomic batch'te yapılır; `getAfter()` ile doğrulanır. |
| `/groups/{groupId}/members/{uid}` | `uid`, `role` (`owner`/`admin`/`member`) ve `joinedAt`. Üyeler üyelikleri okuyabilir; istemcinin collection-group sorgusu yalnız kendi UID'sini döndürebilir. Yönetici/sahip ekleme yetkileri Rules ile ayrılır; sahip kaldırılamaz. |
| `/groups/{groupId}/messages/{messageId}` | Üyelere açık metin mesajları; gönderen kendi mesajını, sahip/yönetici üyeleri düzenleyip silebilir. |
| `/servers/{serverId}` | Üyelik gerektiren sunucu meta verisi ve sahip UID; oluşturma aynı atomic batch'teki owner membership belgesiyle doğrulanır. |
| `/servers/{serverId}/members/{uid}` | `uid`, `roleId`, `joinedAt`. Üyeler kayıtları okuyabilir ve yalnız kendi UID'sine göre sorgulayabilir. Üye/rol yönetimi Rules izinlerini gerektirir; sahip rolü ayrıcalığı korunur. |
| `/servers/{serverId}/roles/{roleId}` | Sunucu sahibinin yönettiği rol ve allow-list izinleri: `viewChannels`, `sendMessages`, `manageChannels`, `manageMembers`, `manageRoles`, `manageMessages`, `manageInvites`. |
| `/servers/{serverId}/channels/{channelId}` | `viewChannels` ile okunabilen; `manageChannels` izniyle değiştirilebilen kanal meta verisi. |
| `/servers/{serverId}/channels/{channelId}/messages/{messageId}` | Kanalı görebilenler okur; mesaj göndermek için ayrıca `sendMessages` gerekir. Düzenleme/silme gönderen veya `manageMessages` izni ister. |
| `/servers/{serverId}/invites/{inviteId}` | `manageInvites` izni olanlara açık davet meta verisi. İstemci davet kabulü güvenilir atomik akış eklenene dek kapalıdır. |
| `/users/{uid}/blockedUsers/{blockedUid}` | UID sahibinin okuyup oluşturabildiği engel; kullanıcı kendisini engelleyemez. Engelleme yeni arkadaşlık/DM akışlarını önler. |
| `/users/{uid}/notificationTokens/{tokenId}` | Yalnız sahibi erişebildiği, UID'ye bağlı Android bildirim tokenı. |
| `/reports/{reportId}` | Doğrulanmış kullanıcı rapor oluşturabilir; yalnız rapor sahibi okuyabilir. İstemci güncelleme/silme veya moderasyon yetkisi alamaz. |

### Kullanıcı adı atomik claim'i ve 48 saat kuralı

Uygulama `/publicProfiles/{uid}` belgesini ve `/usernameReservations/{normalizedUsername}` kaydını aynı Firestore batch içinde yazar. Değişiklikte eski rezervasyon da aynı batch'te `releasedAt` ile bırakılır. Rules profil yeni rezervasyona, rezervasyon da profildeki UID/kullanıcı adı/zaman damgasına `getAfter()` ile bakarak her iki yönlü eşleşmeyi zorunlu kılar. `request.time` username claim zamanı olarak yazılır ve var olan `usernameChangedAt` üzerinden 48 saat geçmeden değişiklik kabul edilmez. Eski ad başka bir UID'ye ancak `releasedAt` üzerinden 48 saat sonra açılır. Rezervasyon belgeleri müşterilerce okunamaz.

Eski callable şemasındaki `reusableAt` alanı geçiş için desteklenir: süresi henüz dolmamış legacy timestamp'ler başka kullanıcıya claim'i reddeder; geçmiş timestamp uygunluğu gösterir. Yeni istemci kodu `reusableAt` değerini null bırakır, eski üretim kayıtlarını değiştirmez.

Eski profil kayıtlarında `avatarPath`/`coverPath` alanları kalmış olabilir. Yeni kod bunları kullanmaz. Rules eski belgelerde mevcut değerlerin korunmasına izin verir ama istemci tarafından eklenmelerini/değiştirilmelerini engeller. Üretim belge veya Storage nesnesi temizliği yapılmadı.

## Sorgu ve index sözleşmesi

İlk sorgular: (1) `relationships` collection-group üzerinde `memberUids array-contains uid`, `status == accepted`, `updatedAt desc`; (2) `threads` collection-group üzerinde `memberUids array-contains uid`, `updatedAt desc`; (3) `members` collection-group üzerinde `uid == currentUid`; (4) mesaj sayfalarında `createdAt` sırası. İlk iki bileşik sorgunun index'i `firestore.indexes.json` içindedir ve `firebase.json` tarafından eşlenir. Yeni filtre/sıralama şekilleri için önce matching index ve Emulator testi eklenmelidir.

## Emulator doğrulaması ve sınırlar

`test/firebase_rules.test.mjs` anonim/doğrulanmamış/üye/katılımcı/yönetici/ilgisiz kullanıcıları, profile allow-list'i, username unique/race/atomiklik/48h/legacy davranışını, özel kullanıcı verisini, arkadaşlıkları, DM ve engellemeyi, grup/sunucu/rol/kanal/davetleri, raporları, bildirim tokenlarını ve varsayılan reddi sınar. Flutter testleri model/preset galerisi ve profil save akışını kapsar.

```sh
npm ci --ignore-scripts
npx firebase emulators:exec --project demo-mobileapp --only auth,firestore "npm test"
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

GitHub Actions aynı doğrulamalar başarılı olunca debug APK üretir. Yalnız trusted `main` push işinde mevcut release sertifikasıyla imzalı `android-test-apk` artifact'i oluşturulur; PR job'larında imza secret'ları yoktur. Bu workflow GitHub Release/Pages yayımlamaz. Üretim kullanımından önce yetkili proje sahibi doğru Firebase projesine güncellenmiş `firestore.rules` dosyasını ayrıca yayımlamalı ve Android cihazda test etmelidir. Üretim Auth, Firestore verisi, Rules/Indexes ve Storage bu çalışmada değiştirilmedi.
