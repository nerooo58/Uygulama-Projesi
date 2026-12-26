import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../calls/call_model.dart';
import '../calls/webrtc_media_engine.dart';
import '../profile/profile_model.dart';
import 'voice_room_media.dart';
import 'voice_room_model.dart';
import 'voice_room_repository.dart';

typedef VoiceMeshMediaEngineFactory = VoiceMeshMediaEngine Function();

/// Root-level controller for server multi-party WebRTC mesh voice channels.
/// Lives above Navigator routes so minimizing or switching screens keeps audio intact.
class VoiceRoomController extends ChangeNotifier {
  VoiceRoomController({
    VoiceRoomSignalingDataSource? repository,
    CallPermissionService? permissions,
    VoiceMeshMediaEngineFactory? mediaEngineFactory,
    DateTime Function()? clock,
    this.hasExternalActiveCall,
    this.heartbeatInterval = VoiceRoomLimits.heartbeatInterval,
    this.statsPollInterval = VoiceRoomLimits.statsPollInterval,
    this.speakingPollInterval = VoiceRoomLimits.speakingPollInterval,
  }) : _repository = repository,
       _permissions = permissions ?? const PermissionHandlerCallPermissions(),
       _mediaEngineFactory =
           mediaEngineFactory ?? WebRtcVoiceMeshEngine.new,
       _now = clock ?? DateTime.now;

  VoiceRoomSignalingDataSource? _repository;
  final CallPermissionService _permissions;
  final VoiceMeshMediaEngineFactory _mediaEngineFactory;
  final DateTime Function() _now;
  final bool Function()? hasExternalActiveCall;
  final Duration heartbeatInterval;
  final Duration statsPollInterval;
  final Duration speakingPollInterval;

  VoiceRoomSignalingDataSource get _resolvedRepo =>
      _repository ??= VoiceRoomRepository();

  String? _currentUid;
  VoiceRoomPhase _phase = VoiceRoomPhase.idle;
  VoiceRoomSessionInfo? _session;
  VoiceMeshMediaEngine? _engine;
  ProfileRecord? _localProfile;

  StreamSubscription<List<VoiceParticipantRecord>>? _participantsSub;
  StreamSubscription<List<VoiceSignalRecord>>? _signalsSub;
  Timer? _heartbeatTimer;
  Timer? _durationTimer;
  Timer? _statsTimer;
  Timer? _speakingTimer;

  List<VoiceParticipantRecord> _rawParticipants =
      const <VoiceParticipantRecord>[];
  final Set<String> _handledSignalIds = <String>{};
  Set<String> _remoteSpeakingUids = const <String>{};

  bool _isMinimized = false;
  bool _isMuted = false;
  bool _isDeafened = false;
  bool _isSpeakerOn = true;
  bool _isCameraEnabled = false;
  bool _isScreenSharing = false;
  bool _isSpeaking = false;
  bool _isBusy = false;
  bool _disposed = false;

  CallConnectionQuality _connectionQuality = CallConnectionQuality.unknown;
  DateTime? _joinedAt;
  Duration _elapsed = Duration.zero;
  String? _errorMessage;
  String? _noticeMessage;

  String? get currentUid => _currentUid;
  VoiceRoomPhase get phase => _phase;
  VoiceRoomSessionInfo? get session => _session;
  bool get isInRoom => _phase != VoiceRoomPhase.idle;
  bool get isMinimized => _isMinimized;
  bool get isMuted => _isMuted;
  bool get isDeafened => _isDeafened;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isCameraEnabled => _isCameraEnabled;
  bool get isScreenSharing => _isScreenSharing;
  bool get isSpeaking => _isSpeaking;
  bool get isBusy => _isBusy;
  CallConnectionQuality get connectionQuality => _connectionQuality;
  Duration get elapsed => _elapsed;
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;

  bool get shouldShowMiniBar => isInRoom && _isMinimized;
  bool get shouldShowFullScreen => isInRoom && !_isMinimized;

  bool isInChannel({required String serverId, required String channelId}) =>
      isInRoom &&
      _session?.serverId == serverId &&
      _session?.channelId == channelId;

