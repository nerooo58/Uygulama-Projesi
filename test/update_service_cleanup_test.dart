import 'dart:async';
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
    'keeps APK after cancellation/failure and removes APK and .part only after version verifies',
    () async {
      final apk = await service.downloadAndVerify(manifest);
      expect(apk.path, endsWith('enano-update-4.apk'));
      await service.recordPendingInstall(manifest, apk);
      expect(await apk.exists(), isTrue);

      final stalePart = File('${apk.path}.part');
      await stalePart.writeAsBytes([1, 2, 3]);

      final afterCancelledInstall = await service.cleanupAfterVerifiedInstall(
        packageName: 'com.nerooo58.mobileapp',
        installedVersionCode: 3,
      );
      expect(afterCancelledInstall, 0);
      expect(await apk.exists(), isTrue);
      expect(await stalePart.exists(), isTrue);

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
      expect(await stalePart.exists(), isFalse);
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

  test(
    'skips network download when cached enano-update APK matches SHA-256',
    () async {
      var networkCalls = 0;
      final countingClient = MockClient.streaming((request, bodyStream) async {
        networkCalls += 1;
        return http.StreamedResponse(
          Stream<List<int>>.value(apkBytes),
          HttpStatus.ok,
          contentLength: apkBytes.length,
        );
      });
      final cachedService = UpdateService(
        client: countingClient,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      final updateDir = Directory('${supportDirectory.path}/update_apks');
      await updateDir.create(recursive: true);
      final preCached = File('${updateDir.path}/enano-update-4.apk');
      await preCached.writeAsBytes(apkBytes);

      final prepared = await cachedService.downloadController.prepareForManifest(
        manifest,
      );
      expect(prepared?.path, preCached.path);
      expect(
        cachedService.downloadController.state.phase,
        UpdateDownloadPhase.ready,
      );
      expect(cachedService.downloadController.state.fromCache, isTrue);

      final downloaded = await cachedService.downloadController
          .startOrAttachDownload(manifest);
      expect(downloaded.path, preCached.path);
      expect(networkCalls, 0);
    },
  );

  test(
    'deletes corrupted cached APK with wrong SHA-256 and cleanly re-downloads',
    () async {
      var networkCalls = 0;
      final streamingClient = MockClient.streaming((request, bodyStream) async {
        networkCalls += 1;
        return http.StreamedResponse(
          Stream<List<int>>.value(apkBytes),
          HttpStatus.ok,
          contentLength: apkBytes.length,
        );
      });
      final reDownloadService = UpdateService(
        client: streamingClient,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      final updateDir = Directory('${supportDirectory.path}/update_apks');
      await updateDir.create(recursive: true);
      final corruptFile = File('${updateDir.path}/enano-update-4.apk');
      await corruptFile.writeAsBytes([0x00, 0x11, 0x22, 0x33]);

      final preCheck = await reDownloadService.findVerifiedCachedApk(manifest);
      expect(preCheck, isNull);
      expect(await corruptFile.exists(), isFalse);

      final downloaded = await reDownloadService.downloadController
          .startOrAttachDownload(manifest);
      expect(networkCalls, 1);
      expect(await downloaded.exists(), isTrue);
      expect(await downloaded.readAsBytes(), apkBytes);
      expect(
        reDownloadService.downloadController.state.phase,
        UpdateDownloadPhase.ready,
      );
      expect(reDownloadService.downloadController.state.fromCache, isFalse);
    },
  );

  test(
    'reports accurate stream byte progress and percentage across chunks',
    () async {
      final chunk1 = List<int>.filled(40, 1);
      final chunk2 = List<int>.filled(60, 2);
      final fullBytes = [...chunk1, ...chunk2];
      final streamManifest = UpdateManifest(
        packageName: 'com.nerooo58.mobileapp',
        version: '0.1.3',
        versionCode: 4,
        minimumSupportedVersionCode: 2,
        apkUrl: Uri.https('example.com', '/stream-release.apk'),
        sha256: sha256.convert(fullBytes).toString(),
        releaseNotes: 'Chunked update',
      );

      final chunkController = StreamController<List<int>>();
      final streamOpened = Completer<void>();
      final chunk1Received = Completer<void>();
      final streamingClient = MockClient.streaming((request, bodyStream) async {
        if (!streamOpened.isCompleted) streamOpened.complete();
        return http.StreamedResponse(
          chunkController.stream,
          HttpStatus.ok,
          contentLength: fullBytes.length,
        );
      });
      final progressService = UpdateService(
        client: streamingClient,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      final progressEvents = <(int, int?, int?)>[];
      progressService.downloadController.addListener(() {
        final s = progressService.downloadController.state;
        if (s.phase == UpdateDownloadPhase.downloading) {
          progressEvents.add((s.receivedBytes, s.totalBytes, s.percent));
          if (s.receivedBytes == 40 && !chunk1Received.isCompleted) {
            chunk1Received.complete();
          }
        }
      });

      final future = progressService.downloadController.startOrAttachDownload(
        streamManifest,
      );
      await streamOpened.future;

      chunkController.add(chunk1);
      await chunk1Received.future;
      expect(progressService.downloadController.state.receivedBytes, 40);
      expect(progressService.downloadController.state.totalBytes, 100);
      expect(progressService.downloadController.state.percent, 40);

      chunkController.add(chunk2);
      await chunkController.close();

      final result = await future;
      expect(await result.readAsBytes(), fullBytes);
      expect(progressEvents, contains((40, 100, 40)));
      expect(progressEvents, contains((100, 100, 100)));
      expect(
        progressService.downloadController.state.phase,
        UpdateDownloadPhase.ready,
      );
    },
  );
}
