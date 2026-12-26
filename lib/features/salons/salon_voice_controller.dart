import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../calls/call_model.dart';
import '../calls/webrtc_media_engine.dart';
import '../voice/voice_room_media.dart';
import '../voice/voice_room_model.dart';
import 'salon_repository.dart';

/// Dedicated multi-party WebRTC voice controller for a 3D Salon.
/// Runs over Firebase Realtime Database signaling so joining/talking never
/// triggers the full-screen server voice overlay and cleans up automatically
/// on disconnect.
class SalonVoiceController extends ChangeNotifier {
  SalonVoiceController({
    required this.salonId,
    required this.currentUid,
    FirebaseDatabase? database,
    CallPermissionService? permissions,
    VoiceMeshMediaEngine Function()? engineFactory,
  }) : _databaseOverride = database,
       _permissions = permissions ?? const PermissionHandlerCallPermissions(),
       _engineFactory = engineFactory ?? WebRtcVoiceMeshEngine.new;

  final String salonId;
  final String currentUid;
  final FirebaseDatabase? _databaseOverride;
  final CallPermissionService _permissions;
  final VoiceMeshMediaEngine Function() _engineFactory;

  VoiceMeshMediaEngine? _engine;
  StreamSubscription<DatabaseEvent>? _participantsSub;
  StreamSubscription<DatabaseEvent>? _signalsSub;
  Timer? _speakingPollTimer;
  Timer? _heartbeatTimer;

  final Set<String> _handledSignalIds = <String>{};
  final Set<String> _remoteSpeakingUids = <String>{};
  Set<String> _activeParticipantUids = const <String>{};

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
  int get participantCount => _activeParticipantUids.length;
  String? get lastError => _lastError;

  Set<String> get speakingUids {
    final result = <String>{..._remoteSpeakingUids};
    if (isLocalSpeaking) {
      result.add(currentUid);
    }
    return result;
  }

  FirebaseDatabase get _database {
    final override = _databaseOverride;
    if (override != null) return override;
    final app = Firebase.app();
    return FirebaseDatabase.instanceFor(
      app: app,
      databaseURL: FirebaseSalonRepository.resolveDatabaseUrl(app),
    );
  }

  DatabaseReference get _participantsRef =>
      _database.ref('salons/$salonId/voiceParticipants');

  DatabaseReference _participantRef(String uid) =>
      _database.ref('salons/$salonId/voiceParticipants/$uid');

  DatabaseReference _incomingSignalsRef(String uid) =>
      _database.ref('salons/$salonId/voiceSignals/$uid');

  DatabaseReference _signalRef(String toUid, String signalId) =>
      _database.ref('salons/$salonId/voiceSignals/$toUid/$signalId');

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

      await engine.initialize(localUid: currentUid);
      if (_disposed) {
        await engine.dispose();
        return false;
      }

      _engine = engine;
      _isMuted = false;
      _isJoined = true;
      await engine.setMicrophoneMuted(false);

      await _participantRef(currentUid)
          .onDisconnect()
          .remove()
          .timeout(const Duration(seconds: 4))
          .catchError((_) {});
      await _publishSelfState();

      _subscribeParticipants();
      _subscribeIncomingSignals();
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

  Future<void> leave() async {
    await _cleanup();
    _safeNotify();
  }

  void _subscribeParticipants() {
    unawaited(_participantsSub?.cancel());
    _participantsSub = _participantsRef.onValue.listen((event) {
      if (_disposed || !_isJoined) return;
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

      _activeParticipantUids = allUids;
      _remoteSpeakingUids
        ..clear()
        ..addAll(remoteSpeaking);
      unawaited(_engine?.syncPeers(remoteUids));
      _safeNotify();
    }, onError: (_) {});
  }

  void _subscribeIncomingSignals() {
    unawaited(_signalsSub?.cancel());
    _signalsSub = _incomingSignalsRef(currentUid).onValue.listen((event) {
      if (_disposed || !_isJoined) return;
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
        _handledSignalIds.add(signalKey);
        if (_handledSignalIds.length > 400) {
          _handledSignalIds.remove(_handledSignalIds.first);
        }
        unawaited(_handleAndDeleteSignal(record));
      });
    }, onError: (_) {});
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
    try {
      await _incomingSignalsRef(toUid)
          .push()
          .set(<String, Object?>{
            'fromUid': currentUid,
            'toUid': toUid,
            'type': type.wireValue,
            'payload': payload,
            'createdAt': ServerValue.timestamp,
          })
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _deleteSignal(String signalId) async {
    try {
      await _signalRef(currentUid, signalId)
          .remove()
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<void> _publishSelfState() async {
    if (_disposed || !_isJoined) return;
    try {
      await _participantRef(currentUid)
          .set(<String, Object?>{
            'uid': currentUid,
            'isMuted': _isMuted,
            'isSpeaking': _isLocalSpeaking && !_isMuted,
            'updatedAt': ServerValue.timestamp,
          })
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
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

  Future<void> _cleanup() async {
    _speakingPollTimer?.cancel();
    _heartbeatTimer?.cancel();
    _speakingPollTimer = null;
    _heartbeatTimer = null;
    unawaited(_participantsSub?.cancel());
    unawaited(_signalsSub?.cancel());
    _participantsSub = null;
    _signalsSub = null;

    final wasJoined = _isJoined;
    _isJoined = false;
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
      await Future.wait<void>(<Future<void>>[
        _participantRef(currentUid)
            .remove()
            .timeout(const Duration(seconds: 2))
            .catchError((_) {}),
        _incomingSignalsRef(currentUid)
            .remove()
            .timeout(const Duration(seconds: 2))
            .catchError((_) {}),
      ]);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_cleanup());
    super.dispose();
  }
}
