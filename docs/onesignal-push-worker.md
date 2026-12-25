# Enano — Ücretsiz Push Bildirim Kurulumu (OneSignal + Cloudflare Worker)

ENANO, Spark planı ücretsiz sınırlarını aşmadan, uygulama kapalıyken (background/terminated) güvenli push bildirim göndermek için **OneSignal** (ücretsiz mobil SDK) ve **Cloudflare Worker** (sunucusuz webhook köprüsü) mimarisini kullanır.

## 1. OneSignal Hesabı Oluşturma
1. [onesignal.com](https://onesignal.com) adresinden ücretsiz hesap açın.
2. Yeni bir **App / Website** oluşturun (Platform: **Android / Flutter**).
3. OneSignal **App ID** değerini kopyalayın (`ONESIGNAL_APP_ID`).
4. **REST API Key** değerini not edin (yalnızca Cloudflare Worker gizli anahtarı olarak kullanılacaktır).

## 2. Cloudflare Worker Kurulumu
1. [cloudflare.com](https://cloudflare.com) üzerinden ücretsiz bir Workers projesi oluşturun.
2. Aşağıdaki örnek worker kodunu projeye yapıştırın:

```javascript
export default {
  async fetch(request, env) {
    if (request.method !== 'POST') {
      return new Response('Method Not Allowed', { status: 405 });
    }

    const authHeader = request.headers.get('Authorization');
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      return new Response('Unauthorized', { status: 401 });
    }

    const idToken = authHeader.split('Bearer ')[1];
    
    // Firebase ID Token doğrulama (veya isteğe bağlı hafif JWT kontrolü)
    try {
      const body = await request.json();
      const { recipientUid, type, title, body: messageBody, data } = body;

      if (!recipientUid || !title) {
        return new Response('Bad Request', { status: 400 });
      }

      // OneSignal REST API çağrısı
      const oneSignalRes = await fetch('https://onesignal.com/api/v1/notifications', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Authorization': `Basic ${env.ONESIGNAL_REST_API_KEY}`
        },
        body: JSON.stringify({
          app_id: env.ONESIGNAL_APP_ID,
          include_external_user_ids: [recipientUid],
          headings: { en: title },
          contents: { en: messageBody || '' },
          data: { type: type || 'general', ...(data || {}) }
        })
      });

      const result = await oneSignalRes.json();
      return new Response(JSON.stringify(result), {
        headers: { 'Content-Type': 'application/json' }
      });
    } catch (err) {
      return new Response(JSON.stringify({ error: err.message }), { status: 500 });
    }
  }
};
```

3. Cloudflare Worker ortam değişkenleri (Secrets) olarak şunları tanımlayın:
   - `ONESIGNAL_APP_ID`
   - `ONESIGNAL_REST_API_KEY`

## 3. GitHub Secrets Yapılandırması
GitHub reposunda `Settings > Secrets and variables > Actions` bölümüne şu 4 anahtarı ekleyin:
1. `CLOUDINARY_CLOUD_NAME`
2. `CLOUDINARY_UPLOAD_PRESET`
3. `ONESIGNAL_APP_ID`
4. `NOTIFY_WEBHOOK_URL` (Cloudflare Worker URL adresi)
