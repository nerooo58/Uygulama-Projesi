import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uygulama_projesi/app.dart';
import 'package:uygulama_projesi/core/update/update_manifest.dart';
import 'package:uygulama_projesi/core/update/update_service.dart';

void main() {
  testWidgets(
    'resuming from notification shade preserves active screen state and throttles checks',
    (tester) async {
      var currentTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final service = _FakeUpdateService(
        manifestBuilder: () => UpdateManifest(
          packageName: 'com.nerooo58.mobileapp',
          version: '0.1.5',
          versionCode: 6,
          minimumSupportedVersionCode: 2,
          apkUrl: Uri.parse(
            'https://github.com/nerooo58/Uygulama-Projesi/releases/download/v0.1.5/app-release.apk',
          ),
          sha256: 'a' * 64,
          releaseNotes: '',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StartupPage(
            service: service,
            packageInfoLoader: () async => const StartupPackageMetadata(
              packageName: 'com.nerooo58.mobileapp',
              version: '0.1.5',
              versionCode: 6,
            ),
            resumeCheckThrottle: const Duration(minutes: 2),
            clock: () => currentTime,
            appBuilder: (version) => _StatefulCounterScreen(version: version),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.fetchCalls, 1);
      expect(find.text('Sayı: 0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('increment-button')));
      await tester.pump();
      expect(find.text('Sayı: 1'), findsOneWidget);

      // Simulate pulling down and closing Android notification shade.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Active tree stays mounted, no loading spinner, and check is throttled.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Sayı: 1'), findsOneWidget);
      expect(service.fetchCalls, 1);

      // Even after the throttle window expires, silent resume check keeps the
      // active screen mounted when no mandatory update is required.
      currentTime = currentTime.add(const Duration(minutes: 5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Sayı: 1'), findsOneWidget);
      expect(service.fetchCalls, 2);
    },
  );

  testWidgets(
    'silent resume check still enforces mandatory update after throttle window',
    (tester) async {
      var currentTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      var requiredMinVersionCode = 2;
      final service = _FakeUpdateService(
        manifestBuilder: () => UpdateManifest(
          packageName: 'com.nerooo58.mobileapp',
          version: '0.2.0',
          versionCode: 8,
          minimumSupportedVersionCode: requiredMinVersionCode,
          apkUrl: Uri.parse(
            'https://github.com/nerooo58/Uygulama-Projesi/releases/download/v0.2.0/app-release.apk',
          ),
          sha256: 'b' * 64,
          releaseNotes: 'Zorunlu güncelleme',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StartupPage(
            service: service,
            packageInfoLoader: () async => const StartupPackageMetadata(
              packageName: 'com.nerooo58.mobileapp',
              version: '0.1.5',
              versionCode: 6,
            ),
            resumeCheckThrottle: const Duration(minutes: 2),
            clock: () => currentTime,
            appBuilder: (version) => _StatefulCounterScreen(version: version),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dismiss optional update on cold start to enter the app.
      final laterButton = find.text('Daha sonra');
      await tester.ensureVisible(laterButton);
      await tester.pumpAndSettle();
      await tester.tap(laterButton);
      await tester.pumpAndSettle();
      expect(find.text('Sayı: 0'), findsOneWidget);

      requiredMinVersionCode = 8;
      currentTime = currentTime.add(const Duration(minutes: 3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Devam etmek için güncelleyin'), findsOneWidget);
      expect(find.text('Daha sonra'), findsNothing);
    },
  );

  testWidgets(
    'cold start shows ENANO E mark briefly and never replays it on resumed',
    (tester) async {
      final service = _FakeUpdateService(
        manifestBuilder: () => UpdateManifest(
          packageName: 'com.nerooo58.mobileapp',
          version: '0.1.5',
          versionCode: 6,
          minimumSupportedVersionCode: 2,
          apkUrl: Uri.parse(
            'https://github.com/nerooo58/Uygulama-Projesi/releases/download/v0.1.5/app-release.apk',
          ),
          sha256: 'c' * 64,
          releaseNotes: '',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StartupPage(
            service: service,
            packageInfoLoader: () async => const StartupPackageMetadata(
              packageName: 'com.nerooo58.mobileapp',
              version: '0.1.5',
              versionCode: 6,
            ),
            appBuilder: (version) => _StatefulCounterScreen(version: version),
          ),
        ),
      );

      expect(find.byType(BackdropFilter), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Sayı: 0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('increment-button')));
      await tester.pump();
      expect(find.text('Sayı: 1'), findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(find.text('Sayı: 1'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    },
  );

  testWidgets(
    'resumed does not cancel or reset an active download on UpdateGatePage',
    (tester) async {
      var currentTime = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final downloadCompleter = Completer<File>();
      final service = _FakeUpdateService(
        manifestBuilder: () => UpdateManifest(
          packageName: 'com.nerooo58.mobileapp',
          version: '0.1.6',
          versionCode: 7,
          minimumSupportedVersionCode: 7,
          apkUrl: Uri.parse(
            'https://github.com/nerooo58/Uygulama-Projesi/releases/download/v0.1.6/app-release.apk',
          ),
          sha256: 'd' * 64,
          releaseNotes: 'Zorunlu sürüm',
        ),
        downloadHandler: (manifest, onProgress, onVerifying) async {
          onProgress?.call(524288, 1048576);
          return downloadCompleter.future;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StartupPage(
            service: service,
            packageInfoLoader: () async => const StartupPackageMetadata(
              packageName: 'com.nerooo58.mobileapp',
              version: '0.1.5',
              versionCode: 6,
            ),
            resumeCheckThrottle: const Duration(minutes: 2),
            clock: () => currentTime,
            appBuilder: (version) => _StatefulCounterScreen(version: version),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Devam etmek için güncelleyin'), findsOneWidget);

      final downloadButton = find.byKey(const Key('start-download-button'));
      await tester.ensureVisible(downloadButton);
      await tester.pumpAndSettle();
      await tester.tap(downloadButton);
      await tester.pump();

      expect(find.text('%50'), findsOneWidget);
      expect(find.text('0.5 / 1.0 MB'), findsOneWidget);
      expect(service.downloadCalls, 1);

      // Pull down/close notification shade and even pass throttle window.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      currentTime = currentTime.add(const Duration(minutes: 5));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // Active download and screen state must remain completely intact.
      expect(service.downloadCalls, 1);
      expect(find.text('%50'), findsOneWidget);
      expect(find.text('0.5 / 1.0 MB'), findsOneWidget);

      downloadCompleter.complete(File('enano-update-7.apk'));
      await tester.pumpAndSettle();

      expect(find.text('Güncelleme indirildi, kuruluma hazır'), findsOneWidget);
      expect(find.text('Kurulumu Başlat'), findsOneWidget);
    },
  );

  testWidgets(
    'cold start manifest failure falls back without locking app and shows diagnostic banner',
    (tester) async {
      final service = _FakeUpdateService(
        manifestBuilder: () => throw const SocketException('Sunucu erişilemiyor'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StartupPage(
            service: service,
            packageInfoLoader: () async => const StartupPackageMetadata(
              packageName: 'com.nerooo58.mobileapp',
              version: '0.1.5',
              versionCode: 6,
            ),
            appBuilder: (version) => _StatefulCounterScreen(version: version),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('update-diagnostic-banner')), findsOneWidget);
      expect(find.text('Sayı: 0'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    },
  );
}

class _FakeUpdateService extends UpdateService {
  _FakeUpdateService({
    required this.manifestBuilder,
    this.downloadHandler,
  });

  final UpdateManifest Function() manifestBuilder;
  final Future<File> Function(
    UpdateManifest manifest,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
    void Function()? onVerifying,
  )?
  downloadHandler;
  int fetchCalls = 0;
  int downloadCalls = 0;

  @override
  Future<UpdateManifest> fetchManifest() async {
    fetchCalls += 1;
    return manifestBuilder();
  }

  @override
  Future<UpdateManifest?> readCachedManifest() async => null;

  @override
  Future<File?> findVerifiedCachedApk(UpdateManifest manifest) async => null;

  @override
  Future<File> downloadAndVerify(
    UpdateManifest manifest, {
    void Function(File cachedFile, int sizeBytes)? onCacheHit,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
    void Function()? onVerifying,
  }) async {
    downloadCalls += 1;
    final handler = downloadHandler;
    if (handler != null) {
      return handler(manifest, onProgress, onVerifying);
    }
    return File('enano-update-${manifest.versionCode}.apk');
  }

  @override
  Future<int> cleanupAfterVerifiedInstall({
    required String packageName,
    required int installedVersionCode,
    int? latestManifestVersionCode,
  }) async => 0;
}

class _StatefulCounterScreen extends StatefulWidget {
  const _StatefulCounterScreen({required this.version});

  final String version;

  @override
  State<_StatefulCounterScreen> createState() => _StatefulCounterScreenState();
}

class _StatefulCounterScreenState extends State<_StatefulCounterScreen> {
  int _count = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Sayı: $_count'),
          TextButton(
            key: const Key('increment-button'),
            onPressed: () => setState(() => _count += 1),
            child: const Text('Artır'),
          ),
        ],
      ),
    ),
  );
}
