import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../../core/firestore/firestore_paths.dart';
import '../calls/call_model.dart';
import '../calls/webrtc_media_engine.dart';
import '../voice/voice_room_media.dart';
import '../voice/voice_room_model.dart';
import 'salon_repository.dart';

/// Dedicated multi-party WebRTC voice controller for a 3D Salon.
/// Uses Firebase Realtime Database signaling when available and automatically
/// falls back to Firestore signaling so voice chat always works cleanly.
class SalonVoiceController extends ChangeNotifier {
  SalonVoiceController({
    required this.salonId,
    required this.currentUid,
    this.serverId,
    FirebaseDatabase? database,
    FirebaseFirestore? firestore,
    CallPermissionService? permissions,
    VoiceMeshMediaEngine Function()? engineFactory,
  }) : _databaseOverride = database,
       _firestoreOverride = firestore,
       _permissions = permissions ?? const PermissionHandlerCallPermissions(),
       _engineFactory = engineFactory ?? WebRtcVoiceMeshEngine.new;

  final String salonId;
  final String currentUid;
  final String? serverId;
  final FirebaseDatabase? _databaseOverride;
  final FirebaseFirestore? _firestoreOverride;
  final CallPermissionService _permissions;
  final VoiceMeshMediaEngine Function() _engineFactory;

  VoiceMeshMediaEngine? _engine;
  FirebaseDatabase? _resolvedDatabase;
  StreamSubscription<DatabaseEvent>? _rtdbParticipantsSub;
  StreamSubscription<DatabaseEvent>? _rtdbSignalsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _fsParticipantsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _fsSignalsSub;
  Timer? _speakingPollTimer;
  Timer? _heartbeatTimer;

  final Set<String> _handledSignalIds = <String>{};
  final Set<String> _remoteSpeakingUids = <String>{};
  Set<String> _activeParticipantUids = const <String>{};

  bool _useFirestoreFallback = false;
  bool _isJoined = false;
  bool _isBusy = false;
  bool _isMuted = true;
  bool _isLocalSpeaking = false;
  bool _disposed = false;
  String? _lastError;

  bool get isJoined => _isJoined;
  bool get isBusy => _isBusy;
  bool get isMuted => _isMuted;
  bool get isMicActive => _isJoined && !_isMuted;
  bool get isLocalSpeaking => _isLocalSpeaking && isMicActive;
  bool get isUsingFirestoreFallback => _useFirestoreFallback;
  int get participantCount => _activeParticipantUids.length;
  String? get lastError => _lastError;

  Set<String> get speakingUids {
    final result = <String>{..._remoteSpeakingUids};
    if (isLocalSpeaking) {
      result.add(currentUid);
    }
    return result;
  }

  FirebaseFirestore? get _firestore {
    final override = _firestoreOverride;
    if (override != null) return override;
    if (serverId == null || serverId!.isEmpty || Firebase.apps.isEmpty) {
      return null;
    }
    return FirebaseFirestore.instance;
  }

  CollectionReference<Map<String, dynamic>>? get _fsParticipantsCol {
    final fs = _firestore;
    final srv = serverId;
    if (fs == null || srv == null || srv.isEmpty) return null;
    return fs.collection(
      FirestorePaths.serverSalonVoiceParticipants(srv, salonId),
    );
  }

  DocumentReference<Map<String, dynamic>>? _fsParticipantDoc(String uid) {
    final fs = _firestore;
    final srv = serverId;
    if (fs == null || srv == null || srv.isEmpty) return null;
    return fs.doc(
      FirestorePaths.serverSalonVoiceParticipant(srv, salonId, uid),
    );
  }

  CollectionReference<Map<String, dynamic>>? get _fsSignalsCol {
    final fs = _firestore;
    final srv = serverId;
    if (fs == null || srv == null || srv.isEmpty) return null;
    return fs.collection(FirestorePaths.serverSalonVoiceSignals(srv, salonId));
  }

