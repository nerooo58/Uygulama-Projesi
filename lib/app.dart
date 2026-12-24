import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/theme/premium_theme.dart';
import 'core/update/update_manifest.dart';
import 'core/update/update_service.dart';
import 'features/auth/firebase_auth_bootstrap.dart';
import 'features/update/update_gate_page.dart';

class MobileApp extends StatelessWidget {
  const MobileApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Uygulama Projesi',
    theme: PremiumTheme.darkTheme,
    darkTheme: PremiumTheme.darkTheme,
    themeMode: ThemeMode.dark,
    home: const StartupPage(),
  );
}

class StartupPage extends StatefulWidget {
  const StartupPage({super.key});

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> with WidgetsBindingObserver {
  final UpdateService _service = UpdateService();
  String? _error;
  String? _currentVersion;
  int _currentVersionCode = 0;
  bool _checking = false;
  _StartupDestination? _destination;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
      _destination = null;
    });
    try {
      final package = await PackageInfo.fromPlatform();
      final versionCode = int.tryParse(package.buildNumber) ?? 0;
      await _cleanupVerifiedInstall(
        packageName: package.packageName,
        versionCode: versionCode,
      );
      final manifest = await _service.fetchManifest();
      await _cleanupVerifiedInstall(
        packageName: package.packageName,
        versionCode: versionCode,
        latestManifestVersionCode: manifest.versionCode,
      );
      if (!mounted) return;
      setState(() {
        _currentVersion = package.version;
        _currentVersionCode = versionCode;
        _destination = manifest.hasNewerVersion(versionCode)
            ? _StartupDestination.update(manifest)
            : _StartupDestination.home();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _cleanupVerifiedInstall({
    required String packageName,
    required int versionCode,
    int? latestManifestVersionCode,
  }) async {
    try {
      await _service.cleanupAfterVerifiedInstall(
        packageName: packageName,
        installedVersionCode: versionCode,
        latestManifestVersionCode: latestManifestVersionCode,
      );
    } on FileSystemException {
      // Cleanup is best-effort and must never block startup or Auth access.
    } on FormatException {
      // Keep malformed pending records intact rather than risking deletion.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking || (_destination == null && _error == null)) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return UpdateCheckFailure(error: _error!, onRetry: _check);
    }
    final destination = _destination!;
    final manifest = destination.manifest;
    if (manifest != null) {
      final mandatory = manifest.requiresMandatoryUpdate(_currentVersionCode);
      return UpdateGatePage(
        manifest: manifest,
        mandatory: mandatory,
        currentVersion: _currentVersion ?? 'bilinmiyor',
        service: _service,
        onContinue: () =>
            setState(() => _destination = _StartupDestination.home()),
      );
    }
    return FirebaseAuthBootstrap(version: _currentVersion ?? 'bilinmiyor');
  }
}

class _StartupDestination {
  const _StartupDestination._({this.manifest});

  const _StartupDestination.update(UpdateManifest manifest)
    : this._(manifest: manifest);

  const _StartupDestination.home() : this._();

  final UpdateManifest? manifest;
}
