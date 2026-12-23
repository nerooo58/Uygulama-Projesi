import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'update_manifest.dart';

const updateManifestUrl =
    'https://nerooo58.github.io/Uygulama-Projesi/latest.json';
const _maxApkBytes = 250 * 1024 * 1024;

class UpdateService {
  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<UpdateManifest> fetchManifest() async {
    final response = await _client
        .get(Uri.parse(updateManifestUrl), headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Sürüm sunucusu HTTP ${response.statusCode} döndürdü.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Sürüm manifesti JSON nesnesi olmalıdır.');
    }
    final manifest = UpdateManifest.fromJson(decoded);
    if (manifest.packageName != 'com.nerooo58.mobileapp') {
      throw const FormatException('Manifest paket kimliği bu uygulamayla eşleşmiyor.');
    }
    return manifest;
  }

  Future<File> downloadAndVerify(UpdateManifest manifest) async {
    final request = http.Request('GET', manifest.apkUrl);
    final response = await _client.send(request).timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('APK sunucusu HTTP ${response.statusCode} döndürdü.');
    }
    final declaredLength = response.contentLength;
    if (declaredLength != null && (declaredLength <= 0 || declaredLength > _maxApkBytes)) {
      throw const FormatException('APK boyutu izin verilen sınırın dışında.');
    }

    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/verified-update.apk');
    if (await file.exists()) await file.delete();

    final digestSink = _DigestSink();
    final hashInput = sha256.startChunkedConversion(digestSink);
    final output = file.openWrite();
    var receivedBytes = 0;
    try {
      await for (final chunk in response.stream.timeout(const Duration(seconds: 45))) {
        receivedBytes += chunk.length;
        if (receivedBytes > _maxApkBytes) {
          throw const FormatException('APK boyutu izin verilen sınırı aşıyor.');
        }
        hashInput.add(chunk);
        output.add(chunk);
      }
      await output.flush();
      await output.close();
      hashInput.close();
      if (receivedBytes == 0) throw const FormatException('İndirilen APK boş.');
      final actualHash = digestSink.digest.toString();
      if (actualHash.toLowerCase() != manifest.sha256.toLowerCase()) {
        throw const FormatException('APK SHA-256 doğrulaması başarısız.');
      }
      return file;
    } catch (_) {
      await output.close();
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get digest => _value ?? (throw StateError('SHA-256 sonucu bulunamadı.'));

  @override
  void add(Digest value) => _value = value;

  @override
  void close() {}
}