  Future<FirebaseDatabase?> _resolveDatabase() async {
    final override = _databaseOverride;
    if (override != null) return override;
    final cached = _resolvedDatabase;
    if (cached != null) return cached;
    if (Firebase.apps.isEmpty) return null;
    try {
      final app = Firebase.app();
      final url = await FirebaseSalonRepository.resolveDatabaseUrlAsync(app);
      final db = FirebaseDatabase.instanceFor(app: app, databaseURL: url);
      _resolvedDatabase = db;
      return db;
    } catch (_) {
      return null;
    }
  }

  DatabaseReference? _participantsRef(FirebaseDatabase? db) =>
      db?.ref('salons/$salonId/voiceParticipants');

  DatabaseReference? _participantRef(FirebaseDatabase? db, String uid) =>
      db?.ref('salons/$salonId/voiceParticipants/$uid');

  DatabaseReference? _incomingSignalsRef(FirebaseDatabase? db, String uid) =>
      db?.ref('salons/$salonId/voiceSignals/$uid');

  DatabaseReference? _signalRef(
    FirebaseDatabase? db,
    String toUid,
    String signalId,
  ) => db?.ref('salons/$salonId/voiceSignals/$toUid/$signalId');

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<bool> toggleMicrophone() async {
    if (_disposed || _isBusy) return false;
    _lastError = null;
    if (!_isJoined) {
      return joinAndUnmute();
    }
    _isMuted = !_isMuted;
    if (_isMuted) {
      _isLocalSpeaking = false;
    }
    try {
      await _engine?.setMicrophoneMuted(_isMuted);
      await _publishSelfState();
    } catch (_) {}
    _safeNotify();
    return true;
  }

