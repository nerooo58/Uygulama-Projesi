import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:uygulama_projesi/core/update/update_manifest.dart';
import 'package:uygulama_projesi/core/update/update_service.dart';
import 'package:uygulama_projesi/features/update/update_gate_page.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxTicks = 300,
}) async {
  for (var i = 0; i < maxTicks; i++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  late Directory tempRoot;
  late Directory supportDirectory;
  late Directory cacheDirectory;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('update-gate-widget-');
    supportDirectory = Directory('${tempRoot.path}/support');
    cacheDirectory = Directory('${tempRoot.path}/cache');
    await supportDirectory.create(recursive: true);
    await cacheDirectory.create(recursive: true);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  testWidgets(
    'shows ready-to-install state immediately without network download when cached APK matches SHA-256',
    (tester) async {
      final apkBytes = List<int>.filled(1024, 0x2A);
      final manifest = UpdateManifest(
        packageName: 'com.nerooo58.mobileapp',
        version: '0.1.6',
        versionCode: 7,
        minimumSupportedVersionCode: 2,
        apkUrl: Uri.https('example.com', '/enano-v7.apk'),
        sha256: sha256.convert(apkBytes).toString(),
        releaseNotes: 'Önbellek testi',
      );

      var networkCalls = 0;
      final client = MockClient.streaming((request, bodyStream) async {
        networkCalls += 1;
        return http.StreamedResponse(
          Stream<List<int>>.value(apkBytes),
          HttpStatus.ok,
          contentLength: apkBytes.length,
        );
      });
      final service = UpdateService(
        client: client,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      await tester.runAsync(() async {
        final updateDir = Directory('${supportDirectory.path}/update_apks');
        await updateDir.create(recursive: true);
        final cached = File('${updateDir.path}/enano-update-7.apk');
        await cached.writeAsBytes(apkBytes);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: UpdateGatePage(
            manifest: manifest,
            mandatory: false,
            currentVersion: '0.1.5',
            service: service,
            onContinue: () {},
          ),
        ),
      );

      await _pumpUntil(tester, () => service.downloadController.state.isReady);
      await tester.pumpAndSettle();

      expect(networkCalls, 0);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.textContaining('Güncelleme indirildi, kuruluma hazır'),
        findsOneWidget,
      );
      expect(find.text('Kurulumu Başlat'), findsOneWidget);
    },
  );

  testWidgets(
    'deletes corrupt cache, renders live stream progress (% and MB), and finishes ready',
    (tester) async {
      final chunk1 = List<int>.filled(512 * 1024, 1);
      final chunk2 = List<int>.filled(512 * 1024, 2);
      final fullBytes = [...chunk1, ...chunk2];
      final manifest = UpdateManifest(
        packageName: 'com.nerooo58.mobileapp',
        version: '0.1.6',
        versionCode: 7,
        minimumSupportedVersionCode: 2,
        apkUrl: Uri.https('example.com', '/enano-v7.apk'),
        sha256: sha256.convert(fullBytes).toString(),
        releaseNotes: 'Canlı ilerleme testi',
      );

      final chunkController = StreamController<List<int>>();
      final streamOpened = Completer<void>();
      var networkCalls = 0;
      final client = MockClient.streaming((request, bodyStream) async {
        networkCalls += 1;
        if (!streamOpened.isCompleted) streamOpened.complete();
        return http.StreamedResponse(
          chunkController.stream,
          HttpStatus.ok,
          contentLength: fullBytes.length,
        );
      });
      final service = UpdateService(
        client: client,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      late File corruptApk;
      await tester.runAsync(() async {
        final updateDir = Directory('${supportDirectory.path}/update_apks');
        await updateDir.create(recursive: true);
        corruptApk = File('${updateDir.path}/enano-update-7.apk');
        await corruptApk.writeAsBytes([0xDE, 0xAD, 0xBE, 0xEF]);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: UpdateGatePage(
            manifest: manifest,
            mandatory: true,
            currentVersion: '0.1.5',
            service: service,
            onContinue: () {},
          ),
        ),
      );

      await _pumpUntil(
        tester,
        () => service.downloadController.state.versionCode == 7,
      );
      await tester.pumpAndSettle();

      expect(await tester.runAsync(() => corruptApk.exists()), isFalse);
      expect(find.text('Güncellemeyi İndir'), findsOneWidget);

      final downloadButton = find.byKey(const Key('start-download-button'));
      await tester.ensureVisible(downloadButton);
      await tester.pumpAndSettle();
      await tester.tap(downloadButton);
      await tester.pump();

      await _pumpUntil(tester, () => streamOpened.isCompleted);

      chunkController.add(chunk1);
      await _pumpUntil(
        tester,
        () => service.downloadController.state.receivedBytes == chunk1.length,
      );
      await tester.pump();

      expect(find.byKey(const Key('update-progress-bar')), findsOneWidget);
      expect(find.text('%50'), findsOneWidget);
      expect(find.text('0.5 / 1.0 MB'), findsOneWidget);

      chunkController.add(chunk2);
      final closeFuture = chunkController.close();
      await _pumpUntil(tester, () => service.downloadController.state.isReady);
      await closeFuture;
      await tester.pumpAndSettle();

      expect(networkCalls, 1);
      expect(find.text('Güncelleme indirildi, kuruluma hazır'), findsOneWidget);
      expect(find.text('Kurulumu Başlat'), findsOneWidget);
    },
  );

  testWidgets(
    'continues background download when UpdateGatePage unmounts and shows ready upon return',
    (tester) async {
      final chunk1 = List<int>.filled(256 * 1024, 3);
      final chunk2 = List<int>.filled(256 * 1024, 4);
      final fullBytes = [...chunk1, ...chunk2];
      final manifest = UpdateManifest(
        packageName: 'com.nerooo58.mobileapp',
        version: '0.1.6',
        versionCode: 7,
        minimumSupportedVersionCode: 2,
        apkUrl: Uri.https('example.com', '/enano-bg-v7.apk'),
        sha256: sha256.convert(fullBytes).toString(),
        releaseNotes: '',
      );

      final chunkController = StreamController<List<int>>();
      final streamOpened = Completer<void>();
      var networkCalls = 0;
      final client = MockClient.streaming((request, bodyStream) async {
        networkCalls += 1;
        if (!streamOpened.isCompleted) streamOpened.complete();
        return http.StreamedResponse(
          chunkController.stream,
          HttpStatus.ok,
          contentLength: fullBytes.length,
        );
      });
      final service = UpdateService(
        client: client,
        supportDirectoryProvider: () async => supportDirectory,
        cacheDirectoryProvider: () async => cacheDirectory,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: UpdateGatePage(
            manifest: manifest,
            mandatory: false,
            currentVersion: '0.1.5',
            service: service,
            onContinue: () {},
          ),
        ),
      );
      await _pumpUntil(
        tester,
        () => service.downloadController.state.versionCode == 7,
      );
      await tester.pumpAndSettle();

      final downloadButton = find.byKey(const Key('start-download-button'));
      await tester.ensureVisible(downloadButton);
      await tester.pumpAndSettle();
      await tester.tap(downloadButton);
      await tester.pump();

      await _pumpUntil(tester, () => streamOpened.isCompleted);

      chunkController.add(chunk1);
      await _pumpUntil(
        tester,
        () => service.downloadController.state.receivedBytes == chunk1.length,
      );
      await tester.pump();
      expect(find.text('%50'), findsOneWidget);

      // Navigate away / unmount UpdateGatePage while download is active.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Geçici ekran'))),
      );
      await tester.pumpAndSettle();

      chunkController.add(chunk2);
      final closeFuture = chunkController.close();
      await _pumpUntil(tester, () => service.downloadController.state.isReady);
      await closeFuture;

      // Return to UpdateGatePage: should show ready immediately without re-downloading.
      await tester.pumpWidget(
        MaterialApp(
          home: UpdateGatePage(
            manifest: manifest,
            mandatory: false,
            currentVersion: '0.1.5',
            service: service,
            onContinue: () {},
          ),
        ),
      );
      await _pumpUntil(tester, () => service.downloadController.state.isReady);
      await tester.pumpAndSettle();

      expect(networkCalls, 1);
      expect(
        find.textContaining('Güncelleme indirildi, kuruluma hazır'),
        findsOneWidget,
      );
      expect(find.text('Kurulumu Başlat'), findsOneWidget);
    },
  );
}
