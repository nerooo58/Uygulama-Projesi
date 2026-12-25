import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

import '../../core/firestore/firestore_paths.dart';

/// Real user online/last-seen state stored at `/presence/{uid}`.
class PresenceRecord {
  const PresenceRecord({
    required this.uid,
    required this.isOnline,
    this.lastSeenAt,
  });

  final String uid;
  final bool isOnline;
  final DateTime? lastSeenAt;

  static PresenceRecord? fromSnapshot(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data();
    if (!snapshot.exists || data == null) return null;
    final rawUid = data['uid'];
    final rawOnline = data['isOnline'];
    if (rawOnline is! bool) return null;
    final rawLastSeen = data['lastSeenAt'];
    final lastSeen = rawLastSeen is Timestamp ? rawLastSeen.toDate() : null;
    return PresenceRecord(
      uid: rawUid is String && rawUid.isNotEmpty ? rawUid : snapshot.id,
      isOnline: rawOnline,
      lastSeenAt: lastSeen,
    );
  }
}

/// Evaluates freshness and formats Turkish last-seen labels without fake data.
abstract final class PresenceEvaluator {
  static const Duration onlineWindow = Duration(minutes: 2);
  static const Duration heartbeatInterval = Duration(seconds: 60);
  static const Duration _maxFutureSkew = Duration(minutes: 1);

  /// Returns `true` only when `isOnline == true` AND `lastSeenAt` is within 2 minutes.
  static bool isEffectivelyOnline(
    PresenceRecord? record, {
    DateTime? now,
  }) {
    if (record == null || !record.isOnline || record.lastSeenAt == null) {
      return false;
    }
    final reference = now ?? DateTime.now();
    final diff = reference.difference(record.lastSeenAt!);
    if (diff < -_maxFutureSkew) return false;
    return diff <= onlineWindow;
  }

  /// Returns `null` when no presence data has been recorded yet.
  static String? formatStatus(
    PresenceRecord? record, {
    DateTime? now,
  }) {
    if (record == null || record.lastSeenAt == null) return null;
    final reference = now ?? DateTime.now();
    if (isEffectivelyOnline(record, now: reference)) {
      return 'Çevrimiçi';
    }
    final localSeen = record.lastSeenAt!.toLocal();
    final localNow = reference.toLocal();
    final time = _hhMm(localSeen);

    final seenDate = DateTime(localSeen.year, localSeen.month, localSeen.day);
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    final yesterday = today.subtract(const Duration(days: 1));

    if (seenDate == today) {
      return 'Son görülme: $time';
    }
    if (seenDate == yesterday) {
      return 'Son görülme: Dün $time';
    }
    final day = localSeen.day.toString().padLeft(2, '0');
    final month = localSeen.month.toString().padLeft(2, '0');
    return 'Son görülme: $day.$month $time';
  }

  static String _hhMm(DateTime dt) {
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}

abstract interface class PresenceDataSource {
  Stream<PresenceRecord?> watchPresence(String uid);

  Future<void> setOnline(String uid);

  Future<void> setOffline(String uid);
}

class PresenceRepository implements PresenceDataSource {
  PresenceRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.doc(FirestorePaths.presenceDoc(uid));

  @override
  Stream<PresenceRecord?> watchPresence(String uid) {
    if (uid.isEmpty) return Stream<PresenceRecord?>.value(null);
    return _doc(uid).snapshots().map((snapshot) {
      try {
        return PresenceRecord.fromSnapshot(snapshot);
      } catch (_) {
        return null;
      }
    });
  }

  @override
  Future<void> setOnline(String uid) async {
    if (uid.isEmpty) return;
    await _doc(uid).set(<String, Object?>{
      'uid': uid,
      'isOnline': true,
      'lastSeenAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setOffline(String uid) async {
    if (uid.isEmpty) return;
    await _doc(uid).set(<String, Object?>{
      'uid': uid,
      'isOnline': false,
      'lastSeenAt': FieldValue.serverTimestamp(),
    });
  }
}

/// Manages a Spark-friendly ~60s heartbeat tied to `AppLifecycleState`.
///
/// Only `paused` and `detached` mark the user offline so pulling down the
/// Android notification shade (`inactive`) never drops presence or resets UI.
class PresenceHeartbeatController {
  PresenceHeartbeatController({
    required this.repository,
    this.interval = PresenceEvaluator.heartbeatInterval,
    bool Function()? isOnlineVisibilityEnabled,
  }) : _isOnlineVisibilityEnabled = isOnlineVisibilityEnabled;

  final PresenceDataSource repository;
  final Duration interval;
  final bool Function()? _isOnlineVisibilityEnabled;

  Timer? _timer;
  String? _activeUid;
  bool _stopped = false;

  bool get _onlineAllowed => _isOnlineVisibilityEnabled?.call() ?? true;

  void start(String uid) {
    if (uid.isEmpty) return;
    _activeUid = uid;
    _stopped = false;
    _timer?.cancel();
    _timer = null;
    if (!_onlineAllowed) {
      return;
    }
    unawaited(_safeSetOnline(uid));
    _timer = Timer.periodic(interval, (_) {
      final current = _activeUid;
      if (_stopped || current == null || current.isEmpty) return;
      if (!_onlineAllowed) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      unawaited(_safeSetOnline(current));
    });
  }

  void setOnlineVisibility(bool enabled) {
    final uid = _activeUid;
    if (_stopped || uid == null || uid.isEmpty) return;
    if (!enabled) {
      _timer?.cancel();
      _timer = null;
      unawaited(_safeSetOffline(uid));
      return;
    }
    start(uid);
  }

  void handleLifecycleState(AppLifecycleState state) {
    final uid = _activeUid;
    if (_stopped || uid == null || uid.isEmpty) return;
    switch (state) {
      case AppLifecycleState.resumed:
        start(uid);
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _timer?.cancel();
        _timer = null;
        unawaited(_safeSetOffline(uid));
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  Future<void> stopAndGoOffline() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    final uid = _activeUid;
    _activeUid = null;
    if (uid != null && uid.isNotEmpty) {
      await _safeSetOffline(uid);
    }
  }

  void dispose() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    final uid = _activeUid;
    _activeUid = null;
    if (uid != null && uid.isNotEmpty) {
      unawaited(_safeSetOffline(uid));
    }
  }

  Future<void> _safeSetOnline(String uid) async {
    try {
      await repository.setOnline(uid);
    } catch (_) {
      // Best-effort heartbeat must never interrupt the active screen.
    }
  }

  Future<void> _safeSetOffline(String uid) async {
    try {
      await repository.setOffline(uid);
    } catch (_) {
      // Best-effort offline write must never block navigation or sign-out.
    }
  }
}
