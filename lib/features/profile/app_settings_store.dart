import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class AppSettingsData {
  const AppSettingsData({
    this.showOnlineStatus = true,
    this.hapticEnabled = true,
    this.inAppNotificationsEnabled = true,
  });

  final bool showOnlineStatus;
  final bool hapticEnabled;
  final bool inAppNotificationsEnabled;

  AppSettingsData copyWith({
    bool? showOnlineStatus,
    bool? hapticEnabled,
    bool? inAppNotificationsEnabled,
  }) => AppSettingsData(
    showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
    hapticEnabled: hapticEnabled ?? this.hapticEnabled,
    inAppNotificationsEnabled:
        inAppNotificationsEnabled ?? this.inAppNotificationsEnabled,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'showOnlineStatus': showOnlineStatus,
    'hapticEnabled': hapticEnabled,
    'inAppNotificationsEnabled': inAppNotificationsEnabled,
  };

  static AppSettingsData fromJson(Map<String, dynamic> json) => AppSettingsData(
    showOnlineStatus: json['showOnlineStatus'] is bool
        ? json['showOnlineStatus'] as bool
        : true,
    hapticEnabled: json['hapticEnabled'] is bool
        ? json['hapticEnabled'] as bool
        : true,
    inAppNotificationsEnabled: json['inAppNotificationsEnabled'] is bool
        ? json['inAppNotificationsEnabled'] as bool
        : true,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettingsData &&
      other.showOnlineStatus == showOnlineStatus &&
      other.hapticEnabled == hapticEnabled &&
      other.inAppNotificationsEnabled == inAppNotificationsEnabled;

  @override
  int get hashCode =>
      Object.hash(showOnlineStatus, hapticEnabled, inAppNotificationsEnabled);
}

class AppSettingsStore extends ChangeNotifier {
  AppSettingsStore({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  static const String fileName = 'enano_settings.json';
  static final AppSettingsStore shared = AppSettingsStore();

  final Future<Directory> Function() _directoryProvider;

  AppSettingsData _data = const AppSettingsData();
  bool _loaded = false;
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future<void>.value();

  AppSettingsData get data => _data;
  bool get showOnlineStatus => _data.showOnlineStatus;
  bool get hapticEnabled => _data.hapticEnabled;
  bool get inAppNotificationsEnabled => _data.inAppNotificationsEnabled;
  bool get isLoaded => _loaded;

  Future<void> load({bool forceReload = false}) {
    if (_loaded && !forceReload) {
      return Future<void>.value();
    }
    final existing = _loadFuture;
    if (existing != null && !forceReload) {
      return existing;
    }
    final future = _readFromDisk();
    _loadFuture = future;
    return future;
  }

  Future<void> _readFromDisk() async {
    try {
      final file = await _resolveFile();
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            final parsed = AppSettingsData.fromJson(decoded);
            if (_data != parsed) {
              _data = parsed;
            }
          }
        }
      }
    } catch (_) {
      // Keep default in-memory settings when storage is unavailable (e.g. unit tests)
      // or JSON is malformed rather than blocking startup or UI interactions.
    } finally {
      _loaded = true;
      _loadFuture = null;
      notifyListeners();
    }
  }

  Future<void> setShowOnlineStatus(bool value) =>
      update(_data.copyWith(showOnlineStatus: value));

  Future<void> setHapticEnabled(bool value) =>
      update(_data.copyWith(hapticEnabled: value));

  Future<void> setInAppNotificationsEnabled(bool value) =>
      update(_data.copyWith(inAppNotificationsEnabled: value));

  Future<void> update(AppSettingsData next) {
    final changed = _data != next;
    _data = next;
    _loaded = true;
    if (changed) {
      notifyListeners();
    }
    final completer = Completer<void>();
    _writeChain = _writeChain.then((_) async {
      try {
        await _persistToDisk(next);
        if (!completer.isCompleted) {
          completer.complete();
        }
      } catch (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    });
    return completer.future;
  }

  Future<void> _persistToDisk(AppSettingsData settings) async {
    final file = await _resolveFile();
    await file.parent.create(recursive: true);
    final payload = jsonEncode(settings.toJson());
    final tempFile = File('${file.path}.tmp');
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
    await tempFile.writeAsString(payload, flush: true);
    await tempFile.rename(file.path);
  }

  Future<File> _resolveFile() async {
    final directory = await _directoryProvider();
    return File('${directory.path}${Platform.pathSeparator}$fileName');
  }

  @visibleForTesting
  void resetForTest([AppSettingsData data = const AppSettingsData()]) {
    _data = data;
    _loaded = true;
    _loadFuture = null;
    notifyListeners();
  }
}
