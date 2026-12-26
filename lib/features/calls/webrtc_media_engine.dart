import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import 'call_model.dart';

class PermissionHandlerCallPermissions implements CallPermissionService {
  const PermissionHandlerCallPermissions();

  @override
  Future<CallPermissionResult> ensureMicrophone() async {
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (status.isGranted) {
        return const CallPermissionResult.ok();
      }
      if (status.isPermanentlyDenied) {
        return const CallPermissionResult(
          granted: false,
          permanentlyDenied: true,
          message:
              'Mikrofon izni kalıcı olarak reddedildi. Ayarlardan izin verin.',
        );
      }
      return const CallPermissionResult(
        granted: false,
        message: 'Arama için mikrofon izni gerekli.',
      );
    } on PlatformException catch (error) {
      return CallPermissionResult(
        granted: false,
        message: 'Mikrofon izni kontrol edilemedi (Kod: ${error.code}).',
      );
    } catch (_) {
      return const CallPermissionResult(
        granted: false,
        message: 'Mikrofon izni alınamadı. Lütfen tekrar deneyin.',
      );
    }
  }

  @override
  Future<CallPermissionResult> ensureCamera() async {
    try {
      var status = await Permission.camera.status;
      if (!status.isGranted) {
        status = await Permission.camera.request();
      }
      if (status.isGranted) {
        return const CallPermissionResult.ok();
      }
      if (status.isPermanentlyDenied) {
        return const CallPermissionResult(
          granted: false,
          permanentlyDenied: true,
          message:
              'Kamera izni kalıcı olarak reddedildi. Ayarlardan izin verin.',
        );
      }
      return const CallPermissionResult(
        granted: false,
        message: 'Görüntülü arama için kamera izni gerekli.',
      );
    } on PlatformException catch (error) {
      return CallPermissionResult(
        granted: false,
        message: 'Kamera izni kontrol edilemedi (Kod: ${error.code}).',
      );
    } catch (_) {
      return const CallPermissionResult(
        granted: false,
        message: 'Kamera izni alınamadı. Lütfen tekrar deneyin.',
      );
    }
  }
}

class WebRtcCallMediaEngine implements CallMediaEngine {
  WebRtcCallMediaEngine({this.extraTurnServers = CallIceConfig.turnServers});

  static const MethodChannel _screenShareChannel = MethodChannel(
    'com.nerooo58.mobileapp/screen_share',
  );

  final List<CallTurnServerConfig> extraTurnServers;

  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  MediaStream? _screenStream;
  MediaStreamTrack? _cameraTrackBackup;
  RTCRtpSender? _videoSender;
  int _localVideoRevision = 0;
  int _remoteVideoRevision = 0;
  bool _renderersInitialized = false;
  bool _hasLocalVideo = false;
  bool _hasRemoteVideo = false;
  bool _screenServiceStarted = false;
  bool _lastVideoTrackNeedsRenegotiation = true;
  bool _disposed = false;

  bool get lastVideoTrackNeedsRenegotiation => _lastVideoTrackNeedsRenegotiation;

  @override
  bool get hasLocalVideo => _hasLocalVideo;

  @override
  bool get hasRemoteVideo => _hasRemoteVideo;

  @override
  ValueChanged<CallIceCandidateData>? onLocalIceCandidate;

  @override
  ValueChanged<CallConnectionQuality>? onConnectionQualityChanged;

  @override
  VoidCallback? onConnected;

  @override
  VoidCallback? onLocalMediaChanged;

  @override
  VoidCallback? onRemoteMediaChanged;

  @override
  VoidCallback? onDisconnected;

