import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'update_manifest.dart';

const updateManifestUrl =
    'https://nerooo58.github.io/Uygulama-Projesi/latest.json';
const _maxApkBytes = 250 * 1024 * 1024;
const _packageName = 'com.nerooo58.mobileapp';
const _legacyApkName = 'verified-update.apk';
const _pendingInstallMarkerName = 'pending-updates.json';

class UpdateService {
  UpdateService({
    http.Client? client,
    Future<Directory> Function()? supportDirectoryProvider,
    Future<Directory> Function()? cacheDirectoryProvider,
  }) : _client = client ?? http.Client(),
       _supportDirectoryProvider =
           supportDirectoryProvider ?? getApplicationSupportDirectory,
       _cacheDirectoryProvider =
           cacheDirectoryProvider ?? getTemporaryDirectory;

  final http.Client _client;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<Directory> Function() _cacheDirectoryProvider;

  Future<UpdateManifest> fetchManifest() async {
    final response = await _client
        .get(
          Uri.parse(updateManifestUrl),
          headers: const {'Accept': 'application/json'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'Sürüm sunucusu HTTP ${response.statusCode} döndürdü.',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Sürüm manifesti JSON nesnesi olmalıdır.');
    }
    final manifest = UpdateManifest.fromJson(decoded);
    if (manifest.packageName != _packageName) {
      throw const FormatException(
        'Manifest paket kimliği bu uygulamayla eşleşmiyor.',
      );
    }
    return manifest;
  }

  Future<File> downloadAndVerify(UpdateManifest manifest) async {
    final directory = await _updateDirectory();
    final fileName = _apkFileName(manifest.versionCode, manifest.sha256);
    final file = File(_join(directory.path, fileName));
    if (await file.exists()) {
      try {
        final savedHash = await sha256.bind(file.openRead()).first;
        if (savedHash.toString() == manifest.sha256.toLowerCase()) return file;
      } on FileSystemException {
        // Download a fresh verified copy below; keep the existing file until
        // the replacement has been completely downloaded and checked.
      }
    }

    final request = http.Request('GET', manifest.apkUrl);
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('APK sunucusu HTTP ${response.statusCode} döndürdü.');
    }
    final declaredLength = response.contentLength;
    if (declaredLength != null &&
        (declaredLength <= 0 || declaredLength > _maxApkBytes)) {
      throw const FormatException('APK boyutu izin verilen sınırın dışında.');
    }

    final partialFile = File('${file.path}.part');
    if (await partialFile.exists()) await partialFile.delete();
    final digestSink = _DigestSink();
    final hashInput = sha256.startChunkedConversion(digestSink);
    final output = partialFile.openWrite();
    var receivedBytes = 0;
    var outputClosed = false;
    var hashClosed = false;
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 45),
      )) {
        receivedBytes += chunk.length;
        if (receivedBytes > _maxApkBytes) {
          throw const FormatException('APK boyutu izin verilen sınırı aşıyor.');
        }
        hashInput.add(chunk);
        output.add(chunk);
      }
      await output.flush();
      await output.close();
      outputClosed = true;
      hashInput.close();
      hashClosed = true;
      if (receivedBytes == 0) {
        throw const FormatException('İndirilen APK boş.');
      }
      final actualHash = digestSink.digest.toString();
      if (actualHash.toLowerCase() != manifest.sha256.toLowerCase()) {
        throw const FormatException('APK SHA-256 doğrulaması başarısız.');
      }
      if (await file.exists()) await file.delete();
      return await partialFile.rename(file.path);
    } catch (_) {
      if (!hashClosed) hashInput.close();
      if (!outputClosed) {
        try {
          await output.close();
        } on FileSystemException {
          // The stream may already be closed after a flush/close error.
        }
      }
      if (await partialFile.exists()) await partialFile.delete();
      rethrow;
    }
  }

  /// Records the verified APK before opening Android's user-confirmed installer.
  /// The record survives process death and is checked on the next app startup.
  Future<void> recordPendingInstall(UpdateManifest manifest, File apk) async {
    final directory = await _updateDirectory();
    final fileName = _apkFileName(manifest.versionCode, manifest.sha256);
    final expectedFile = File(_join(directory.path, fileName));
    if (apk.absolute.path != expectedFile.absolute.path ||
        !await expectedFile.exists()) {
      throw const FormatException('Doğrulanmış güncelleme APK’sı bulunamadı.');
    }
    final actualHash = await sha256.bind(expectedFile.openRead()).first;
    if (actualHash.toString() != manifest.sha256.toLowerCase()) {
      throw const FormatException(
        'Kurulum öncesi APK SHA-256 doğrulaması başarısız.',
      );
    }

    final marker = File(_join(directory.path, _pendingInstallMarkerName));
    final entries = await _readPendingEntries(marker);
    entries.removeWhere((entry) => entry['fileName'] == fileName);
    entries.add({
      'versionCode': manifest.versionCode,
      'fileName': fileName,
      'sha256': manifest.sha256.toLowerCase(),
    });
    await _writePendingEntries(marker, entries);
  }

  /// Deletes staged APKs only after PackageInfo confirms that this package is
  /// running at or above the version that was awaiting installation.
  ///
  /// [latestManifestVersionCode] is optional because pending install records
  /// can be reconciled offline. The legacy cache APK is removed only when the
  /// installed build has also caught up with the latest manifest.
  Future<int> cleanupAfterVerifiedInstall({
    required String packageName,
    required int installedVersionCode,
    int? latestManifestVersionCode,
  }) async {
    if (packageName != _packageName || installedVersionCode < 1) return 0;

    final directory = await _updateDirectory();
    final marker = File(_join(directory.path, _pendingInstallMarkerName));
    var deletedCount = 0;
    if (await marker.exists()) {
      final entries = await _readPendingEntries(marker);
      final remaining = <Map<String, dynamic>>[];
      for (final entry in entries) {
        final versionCode = entry['versionCode'];
        final fileName = entry['fileName'];
        final hash = entry['sha256'];
        final validEntry =
            versionCode is int &&
            versionCode > 0 &&
            hash is String &&
            RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(hash) &&
            fileName == _apkFileName(versionCode, hash);
        if (!validEntry || versionCode > installedVersionCode) {
          remaining.add(entry);
          continue;
        }

        final oldApk = File(_join(directory.path, fileName as String));
        if (await oldApk.exists()) {
          await oldApk.delete();
          deletedCount++;
        }
      }
      if (remaining.isEmpty) {
        await marker.delete();
      } else {
        await _writePendingEntries(marker, remaining);
      }
    }

    if (latestManifestVersionCode != null &&
        latestManifestVersionCode > 0 &&
        installedVersionCode >= latestManifestVersionCode) {
      final cacheDirectory = await _cacheDirectoryProvider();
      final legacyApk = File(_join(cacheDirectory.path, _legacyApkName));
      if (await legacyApk.exists()) {
        await legacyApk.delete();
        deletedCount++;
      }
    }
    return deletedCount;
  }

  Future<Directory> _updateDirectory() async {
    final supportDirectory = await _supportDirectoryProvider();
    final directory = Directory(_join(supportDirectory.path, 'update_apks'));
    await directory.create(recursive: true);
    return directory;
  }

  Future<List<Map<String, dynamic>>> _readPendingEntries(File marker) async {
    if (!await marker.exists()) return [];
    final decoded = jsonDecode(await marker.readAsString());
    if (decoded is! Map<String, dynamic> || decoded['pending'] is! List) {
      throw const FormatException('Bekleyen güncelleme kaydı bozuk.');
    }
    final entries = <Map<String, dynamic>>[];
    for (final rawEntry in decoded['pending'] as List<dynamic>) {
      if (rawEntry is! Map) {
        throw const FormatException('Bekleyen güncelleme kaydı geçersiz.');
      }
      entries.add(Map<String, dynamic>.from(rawEntry));
    }
    return entries;
  }

  Future<void> _writePendingEntries(
    File marker,
    List<Map<String, dynamic>> entries,
  ) async {
    final temporary = File('${marker.path}.tmp');
    if (await temporary.exists()) await temporary.delete();
    await temporary.writeAsString(
      jsonEncode({'pending': entries}),
      flush: true,
    );
    await temporary.rename(marker.path);
  }

  String _apkFileName(int versionCode, String sha256Value) =>
      'verified-update-$versionCode-${sha256Value.toLowerCase().substring(0, 12)}.apk';

  String _join(String directory, String name) =>
      '$directory${Platform.pathSeparator}$name';
}

class _DigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get digest =>
      _value ?? (throw StateError('SHA-256 sonucu bulunamadı.'));

  @override
  void add(Digest value) => _value = value;

  @override
  void close() {}
}
