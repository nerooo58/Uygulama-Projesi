import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../calls/call_model.dart';
import 'voice_room_model.dart';

class _PeerEntry {
  _PeerEntry({required this.uid, required this.pc});

  final String uid;
  final RTCPeerConnection pc;
  final RTCVideoRenderer renderer = RTCVideoRenderer();
  final List<CallIceCandidateData> pendingCandidates = <CallIceCandidateData>[];
  MediaStream? remoteStream;
  bool rendererInitialized = false;
  bool hasRemoteVideo = false;
  bool remoteDescriptionSet = false;
  bool makingOffer = false;
  CallConnectionQuality quality = CallConnectionQuality.unknown;
}

class WebRtcVoiceMeshEngine implements VoiceMeshMediaEngine {
  WebRtcVoiceMeshEngine({this.extraTurnServers = CallIceConfig.turnServers});

  static const MethodChannel _screenShareChannel = MethodChannel(
    'com.nerooo58.mobileapp/screen_share',
  );
  static const double _speakingLevelThreshold = 0.025;

  final List<CallTurnServerConfig> extraTurnServers;
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, _PeerEntry> _peers = <String, _PeerEntry>{};

  String? _localUid;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  MediaStreamTrack? _cameraTrackBackup;

  bool _localRendererInitialized = false;
  bool _hasLocalVideo = false;
  bool _isMuted = false;
  bool _isDeafened = false;
  bool _screenServiceStarted = false;
  bool _disposed = false;
  bool _lastLocalSpeaking = false;
  DateTime? _lastSpokeAt;
  Set<String> _lastRemoteSpeakingUids = const <String>{};

  @override
  bool get hasLocalVideo => _hasLocalVideo;

  @override
  Future<void> Function(String toUid, CallSessionDescription offer)?
  onLocalOffer;

  @override
  Future<void> Function(String toUid, CallSessionDescription answer)?
  onLocalAnswer;

  @override
  Future<void> Function(String toUid, CallIceCandidateData candidate)?
  onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  ValueChanged<bool>? onLocalSpeakingChanged;

  @override
  ValueChanged<Set<String>>? onRemoteSpeakingUidsChanged;

  @override
  VoidCallback? onMediaChanged;