  @override
  Future<void> initialize({required bool enableVideo}) async {
    _disposed = false;
    await _ensureRenderers();

    final config = CallIceConfig.buildConfiguration(
      extraTurnServers: extraTurnServers,
    );
    final pc = await createPeerConnection(config);
    _peerConnection = pc;

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      final raw = candidate.candidate;
      if (_disposed || raw == null || raw.isEmpty) {
        return;
      }
      onLocalIceCandidate?.call(
        CallIceCandidateData(
          candidate: raw,
          sdpMid: candidate.sdpMid,
          sdpMLineIndex: candidate.sdpMLineIndex,
        ),
      );
    };

    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (_disposed) {
        return;
      }
      switch (state) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          onConnected?.call();
          onConnectionQualityChanged?.call(CallConnectionQuality.good);
        case RTCIceConnectionState.RTCIceConnectionStateChecking:
          onConnectionQualityChanged?.call(CallConnectionQuality.unknown);
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          onConnectionQualityChanged?.call(CallConnectionQuality.poor);
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
        case RTCIceConnectionState.RTCIceConnectionStateClosed:
          onConnectionQualityChanged?.call(CallConnectionQuality.poor);
          onDisconnected?.call();
        case RTCIceConnectionState.RTCIceConnectionStateNew:
        case RTCIceConnectionState.RTCIceConnectionStateCount:
          break;
      }
    };

    pc.onAddStream = (MediaStream stream) {
      if (_disposed) {
        return;
      }
      _attachRemoteStream(stream);
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (_disposed) {
        return;
      }
      if (event.streams.isNotEmpty) {
        _attachRemoteStream(event.streams.first);
      } else {
        unawaited(_attachFallbackRemoteTrack(event.track));
      }
    };

    pc.onRemoveStream = (MediaStream stream) {
      if (_disposed) {
        return;
      }
      if (_remoteStream?.id == stream.id) {
        _remoteStream = null;
        _remoteRenderer.srcObject = null;
        _hasRemoteVideo = false;
        _remoteVideoRevision++;
        onRemoteMediaChanged?.call();
      }
    };

    final mediaConstraints = <String, Object?>{
      'audio': <String, Object?>{
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': enableVideo
          ? <String, Object?>{
              'facingMode': 'user',
              'width': <String, Object?>{'ideal': 1280},
              'height': <String, Object?>{'ideal': 720},
              'frameRate': <String, Object?>{'ideal': 24},
            }
          : false,
    };

    final stream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
    _localStream = stream;
    _localRenderer.srcObject = stream;
    _hasLocalVideo = stream.getVideoTracks().isNotEmpty;
    if (_hasLocalVideo) {
      _cameraTrackBackup = stream.getVideoTracks().first;
    }

    for (final track in stream.getTracks()) {
      final sender = await pc.addTrack(track, stream);
      if (track.kind == 'video') {
        _videoSender = sender;
      }
    }

    await setSpeakerphoneOn(enableVideo);
  }

  void _attachRemoteStream(MediaStream stream) {
    _remoteStream = stream;
    _remoteRenderer.srcObject = stream;
    final videoTracks = stream.getVideoTracks();
    for (final track in videoTracks) {
      track.onUnMute = () {
        if (_disposed) return;
        _hasRemoteVideo = true;
        _remoteRenderer.srcObject = _remoteStream;
        _remoteVideoRevision++;
        onRemoteMediaChanged?.call();
      };
      track.onEnded = () {
        if (_disposed) return;
        final activeTracks = _remoteStream?.getVideoTracks() ?? const [];
        _hasRemoteVideo = activeTracks.any((t) => t.enabled);
        _remoteVideoRevision++;
        onRemoteMediaChanged?.call();
      };
    }
    _hasRemoteVideo = videoTracks.any((t) => t.enabled);
    _remoteVideoRevision++;
    onRemoteMediaChanged?.call();
  }

  Future<void> _attachFallbackRemoteTrack(MediaStreamTrack track) async {
    final existing = _remoteStream;
    final stream = existing ?? await createLocalMediaStream('remote-fallback');
    if (_disposed) {
      return;
    }
    await stream.addTrack(track);
    if (_disposed) {
      return;
    }
    _attachRemoteStream(stream);
  }

  Future<void> _ensureRenderers() async {
    if (_renderersInitialized) {
      return;
    }
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  @override
  Future<CallSessionDescription> createOffer() async {
    final pc = _peerConnection;
    if (pc == null) {
      throw const CallOperationException(
        'Bağlantı motoru hazır değil.',
        code: 'peer-not-ready',
      );
    }
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    return CallSessionDescription(
      type: offer.type ?? 'offer',
      sdp: offer.sdp ?? '',
    );
  }

  @override
  Future<CallSessionDescription> acceptOfferAndCreateAnswer(
    CallSessionDescription offer,
  ) async {
    final pc = _peerConnection;
    if (pc == null) {
      throw const CallOperationException(
        'Bağlantı motoru hazır değil.',
        code: 'peer-not-ready',
      );
    }
    await pc.setRemoteDescription(RTCSessionDescription(offer.sdp, offer.type));
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    return CallSessionDescription(
      type: answer.type ?? 'answer',
      sdp: answer.sdp ?? '',
    );
  }

  @override
  Future<void> applyRemoteAnswer(CallSessionDescription answer) async {
    final pc = _peerConnection;
    if (pc == null) {
      return;
    }
    await pc.setRemoteDescription(
      RTCSessionDescription(answer.sdp, answer.type),
    );
  }

  @override
  Future<void> addRemoteIceCandidate(CallIceCandidateData candidate) async {
    final pc = _peerConnection;
    if (pc == null) {
      return;
    }
    try {
      await pc.addCandidate(
        RTCIceCandidate(
          candidate.candidate,
          candidate.sdpMid,
          candidate.sdpMLineIndex,
        ),
      );
    } catch (_) {
      // Ignore late or duplicate ICE candidates safely.
    }
  }

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    final stream = _localStream;
    if (stream == null) {
      return;
    }
    for (final track in stream.getAudioTracks()) {
      track.enabled = !muted;
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool speakerOn) async {
    try {
      await Helper.setSpeakerphoneOn(speakerOn);
    } catch (_) {
      // Audio route switching is best-effort across devices.
    }
  }

  @override
  Future<bool> setCameraEnabled(bool enabled) async {
    final pc = _peerConnection;
    final stream = _localStream;
    if (pc == null || stream == null) {
      return false;
    }

    final existingTracks = stream.getVideoTracks();
    if (!enabled) {
      for (final track in existingTracks) {
        track.enabled = false;
      }
      _hasLocalVideo = false;
      _localVideoRevision++;
      onLocalMediaChanged?.call();
      return false;
    }

    if (existingTracks.isNotEmpty) {
      for (final track in existingTracks) {
        track.enabled = true;
      }
      final primaryTrack = existingTracks.first;
      _cameraTrackBackup = primaryTrack;
      final senders = await pc.getSenders();
      final videoSender = _findVideoSender(senders);
      if (videoSender != null) {
        await videoSender.replaceTrack(primaryTrack);
        _lastVideoTrackNeedsRenegotiation = false;
      } else {
        _videoSender = await pc.addTrack(primaryTrack, stream);
        _lastVideoTrackNeedsRenegotiation = true;
      }
      await _tuneVideoSenderForLowLatency(
        videoSender ?? _videoSender,
        isScreenShare: false,
      );
      _localRenderer.srcObject = stream;
      _hasLocalVideo = true;
      _localVideoRevision++;
      onLocalMediaChanged?.call();
      return true;
    }

    final camStream = await navigator.mediaDevices.getUserMedia(
      <String, Object?>{
        'audio': false,
        'video': <String, Object?>{
          'facingMode': 'user',
          'width': <String, Object?>{'ideal': 960},
          'height': <String, Object?>{'ideal': 540},
          'frameRate': <String, Object?>{'ideal': 24},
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
    final senders = await pc.getSenders();
    final videoSender = _findVideoSender(senders);
    if (videoSender != null) {
      await videoSender.replaceTrack(newTrack);
      _lastVideoTrackNeedsRenegotiation = false;
    } else {
      _videoSender = await pc.addTrack(newTrack, stream);
      _lastVideoTrackNeedsRenegotiation = true;
    }
    await _tuneVideoSenderForLowLatency(
      videoSender ?? _videoSender,
      isScreenShare: false,
    );
    _localRenderer.srcObject = stream;
    _hasLocalVideo = true;
    _localVideoRevision++;
    onLocalMediaChanged?.call();
    return true;
  }

  @override
  Future<void> switchCamera() async {
    final stream = _localStream;
    if (stream == null) {
      return;
    }
    final videoTracks = stream.getVideoTracks();
    if (videoTracks.isEmpty) {
      return;
    }
    try {
      await Helper.switchCamera(videoTracks.first);
    } catch (_) {
      // Some emulators/tablets expose only one camera.
    }
  }

  @override
  Future<void> startScreenShare() async {
    final pc = _peerConnection;
    if (pc == null) {
      throw const CallOperationException(
        'Aktif bağlantı olmadan ekran paylaşılamaz.',
        code: 'peer-not-ready',
      );
    }
    String? serviceError;
    if (Platform.isAndroid) {
      try {
        final started = await _screenShareChannel.invokeMethod<bool>(
          'startMediaProjectionService',
        );
        _screenServiceStarted = started ?? false;
      } on PlatformException catch (error) {
        _screenServiceStarted = false;
        serviceError = error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : error.code;
      }
    }

    try {
      final displayStream = await _requestLowLatencyDisplayStream();
      final screenTracks = displayStream.getVideoTracks();
      if (screenTracks.isEmpty) {
        await displayStream.dispose();
        await _stopMediaProjectionService();
        throw const CallOperationException(
          'Ekran görüntüsü akışı başlatılamadı (video izi bulunamadı).',
          code: 'no-screen-track',
        );
      }
      _screenStream = displayStream;
      final screenTrack = screenTracks.first;

      final senders = await pc.getSenders();
      final videoSender = _findVideoSender(senders);
      if (videoSender != null) {
        await videoSender.replaceTrack(screenTrack);
        _lastVideoTrackNeedsRenegotiation = false;
      } else {
        _videoSender = await pc.addTrack(screenTrack, displayStream);
        _lastVideoTrackNeedsRenegotiation = true;
      }
      await _tuneVideoSenderForLowLatency(
        videoSender ?? _videoSender,
        isScreenShare: true,
      );
      _localRenderer.srcObject = displayStream;
      _hasLocalVideo = true;
      _localVideoRevision++;
      onLocalMediaChanged?.call();
    } on CallOperationException {
      rethrow;
    } on PlatformException catch (error) {
      final lastNativeError = await _readLastMediaProjectionError();
      await _stopMediaProjectionService();
      final detail = _combineErrorDetail(
        primary: error.message,
        secondary: lastNativeError ?? serviceError,
      );
      throw CallOperationException(
        detail == null
            ? 'Ekran paylaşımı izni reddedildi veya başlatılamadı.'
            : 'Ekran paylaşımı başlatılamadı: $detail',
        code: error.code,
      );
    } catch (error) {
      final lastNativeError = await _readLastMediaProjectionError();
      await _stopMediaProjectionService();
      final detail = _combineErrorDetail(
        primary: error.toString(),
        secondary: lastNativeError ?? serviceError,
      );
      throw CallOperationException(
        detail == null
            ? 'Ekran paylaşımı başlatılamadı.'
            : 'Ekran paylaşımı başlatılamadı: $detail',
        code: error.runtimeType.toString(),
      );
    }
  }

  @override
  Future<void> stopScreenShare() async {
    final screenStream = _screenStream;
    _screenStream = null;
    if (screenStream != null) {
      for (final track in screenStream.getTracks()) {
        await track.stop();
      }
      await screenStream.dispose();
    }

    final pc = _peerConnection;
    final backup = _cameraTrackBackup;
    if (pc != null) {
      final senders = await pc.getSenders();
      final videoSender = _findVideoSender(senders);
      if (videoSender != null) {
        await videoSender.replaceTrack(backup);
        _lastVideoTrackNeedsRenegotiation = false;
        if (backup != null && backup.enabled) {
          await _tuneVideoSenderForLowLatency(
            videoSender,
            isScreenShare: false,
          );
        }
      } else {
        _lastVideoTrackNeedsRenegotiation = false;
      }
    }

    if (_localStream != null) {
      _localRenderer.srcObject = _localStream;
      _hasLocalVideo = backup != null && backup.enabled;
    } else {
      _hasLocalVideo = false;
    }
    _localVideoRevision++;
    onLocalMediaChanged?.call();

    await _stopMediaProjectionService();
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
    RTCRtpSender? sender, {
    required bool isScreenShare,
  }) async {
    if (sender == null) return;
    try {
      final params = sender.parameters;
      final encodings = params.encodings;
      if (encodings == null || encodings.isEmpty) return;
      for (final encoding in encodings) {
        encoding.maxBitrate = isScreenShare ? 1200000 : 800000;
        encoding.maxFramerate = isScreenShare ? 24 : 20;
        encoding.scaleResolutionDownBy = 1.0;
        encoding.networkPriority = RTCPriorityType.high;
      }
      params.degradationPreference =
          RTCDegradationPreference.MAINTAIN_FRAMERATE;
      await sender.setParameters(params);
    } catch (_) {
      // Encoding tuning is best-effort across Android WebRTC builds.
    }
  }

  RTCRtpSender? _findVideoSender(List<RTCRtpSender> senders) {
    final cached = _videoSender;
    if (cached != null) {
      for (final sender in senders) {
        if (sender.senderId == cached.senderId) {
          return sender;
        }
      }
    }
    for (final sender in senders) {
      if (sender.track?.kind == 'video') {
        _videoSender = sender;
        return sender;
      }
    }
    return cached;
  }

  Future<String?> _readLastMediaProjectionError() async {
    if (!Platform.isAndroid) {
      return null;
    }
    try {
      final raw = await _screenShareChannel
          .invokeMethod<String>('getLastMediaProjectionError')
          .timeout(const Duration(milliseconds: 300));
      final trimmed = raw?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  String? _combineErrorDetail({String? primary, String? secondary}) {
    final p = primary?.trim();
    final s = secondary?.trim();
    if (s != null && s.isNotEmpty && p != null && p.isNotEmpty && p != s) {
      return '$p ($s)';
    }
    if (p != null && p.isNotEmpty) {
      return p;
    }
    if (s != null && s.isNotEmpty) {
      return s;
    }
    return null;
  }

  Future<void> _stopMediaProjectionService() async {
    if (!Platform.isAndroid || !_screenServiceStarted) {
      return;
    }
    _screenServiceStarted = false;
    try {
      await _screenShareChannel.invokeMethod<bool>(
        'stopMediaProjectionService',
      );
    } catch (_) {
      // Stopping foreground service is best-effort during cleanup.
    }
  }

  @override
  Future<CallConnectionQuality> sampleConnectionQuality() async {
    final pc = _peerConnection;
    if (pc == null) {
      return CallConnectionQuality.unknown;
    }
    try {
      final reports = await pc.getStats();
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
        return CallConnectionQuality.unknown;
      }
      if ((rttSeconds != null && rttSeconds > 0.35) ||
          (lossRatio != null && lossRatio > 0.08)) {
        return CallConnectionQuality.poor;
      }
      if ((rttSeconds != null && rttSeconds > 0.16) ||
          (lossRatio != null && lossRatio > 0.03)) {
        return CallConnectionQuality.fair;
      }
      return CallConnectionQuality.good;
    } catch (_) {
      return CallConnectionQuality.unknown;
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
    if (!_renderersInitialized || !_hasLocalVideo) {
      return null;
    }
    return RTCVideoView(
      _localRenderer,
      key: ValueKey<String>('local-$_localVideoRevision-${objectFit.name}'),
      mirror: mirror && _screenStream == null,
      objectFit: objectFit,
    );
  }

  @override
  Widget? buildRemoteVideoView() => buildRemoteVideoViewWithFit();

  Widget? buildRemoteVideoViewWithFit({
    RTCVideoViewObjectFit objectFit =
        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
  }) {
    if (!_renderersInitialized || !_hasRemoteVideo) {
      return null;
    }
    return RTCVideoView(
      _remoteRenderer,
      key: ValueKey<String>('remote-$_remoteVideoRevision-${objectFit.name}'),
      objectFit: objectFit,
    );
  }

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
    _remoteStream = null;
    _cameraTrackBackup = null;
    _videoSender = null;
    if (local != null) {
      for (final track in local.getTracks()) {
        await track.stop();
      }
      await local.dispose();
    }

    final pc = _peerConnection;
    _peerConnection = null;
    if (pc != null) {
      await pc.close();
      await pc.dispose();
    }

    if (_renderersInitialized) {
      _localRenderer.srcObject = null;
      _remoteRenderer.srcObject = null;
      await _localRenderer.dispose();
      await _remoteRenderer.dispose();
      _renderersInitialized = false;
    }

    _hasLocalVideo = false;
    _hasRemoteVideo = false;
  }
}
