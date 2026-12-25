import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'update_manifest.dart';
import 'update_service.dart';

enum UpdateDownloadPhase {
  idle,
  checkingCache,
  downloading,
  verifying,
  ready,
  failed,
}

class UpdateDownloadState {
  const UpdateDownloadState._({
    required this.phase,
    this.versionCode,
    this.receivedBytes = 0,
    this.totalBytes,
    this.apkFile,
    this.errorMessage,
    this.fromCache = false,
  });

  const UpdateDownloadState.idle({int? versionCode})
    : this._(phase: UpdateDownloadPhase.idle, versionCode: versionCode);

  const UpdateDownloadState.checkingCache({required int versionCode})
    : this._(
        phase: UpdateDownloadPhase.checkingCache,
        versionCode: versionCode,
      );

  const UpdateDownloadState.downloading({
    required int versionCode,
    required int receivedBytes,
    int? totalBytes,
  }) : this._(
         phase: UpdateDownloadPhase.downloading,
         versionCode: versionCode,
         receivedBytes: receivedBytes,
         totalBytes: totalBytes,
       );

  const UpdateDownloadState.verifying({
    required int versionCode,
    required int receivedBytes,
    int? totalBytes,
  }) : this._(
         phase: UpdateDownloadPhase.verifying,
         versionCode: versionCode,
         receivedBytes: receivedBytes,
         totalBytes: totalBytes,
       );

  const UpdateDownloadState.ready({
    required int versionCode,
    required File apkFile,
    required int receivedBytes,
    int? totalBytes,
    bool fromCache = false,
  }) : this._(
         phase: UpdateDownloadPhase.ready,
         versionCode: versionCode,
         apkFile: apkFile,
         receivedBytes: receivedBytes,
         totalBytes: totalBytes,
         fromCache: fromCache,
       );

  const UpdateDownloadState.failed({
    required int versionCode,
    required String errorMessage,
  }) : this._(
         phase: UpdateDownloadPhase.failed,
         versionCode: versionCode,
         errorMessage: errorMessage,
       );

  final UpdateDownloadPhase phase;
  final int? versionCode;
  final int receivedBytes;
  final int? totalBytes;
  final File? apkFile;
  final String? errorMessage;
  final bool fromCache;

  double? get progress {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  int? get percent {
    final ratio = progress;
    if (ratio == null) return null;
    return (ratio * 100).round().clamp(0, 100);
  }

  bool get isActive =>
      phase == UpdateDownloadPhase.checkingCache ||
      phase == UpdateDownloadPhase.downloading ||
      phase == UpdateDownloadPhase.verifying;

  bool get isReady => phase == UpdateDownloadPhase.ready && apkFile != null;
}

class UpdateDownloadController extends ChangeNotifier {
  UpdateDownloadController(this._service);

  final UpdateService _service;
  UpdateDownloadState _state = const UpdateDownloadState.idle();
  Future<File>? _inFlightFuture;
  int? _inFlightVersionCode;
  String? _inFlightSha256;
  String? _readySha256;

  UpdateDownloadState get state => _state;

  void _setState(UpdateDownloadState next) {
    _state = next;
    notifyListeners();
  }

  Future<File?> prepareForManifest(UpdateManifest manifest) async {
    final targetHash = manifest.sha256.toLowerCase();
    if (_inFlightFuture != null &&
        _inFlightVersionCode == manifest.versionCode &&
        _inFlightSha256 == targetHash) {
      return null;
    }

    if (_state.isReady &&
        _state.versionCode == manifest.versionCode &&
        _readySha256 == targetHash) {
      final existing = _state.apkFile!;
      if (await existing.exists()) {
        return existing;
      }
    }

    try {
      final cached = await _service.findVerifiedCachedApk(manifest);
      if (cached != null) {
        final size = await cached.length();
        _readySha256 = targetHash;
        _setState(
          UpdateDownloadState.ready(
            versionCode: manifest.versionCode,
            apkFile: cached,
            receivedBytes: size,
            totalBytes: size,
            fromCache: true,
          ),
        );
        return cached;
      }
    } catch (_) {
      // Cache probing is best-effort on screen open; manual download still
      // surfaces any real storage/network errors explicitly.
    }

    if (_state.versionCode != manifest.versionCode ||
        _state.phase == UpdateDownloadPhase.ready) {
      _readySha256 = null;
      _setState(UpdateDownloadState.idle(versionCode: manifest.versionCode));
    }
    return null;
  }

  Future<File> startOrAttachDownload(UpdateManifest manifest) {
    final targetHash = manifest.sha256.toLowerCase();
    final activeFuture = _inFlightFuture;
    if (activeFuture != null &&
        _inFlightVersionCode == manifest.versionCode &&
        _inFlightSha256 == targetHash) {
      return activeFuture;
    }

    _inFlightVersionCode = manifest.versionCode;
    _inFlightSha256 = targetHash;
    _readySha256 = null;
    _setState(
      UpdateDownloadState.checkingCache(versionCode: manifest.versionCode),
    );

    late final Future<File> runFuture;
    runFuture = _executeDownload(manifest, targetHash).whenComplete(() {
      if (identical(_inFlightFuture, runFuture)) {
        _inFlightFuture = null;
        _inFlightVersionCode = null;
        _inFlightSha256 = null;
      }
    });
    _inFlightFuture = runFuture;
    return runFuture;
  }

  Future<File> _executeDownload(
    UpdateManifest manifest,
    String targetHash,
  ) async {
    var lastReceived = 0;
    int? lastTotal;
    var usedCache = false;

    try {
      final file = await _service.downloadAndVerify(
        manifest,
        onCacheHit: (cachedFile, size) {
          usedCache = true;
          lastReceived = size;
          lastTotal = size;
        },
        onProgress: (receivedBytes, totalBytes) {
          lastReceived = receivedBytes;
          lastTotal = totalBytes;
          _setState(
            UpdateDownloadState.downloading(
              versionCode: manifest.versionCode,
              receivedBytes: receivedBytes,
              totalBytes: totalBytes,
            ),
          );
        },
        onVerifying: () {
          _setState(
            UpdateDownloadState.verifying(
              versionCode: manifest.versionCode,
              receivedBytes: lastReceived,
              totalBytes: lastTotal,
            ),
          );
        },
      );

      final finalSize = lastReceived > 0 ? lastReceived : await file.length();
      _readySha256 = targetHash;
      _setState(
        UpdateDownloadState.ready(
          versionCode: manifest.versionCode,
          apkFile: file,
          receivedBytes: finalSize,
          totalBytes: lastTotal ?? finalSize,
          fromCache: usedCache,
        ),
      );
      return file;
    } catch (error) {
      _readySha256 = null;
      _setState(
        UpdateDownloadState.failed(
          versionCode: manifest.versionCode,
          errorMessage: error.toString(),
        ),
      );
      rethrow;
    }
  }
}
