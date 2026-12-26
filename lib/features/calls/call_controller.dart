import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../core/notifications/push_notification_service.dart';
import '../profile/profile_model.dart';
import 'call_model.dart';
import 'call_signaling_repository.dart';
import 'webrtc_media_engine.dart';

typedef CallMediaEngineFactory = CallMediaEngine Function();

/// Root-level call controller managing WebRTC lifecycle, signaling, timers,
/// media toggles, permissions, and incoming call listener across screens.
class CallController extends ChangeNotifier {
  CallController({
    CallSignalingDataSource? signaling,
    CallPermissionService? permissions,
    CallMediaEngineFactory? mediaEngineFactory,
    DateTime Function()? clock,
    this.hasExternalActiveVoice,
    this.unansweredTimeout = const Duration(seconds: 45),
    this.statsPollInterval = const Duration(seconds: 3),
  }) : _signaling = signaling,
       _permissions = permissions ?? const PermissionHandlerCallPermissions(),
       _mediaEngineFactory = mediaEngineFactory ?? WebRtcCallMediaEngine.new,
       _now = clock ?? DateTime.now;

  CallSignalingDataSource? _signaling;
  final CallPermissionService _permissions;
  final CallMediaEngineFactory _mediaEngineFactory;
  final DateTime Function() _now;
  final bool Function()? hasExternalActiveVoice;
  final Duration unansweredTimeout;
  final Duration statsPollInterval;

  CallSignalingDataSource get _resolvedSignaling =>
      _signaling ??= CallSignalingRepository();

  String? _currentUid;
  StreamSubscription<List<CallRecord>>? _incomingSub;
  StreamSubscription<CallRecord?>? _callDocSub;
  StreamSubscription<List<CallIceCandidateData>>? _remoteCandidatesSub;

  Timer? _ringTimeoutTimer;
  Timer? _durationTimer;
  Timer? _statsTimer;

  CallMediaEngine? _engine;
  CallPhase _phase = CallPhase.idle;
  CallType _callType = CallType.audio;
  CallRecord? _activeCall;
  ProfileRecord? _peerProfile;
  ProfileRecord? _localProfile;
  bool _isMinimized = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isCameraEnabled = false;
  bool _isScreenSharing = false;
  bool _hasRemoteVideo = false;
  bool _isBusy = false;
  bool _remoteAnswerApplied = false;
  bool _renegotiating = false;
  bool _renegotiationPending = false;
  int _lastHandledOfferSeq = 0;
  int _lastHandledAnswerSeq = 0;
  bool _disposed = false;

  CallConnectionQuality _connectionQuality = CallConnectionQuality.unknown;
  DateTime? _connectedAt;
  Duration _elapsed = Duration.zero;
  String? _errorMessage;
  String? _noticeMessage;

  final Set<String> _appliedCandidateKeys = <String>{};
  final Set<String> _dismissedCallIds = <String>{};

  String? get currentUid => _currentUid;
  CallPhase get phase => _phase;
  CallType get callType => _callType;
  CallRecord? get activeCall => _activeCall;
  ProfileRecord? get peerProfile => _peerProfile;
  ProfileRecord? get localProfile => _localProfile;
  bool get isMinimized => _isMinimized;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isCameraEnabled => _isCameraEnabled;
  bool get isScreenSharing => _isScreenSharing;
  bool get hasRemoteVideo => _hasRemoteVideo;
  bool get isBusy => _isBusy;
  CallConnectionQuality get connectionQuality => _connectionQuality;
  Duration get elapsed => _elapsed;
  String? get errorMessage => _errorMessage;
  String? get noticeMessage => _noticeMessage;

  bool get hasCall => _phase != CallPhase.idle;

  bool get shouldShowMiniBar => hasCall && _isMinimized;

  bool get shouldShowIncomingScreen =>
      _phase == CallPhase.incoming && !_isMinimized;

  bool get shouldShowActiveScreen =>
      (_phase == CallPhase.outgoing ||
          _phase == CallPhase.connecting ||
          _phase == CallPhase.active) &&
      !_isMinimized;

  Widget? buildLocalVideoView({bool mirror = true}) =>
      _engine?.buildLocalVideoView(mirror: mirror);