  Future<bool> joinAndUnmute() async {
    if (_disposed || _isBusy) return false;
    if (_isJoined) {
      if (_isMuted) {
        return toggleMicrophone();
      }
      return true;
    }

    _isBusy = true;
    _lastError = null;
    _safeNotify();

    try {
      final perm = await _permissions.ensureMicrophone();
      if (!perm.granted) {
        _lastError = perm.message ?? 'Konuşmak için mikrofon izni gerekli.';
        return false;
      }

      final engine = _engineFactory();
      engine.onLocalOffer = (toUid, offer) => _sendSignal(
        toUid: toUid,
        type: VoiceSignalType.offer,
        sdp: offer,
      );
      engine.onLocalAnswer = (toUid, answer) => _sendSignal(
        toUid: toUid,
        type: VoiceSignalType.answer,
        sdp: answer,
      );
      engine.onLocalIceCandidate = (toUid, candidate) => _sendSignal(
        toUid: toUid,
        type: VoiceSignalType.ice,
        iceCandidate: candidate,
      );
      engine.onLocalSpeakingChanged = (speaking) {
        final next = speaking && !_isMuted;
        if (_isLocalSpeaking != next) {
          _isLocalSpeaking = next;
          unawaited(_publishSelfState());
          _safeNotify();
        }
      };
      engine.onRemoteSpeakingUidsChanged = (uids) {
        if (!setEquals(_remoteSpeakingUids, uids)) {
          _remoteSpeakingUids
            ..clear()
            ..addAll(uids);
          _safeNotify();
        }
      };

      try {
        await engine.initialize(localUid: currentUid);
      } catch (_) {
        await engine.dispose().catchError((_) {});
        _lastError =
            'Mikrofon başlatılamadı. Cihaz ses ayarlarını ve iznini kontrol edin.';
        return false;
      }
      if (_disposed) {
        await engine.dispose();
        return false;
      }

      _engine = engine;
      _isMuted = false;
      _isJoined = true;
      await engine.setMicrophoneMuted(false);
      await engine.setSpeakerphoneOn(true);

      // Prefer Realtime Database if reachable & writable; otherwise switch
      // seamlessly to Firestore signaling so salon mic works reliably.
      final rtdb = await _resolveDatabase();
      _useFirestoreFallback = false;
      var rtdbOk = false;

      if (rtdb != null) {
        _subscribeRtdbIncomingSignals(rtdb);
        try {
          await _participantRef(rtdb, currentUid)!
              .onDisconnect()
              .remove()
              .timeout(const Duration(seconds: 3))
              .catchError((_) {});
          rtdbOk = await _publishRtdbSelfState(rtdb);
        } catch (_) {
          rtdbOk = false;
        }
      }

      if (rtdbOk && rtdb != null) {
        _subscribeRtdbParticipants(rtdb);
      } else {
        await _cancelRtdbSubscriptions();
        final fsReady = await _activateFirestoreFallback();
        if (!fsReady) {
          await _cleanup();
          _lastError =
              'Salon ses kanalı başlatılamadı. İnternet bağlantınızı ve kuralları kontrol edin.';
          return false;
        }
      }

      _startTimers();
      _safeNotify();
      return true;
    } catch (_) {
      await _cleanup();
      _lastError = 'Salon sesi başlatılamadı. Bağlantınızı kontrol edin.';
      return false;
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<bool> _activateFirestoreFallback() async {
    if (_disposed || !_isJoined) return false;
    if (_fsParticipantsCol == null || _fsSignalsCol == null) {
      return false;
    }
    _useFirestoreFallback = true;
    await _cancelRtdbSubscriptions();
    _subscribeFirestoreIncomingSignals();
    final wroteSelf = await _publishFirestoreSelfState();
    if (!wroteSelf) {
      return false;
    }
    _subscribeFirestoreParticipants();
    _safeNotify();
    return true;
  }

  Future<void> leave() async {
    await _cleanup();
    _safeNotify();
  }

  void _applyParticipantsSnapshot({
    required Set<String> allUids,
    required Set<String> remoteUids,
    required Set<String> remoteSpeaking,
  }) {
    _activeParticipantUids = allUids;
    _remoteSpeakingUids
      ..clear()
      ..addAll(remoteSpeaking);
    unawaited(_engine?.syncPeers(remoteUids));
    _safeNotify();
  }

  void _subscribeRtdbParticipants(FirebaseDatabase db) {
    unawaited(_rtdbParticipantsSub?.cancel());
    _rtdbParticipantsSub = _participantsRef(db)?.onValue.listen(
      (event) {
        if (_disposed || !_isJoined || _useFirestoreFallback) return;
        final raw = event.snapshot.value;
        final allUids = <String>{};
        final remoteUids = <String>{};
        final remoteSpeaking = <String>{};

        if (raw is Map) {
          raw.forEach((key, value) {
            if (key is! String || value is! Map) return;
            allUids.add(key);
            if (key != currentUid) {
              remoteUids.add(key);
              final muted = value['isMuted'] == true;
              final speaking = value['isSpeaking'] == true;
              if (speaking && !muted) {
                remoteSpeaking.add(key);
              }
            }
          });
        }
        _applyParticipantsSnapshot(
          allUids: allUids,
          remoteUids: remoteUids,
          remoteSpeaking: remoteSpeaking,
        );
      },
      onError: (_) {
        if (!_disposed && _isJoined && !_useFirestoreFallback) {
          unawaited(_activateFirestoreFallback());
        }
      },
    );
  }

  void _subscribeRtdbIncomingSignals(FirebaseDatabase db) {
    unawaited(_rtdbSignalsSub?.cancel());
    _rtdbSignalsSub = _incomingSignalsRef(db, currentUid)?.onValue.listen(
      (event) {
        if (_disposed || !_isJoined || _useFirestoreFallback) return;
        final raw = event.snapshot.value;
        if (raw is! Map) return;
        raw.forEach((signalKey, value) {
          if (signalKey is! String || value is! Map) return;
          if (_handledSignalIds.contains(signalKey)) return;
          final record = _parseSignal(signalKey, value);
          if (record == null) {
            unawaited(_deleteSignal(signalKey));
            return;
          }
          _rememberHandledSignal(signalKey);
          unawaited(_handleAndDeleteSignal(record));
        });
      },
      onError: (_) {
        if (!_disposed && _isJoined && !_useFirestoreFallback) {
          unawaited(_activateFirestoreFallback());
        }
      },
    );
  }

  void _subscribeFirestoreParticipants() {
    final col = _fsParticipantsCol;
    if (col == null) return;
    unawaited(_fsParticipantsSub?.cancel());
    _fsParticipantsSub = col.snapshots().listen((snapshot) {
      if (_disposed || !_isJoined || !_useFirestoreFallback) return;
      final allUids = <String>{};
      final remoteUids = <String>{};
      final remoteSpeaking = <String>{};

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final uid = doc.id;
        allUids.add(uid);
        if (uid != currentUid) {
          remoteUids.add(uid);
          final muted = data['isMuted'] == true;
          final speaking = data['isSpeaking'] == true;
          if (speaking && !muted) {
            remoteSpeaking.add(uid);
          }
        }
      }
      _applyParticipantsSnapshot(
        allUids: allUids,
        remoteUids: remoteUids,
        remoteSpeaking: remoteSpeaking,
      );
    }, onError: (_) {});
  }

  void _subscribeFirestoreIncomingSignals() {
    final col = _fsSignalsCol;
    if (col == null) return;
    unawaited(_fsSignalsSub?.cancel());
    _fsSignalsSub = col
        .where('toUid', isEqualTo: currentUid)
        .snapshots()
        .listen((snapshot) {
          if (_disposed || !_isJoined || !_useFirestoreFallback) return;
          for (final doc in snapshot.docs) {
            final signalId = doc.id;
            if (_handledSignalIds.contains(signalId)) continue;
            final record = _parseSignal(signalId, doc.data());
            if (record == null) {
              unawaited(_deleteSignal(signalId));
              continue;
            }
            _rememberHandledSignal(signalId);
            unawaited(_handleAndDeleteSignal(record));
          }
        }, onError: (_) {});
  }

  void _rememberHandledSignal(String signalId) {
    _handledSignalIds.add(signalId);
    if (_handledSignalIds.length > 400) {
      _handledSignalIds.remove(_handledSignalIds.first);
    }
  }

  Future<void> _handleAndDeleteSignal(VoiceSignalRecord signal) async {
    try {
      await _engine?.handleRemoteSignal(signal);
    } catch (_) {}
    await _deleteSignal(signal.id);
  }

  VoiceSignalRecord? _parseSignal(String id, Map<dynamic, dynamic> data) {
    final fromUid = data['fromUid'];
    final toUid = data['toUid'];
    final type = VoiceSignalType.fromWire(data['type']);
    final payload = data['payload'];
    if (fromUid is! String ||
        toUid is! String ||
        type == null ||
        payload is! Map) {
      return null;
    }
    CallSessionDescription? sdp;
    CallIceCandidateData? ice;
    switch (type) {
      case VoiceSignalType.offer:
      case VoiceSignalType.answer:
        sdp = CallSessionDescription.fromMap(payload);
        if (sdp == null) return null;
      case VoiceSignalType.ice:
        ice = CallIceCandidateData.fromMap(payload);
        if (ice == null) return null;
    }
    return VoiceSignalRecord(
      id: id,
      fromUid: fromUid,
      toUid: toUid,
      type: type,
      sdpDescription: sdp,
      iceCandidate: ice,
    );
  }

  Future<void> _sendSignal({
    required String toUid,
    required VoiceSignalType type,
    CallSessionDescription? sdp,
    CallIceCandidateData? iceCandidate,
  }) async {
    if (_disposed || !_isJoined || toUid == currentUid) return;
    final payload = switch (type) {
      VoiceSignalType.offer || VoiceSignalType.answer => sdp?.toMap(),
      VoiceSignalType.ice => iceCandidate?.toMap(),
    };
    if (payload == null) return;

    if (_useFirestoreFallback) {
      final col = _fsSignalsCol;
      if (col == null) return;
      try {
        await col
            .add(<String, Object?>{
              'fromUid': currentUid,
              'toUid': toUid,
              'type': type.wireValue,
              'payload': payload,
              'createdAt': FieldValue.serverTimestamp(),
            })
            .timeout(const Duration(seconds: 4));
      } catch (_) {}
      return;
    }

    final db = _resolvedDatabase ?? _databaseOverride;
    if (db == null) return;
    try {
      await _incomingSignalsRef(db, toUid)!
          .push()
          .set(<String, Object?>{
            'fromUid': currentUid,
            'toUid': toUid,
            'type': type.wireValue,
            'payload': payload,
            'createdAt': ServerValue.timestamp,
          })
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      unawaited(_activateFirestoreFallback());
    }
  }

  Future<void> _deleteSignal(String signalId) async {
    if (_useFirestoreFallback) {
      final col = _fsSignalsCol;
      if (col == null) return;
      try {
        await col.doc(signalId).delete().timeout(const Duration(seconds: 3));
      } catch (_) {}
      return;
    }
    final db = _resolvedDatabase ?? _databaseOverride;
    if (db == null) return;
    try {
      await _signalRef(db, currentUid, signalId)!
          .remove()
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<bool> _publishRtdbSelfState(FirebaseDatabase db) async {
    if (_disposed || !_isJoined) return false;
    try {
      await _participantRef(db, currentUid)!
          .set(<String, Object?>{
            'uid': currentUid,
            'isMuted': _isMuted,
            'isSpeaking': _isLocalSpeaking && !_isMuted,
            'updatedAt': ServerValue.timestamp,
          })
          .timeout(const Duration(seconds: 3));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _publishFirestoreSelfState() async {
    if (_disposed || !_isJoined) return false;
    final doc = _fsParticipantDoc(currentUid);
    if (doc == null) return false;
    try {
      await doc
          .set(<String, Object?>{
            'uid': currentUid,
            'isMuted': _isMuted,
            'isSpeaking': _isLocalSpeaking && !_isMuted,
            'updatedAt': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 4));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _publishSelfState() async {
    if (_disposed || !_isJoined) return;
    if (_useFirestoreFallback) {
      await _publishFirestoreSelfState();
      return;
    }
    final db = _resolvedDatabase ?? _databaseOverride;
    if (db == null) {
      await _activateFirestoreFallback();
      return;
    }
    final ok = await _publishRtdbSelfState(db);
    if (!ok) {
      await _activateFirestoreFallback();
    }
  }

  void _startTimers() {
    _speakingPollTimer?.cancel();
    _speakingPollTimer = Timer.periodic(
      VoiceRoomLimits.speakingPollInterval,
      (_) {
        if (!_disposed && _isJoined) {
          unawaited(_engine?.sampleAudioLevels());
        }
      },
    );
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!_disposed && _isJoined) {
        unawaited(_publishSelfState());
      }
    });
  }

  Future<void> _cancelRtdbSubscriptions() async {
    await _rtdbParticipantsSub?.cancel();
    await _rtdbSignalsSub?.cancel();
    _rtdbParticipantsSub = null;
    _rtdbSignalsSub = null;
  }

  Future<void> _cleanup() async {
    _speakingPollTimer?.cancel();
    _heartbeatTimer?.cancel();
    _speakingPollTimer = null;
    _heartbeatTimer = null;
    unawaited(_rtdbParticipantsSub?.cancel());
    unawaited(_rtdbSignalsSub?.cancel());
    unawaited(_fsParticipantsSub?.cancel());
    unawaited(_fsSignalsSub?.cancel());
    _rtdbParticipantsSub = null;
    _rtdbSignalsSub = null;
    _fsParticipantsSub = null;
    _fsSignalsSub = null;

    final wasJoined = _isJoined;
    final usedFs = _useFirestoreFallback;
    _isJoined = false;
    _useFirestoreFallback = false;
    _isMuted = true;
    _isLocalSpeaking = false;
    _remoteSpeakingUids.clear();
    _activeParticipantUids = const <String>{};
    _handledSignalIds.clear();

    final engine = _engine;
    _engine = null;
    if (engine != null) {
      await engine.dispose().catchError((_) {});
    }
    if (wasJoined) {
      final cleanups = <Future<void>>[];
      final db = _resolvedDatabase ?? _databaseOverride;
      if (db != null) {
        cleanups.add(
          _participantRef(db, currentUid)!
              .remove()
              .timeout(const Duration(seconds: 2))
              .catchError((_) {}),
        );
        cleanups.add(
          _incomingSignalsRef(db, currentUid)!
              .remove()
              .timeout(const Duration(seconds: 2))
              .catchError((_) {}),
        );
      }
      if (usedFs) {
        final fsDoc = _fsParticipantDoc(currentUid);
        if (fsDoc != null) {
          cleanups.add(
            fsDoc
                .delete()
                .timeout(const Duration(seconds: 2))
                .catchError((_) {}),
          );
        }
      }
      if (cleanups.isNotEmpty) {
        await Future.wait<void>(cleanups);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_cleanup());
    super.dispose();
  }
}
