import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'update_download_controller.dart';
import 'update_manifest.dart';

export 'update_download_controller.dart';

const updateManifestUrl =
    'https://nerooo58.github.io/Uygulama-Projesi/latest.json';
const _maxApkBytes = 250 * 1024 * 1024;
const _packageName = 'com.nerooo58.mobileapp';
const _legacyApkName = 'verified-update.apk';
const _pendingInstallMarkerName = 'pending-updates.json';
const _lastManifestFileName = 'last-manifest.json';

enum UpdateCheckStatus { idle, ok, failedWithFallback }

class UpdateCheckDiagnostic {
  const UpdateCheckDiagnostic({
    required this.status,
    required this.checkedAt,
    this.remoteVersionCode,
    this.errorMessage,
  });

  final UpdateCheckStatus status;
  final DateTime checkedAt;
  final int? remoteVersionCode;
  final String? errorMessage;
}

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

  static final UpdateService shared = UpdateService();

  final http.Client _client;
  final Future<Directory> Function() _supportDirectoryProvider;
  final Future<Directory> Function() _cacheDirectoryProvider;

  late final UpdateDownloadController downloadController =
      UpdateDownloadController(this);

  final ValueNotifier<UpdateCheckDiagnostic?> checkDiagnostic =
      ValueNotifier<UpdateCheckDiagnostic?>(null);

  Future<UpdateManifest> fetchManifest() async {
    try {
      final response = await _client
          .get(
            Uri.parse(updateManifestUrl),
            headers: const {
              'Accept': 'application/json',
              'Cache-Control': 'no-cache, no-store',
              'Pragma': 'no-cache',
            },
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

      checkDiagnostic.value = UpdateCheckDiagnostic(
        status: UpdateCheckStatus.ok,
        checkedAt: DateTime.now(),
        remoteVersionCode: manifest.versionCode,
      );
      developer.log(
        'Manifest kontrolü başarılı: v${manifest.version} (${manifest.versionCode})',
        name: 'enano.update',
      );
      await _persistLastManifest(manifest);
      return manifest;
    } catch (error, stackTrace) {
      checkDiagnostic.value = UpdateCheckDiagnostic(
        status: UpdateCheckStatus.failedWithFallback,
        checkedAt: DateTime.now(),
        errorMessage: error.toString(),
      );
      developer.log(
        'Manifest kontrolü başarısız oldu: $error',
        name: 'enano.update',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<UpdateManifest?> readCachedManifest() async {
    try {
      final directory = await _updateDirectory();
      final file = File(_join(directory.path, _lastManifestFileName));
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final manifest = UpdateManifest.fromJson(decoded);
      if (manifest.packageName != _packageName) return null;
      return manifest;
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistLastManifest(UpdateManifest manifest) async {
    try {
      final directory = await _updateDirectory();
      final file = File(_join(directory.path, _lastManifestFileName));
      final temporary = File('${file.path}.tmp');
      if (await temporary.exists()) await temporary.delete();
      await temporary.writeAsString(jsonEncode(manifest.toJson()), flush: true);
      await temporary.rename(file.path);
    } catch (_) {
      // Caching manifest metadata for offline fallback is best-effort.
    }
  }

  String apkFileName(int versionCode) => 'enano-update-$versionCode.apk';

  /// Returns the cached APK for [manifest.versionCode] only if it exists, is
  /// non-empty, and matches [manifest.sha256]. Any corrupted or mismatched
  /// cached APK for that version code is immediately deleted.
  Future<File?> findVerifiedCachedApk(UpdateManifest manifest) async {
    final directory = await _updateDirectory();
    final file = File(_join(directory.path, apkFileName(manifest.versionCode)));
    if (!await file.exists()) return null;

    try {
      if (await file.length() <= 0) {
        await file.delete();
        return null;
      }
      final savedHash = await sha256.bind(file.openRead()).first;
      if (savedHash.toString().toLowerCase() == manifest.sha256.toLowerCase()) {
        return file;
      }
      await file.delete();
    } on FileSystemException {
      try {
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // Ignore deletion failure; the subsequent download replaces it.
      }
    }
    return null;
  }

  Future<File> downloadAndVerify(
    UpdateManifest manifest, {
    void Function(File cachedFile, int sizeBytes)? onCacheHit,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
    void Function()? onVerifying,
  }) async {
    final cached = await findVerifiedCachedApk(manifest);
    if (cached != null) {
      final cachedSize = await cached.length();
      onCacheHit?.call(cached, cachedSize);
      return cached;
    }

    final directory = await _updateDirectory();
    final file = File(_join(directory.path, apkFileName(manifest.versionCode)));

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
      onProgress?.call(0, declaredLength);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 45),
      )) {
        receivedBytes += chunk.length;
        if (receivedBytes > _maxApkBytes) {
          throw const FormatException('APK boyutu izin verilen sınırı aşıyor.');
        }
        hashInput.add(chunk);
        output.add(chunk);
        onProgress?.call(receivedBytes, declaredLength);
      }
      onVerifying?.call();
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
  /// Re-checks SHA-256 before persisting the pending-install record.
  Future<void> recordPendingInstall(UpdateManifest manifest, File apk) async {
    final directory = await _updateDirectory();
    final fileName = apkFileName(manifest.versionCode);
    final expectedFile = File(_join(directory.path, fileName));
    if (apk.absolute.path != expectedFile.absolute.path ||
        !await expectedFile.exists()) {
      throw const FormatException('Doğrulanmış güncelleme APK’sı bulunamadı.');
    }
    final actualHash = await sha256.bind(expectedFile.openRead()).first;
    if (actualHash.toString().toLowerCase() != manifest.sha256.toLowerCase()) {
      await expectedFile.delete();
      throw const FormatException(
        'Kurulum öncesi APK SHA-256 doğrulaması başarısız.',
      );
    }

    final marker = File(_join(directory.path, _pendingInstallMarkerName));
    final entries = await _readPendingEntries(marker);
    entries.removeWhere(
      (entry) =>
          entry['fileName'] == fileName ||
          entry['versionCode'] == manifest.versionCode,
    );
    entries.add({
      'versionCode': manifest.versionCode,
      'fileName': fileName,
      'sha256': manifest.sha256.toLowerCase(),
    });
    await _writePendingEntries(marker, entries);
  }

  /// Deletes staged APKs and `.part` leftovers only after PackageInfo confirms
  /// that this package is running at or above the staged version.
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
            (fileName == apkFileName(versionCode) ||
                fileName == _legacyVersionedApkName(versionCode, hash));
        if (!validEntry || versionCode > installedVersionCode) {
          remaining.add(entry);
          continue;
        }

        final oldApk = File(_join(directory.path, fileName as String));
        if (await oldApk.exists()) {
          await oldApk.delete();
          deletedCount++;
        }
        final oldPart = File('${oldApk.path}.part');
        if (await oldPart.exists()) {
          await oldPart.delete();
        }
      }
      if (remaining.isEmpty) {
        await marker.delete();
      } else {
        await _writePendingEntries(marker, remaining);
      }
    }

    // Also clean any orphaned APK or `.part` files belonging to versions
    // at or below [installedVersionCode].
    final apkPattern = RegExp(
      r'^(?:enano-update-(\d+)|verified-update-(\d+)-[a-f0-9]+)\.apk(\.part)?$',
    );
    await for (final entity in directory.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? entity.path.split(Platform.pathSeparator).last
          : entity.uri.pathSegments.last;
      final match = apkPattern.firstMatch(name);
      if (match == null) continue;
      final versionText = match.group(1) ?? match.group(2);
      final artifactVersionCode = int.tryParse(versionText ?? '');
      if (artifactVersionCode != null &&
          artifactVersionCode <= installedVersionCode) {
        final isPart = match.group(3) != null;
        await entity.delete();
        if (!isPart) {
          deletedCount++;
        }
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

  String _legacyVersionedApkName(int versionCode, String sha256Value) =>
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
