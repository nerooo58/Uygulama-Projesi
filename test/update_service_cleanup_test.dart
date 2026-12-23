import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:uygulama_projesi/core/update/update_manifest.dart';
import 'package:uygulama_projesi/core/update/update_service.dart';

void main() {
  late Directory tempRoot;
  late Directory supportDirectory;
  late Directory cacheDirectory;
  late UpdateService service;
  late UpdateManifest manifest;
  final apkBytes = <int>[0x50, 0x4b, 0x03, 0x04, 0x01, 0x02, 0x03];

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('update-cleanup-test-');
    supportDirectory = Directory('${tempRoot.path}/support');
    cacheDirectory = Directory('${tempRoot.path}/cache');
    await supportDirectory.create(recursive: true);
    await cacheDirectory.create(recursive: true);

    final hash = sha256.convert(apkBytes).toString();
    manifest = UpdateManifest(
      packageName: 'com.nerooo58.mobileapp',
      version: '0.1.3',
      versionCode: 4,
      minimumSupportedVersionCode: 2,
      apkUrl: Uri.https('example.com', '/app-release.apk'),
      sha256: hash,
      releaseNotes: 'Test update',
    );

    final client = MockClient(
      (_) async => http.Response.bytes(apkBytes, HttpStatus.ok),
    );
    service = UpdateService(
      client: client,
      supportDirectoryProvider: () async => supportDirectory,
      cacheDirectoryProvider: () async => cacheDirectory,
    );
  });

  tearDown(() async {
    await tempRoot.delete(recursive: true);
  });

  test(
    'keeps APK after cancellation/failure and removes only after version verifies',
    () async {
      final apk = await service.downloadAndVerify(manifest);
      await service.recordPendingInstall(manifest, apk);
      expect(await apk.exists(), isTrue);

      final afterCancelledInstall = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.nerooo58.mobileapp',
        installedVersionCode: 3,
      );
      expect(afterCancelledInstall, 0);
      expect(await apk.exists(), isTrue);

      final wrongPackage = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.other.app',
        installedVersionCode: 4,
      );
      expect(wrongPackage, 0);
      expect(await apk.exists(), isTrue);

      final successfulInstall = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.nerooo58.mobileapp',
        installedVersionCode: 4,
      );
      expect(successfulInstall, 1);
      expect(await apk.exists(), isFalse);
      expect(
        await File(
          '${supportDirectory.path}/update_apks/pending-updates.json',
        ).exists(),
        isFalse,
      );
    },
  );

  test(
    'keeps legacy cache APK until installed version reaches latest manifest',
    () async {
      final legacyApk = File('${cacheDirectory.path}/verified-update.apk');
      await legacyApk.writeAsBytes(apkBytes);

      final cancelledInstall = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.nerooo58.mobileapp',
        installedVersionCode: 3,
        latestManifestVersionCode: 4,
      );
      expect(cancelledInstall, 0);
      expect(await legacyApk.exists(), isTrue);

      final successfulInstall = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.nerooo58.mobileapp',
        installedVersionCode: 4,
        latestManifestVersionCode: 4,
      );
      expect(successfulInstall, 1);
      expect(await legacyApk.exists(), isFalse);
    },
  );
}
