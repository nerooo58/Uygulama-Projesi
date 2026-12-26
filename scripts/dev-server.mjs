import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');
const port = Number(process.env.PORT || 3000);

function escapeHtml(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function readVersionFromPubspec() {
  try {
    const content = fs.readFileSync(path.join(rootDir, 'pubspec.yaml'), 'utf8');
    const match = content.match(/^version:\s*([^\s'"]+)/m);
    return match ? match[1] : 'unknown';
  } catch {
    return 'unknown';
  }
}

function readLatestManifest() {
  try {
    return fs.readFileSync(path.join(rootDir, 'latest.json'), 'utf8');
  } catch {
    return '{}';
  }
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url || '/', `http://localhost:${port}`);

  if (url.pathname === '/latest.json') {
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    });
    res.end(readLatestManifest());
    return;
  }

  if (url.pathname === '/health') {
    res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify({ ok: true }));
    return;
  }

  const version = escapeHtml(readVersionFromPubspec());
  let manifestInfo = '';
  try {
    const parsed = JSON.parse(readLatestManifest());
    manifestInfo = `${escapeHtml(parsed.version ?? '')} (+${escapeHtml(parsed.versionCode ?? '')})`;
  } catch {
    manifestInfo = 'invalid manifest';
  }

  const html = `<!doctype html>
<html lang="tr">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>ENANO — Flutter Android App</title>
  <style>
    body {
      margin: 0;
      min-height: 100vh;
      display: grid;
      place-items: center;
      background: #080b18;
      color: #eef2ff;
      font-family: system-ui, -apple-system, sans-serif;
    }
    main {
      max-width: 520px;
      padding: 28px;
      border-radius: 20px;
      background: #10152c;
      border: 1px solid rgba(120, 145, 255, 0.24);
    }
    h1 { margin: 0 0 8px; font-size: 1.5rem; }
    p { margin: 8px 0; color: #b7c2e6; line-height: 1.5; }
    code { color: #5ce1e6; }
    a { color: #5ce1e6; }
  </style>
</head>
<body>
  <main>
    <h1>ENANO (Android / Flutter)</h1>
    <p>Paket kimliği: <code>com.nerooo58.mobileapp</code></p>
    <p><code>pubspec.yaml</code> sürümü: <code>${version}</code></p>
    <p><code>latest.json</code> yayındaki sürüm: <code>${manifestInfo}</code> (<a href="/latest.json">latest.json</a>)</p>
    <p>Bu proje native Flutter/Android uygulamasıdır; APK derleme ve yayınlama <code>.github/workflows/android.yml</code> üzerinden yürütülür.</p>
  </main>
</body>
</html>`;

  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end(html);
});

server.listen(port, '0.0.0.0', () => {
  console.log(`ENANO preview/manifest server listening on http://0.0.0.0:${port}`);
});