  List<VoiceParticipantRecord> get activeParticipants {
    final now = _now();
    final filtered = <VoiceParticipantRecord>[];
    for (final p in _rawParticipants) {
      if (p.isStaleAt(now)) {
        continue;
      }
      if (p.uid == _currentUid) {
        filtered.add(
          p.copyWith(
            isMuted: _isMuted,
            isDeafened: _isDeafened,
            isVideoOn: _isCameraEnabled,
            isScreenSharing: _isScreenSharing,
            isSpeaking: _isSpeaking && !_isMuted && !_isDeafened,
          ),
        );
      } else {
        final remoteLiveSpeaking =
            !p.isMuted &&
            !p.isDeafened &&
            (p.isSpeaking || _remoteSpeakingUids.contains(p.uid));
        filtered.add(p.copyWith(isSpeaking: remoteLiveSpeaking));
      }
    }
    return List<VoiceParticipantRecord>.unmodifiable(filtered);
  }

  Widget? buildLocalVideoView({bool mirror = true}) =>
      _engine?.buildLocalVideoView(mirror: mirror);

  Widget? buildLocalVideoViewWithFit({
    bool mirror = true,
    bool fillScreen = true,
  }) {
    final engine = _engine;
    if (engine is WebRtcVoiceMeshEngine) {
      return engine.buildLocalVideoViewWithFit(
        mirror: mirror,
        objectFit: fillScreen
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      );
    }
    return engine?.buildLocalVideoView(mirror: mirror);
  }

  Widget? buildRemoteVideoView(String peerUid) =>
      _engine?.buildRemoteVideoView(peerUid);

  Widget? buildRemoteVideoViewWithFit(
    String peerUid, {
    bool fillScreen = true,
  }) {
    final engine = _engine;
    if (engine is WebRtcVoiceMeshEngine) {
      return engine.buildRemoteVideoViewWithFit(
        peerUid,
        objectFit: fillScreen
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      );
    }
    return engine?.buildRemoteVideoView(peerUid);
  }

  bool hasRemoteVideoFor(String peerUid) =>
      _engine?.hasRemoteVideoFor(peerUid) ?? false;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// AppLifecycleState transitions (such as pulling down the Android
  /// notification shade) must never drop, pause, or reset the active voice room.
  void handleLifecycleState(AppLifecycleState state) {
    // Intentionally kept as a lifecycle-safe no-op.
  }

  void bindUser(String uid) {
    if (_disposed || uid.isEmpty) return;
    if (_currentUid == uid) return;
    if (_currentUid != null && _currentUid != uid) {
      unawaited(leaveRoom());
    }
    _currentUid = uid;
  }

  Future<void> unbindUser() async {
    _currentUid = null;
    await leaveRoom();
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();
  }

  void dismissError() {
    if (_errorMessage == null && _noticeMessage == null) return;
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();
  }

  void minimize() {
    if (!isInRoom || _isMinimized) return;
    _isMinimized = true;
    _safeNotify();
  }

  void maximize() {
    if (!isInRoom || !_isMinimized) return;
    _isMinimized = false;
    _safeNotify();
  }

  Future<bool> joinRoom({
    required String serverId,
    required String serverName,
    required String channelId,
    required String channelName,
    required ProfileRecord? profile,
  }) async {
    final uid = _currentUid ?? profile?.uid;
    if (_disposed || _isBusy) return false;
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Ses odasına katılmak için oturum açmış olmanız gerekiyor.';
      _safeNotify();
      return false;
    }
    _currentUid = uid;

    if (hasExternalActiveCall?.call() == true) {
      _errorMessage =
          'Aktif bir 1-1 aramanız var. Ses odasına girmek için önce aramayı sonlandırın.';
      _safeNotify();
      return false;
    }

    if (isInChannel(serverId: serverId, channelId: channelId)) {
      _isMinimized = false;
      _safeNotify();
      return true;
    }

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();

