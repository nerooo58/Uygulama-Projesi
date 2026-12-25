import 'dart:async';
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

class StartupPackageMetadata {
  const StartupPackageMetadata({
    required this.packageName,
    required this.version,
    required this.versionCode,
  });

  final String packageName;
  final String version;
  final int versionCode;
}

class StartupPage extends StatefulWidget {
  const StartupPage({
    this.service,
    this.packageInfoLoader,
    this.appBuilder,
    this.resumeCheckThrottle = const Duration(minutes: 2),
    this.clock,
    super.key,
  });

  final UpdateService? service;
  final Future<StartupPackageMetadata> Function()? packageInfoLoader;
  final Widget Function(String version)? appBuilder;
  final Duration resumeCheckThrottle;
  final DateTime Function()? clock;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> with WidgetsBindingObserver {
  late final UpdateService _service;
  late final DateTime Function() _now;
  String? _diagnosticError;
  bool _retryingFromBanner = false;
  String? _currentVersion;
  int _currentVersionCode = 0;
  bool _checking = false;
  DateTime? _lastCheckCompletedAt;
  _StartupDestination? _destination;
  Widget? _cachedAppChild;
  String? _cachedAppVersion;
  bool _coldStartEntranceDone = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? UpdateService.shared;
    _now = widget.clock ?? DateTime.now;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check(silent: false));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Never unmount or replace an active screen on resume (e.g. closing the
    // Android notification shade / quick settings panel). Only perform a
    // throttled silent background check for mandatory updates.
    if (_destination == null) return;
    final lastCheck = _lastCheckCompletedAt;
    if (lastCheck != null &&
        _now().difference(lastCheck) < widget.resumeCheckThrottle) {
      return;
    }
    unawaited(_check(silent: true));
  }

  Future<StartupPackageMetadata> _loadPackageMetadata() async {
    final loader = widget.packageInfoLoader;
    if (loader != null) return loader();
    final package = await PackageInfo.fromPlatform();
    return StartupPackageMetadata(
      packageName: package.packageName,
      version: package.version,
      versionCode: int.tryParse(package.buildNumber) ?? 0,
    );
  }

  Future<void> _check({required bool silent}) async {
    if (_checking) return;
    if (!silent) {
      setState(() {
        _checking = true;
        _diagnosticError = null;
        _destination = null;
      });
    } else {
      _checking = true;
    }

    String? loadedVersion;
    var loadedVersionCode = 0;
    try {
      final package = await _loadPackageMetadata();
      loadedVersion = package.version;
      loadedVersionCode = package.versionCode;
      await _cleanupVerifiedInstall(
        packageName: package.packageName,
        versionCode: loadedVersionCode,
      );
      final manifest = await _service.fetchManifest();
      await _cleanupVerifiedInstall(
        packageName: package.packageName,
        versionCode: loadedVersionCode,
        latestManifestVersionCode: manifest.versionCode,
      );
      if (!mounted) return;
      _lastCheckCompletedAt = _now();
      final hasNewer = manifest.hasNewerVersion(loadedVersionCode);
      final mandatory = manifest.requiresMandatoryUpdate(loadedVersionCode);

      if (silent) {
        if (hasNewer && mandatory) {
          final currentManifest = _destination?.manifest;
          final alreadyMandatorySameVersion =
              currentManifest != null &&
              currentManifest.versionCode == manifest.versionCode &&
              currentManifest.requiresMandatoryUpdate(loadedVersionCode);
          if (!alreadyMandatorySameVersion) {
            setState(() {
              _currentVersion = loadedVersion;
              _currentVersionCode = loadedVersionCode;
              _diagnosticError = null;
              _destination = _StartupDestination.update(manifest);
            });
          }
        }
        return;
      }

      setState(() {
        _currentVersion = loadedVersion;
        _currentVersionCode = loadedVersionCode;
        _diagnosticError = null;
        _destination = hasNewer
            ? _StartupDestination.update(manifest)
            : _StartupDestination.home();
      });
    } catch (error) {
      if (!mounted || silent) return;
      final cachedManifest = loadedVersionCode > 0
          ? await _safeReadCachedManifest()
          : null;
      if (!mounted) return;
      if (cachedManifest != null &&
          cachedManifest.hasNewerVersion(loadedVersionCode) &&
          cachedManifest.requiresMandatoryUpdate(loadedVersionCode)) {
        setState(() {
          _currentVersion = loadedVersion;
          _currentVersionCode = loadedVersionCode;
          _diagnosticError = null;
          _destination = _StartupDestination.update(cachedManifest);
        });
        return;
      }

      // Safe non-blocking fallback: record diagnostic error and allow access
      // without locking startup when the update server cannot be reached.
      setState(() {
        if (loadedVersion != null) {
          _currentVersion = loadedVersion;
          _currentVersionCode = loadedVersionCode;
        }
        _diagnosticError = error.toString();
        _destination ??= _StartupDestination.home();
      });
    } finally {
      if (mounted) {
        if (!silent) {
          setState(() => _checking = false);
        } else {
          _checking = false;
        }
      }
    }
  }