  @override
  Future<void> initialize({required String localUid}) async {
    _disposed = false;
    _localUid = localUid;
    if (!_localRendererInitialized) {
      await _localRenderer.initialize();
      _localRendererInitialized = true;
    }

    final stream = await navigator.mediaDevices.getUserMedia(<String, Object?>{
      'audio': <String, Object?>{
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });
    if (_disposed) {
      for (final t in stream.getTracks()) {
        await t.stop();
      }
      await stream.dispose();
      return;
    }
    _localStream = stream;
    _localRenderer.srcObject = stream;
    _hasLocalVideo = false;
    await setSpeakerphoneOn(true);
  }

  @override
  Future<void> syncPeers(Set<String> activePeerUids) async {
    final localUid = _localUid;
    if (_disposed || localUid == null) {
      return;
    }

    final toRemove = _peers.keys
        .where((uid) => !activePeerUids.contains(uid))
        .toList(growable: false);
    for (final uid in toRemove) {
      await _closePeer(uid);
    }

    for (final peerUid in activePeerUids) {
      if (peerUid == localUid || _peers.containsKey(peerUid)) {
        continue;
      }
      final entry = await _createPeer(peerUid);
      if (_disposed || entry == null) {
        continue;
      }
      // Deterministic offerer rule prevents simultaneous-offer SDP glare.
      if (localUid.compareTo(peerUid) < 0) {
        await _sendOffer(entry);
      }
    }
  }

  Future<_PeerEntry?> _createPeer(String peerUid) async {
    if (_disposed) return null;
    final config = CallIceConfig.buildConfiguration(
      extraTurnServers: extraTurnServers,
    );
    final pc = await createPeerConnection(config);
    if (_disposed) {
      await pc.close();
      await pc.dispose();
      return null;
    }

    final entry = _PeerEntry(uid: peerUid, pc: pc);
    await entry.renderer.initialize();
    entry.rendererInitialized = true;
    _peers[peerUid] = entry;

    final localStream = _localStream;
    if (localStream != null) {
      for (final track in localStream.getAudioTracks()) {
        await pc.addTrack(track, localStream);
      }
      final activeVideo = _screenStream?.getVideoTracks().firstOrNull ??
          (_hasLocalVideo ? _cameraTrackBackup : null);
      if (activeVideo != null) {
        final targetStream = _screenStream ?? localStream;
        await pc.addTrack(activeVideo, targetStream);
      }
    }

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final raw = candidate.candidate;
      if (_disposed || raw == null || raw.isEmpty) {
        return;
      }
      final cb = onLocalIceCandidate;
      if (cb != null) {
        unawaited(
          cb(
            peerUid,
            CallIceCandidateData(
              candidate: raw,
              sdpMid: candidate.sdpMid,
              sdpMLineIndex: candidate.sdpMLineIndex,
            ),
          ),
        );
      }
    };

    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (_disposed) return;
      switch (state) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          entry.quality = CallConnectionQuality.good;
        case RTCIceConnectionState.RTCIceConnectionStateChecking:
          entry.quality = CallConnectionQuality.unknown;
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
        case RTCIceConnectionState.RTCIceConnectionStateClosed:
          entry.quality = CallConnectionQuality.poor;
        case RTCIceConnectionState.RTCIceConnectionStateNew:
        case RTCIceConnectionState.RTCIceConnectionStateCount:
          break;
      }
      _emitAggregatedQuality();
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (_disposed) return;
      if (event.streams.isNotEmpty) {
        final stream = event.streams.first;
        entry.remoteStream = stream;
        for (final audioTrack in stream.getAudioTracks()) {
          audioTrack.enabled = !_isDeafened;
        }
        entry.renderer.srcObject = stream;
        final videoTracks = stream.getVideoTracks();
        for (final track in videoTracks) {
          track.onUnMute = () {
            if (_disposed) return;
            entry.hasRemoteVideo = true;
            entry.renderer.srcObject = entry.remoteStream;
            onMediaChanged?.call();
          };
          track.onEnded = () {
            if (_disposed) return;
            final active = entry.remoteStream?.getVideoTracks() ?? const [];
            entry.hasRemoteVideo = active.any((t) => t.enabled);
            onMediaChanged?.call();
          };
        }
        entry.hasRemoteVideo = videoTracks.any((t) => t.enabled);
      } else if (event.track.kind == 'audio') {
        event.track.enabled = !_isDeafened;
      } else if (event.track.kind == 'video') {
        event.track.onUnMute = () {
          if (_disposed) return;
          entry.hasRemoteVideo = true;
          onMediaChanged?.call();
        };
        event.track.onEnded = () {
          if (_disposed) return;
          entry.hasRemoteVideo = false;
          onMediaChanged?.call();
        };
        entry.hasRemoteVideo = event.track.enabled;
      }
      onMediaChanged?.call();
    };

    pc.onRemoveStream = (MediaStream _) {
      if (_disposed) return;
      entry.remoteStream = null;
      entry.renderer.srcObject = null;
      entry.hasRemoteVideo = false;
      onMediaChanged?.call();
    };

    return entry;
  }

  Future<void> _sendOffer(_PeerEntry entry) async {
    if (_disposed || entry.makingOffer) return;
    entry.makingOffer = true;
    try {
      final offer = await entry.pc.createOffer();
      await entry.pc.setLocalDescription(offer);
      final cb = onLocalOffer;
      if (cb != null && offer.sdp != null && offer.sdp!.isNotEmpty) {
        await cb(
          entry.uid,
          CallSessionDescription(
            type: offer.type ?? 'offer',
            sdp: offer.sdp!,
          ),
        );
      }
    } catch (_) {
      // Ignore transient signaling errors during peer teardown.
    } finally {
      entry.makingOffer = false;
    }
  }

  @override
  Future<void> handleRemoteSignal(VoiceSignalRecord signal) async {
    final localUid = _localUid;
    if (_disposed || localUid == null || signal.fromUid == localUid) {
      return;
    }

    var entry = _peers[signal.fromUid];
    if (entry == null && signal.type == VoiceSignalType.offer) {
      entry = await _createPeer(signal.fromUid);
    }
    if (entry == null || _disposed) {
      return;
    }

    switch (signal.type) {
      case VoiceSignalType.offer:
        final offer = signal.sdpDescription;
        if (offer == null) return;
        final polite = localUid.compareTo(signal.fromUid) > 0;
        final offerCollision =
            entry.makingOffer ||
            entry.pc.signalingState != RTCSignalingState.RTCSignalingStateStable;
        if (offerCollision && !polite) {
          return;
        }
        try {
          await entry.pc.setRemoteDescription(
            RTCSessionDescription(offer.sdp, offer.type),
          );
          entry.remoteDescriptionSet = true;
          await _flushPendingCandidates(entry);
          final answer = await entry.pc.createAnswer();
          await entry.pc.setLocalDescription(answer);
          final cb = onLocalAnswer;
          if (cb != null && answer.sdp != null && answer.sdp!.isNotEmpty) {
            await cb(
              signal.fromUid,
              CallSessionDescription(
                type: answer.type ?? 'answer',
                sdp: answer.sdp!,
              ),
            );
          }
        } catch (_) {}
      case VoiceSignalType.answer:
        final answer = signal.sdpDescription;
        if (answer == null) return;
        try {
          await entry.pc.setRemoteDescription(
            RTCSessionDescription(answer.sdp, answer.type),
          );
          entry.remoteDescriptionSet = true;
          await _flushPendingCandidates(entry);
        } catch (_) {}
      case VoiceSignalType.ice:
        final ice = signal.iceCandidate;
        if (ice == null) return;
        if (!entry.remoteDescriptionSet) {
          entry.pendingCandidates.add(ice);
          return;
        }
        await _addIce(entry.pc, ice);
    }
  }

  Future<void> _flushPendingCandidates(_PeerEntry entry) async {
    if (entry.pendingCandidates.isEmpty) return;
    final queued = List<CallIceCandidateData>.of(entry.pendingCandidates);
    entry.pendingCandidates.clear();
    for (final c in queued) {
      await _addIce(entry.pc, c);
    }
  }

  Future<void> _addIce(RTCPeerConnection pc, CallIceCandidateData ice) async {
    try {
      await pc.addCandidate(
        RTCIceCandidate(ice.candidate, ice.sdpMid, ice.sdpMLineIndex),
      );
    } catch (_) {}
  }

  Future<void> _closePeer(String peerUid) async {
    final entry = _peers.remove(peerUid);
    if (entry == null) return;
    entry.pendingCandidates.clear();
    entry.remoteStream = null;
    if (entry.rendererInitialized) {
      entry.renderer.srcObject = null;
      await entry.renderer.dispose();
      entry.rendererInitialized = false;
    }
    await entry.pc.close();
    await entry.pc.dispose();
    if (!_disposed) {
      _emitAggregatedQuality();
      onMediaChanged?.call();
    }
  }

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    _isMuted = muted;
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getAudioTracks()) {
        track.enabled = !muted && !_isDeafened;
      }
    }
    if ((muted || _isDeafened) && _lastLocalSpeaking) {
      _lastLocalSpeaking = false;
      onLocalSpeakingChanged?.call(false);
    }
  }

  @override
  Future<void> setDeafened(bool deafened) async {
    _isDeafened = deafened;
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getAudioTracks()) {
        track.enabled = !_isMuted && !deafened;
      }
    }
    for (final entry in _peers.values) {
      final remote = entry.remoteStream;
      if (remote == null) continue;
      for (final track in remote.getAudioTracks()) {
        track.enabled = !deafened;
      }
    }
    if (deafened && _lastLocalSpeaking) {
      _lastLocalSpeaking = false;
      onLocalSpeakingChanged?.call(false);
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool speakerOn) async {
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {}
  }

  @override
  Future<bool> setCameraEnabled(bool enabled) async {
    final stream = _localStream;
    if (stream == null) return false;

    final existing = stream.getVideoTracks();
    if (!enabled) {
      for (final track in existing) {
        track.enabled = false;
      }
      _hasLocalVideo = false;
      onMediaChanged?.call();
      return false;
    }

    if (existing.isNotEmpty) {
      for (final track in existing) {
        track.enabled = true;
      }
      await _applyVideoTrackToPeers(existing.first, stream);
      _hasLocalVideo = true;
      onMediaChanged?.call();
      return true;
    }

    final camStream = await navigator.mediaDevices.getUserMedia(
      <String, Object?>{
        'audio': false,
        'video': <String, Object?>{
          'facingMode': 'user',
          'width': <String, Object?>{'ideal': 960},
          'height': <String, Object?>{'ideal': 540},
          'frameRate': <String, Object?>{'ideal': 20},
        },
      },
    );
    final videoTracks = camStream.getVideoTracks();
    if (videoTracks.isEmpty) {
      await camStream.dispose();
      return false;
    }
    final newTrack = videoTracks.first;
    _cameraTrackBackup = newTrack;
    await stream.addTrack(newTrack);
    _localRenderer.srcObject = stream;
    _hasLocalVideo = true;
    await _applyVideoTrackToPeers(newTrack, stream);
    onMediaChanged?.call();
    return true;
  }

  Future<void> _applyVideoTrackToPeers(
    MediaStreamTrack? track,
    MediaStream stream,
  ) async {
    for (final entry in _peers.values) {
      final senders = await entry.pc.getSenders();
      RTCRtpSender? videoSender;
      for (final s in senders) {
        if (s.track?.kind == 'video') {
          videoSender = s;
          break;
        }
      }
      if (videoSender != null) {
        await videoSender.replaceTrack(track);
        if (track != null) {
          await _tuneVideoSenderForLowLatency(
            videoSender,
            isScreenShare: _screenStream != null,
          );
        }
      } else if (track != null) {
        final addedSender = await entry.pc.addTrack(track, stream);
        await _tuneVideoSenderForLowLatency(
          addedSender,
          isScreenShare: _screenStream != null,
        );
        if (entry.pc.signalingState ==
            RTCSignalingState.RTCSignalingStateStable) {
          await _sendOffer(entry);
        }
      }
    }
  }

  Future<MediaStream> _requestLowLatencyDisplayStream() async {
    try {
      return await navigator.mediaDevices.getDisplayMedia(<String, Object?>{
        'video': <String, Object?>{
          'width': <String, Object?>{'ideal': 960, 'max': 1280},
          'height': <String, Object?>{'ideal': 540, 'max': 720},
          'frameRate': <String, Object?>{'ideal': 20, 'max': 24},
        },
        'audio': false,
      });
    } catch (_) {
      return navigator.mediaDevices.getDisplayMedia(<String, Object?>{
        'video': true,
        'audio': false,
      });
    }
  }

  Future<void> _tuneVideoSenderForLowLatency(
    RTCRtpSender sender, {
    required bool isScreenShare,
  }) async {
    try {
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) return;
      for (final encoding in encodings) {
        encoding.maxBitrate = isScreenShare ? 700000 : 500000;
        encoding.maxFramerate = isScreenShare ? 20 : 18;
        encoding.scaleResolutionDownBy = 1.0;
        encoding.networkPriority = RTCPriorityType.high;
      }
      params.degradationPreference =
          RTCDegradationPreference.MAINTAIN_FRAMERATE;
      await sender.setParameters(params);
    } catch (_) {}
  }

  @override
  Future<void> switchCamera() async {
    final stream = _localStream;
    if (stream == null) return;
    final videoTracks = stream.getVideoTracks();
    if (videoTracks.isEmpty) return;
    try {
      await Helper.switchCamera(videoTracks.first);
    } catch (_) {}
  }

  @override
  Future<void> startScreenShare() async {
    if (_localStream == null) {
      throw const VoiceRoomOperationException(
        'Aktif ses oturumu olmadan ekran paylaşılamaz.',
        code: 'voice-not-ready',
      );
    }
    if (Platform.isAndroid) {
      try {
        final started = await _screenShareChannel.invokeMethod<bool>(
          'startMediaProjectionService',
        );
        _screenServiceStarted = started ?? false;
      } on PlatformException {
        _screenServiceStarted = false;
      }
    }

    try {
      final displayStream = await _requestLowLatencyDisplayStream();
      final screenTracks = displayStream.getVideoTracks();
      if (screenTracks.isEmpty) {
        await displayStream.dispose();
        await _stopMediaProjectionService();
        throw const VoiceRoomOperationException(
          'Ekran görüntüsü akışı başlatılamadı.',
          code: 'no-screen-track',
        );
      }
      _screenStream = displayStream;
      final screenTrack = screenTracks.first;
      await _applyVideoTrackToPeers(screenTrack, displayStream);
      _localRenderer.srcObject = displayStream;
      _hasLocalVideo = true;
      onMediaChanged?.call();
    } on VoiceRoomOperationException {
      rethrow;
    } on PlatformException catch (error) {
      await _stopMediaProjectionService();
      throw VoiceRoomOperationException(
        'Ekran paylaşımı izni reddedildi veya başlatılamadı.',
        code: error.code,
      );
    } catch (error) {
      await _stopMediaProjectionService();
      throw VoiceRoomOperationException(
        'Ekran paylaşımı başlatılamadı.',
        code: error.runtimeType.toString(),
      );
    }
  }

  @override
  Future<void> stopScreenShare() async {
    final screen = _screenStream;
    _screenStream = null;
    if (screen != null) {
      for (final track in screen.getTracks()) {
        await track.stop();
      }
      await screen.dispose();
    }

    final backup = _cameraTrackBackup;
    final localStream = _localStream;
    if (localStream != null) {
      await _applyVideoTrackToPeers(backup, localStream);
      _localRenderer.srcObject = localStream;
      _hasLocalVideo = backup != null && backup.enabled;
    } else {
      _hasLocalVideo = false;
    }
    await _stopMediaProjectionService();
    onMediaChanged?.call();
  }

  Future<void> _stopMediaProjectionService() async {
    if (!Platform.isAndroid || !_screenServiceStarted) return;
    _screenServiceStarted = false;
    try {
      await _screenShareChannel.invokeMethod<bool>(
        'stopMediaProjectionService',
      );
    } catch (_) {}
  }

  @override
  Future<CallConnectionQuality> sampleConnectionQuality() async {
    if (_peers.isEmpty) {
      return CallConnectionQuality.unknown;
    }
    var worst = CallConnectionQuality.unknown;
    for (final entry in _peers.values) {
      try {
        final reports = await entry.pc.getStats();
        double? rttSeconds;
        double? lossRatio;
        for (final report in reports) {
          final values = report.values;
          if (report.type == 'candidate-pair' && values['nominated'] == true) {
            final rawRtt = values['currentRoundTripTime'];
            if (rawRtt is num) {
              rttSeconds = rawRtt.toDouble();
            }
          }
          if (report.type == 'inbound-rtp' &&
              (values['kind'] == 'audio' || values['mediaType'] == 'audio')) {
            final lost = values['packetsLost'];
            final received = values['packetsReceived'];
            if (lost is num && received is num && (lost + received) > 0) {
              lossRatio = lost / (lost + received);
            }
          }
        }
        if (rttSeconds == null && lossRatio == null) {
          continue;
        }
        final CallConnectionQuality peerQuality;
        if ((rttSeconds != null && rttSeconds > 0.35) ||
            (lossRatio != null && lossRatio > 0.08)) {
          peerQuality = CallConnectionQuality.poor;
        } else if ((rttSeconds != null && rttSeconds > 0.16) ||
            (lossRatio != null && lossRatio > 0.03)) {
          peerQuality = CallConnectionQuality.fair;
        } else {
          peerQuality = CallConnectionQuality.good;
        }
        entry.quality = peerQuality;
        worst = _worseQuality(worst, peerQuality);
      } catch (_) {}
    }
    return worst;
  }

  CallConnectionQuality _worseQuality(
    CallConnectionQuality current,
    CallConnectionQuality candidate,
  ) {
    if (candidate == CallConnectionQuality.unknown) return current;
    if (current == CallConnectionQuality.unknown) return candidate;
    return candidate.index > current.index ? candidate : current;
  }

  void _emitAggregatedQuality() {
    if (_disposed) return;
    var worst = CallConnectionQuality.unknown;
    for (final entry in _peers.values) {
      worst = _worseQuality(worst, entry.quality);
    }
    onConnectionQualityChanged?.call(worst);
  }

  @override
  Future<void> sampleAudioLevels() async {
    if (_disposed || _peers.isEmpty) {
      if (_lastLocalSpeaking) {
        _lastLocalSpeaking = false;
        onLocalSpeakingChanged?.call(false);
      }
      if (_lastRemoteSpeakingUids.isNotEmpty) {
        _lastRemoteSpeakingUids = const <String>{};
        onRemoteSpeakingUidsChanged?.call(const <String>{});
      }
      return;
    }

    var localSpeakingNow = false;
    final remoteSpeaking = <String>{};
    var checkedLocal = false;

    for (final entry in _peers.values) {
      try {
        final reports = await entry.pc.getStats();
        for (final report in reports) {
          final values = report.values;
          if (!checkedLocal &&
              !_isMuted &&
              !_isDeafened &&
              report.type == 'media-source' &&
              values['kind'] == 'audio') {
            checkedLocal = true;
            final level = values['audioLevel'];
            if (level is num && level.toDouble() > _speakingLevelThreshold) {
              localSpeakingNow = true;
            }
          }
          if (report.type == 'inbound-rtp' &&
              (values['kind'] == 'audio' || values['mediaType'] == 'audio')) {
            final level = values['audioLevel'];
            if (level is num && level.toDouble() > _speakingLevelThreshold) {
              remoteSpeaking.add(entry.uid);
            }
          }
        }
      } catch (_) {}
    }

    if (_disposed) return;

    final now = DateTime.now();
    if (localSpeakingNow) {
      _lastSpokeAt = now;
    }
    final smoothedLocal =
        !_isMuted &&
        !_isDeafened &&
        (localSpeakingNow ||
            (_lastSpokeAt != null &&
                now.difference(_lastSpokeAt!) <
                    const Duration(milliseconds: 900)));

    if (smoothedLocal != _lastLocalSpeaking) {
      _lastLocalSpeaking = smoothedLocal;
      onLocalSpeakingChanged?.call(smoothedLocal);
    }

    if (remoteSpeaking.length != _lastRemoteSpeakingUids.length ||
        !remoteSpeaking.containsAll(_lastRemoteSpeakingUids)) {
      _lastRemoteSpeakingUids = Set<String>.unmodifiable(remoteSpeaking);
      onRemoteSpeakingUidsChanged?.call(_lastRemoteSpeakingUids);
    }
  }

  @override
  Widget? buildLocalVideoView({bool mirror = true}) =>
      buildLocalVideoViewWithFit(mirror: mirror);

  Widget? buildLocalVideoViewWithFit({
    bool mirror = true,
    RTCVideoViewObjectFit objectFit =
        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
  }) {
    if (!_localRendererInitialized || !_hasLocalVideo) {
      return null;
    }
    return RTCVideoView(
      _localRenderer,
      key: ValueKey<String>('voice-local-${objectFit.name}'),
      mirror: mirror && _screenStream == null,
      objectFit: objectFit,
    );
  }

  @override
  Widget? buildRemoteVideoView(String peerUid) =>
      buildRemoteVideoViewWithFit(peerUid);

  Widget? buildRemoteVideoViewWithFit(
    String peerUid, {
    RTCVideoViewObjectFit objectFit =
        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
  }) {
    final entry = _peers[peerUid];
    if (entry == null || !entry.rendererInitialized || !entry.hasRemoteVideo) {
      return null;
    }
    return RTCVideoView(
      entry.renderer,
      key: ValueKey<String>('voice-remote-$peerUid-${objectFit.name}'),
      objectFit: objectFit,
    );
  }

  @override
  bool hasRemoteVideoFor(String peerUid) =>
      _peers[peerUid]?.hasRemoteVideo ?? false;

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _stopMediaProjectionService();

    final screen = _screenStream;
    _screenStream = null;
    if (screen != null) {
      for (final track in screen.getTracks()) {
        await track.stop();
      }
      await screen.dispose();
    }

    final local = _localStream;
    _localStream = null;
    _cameraTrackBackup = null;
    if (local != null) {
      for (final track in local.getTracks()) {
        await track.stop();
      }
      await local.dispose();
    }

    final peerIds = _peers.keys.toList(growable: false);
    for (final uid in peerIds) {
      await _closePeer(uid);
    }

    if (_localRendererInitialized) {
      _localRenderer.srcObject = null;
      await _localRenderer.dispose();
      _localRendererInitialized = false;
    }
    _hasLocalVideo = false;
    _lastLocalSpeaking = false;
    _lastRemoteSpeakingUids = const <String>{};
  }
}
