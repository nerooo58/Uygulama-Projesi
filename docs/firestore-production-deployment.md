# Firestore üretim dağıtımı

**Dağıtım tarihi:** 23 Aralık 2026, yaklaşık 22:07 (UTC+03:00)

## Hedef ve kapsam

- Firebase proje kimliği: `uygulamaproje` (`UygulamaProje`)
- Firestore veritabanı: `(default)`
- Bölge: `eur3`
- Yayımlanan yapılandırma: `firestore.rules` ve `firestore.indexes.json`
- Dağıtım kapsamı: `firestore:rules,firestore:indexes`

Dağıtım, `firebase deploy --only firestore:rules,firestore:indexes --project uygulamaproje` komutuyla yapıldı. Firebase CLI, rules dosyasını başarıyla derleyip `cloud.firestore` için yayımladığını ve index yapılandırmasını `(default)` veritabanına dağıttığını bildirdi.

## Doğrulama

Firebase Console’daki Rules geçmişinin en yeni kaydı dağıtım anına karşılık gelen `Today • 7:07 PM` olarak göründü. Rules sayfasında yayımlanan kural metni görüntülendi. Indexes sayfasında iki beklenen collection-group index’i listelendi. Firebase CLI’nin salt-okunur index sorgusu 23 Aralık 2026 22:12 (UTC+03:00) itibarıyla ikisini de `[READY]` gösterdi.

| Collection group | Alanlar | Doğrulanan durum |
|---|---|---|
| `relationships` | `memberUids` CONTAINS, `status` ASCENDING, `updatedAt` DESCENDING | READY |
| `threads` | `memberUids` CONTAINS, `updatedAt` DESCENDING | READY |

Rules Emulator testleri, üretim `firestore.rules` dosyası ve `firebase.json` eşlemesiyle çalıştırıldı; **21/21 test geçti**.

## Değişmeyen alanlar

Firebase Authentication ayarları, Storage rules, uygulama kodu ve üretim verileri değiştirilmedi. Dağıtım sırasında Firestore’a kullanıcı, test veya örnek veri eklenmedi.

## Firebase Console bağlantıları

- [Firestore Rules](https://console.firebase.google.com/project/uygulamaproje/firestore/databases/-default-/security/rules)
- [Firestore Indexes](https://console.firebase.google.com/project/uygulamaproje/firestore/databases/-default-/indexes)
- [Firebase proje özeti](https://console.firebase.google.com/project/uygulamaproje/overview)