  Future<void> _recheckFromDiagnosticBanner() async {
    if (_checking || _retryingFromBanner) return;
    setState(() => _retryingFromBanner = true);
    try {
      final package = await _loadPackageMetadata();
      final manifest = await _service.fetchManifest();
      if (!mounted) return;
      _lastCheckCompletedAt = _now();
      final hasNewer = manifest.hasNewerVersion(package.versionCode);
      setState(() {
        _currentVersion = package.version;
        _currentVersionCode = package.versionCode;
        _diagnosticError = null;
        if (hasNewer) {
          _destination = _StartupDestination.update(manifest);
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _diagnosticError = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _retryingFromBanner = false);
      }
    }
  }

  Future<UpdateManifest?> _safeReadCachedManifest() async {
    try {
      return await _service.readCachedManifest();
    } catch (_) {
      return null;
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

  Widget _resolveAppChild(String version) {
    if (_cachedAppChild != null && _cachedAppVersion == version) {
      return _cachedAppChild!;
    }
    _cachedAppVersion = version;
    final builder = widget.appBuilder;
    final content = builder != null
        ? builder(version)
        : FirebaseAuthBootstrap(version: version);
    if (!_coldStartEntranceDone) {
      _coldStartEntranceDone = true;
      _cachedAppChild = _ColdStartEntrance(child: content);
    } else {
      _cachedAppChild = content;
    }
    return _cachedAppChild!;
  }

  @override
  Widget build(BuildContext context) {
    final destination = _destination;
    if (destination == null) {
      return const Scaffold(
        backgroundColor: PremiumTheme.midnight,
        body: Center(
          child: _ColdStartLogoMark(),
        ),
      );
    }

    final manifest = destination.manifest;
    if (manifest != null) {
      final mandatory = manifest.requiresMandatoryUpdate(_currentVersionCode);
      return UpdateGatePage(
        key: ValueKey<int>(manifest.versionCode),
        manifest: manifest,
        mandatory: mandatory,
        currentVersion: _currentVersion ?? 'bilinmiyor',
        service: _service,
        onContinue: () =>
            setState(() => _destination = _StartupDestination.home()),
      );
    }

    final appChild = _resolveAppChild(_currentVersion ?? 'bilinmiyor');
    final diagnosticError = _diagnosticError;
    if (diagnosticError == null) {
      return appChild;
    }

    return ColoredBox(
      color: PremiumTheme.midnight,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            child: UpdateCheckDiagnosticBanner(
              key: const Key('update-diagnostic-banner'),
              error: diagnosticError,
              onRetry: _retryingFromBanner
                  ? () {}
                  : () => unawaited(_recheckFromDiagnosticBanner()),
              onDismiss: () => setState(() => _diagnosticError = null),
            ),
          ),
          Expanded(child: appChild),
        ],
      ),
    );
  }
}

class _StartupDestination {
  const _StartupDestination._({this.manifest});

  const _StartupDestination.update(UpdateManifest manifest)
    : this._(manifest: manifest);

  const _StartupDestination.home() : this._();

  final UpdateManifest? manifest;
}

class _ColdStartLogoMark extends StatelessWidget {
  const _ColdStartLogoMark();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.84, end: 1.0),
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOutBack,
    child: const EnanoLogoMark(size: 108),
    builder: (context, scale, child) =>
        Transform.scale(scale: scale, child: child),
  );
}

/// Runs a single snappy cold-start scale/slide entrance once per process launch.
/// Never replays on AppLifecycleState.resumed because the parent caches it.
class _ColdStartEntrance extends StatefulWidget {
  const _ColdStartEntrance({required this.child});

  final Widget child;

  @override
  State<_ColdStartEntrance> createState() => _ColdStartEntranceState();
}

class _ColdStartEntranceState extends State<_ColdStartEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.965,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.02),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) {
      if (_controller.isCompleted) return child!;
      return SlideTransition(
        position: _slide,
        child: ScaleTransition(scale: _scale, child: child),
      );
    },
  );
}
