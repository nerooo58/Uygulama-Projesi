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
      await tester.tap(find.text('Daha sonra'));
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
}

class _FakeUpdateService extends UpdateService {
  _FakeUpdateService({required this.manifestBuilder});

  final UpdateManifest Function() manifestBuilder;
  int fetchCalls = 0;

  @override
  Future<UpdateManifest> fetchManifest() async {
    fetchCalls += 1;
    return manifestBuilder();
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