    try {
      if (isInRoom) {
        await _cleanupRoom(notifyRemote: true);
      }

      final micPerm = await _permissions.ensureMicrophone();
      if (!micPerm.granted) {
        _errorMessage = micPerm.message ?? 'Ses odası için mikrofon izni gerekli.';
        _safeNotify();
        return false;
      }

      final currentParticipants = await _resolvedRepo.getParticipants(
        serverId: serverId,
        channelId: channelId,
      );
      final now = _now();
      final activeOthers = currentParticipants
          .where((p) => p.uid != uid && !p.isStaleAt(now))
          .toList(growable: false);

      if (activeOthers.length >= VoiceRoomLimits.maxParticipants) {
        _errorMessage =
            'Ses odası şu an dolu (${VoiceRoomLimits.maxParticipants}/${VoiceRoomLimits.maxParticipants}).';
        _safeNotify();
        return false;
      }

      final engine = _createAndWireEngine(serverId: serverId, channelId: channelId, uid: uid);
      _engine = engine;
      _localProfile = profile;
      _session = VoiceRoomSessionInfo(
        serverId: serverId,
        serverName: serverName,
        channelId: channelId,
        channelName: channelName,
      );
      _phase = VoiceRoomPhase.joining;
      _isMinimized = false;
      _isMuted = false;
      _isDeafened = false;
      _isSpeakerOn = true;
      _isCameraEnabled = false;
      _isScreenSharing = false;
      _isSpeaking = false;
      _connectionQuality = CallConnectionQuality.unknown;
      _joinedAt = now;
      _elapsed = Duration.zero;
      _rawParticipants = const <VoiceParticipantRecord>[];
      _handledSignalIds.clear();
      _remoteSpeakingUids = const <String>{};
      _safeNotify();

      await engine.initialize(localUid: uid);
      if (_disposed || _session == null) {
        await engine.dispose();
        return false;
      }

      final localRecord = _buildLocalRecord(uid: uid, now: now);
      await _resolvedRepo.upsertParticipant(
        serverId: serverId,
        channelId: channelId,
        participant: localRecord,
        isCreate: true,
      );

      _rawParticipants = <VoiceParticipantRecord>[
        ...activeOthers,
        localRecord,
      ];
      _phase = VoiceRoomPhase.active;

      _subscribeParticipants(serverId: serverId, channelId: channelId);
      _subscribeSignals(serverId: serverId, channelId: channelId, uid: uid);
      _startTimers(serverId: serverId, channelId: channelId);

      await engine.syncPeers(activeOthers.map((p) => p.uid).toSet());
      _safeNotify();
      return true;
    } on VoiceRoomOperationException catch (error) {
      await _cleanupRoom(notifyRemote: false);
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
      return false;
    } catch (error) {
      await _cleanupRoom(notifyRemote: false);
      _errorMessage =
          'Ses odasına bağlanılamadı (Kod: ${error.runtimeType}).';
      _safeNotify();
      return false;
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> leaveRoom() async {
    await _cleanupRoom(notifyRemote: true);
    _safeNotify();
  }

  VoiceParticipantRecord _buildLocalRecord({
    required String uid,
    required DateTime now,
  }) {
    final profile = _localProfile;
    final displayName = profile?.displayName.trim().isNotEmpty == true
        ? profile!.displayName.trim()
        : 'Kullanıcı';
    return VoiceParticipantRecord(
      uid: uid,
      displayName: displayName,
      username: profile?.username,
      avatarKey: VoiceParticipantRecord.encodeAvatarKey(profile),
      isMuted: _isMuted,
      isDeafened: _isDeafened,
      isVideoOn: _isCameraEnabled,
      isScreenSharing: _isScreenSharing,
      isSpeaking: _isSpeaking && !_isMuted && !_isDeafened,
      joinedAt: _joinedAt ?? now,
      lastSeenAt: now,
    );
  }

  VoiceMeshMediaEngine _createAndWireEngine({
    required String serverId,
    required String channelId,
    required String uid,
  }) {
    final engine = _mediaEngineFactory();
    engine.onLocalOffer = (toUid, offer) => _resolvedRepo.sendSignal(
      serverId: serverId,
      channelId: channelId,
      fromUid: uid,
      toUid: toUid,
      type: VoiceSignalType.offer,
      sdp: offer,
    );
    engine.onLocalAnswer = (toUid, answer) => _resolvedRepo.sendSignal(
      serverId: serverId,
      channelId: channelId,
      fromUid: uid,
      toUid: toUid,
      type: VoiceSignalType.answer,
      sdp: answer,
    );
    engine.onLocalIceCandidate = (toUid, candidate) => _resolvedRepo.sendSignal(
      serverId: serverId,
      channelId: channelId,
      fromUid: uid,
      toUid: toUid,
      type: VoiceSignalType.ice,
      iceCandidate: candidate,
    );
    engine.onConnectionQualityChanged = (quality) {
      if (_disposed || quality == _connectionQuality) return;
      _connectionQuality = quality;
      _safeNotify();
    };
    engine.onLocalSpeakingChanged = (speaking) {
      if (_disposed || _phase != VoiceRoomPhase.active) return;
      final normalized = speaking && !_isMuted && !_isDeafened;
      if (normalized == _isSpeaking) return;
      _isSpeaking = normalized;
      _safeNotify();
      unawaited(_pushLocalParticipantState());
    };
    engine.onRemoteSpeakingUidsChanged = (uids) {
      if (_disposed) return;
      _remoteSpeakingUids = uids;
      _safeNotify();
    };
    engine.onMediaChanged = _safeNotify;
    return engine;
  }

  void _subscribeParticipants({
    required String serverId,
    required String channelId,
  }) {
    _participantsSub?.cancel();
    _participantsSub = _resolvedRepo
        .watchParticipants(serverId: serverId, channelId: channelId)
        .listen(
          (participants) {
            if (_disposed || _session?.channelId != channelId) return;
            _rawParticipants = participants;
            final now = _now();
            final peerUids = participants
                .where((p) => p.uid != _currentUid && !p.isStaleAt(now))
                .map((p) => p.uid)
                .toSet();
            final engine = _engine;
            if (engine != null) {
              unawaited(engine.syncPeers(peerUids));
            }
            _safeNotify();
          },
          onError: (Object error) {
            if (_disposed) return;
            _noticeMessage = error is VoiceRoomOperationException
                ? error.diagnosticMessage
                : 'Katılımcı listesi güncellenemedi.';
            _safeNotify();
          },
        );
  }

  void _subscribeSignals({
    required String serverId,
    required String channelId,
    required String uid,
  }) {
    _signalsSub?.cancel();
    _signalsSub = _resolvedRepo
        .watchIncomingSignals(
          serverId: serverId,
          channelId: channelId,
          toUid: uid,
        )
        .listen((signals) {
          final engine = _engine;
          if (_disposed || engine == null || _session?.channelId != channelId) {
            return;
          }
          for (final signal in signals) {
            if (_handledSignalIds.add(signal.id)) {
              unawaited(engine.handleRemoteSignal(signal));
              unawaited(
                _resolvedRepo.deleteSignal(
                  serverId: serverId,
                  channelId: channelId,
                  signalId: signal.id,
                ),
              );
            }
          }
        });
  }

  void _startTimers({required String serverId, required String channelId}) {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _phase != VoiceRoomPhase.active || _joinedAt == null) {
        return;
      }
      _elapsed = _now().difference(_joinedAt!);
      _safeNotify();
    });

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (_disposed || _phase != VoiceRoomPhase.active) return;
      if (_session?.serverId != serverId || _session?.channelId != channelId) {
        return;
      }
      unawaited(_pushLocalParticipantState());
    });

    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(statsPollInterval, (_) {
      if (_disposed || _phase != VoiceRoomPhase.active) return;
      unawaited(_pollQuality());
    });

    _speakingTimer?.cancel();
    _speakingTimer = Timer.periodic(speakingPollInterval, (_) {
      if (_disposed || _phase != VoiceRoomPhase.active) return;
      final engine = _engine;
      if (engine != null) {
        unawaited(engine.sampleAudioLevels());
      }
    });
  }

  Future<void> _pollQuality() async {
    final engine = _engine;
    if (engine == null) return;
    final next = await engine.sampleConnectionQuality();
    if (_disposed || next == _connectionQuality) return;
    _connectionQuality = next;
    _safeNotify();
  }

  Future<void> _pushLocalParticipantState() async {
    final session = _session;
    final uid = _currentUid;
    if (_disposed || session == null || uid == null || uid.isEmpty) {
      return;
    }
    try {
      await _resolvedRepo.upsertParticipant(
        serverId: session.serverId,
        channelId: session.channelId,
        participant: _buildLocalRecord(uid: uid, now: _now()),
        isCreate: false,
      );
    } on VoiceRoomOperationException catch (error) {
      if (!_disposed) {
        _noticeMessage = error.diagnosticMessage;
        _safeNotify();
      }
    }
  }

  Future<void> toggleMute() async {
    final engine = _engine;
    if (engine == null || !isInRoom) return;
    final next = !_isMuted;
    _isMuted = next;
    if (next) {
      _isSpeaking = false;
    } else if (_isDeafened) {
      // Unmuting mic also exits deafen so audio flows both ways cleanly.
      _isDeafened = false;
      await engine.setDeafened(false);
    }
    _safeNotify();
    await engine.setMicrophoneMuted(next);
    await _pushLocalParticipantState();
  }

  Future<void> toggleDeafen() async {
    final engine = _engine;
    if (engine == null || !isInRoom) return;
    final next = !_isDeafened;
    _isDeafened = next;
    if (next) {
      _isMuted = true;
      _isSpeaking = false;
      await engine.setMicrophoneMuted(true);
    }
    _safeNotify();
    await engine.setDeafened(next);
    await _pushLocalParticipantState();
  }

  Future<void> toggleSpeakerphone() async {
    final engine = _engine;
    if (engine == null || !isInRoom) return;
    final next = !_isSpeakerOn;
    _isSpeakerOn = next;
    _safeNotify();
    await engine.setSpeakerphoneOn(next);
  }

  Future<void> toggleCamera() async {
    final engine = _engine;
    if (engine == null || !isInRoom) return;
    if (_isScreenSharing) {
      _noticeMessage =
          'Kamera açmak için önce ekran paylaşımını durdurun.';
      _safeNotify();
      return;
    }
    final target = !_isCameraEnabled;
    if (target) {
      final camPerm = await _permissions.ensureCamera();
      if (!camPerm.granted) {
        _errorMessage = camPerm.message ?? 'Kamera izni gerekli.';
        _safeNotify();
        return;
      }
    }
    try {
      final enabled = await engine.setCameraEnabled(target);
      _isCameraEnabled = enabled;
      _errorMessage = null;
      _safeNotify();
      await _pushLocalParticipantState();
    } on VoiceRoomOperationException catch (error) {
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      _errorMessage = 'Kamera değiştirilemedi (Kod: ${error.runtimeType}).';
      _safeNotify();
    }
  }

  Future<void> switchCamera() async {
    final engine = _engine;
    if (engine == null || !_isCameraEnabled || _isScreenSharing) return;
    await engine.switchCamera();
  }

  Future<void> toggleScreenShare() async {
    final engine = _engine;
    if (engine == null || !isInRoom) return;
    if (_isScreenSharing) {
      await engine.stopScreenShare();
      _isScreenSharing = false;
      _safeNotify();
      await _pushLocalParticipantState();
      return;
    }
    try {
      await engine.startScreenShare();
      _isScreenSharing = true;
      _errorMessage = null;
      _safeNotify();
      await _pushLocalParticipantState();
    } on VoiceRoomOperationException catch (error) {
      _isScreenSharing = false;
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      _isScreenSharing = false;
      _errorMessage =
          'Ekran paylaşımı başlatılamadı (Kod: ${error.runtimeType}).';
      _safeNotify();
    }
  }

  Future<void> _cleanupRoom({required bool notifyRemote}) async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    _speakingTimer?.cancel();
    _speakingTimer = null;

    // Reset local room state first so the UI leaves the room screen
    // immediately, even if a remote cleanup step is slow or fails.
    final prevSession = _session;
    final uid = _currentUid ?? _localProfile?.uid;

    _session = null;
    _phase = VoiceRoomPhase.idle;
    _isMinimized = false;
    _isMuted = false;
    _isDeafened = false;
    _isSpeakerOn = true;
    _isCameraEnabled = false;
    _isScreenSharing = false;
    _isSpeaking = false;
    _connectionQuality = CallConnectionQuality.unknown;
    _joinedAt = null;
    _elapsed = Duration.zero;
    _rawParticipants = const <VoiceParticipantRecord>[];
    _handledSignalIds.clear();
    _remoteSpeakingUids = const <String>{};
    _safeNotify();

    final participantsSub = _participantsSub;
    _participantsSub = null;
    if (participantsSub != null) {
      unawaited(participantsSub.cancel());
    }
    final signalsSub = _signalsSub;
    _signalsSub = null;
    if (signalsSub != null) {
      unawaited(signalsSub.cancel());
    }

    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.dispose());
    }

    if (notifyRemote && prevSession != null && uid != null && uid.isNotEmpty) {
      try {
        await _resolvedRepo.removeParticipant(
          serverId: prevSession.serverId,
          channelId: prevSession.channelId,
          uid: uid,
        );
        await _resolvedRepo.cleanupSignalsFromUser(
          serverId: prevSession.serverId,
          channelId: prevSession.channelId,
          uid: uid,
        );
      } catch (_) {
        // Local leave already completed; remote cleanup is best-effort.
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _heartbeatTimer?.cancel();
    _durationTimer?.cancel();
    _statsTimer?.cancel();
    _speakingTimer?.cancel();
    unawaited(_participantsSub?.cancel());
    unawaited(_signalsSub?.cancel());

    final prevSession = _session;
    final uid = _currentUid ?? _localProfile?.uid;
    _session = null;
    _phase = VoiceRoomPhase.idle;

    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.dispose());
    }
    if (prevSession != null && uid != null && uid.isNotEmpty && _repository != null) {
      unawaited(
        _repository!.removeParticipant(
          serverId: prevSession.serverId,
          channelId: prevSession.channelId,
          uid: uid,
        ),
      );
    }
    super.dispose();
  }
}

class VoiceRoomScope extends InheritedNotifier<VoiceRoomController> {
  const VoiceRoomScope({
    required VoiceRoomController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static VoiceRoomController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VoiceRoomScope>()?.notifier;

  static VoiceRoomController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No VoiceRoomScope found above this context.');
    return controller!;
  }
}