  Widget? buildLocalVideoViewWithFit({
    bool mirror = true,
    bool fillScreen = true,
  }) {
    final engine = _engine;
    if (engine is WebRtcCallMediaEngine) {
      return engine.buildLocalVideoViewWithFit(
        mirror: mirror,
        objectFit: fillScreen
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      );
    }
    return engine?.buildLocalVideoView(mirror: mirror);
  }

  Widget? buildRemoteVideoView() => _engine?.buildRemoteVideoView();

  Widget? buildRemoteVideoViewWithFit({bool fillScreen = true}) {
    final engine = _engine;
    if (engine is WebRtcCallMediaEngine) {
      return engine.buildRemoteVideoViewWithFit(
        objectFit: fillScreen
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
      );
    }
    return engine?.buildRemoteVideoView();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Called when app lifecycle changes (e.g., pulling down the Android
  /// notification shade). Active calls are intentionally NEVER reset here.
  void handleLifecycleState(AppLifecycleState state) {
    // Keep audio/video/screen share and active call screen completely intact.
  }

  /// Starts listening for incoming ringing calls for the signed-in user.
  void bindUser(String uid, {ProfileRecord? profile}) {
    if (_disposed || uid.isEmpty) {
      return;
    }
    if (profile != null && profile.uid == uid) {
      _localProfile = profile;
    }
    if (_currentUid == uid && _incomingSub != null) {
      if (_localProfile == null || _localProfile!.uid != uid) {
        unawaited(_refreshLocalProfile(uid));
      }
      return;
    }
    if (_currentUid != null && _currentUid != uid) {
      unawaited(_cleanupActiveCall(updateRemoteStatus: false));
      _localProfile = profile?.uid == uid ? profile : null;
    }
    _currentUid = uid;
    _dismissedCallIds.clear();
    if (_localProfile == null || _localProfile!.uid != uid) {
      unawaited(_refreshLocalProfile(uid));
    }
    _incomingSub?.cancel();
    _incomingSub = _resolvedSignaling
        .watchIncomingCalls(uid)
        .listen(
          _handleIncomingSnapshot,
          onError: (Object error) {
            if (_disposed) {
              return;
            }
            if (_phase == CallPhase.idle) {
              _noticeMessage = error is CallOperationException
                  ? error.diagnosticMessage
                  : 'Gelen arama dinleyicisi hatası.';
              _safeNotify();
            }
          },
        );
  }

  void updateLocalProfile(ProfileRecord? profile) {
    if (_disposed || profile == null || profile.uid != _currentUid) return;
    _localProfile = profile;
    _safeNotify();
  }

  Future<void> _refreshLocalProfile(String uid) async {
    try {
      final loaded = await _resolvedSignaling.loadProfile(uid);
      if (_disposed || _currentUid != uid) return;
      if (!_isDefaultFallbackProfile(loaded)) {
        _localProfile = loaded;
        _safeNotify();
      }
    } catch (_) {}
  }

  bool _isDefaultFallbackProfile(ProfileRecord profile) {
    final name = profile.displayName.trim();
    final hasPhoto = profile.photoUrl?.trim().isNotEmpty == true;
    final hasTag = profile.username?.trim().isNotEmpty == true;
    return !hasPhoto &&
        !hasTag &&
        (name.isEmpty || name == 'Kullanıcı') &&
        profile.avatarCharacter == ProfileAvatarCatalog.defaultCharacter &&
        profile.avatarBackground == ProfileAvatarCatalog.defaultBackground &&
        profile.avatarPattern == ProfileAvatarCatalog.defaultPattern &&
        profile.profileBadge == ProfileAvatarCatalog.defaultBadge;
  }

  Future<void> _refreshPeerProfile(
    String callId,
    String peerUid, {
    bool retryOnce = false,
  }) async {
    try {
      final loaded = await _resolvedSignaling.loadProfile(peerUid);
      if (_disposed || _activeCall?.id != callId) return;
      final current = _peerProfile;
      final loadedIsFallback = _isDefaultFallbackProfile(loaded);
      final currentIsFallback =
          current == null || _isDefaultFallbackProfile(current);
      if (!loadedIsFallback || currentIsFallback) {
        _peerProfile = loaded;
        _safeNotify();
      }
      if (retryOnce && loadedIsFallback) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (_disposed || _activeCall?.id != callId) return;
        await _refreshPeerProfile(callId, peerUid);
      }
    } catch (_) {}
  }

  /// Stops incoming call listener and disposes any active WebRTC session on signOut.
  Future<void> unbindUser() async {
    _currentUid = null;
    _localProfile = null;
    await _incomingSub?.cancel();
    _incomingSub = null;
    _dismissedCallIds.clear();
    await _cleanupActiveCall(updateRemoteStatus: false);
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();
  }

  void _handleIncomingSnapshot(List<CallRecord> incomingCalls) {
    if (_disposed || _currentUid == null) {
      return;
    }
    if (_phase != CallPhase.idle) {
      return;
    }
    for (final call in incomingCalls) {
      if (_dismissedCallIds.contains(call.id)) {
        continue;
      }
      if (call.status == CallStatus.ringing && call.calleeUid == _currentUid) {
        unawaited(_presentIncomingCall(call));
        return;
      }
    }
  }

  Future<void> _presentIncomingCall(CallRecord call) async {
    _activeCall = call;
    _callType = call.callType;
    _phase = CallPhase.incoming;
    _isMinimized = false;
    _errorMessage = null;
    _noticeMessage = null;
    _peerProfile = ProfileRecord(uid: call.callerUid, displayName: 'Kullanıcı');
    _safeNotify();

    _subscribeCallDocument(call.id);
    _startRingTimeout(call.id);

    await _refreshPeerProfile(call.id, call.callerUid, retryOnce: true);
  }

  Future<void> handleRemoteCallAction({
    required String callId,
    required PushCallAction action,
  }) async {
    final cleanId = callId.trim();
    final uid = _currentUid;
    if (_disposed || cleanId.isEmpty || uid == null || uid.isEmpty) {
      return;
    }
    unawaited(PushNotificationService.shared.cancelCallNotification(cleanId));

    final current = _activeCall;
    if (current != null && current.id == cleanId) {
      switch (action) {
        case PushCallAction.decline:
          await declineIncomingCall();
          return;
        case PushCallAction.accept:
          if (_phase == CallPhase.incoming) {
            await acceptIncomingCall();
          } else {
            maximize();
          }
          return;
        case PushCallAction.open:
          maximize();
          return;
      }
    }

    if (action == PushCallAction.decline) {
      _dismissedCallIds.add(cleanId);
      try {
        await _resolvedSignaling.updateStatus(
          callId: cleanId,
          status: CallStatus.declined,
        );
      } on CallOperationException {
        // Ignore if call already terminated remotely.
      }
      return;
    }

    if (_phase != CallPhase.idle) {
      return;
    }

    try {
      final record = await _resolvedSignaling
          .watchCall(cleanId)
          .first
          .timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (_disposed || _currentUid != uid) {
        return;
      }
      if (record == null ||
          record.calleeUid != uid ||
          record.status.isTerminal) {
        _noticeMessage = record?.status == CallStatus.missed
            ? 'Arama cevaplanmadı.'
            : 'Arama artık aktif değil.';
        _safeNotify();
        return;
      }
      if (_phase == CallPhase.idle && record.status == CallStatus.ringing) {
        await _presentIncomingCall(record);
      }
      if (action == PushCallAction.accept &&
          _phase == CallPhase.incoming &&
          _activeCall?.id == cleanId) {
        await acceptIncomingCall();
      }
    } catch (_) {
      if (!_disposed) {
        _noticeMessage = 'Arama bilgisi yüklenemedi.';
        _safeNotify();
      }
    }
  }

  Future<void> startCall({
    required ProfileRecord peer,
    required CallType type,
  }) async {
    final uid = _currentUid;
    if (_disposed || _isBusy) {
      return;
    }
    if (uid == null || uid.isEmpty) {
      _errorMessage = 'Arama yapmak için oturum açmış olmanız gerekiyor.';
      _safeNotify();
      return;
    }
    if (hasExternalActiveVoice?.call() == true) {
      _errorMessage =
          'Aktif bir ses odasındasınız. 1-1 arama başlatmak için önce ses odasından ayrılın.';
      _safeNotify();
      return;
    }
    if (_phase != CallPhase.idle) {
      _isMinimized = false;
      _safeNotify();
      return;
    }

    _isBusy = true;
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();

    try {
      final micPerm = await _permissions.ensureMicrophone();
      if (!micPerm.granted) {
        _errorMessage = micPerm.message ?? 'Mikrofon izni gerekli.';
        _safeNotify();
        return;
      }

      var enableVideo = type == CallType.video;
      if (enableVideo) {
        final camPerm = await _permissions.ensureCamera();
        if (!camPerm.granted) {
          _errorMessage = camPerm.message ?? 'Kamera izni gerekli.';
          _safeNotify();
          return;
        }
      }

      final engine = _createAndWireEngine();
      _engine = engine;
      _peerProfile = peer;
      _callType = type;
      _phase = CallPhase.outgoing;
      _isMinimized = false;
      _isMuted = false;
      _isSpeakerOn = enableVideo;
      _isCameraEnabled = enableVideo;
      _isScreenSharing = false;
      _hasRemoteVideo = false;
      _connectionQuality = CallConnectionQuality.unknown;
      _elapsed = Duration.zero;
      _connectedAt = null;
      _remoteAnswerApplied = false;
      _renegotiating = false;
      _renegotiationPending = false;
      _lastHandledOfferSeq = 0;
      _lastHandledAnswerSeq = 0;
      _appliedCandidateKeys.clear();
      _safeNotify();

      await engine.initialize(enableVideo: enableVideo);
      final offer = await engine.createOffer();
      final callRecord = await _resolvedSignaling.createCall(
        callerUid: uid,
        calleeUid: peer.uid,
        callType: type,
        offer: offer,
      );
      if (_disposed || _phase == CallPhase.idle) {
        await engine.dispose();
        return;
      }

      _activeCall = callRecord;
      _lastHandledOfferSeq = callRecord.offerSeq > 0 ? callRecord.offerSeq : 1;
      _subscribeCallDocument(callRecord.id);
      _subscribeRemoteCandidates(
        callId: callRecord.id,
        currentUid: uid,
        fromCaller: false,
      );
      _startRingTimeout(callRecord.id);
      if (peer.photoUrl?.trim().isNotEmpty != true ||
          _isDefaultFallbackProfile(peer)) {
        unawaited(_refreshPeerProfile(callRecord.id, peer.uid));
      }
      _safeNotify();
    } on CallOperationException catch (error) {
      await _cleanupActiveCall(updateRemoteStatus: false);
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      await _cleanupActiveCall(updateRemoteStatus: false);
      _errorMessage =
          'Arama başlatılamadı. Lütfen tekrar deneyin (Kod: ${error.runtimeType}).';
      _safeNotify();
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> acceptIncomingCall() async {
    final uid = _currentUid;
    final call = _activeCall;
    if (_disposed || _isBusy || uid == null || call == null) {
      return;
    }
    if (_phase != CallPhase.incoming) {
      return;
    }
    if (hasExternalActiveVoice?.call() == true) {
      _errorMessage =
          'Aktif bir ses odasındasınız. Aramayı cevaplamak için önce ses odasından ayrılın.';
      _safeNotify();
      return;
    }

    _isBusy = true;
    _errorMessage = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    unawaited(PushNotificationService.shared.cancelCallNotification(call.id));
    _safeNotify();

    try {
      final micPerm = await _permissions.ensureMicrophone();
      if (!micPerm.granted) {
        _errorMessage = micPerm.message ?? 'Mikrofon izni gerekli.';
        await declineIncomingCall(keepError: true);
        return;
      }

      var enableVideo = call.callType == CallType.video;
      if (enableVideo) {
        final camPerm = await _permissions.ensureCamera();
        if (!camPerm.granted) {
          // Allow audio answer gracefully with clear notice if camera denied.
          enableVideo = false;
          _noticeMessage =
              camPerm.message ??
              'Kamera izni reddedildi; arama sesli olarak bağlanıyor.';
        }
      }

      final offer = call.offer;
      if (offer == null) {
        throw const CallOperationException(
          'Karşı tarafın bağlantı bilgisi bulunamadı.',
          code: 'missing-offer',
        );
      }

      final engine = _createAndWireEngine();
      _engine = engine;
      _phase = CallPhase.connecting;
      _isMinimized = false;
      _isMuted = false;
      _isSpeakerOn = enableVideo;
      _isCameraEnabled = enableVideo;
      _isScreenSharing = false;
      _hasRemoteVideo = false;
      _connectionQuality = CallConnectionQuality.unknown;
      _renegotiating = false;
      _renegotiationPending = false;
      _lastHandledOfferSeq = call.offerSeq > 0 ? call.offerSeq : 1;
      _lastHandledAnswerSeq = call.answerSeq > 0 ? call.answerSeq : 1;
      _appliedCandidateKeys.clear();
      _safeNotify();

      await engine.initialize(enableVideo: enableVideo);
      final answer = await engine.acceptOfferAndCreateAnswer(offer);
      await _resolvedSignaling.updateStatus(
        callId: call.id,
        status: CallStatus.accepted,
        answer: answer,
      );
      _subscribeRemoteCandidates(
        callId: call.id,
        currentUid: uid,
        fromCaller: true,
      );
      _markActiveIfNeeded();
      _safeNotify();
    } on CallOperationException catch (error) {
      await _cleanupActiveCall(updateRemoteStatus: false);
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      await _cleanupActiveCall(updateRemoteStatus: false);
      _errorMessage =
          'Arama cevaplanamadı. Lütfen tekrar deneyin (Kod: ${error.runtimeType}).';
      _safeNotify();
    } finally {
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> declineIncomingCall({bool keepError = false}) async {
    final call = _activeCall;
    if (call != null) {
      _dismissedCallIds.add(call.id);
      unawaited(PushNotificationService.shared.cancelCallNotification(call.id));
      try {
        await _resolvedSignaling.updateStatus(
          callId: call.id,
          status: CallStatus.declined,
        );
      } on CallOperationException {
        // Ignore decline update failure while closing local ringing state.
      }
    }
    await _cleanupActiveCall(updateRemoteStatus: false);
    if (!keepError) {
      _errorMessage = null;
    }
    _safeNotify();
  }

  Future<void> endCall() async {
    await _cleanupActiveCall(updateRemoteStatus: true);
    _safeNotify();
  }

  void minimize() {
    if (!hasCall || _isMinimized) {
      return;
    }
    _isMinimized = true;
    _safeNotify();
  }

  void maximize() {
    if (!hasCall || !_isMinimized) {
      return;
    }
    _isMinimized = false;
    _safeNotify();
  }

  void dismissError() {
    if (_errorMessage == null && _noticeMessage == null) {
      return;
    }
    _errorMessage = null;
    _noticeMessage = null;
    _safeNotify();
  }

  Future<void> toggleMute() async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    final next = !_isMuted;
    _isMuted = next;
    _safeNotify();
    await engine.setMicrophoneMuted(next);
  }

  Future<void> toggleSpeaker() async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    final next = !_isSpeakerOn;
    _isSpeakerOn = next;
    _safeNotify();
    await engine.setSpeakerphoneOn(next);
  }

  Future<void> toggleCamera() async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    if (_isScreenSharing) {
      _noticeMessage = 'Kamera değiştirmek için önce ekran paylaşımını durdurun.';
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
      final needsRenegotiation =
          engine is! WebRtcCallMediaEngine ||
          engine.lastVideoTrackNeedsRenegotiation;
      if (needsRenegotiation) {
        await _scheduleRenegotiation();
      }
    } on CallOperationException catch (error) {
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      _errorMessage =
          'Kamera değiştirilemedi (Kod: ${error.runtimeType}).';
      _safeNotify();
    }
  }

  Future<void> switchCamera() async {
    final engine = _engine;
    if (engine == null || !_isCameraEnabled || _isScreenSharing) {
      return;
    }
    await engine.switchCamera();
  }

  Future<void> toggleScreenShare() async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    if (_isScreenSharing) {
      try {
        await engine.stopScreenShare();
        _isScreenSharing = false;
        _isCameraEnabled = engine.hasLocalVideo;
        _errorMessage = null;
        _safeNotify();
        final needsRenegotiation =
            engine is! WebRtcCallMediaEngine ||
            engine.lastVideoTrackNeedsRenegotiation;
        if (needsRenegotiation) {
          await _scheduleRenegotiation();
        }
      } on CallOperationException catch (error) {
        _errorMessage = error.diagnosticMessage;
        _safeNotify();
      } catch (error) {
        _errorMessage =
            'Ekran paylaşımı durdurulamadı (Kod: ${error.runtimeType}).';
        _safeNotify();
      }
      return;
    }
    try {
      await engine.startScreenShare();
      _isScreenSharing = true;
      _errorMessage = null;
      _safeNotify();
      final needsRenegotiation =
          engine is! WebRtcCallMediaEngine ||
          engine.lastVideoTrackNeedsRenegotiation;
      if (needsRenegotiation) {
        await _scheduleRenegotiation();
      }
    } on CallOperationException catch (error) {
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

  Future<void> _scheduleRenegotiation() async {
    if (_disposed || _phase == CallPhase.idle) {
      return;
    }
    if (_renegotiating) {
      _renegotiationPending = true;
      return;
    }
    _renegotiating = true;
    try {
      do {
        _renegotiationPending = false;
        final engine = _engine;
        final call = _activeCall;
        final uid = _currentUid;
        if (_disposed ||
            engine == null ||
            call == null ||
            uid == null ||
            _phase == CallPhase.idle ||
            call.status.isTerminal) {
          break;
        }
        final offer = await engine.createOffer();
        if (_disposed || _activeCall?.id != call.id) {
          break;
        }
        if (call.status == CallStatus.ringing && call.callerUid == uid) {
          await _resolvedSignaling.updateOffer(callId: call.id, offer: offer);
        } else if (call.status == CallStatus.accepted) {
          final nextSeq =
              (_lastHandledOfferSeq > call.offerSeq
                  ? _lastHandledOfferSeq
                  : call.offerSeq) +
              1;
          _lastHandledOfferSeq = nextSeq;
          await _resolvedSignaling.updateRenegotiationOffer(
            callId: call.id,
            offer: offer,
            offerSeq: nextSeq,
            offerByUid: uid,
          );
        }
      } while (_renegotiationPending && !_disposed);
    } on CallOperationException catch (error) {
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      _errorMessage =
          'Görüntü akışı karşı tarafa aktarılamadı (Kod: ${error.runtimeType}).';
      _safeNotify();
    } finally {
      _renegotiating = false;
    }
  }

  CallMediaEngine _createAndWireEngine() {
    final engine = _mediaEngineFactory();
    engine.onLocalIceCandidate = (candidate) {
      final call = _activeCall;
      final uid = _currentUid;
      if (_disposed || call == null || uid == null) {
        return;
      }
      unawaited(
        _resolvedSignaling.addIceCandidate(
          callId: call.id,
          memberUids: call.memberUids,
          senderUid: uid,
          isCaller: call.callerUid == uid,
          candidate: candidate,
        ),
      );
    };
    engine.onConnectionQualityChanged = (quality) {
      if (_disposed || quality == _connectionQuality) {
        return;
      }
      _connectionQuality = quality;
      _safeNotify();
    };
    engine.onConnected = () {
      if (_disposed) {
        return;
      }
      _markActiveIfNeeded();
      _safeNotify();
    };
    engine.onLocalMediaChanged = () {
      if (_disposed) {
        return;
      }
      _safeNotify();
    };
    engine.onRemoteMediaChanged = () {
      if (_disposed) {
        return;
      }
      _hasRemoteVideo = engine.hasRemoteVideo;
      _safeNotify();
    };
    engine.onDisconnected = () {
      if (_disposed || _phase == CallPhase.idle) {
        return;
      }
      _connectionQuality = CallConnectionQuality.poor;
      _safeNotify();
    };
    return engine;
  }

  void _subscribeCallDocument(String callId) {
    _callDocSub?.cancel();
    _callDocSub = _resolvedSignaling
        .watchCall(callId)
        .listen(
          (record) {
            if (_disposed || record == null || _activeCall?.id != callId) {
              return;
            }
            _activeCall = record;
            if (record.status.isTerminal) {
              _dismissedCallIds.add(record.id);
              unawaited(_cleanupActiveCall(updateRemoteStatus: false));
              _noticeMessage = switch (record.status) {
                CallStatus.declined => 'Arama reddedildi.',
                CallStatus.missed => 'Arama cevaplanmadı.',
                _ => null,
              };
              _safeNotify();
              return;
            }

            final uid = _currentUid;
            if (_phase == CallPhase.outgoing &&
                record.status == CallStatus.accepted) {
              _ringTimeoutTimer?.cancel();
              _ringTimeoutTimer = null;
              _phase = CallPhase.connecting;
              final answer = record.answer;
              if (answer != null && !_remoteAnswerApplied) {
                _remoteAnswerApplied = true;
                final seq = record.answerSeq > 0 ? record.answerSeq : 1;
                if (seq > _lastHandledAnswerSeq) {
                  _lastHandledAnswerSeq = seq;
                }
                unawaited(_applyAnswerAndActivate(answer));
              }
              _safeNotify();
              return;
            }

            if (uid != null &&
                record.status == CallStatus.accepted &&
                (_phase == CallPhase.connecting || _phase == CallPhase.active)) {
              final remoteOffer = record.offer;
              if (remoteOffer != null &&
                  record.offerSeq > _lastHandledOfferSeq &&
                  record.offerByUid != null &&
                  record.offerByUid != uid) {
                _lastHandledOfferSeq = record.offerSeq;
                final nextAnswerSeq =
                    (_lastHandledAnswerSeq > record.answerSeq
                        ? _lastHandledAnswerSeq
                        : record.answerSeq) +
                    1;
                _lastHandledAnswerSeq = nextAnswerSeq;
                unawaited(
                  _handleRemoteRenegotiationOffer(
                    callId: record.id,
                    offer: remoteOffer,
                    answerSeq: nextAnswerSeq,
                    answerByUid: uid,
                  ),
                );
              }

              final remoteAnswer = record.answer;
              if (remoteAnswer != null &&
                  record.answerSeq > _lastHandledAnswerSeq &&
                  record.answerByUid != null &&
                  record.answerByUid != uid) {
                _lastHandledAnswerSeq = record.answerSeq;
                unawaited(_applyAnswerAndActivate(remoteAnswer));
              }
            }
          },
          onError: (Object error) {
            if (_disposed) {
              return;
            }
            _errorMessage = error is CallOperationException
                ? error.diagnosticMessage
                : 'Arama durumu dinlenemedi.';
            _safeNotify();
          },
        );
  }

  Future<void> _handleRemoteRenegotiationOffer({
    required String callId,
    required CallSessionDescription offer,
    required int answerSeq,
    required String answerByUid,
  }) async {
    final engine = _engine;
    if (engine == null || _disposed) {
      return;
    }
    try {
      final answer = await engine.acceptOfferAndCreateAnswer(offer);
      if (_disposed || _activeCall?.id != callId) {
        return;
      }
      await _resolvedSignaling.updateRenegotiationAnswer(
        callId: callId,
        answer: answer,
        answerSeq: answerSeq,
        answerByUid: answerByUid,
      );
      _markActiveIfNeeded();
      _safeNotify();
    } on CallOperationException catch (error) {
      _errorMessage = error.diagnosticMessage;
      _safeNotify();
    } catch (error) {
      _errorMessage =
          'Karşı taraf görüntü güncellemesi uygulanamadı (Kod: ${error.runtimeType}).';
      _safeNotify();
    }
  }

  Future<void> _applyAnswerAndActivate(CallSessionDescription answer) async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    try {
      await engine.applyRemoteAnswer(answer);
      if (_disposed || _phase == CallPhase.idle) {
        return;
      }
      _markActiveIfNeeded();
      _safeNotify();
    } catch (error) {
      _errorMessage =
          'Karşı taraf bağlantısı kurulamadı (Kod: ${error.runtimeType}).';
      _safeNotify();
    }
  }

  void _subscribeRemoteCandidates({
    required String callId,
    required String currentUid,
    required bool fromCaller,
  }) {
    _remoteCandidatesSub?.cancel();
    _remoteCandidatesSub = _resolvedSignaling
        .watchIceCandidates(
          callId: callId,
          currentUid: currentUid,
          fromCaller: fromCaller,
        )
        .listen((candidates) {
          final engine = _engine;
          if (_disposed || engine == null) {
            return;
          }
          for (final candidate in candidates) {
            final key =
                '${candidate.candidate}|${candidate.sdpMid ?? ''}|${candidate.sdpMLineIndex ?? ''}';
            if (_appliedCandidateKeys.add(key)) {
              unawaited(engine.addRemoteIceCandidate(candidate));
            }
          }
        });
  }

  void _startRingTimeout(String callId) {
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = Timer(unansweredTimeout, () {
      if (_disposed || _activeCall?.id != callId) {
        return;
      }
      if (_phase == CallPhase.outgoing || _phase == CallPhase.incoming) {
        unawaited(_markCallMissed(callId));
      }
    });
  }

  Future<void> _markCallMissed(String callId) async {
    _dismissedCallIds.add(callId);
    try {
      await _resolvedSignaling.updateStatus(
        callId: callId,
        status: CallStatus.missed,
      );
    } on CallOperationException {
      // Best-effort status update on timeout.
    }
    if (_activeCall?.id == callId) {
      await _cleanupActiveCall(updateRemoteStatus: false);
      _noticeMessage = 'Arama cevaplanmadı.';
      _safeNotify();
    }
  }

  void _markActiveIfNeeded() {
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    if (_phase == CallPhase.active) {
      return;
    }
    _phase = CallPhase.active;
    _connectedAt ??= _now();
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || _phase != CallPhase.active || _connectedAt == null) {
        return;
      }
      _elapsed = _now().difference(_connectedAt!);
      _safeNotify();
    });
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(statsPollInterval, (_) {
      if (_disposed || _phase != CallPhase.active) {
        return;
      }
      unawaited(_pollConnectionQuality());
    });
  }

  Future<void> _pollConnectionQuality() async {
    final engine = _engine;
    if (engine == null) {
      return;
    }
    final next = await engine.sampleConnectionQuality();
    if (_disposed || next == _connectionQuality) {
      return;
    }
    _connectionQuality = next;
    _safeNotify();
  }

  Future<void> _cleanupActiveCall({required bool updateRemoteStatus}) async {
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _durationTimer?.cancel();
    _durationTimer = null;
    _statsTimer?.cancel();
    _statsTimer = null;

    // Reset local call state first so the UI leaves the call screen
    // immediately, even if a remote cleanup step is slow or fails.
    final previousCall = _activeCall;
    if (previousCall != null) {
      unawaited(
        PushNotificationService.shared.cancelCallNotification(previousCall.id),
      );
    }
    _activeCall = null;
    _peerProfile = null;
    _phase = CallPhase.idle;
    _isMinimized = false;
    _isMuted = false;
    _isSpeakerOn = false;
    _isCameraEnabled = false;
    _isScreenSharing = false;
    _hasRemoteVideo = false;
    _connectionQuality = CallConnectionQuality.unknown;
    _connectedAt = null;
    _elapsed = Duration.zero;
    _remoteAnswerApplied = false;
    _renegotiating = false;
    _renegotiationPending = false;
    _lastHandledOfferSeq = 0;
    _lastHandledAnswerSeq = 0;
    _appliedCandidateKeys.clear();
    _safeNotify();

    final callDocSub = _callDocSub;
    _callDocSub = null;
    if (callDocSub != null) {
      unawaited(callDocSub.cancel());
    }
    final remoteCandidatesSub = _remoteCandidatesSub;
    _remoteCandidatesSub = null;
    if (remoteCandidatesSub != null) {
      unawaited(remoteCandidatesSub.cancel());
    }

    if (updateRemoteStatus &&
        previousCall != null &&
        !previousCall.status.isTerminal) {
      _dismissedCallIds.add(previousCall.id);
      try {
        await _resolvedSignaling.updateStatus(
          callId: previousCall.id,
          status: CallStatus.ended,
        );
      } on CallOperationException {
        // Always release local media even if remote status update fails.
      }
    }

    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.dispose());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _statsTimer?.cancel();
    unawaited(_incomingSub?.cancel());
    unawaited(_callDocSub?.cancel());
    unawaited(_remoteCandidatesSub?.cancel());
    final engine = _engine;
    _engine = null;
    if (engine != null) {
      unawaited(engine.dispose());
    }
    super.dispose();
  }
}

class CallScope extends InheritedNotifier<CallController> {
  const CallScope({
    required CallController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static CallController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CallScope>()?.notifier;

  static CallController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No CallScope found above this context.');
    return controller!;
  }
}
