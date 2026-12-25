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
  MediaStream? _screenStream;
  MediaStreamTrack? _cameraTrackBackup;
  bool _renderersInitialized = false;
  bool _hasLocalVideo = false;
  bool _hasRemoteVideo = false;
  bool _screenServiceStarted = false;
  bool _disposed = false;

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

    pc.onTrack = (RTCTrackEvent event) {
      if (_disposed) {
        return;
      }
      if (event.streams.isNotEmpty) {
        final stream = event.streams.first;
        _remoteRenderer.srcObject = stream;
        _hasRemoteVideo = stream.getVideoTracks().any((t) => t.enabled);
      } else if (event.track.kind == 'video') {
        _hasRemoteVideo = event.track.enabled;
      }
      onRemoteMediaChanged?.call();
    };

    pc.onRemoveStream = (MediaStream _) {
      if (_disposed) {
        return;
      }
      _remoteRenderer.srcObject = null;
      _hasRemoteVideo = false;
      onRemoteMediaChanged?.call();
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
      await pc.addTrack(track, stream);
    }

    await setSpeakerphoneOn(enableVideo);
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
      return false;
    }

    if (existingTracks.isNotEmpty) {
      for (final track in existingTracks) {
        track.enabled = true;
      }
      _hasLocalVideo = true;
      return true;
    }

    final camStream = await navigator.mediaDevices.getUserMedia(
      <String, Object?>{
        'audio': false,
        'video': <String, Object?>{
          'facingMode': 'user',
          'width': <String, Object?>{'ideal': 1280},
          'height': <String, Object?>{'ideal': 720},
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
    } else {
      await pc.addTrack(newTrack, stream);
    }
    _localRenderer.srcObject = stream;
    _hasLocalVideo = true;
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
      final displayStream = await navigator.mediaDevices.getDisplayMedia(
        <String, Object?>{'video': true, 'audio': false},
      );
      final screenTracks = displayStream.getVideoTracks();
      if (screenTracks.isEmpty) {
        await displayStream.dispose();
        await _stopMediaProjectionService();
        throw const CallOperationException(
          'Ekran görüntüsü akışı başlatılamadı.',
          code: 'no-screen-track',
        );
      }
      _screenStream = displayStream;
      final screenTrack = screenTracks.first;

      final senders = await pc.getSenders();
      final videoSender = _findVideoSender(senders);
      if (videoSender != null) {
        await videoSender.replaceTrack(screenTrack);
      } else {
        await pc.addTrack(screenTrack, displayStream);
      }
      _localRenderer.srcObject = displayStream;
      _hasLocalVideo = true;
    } on CallOperationException {
      rethrow;
    } on PlatformException catch (error) {
      await _stopMediaProjectionService();
      throw CallOperationException(
        'Ekran paylaşımı izni reddedildi veya başlatılamadı.',
        code: error.code,
      );
    } catch (error) {
      await _stopMediaProjectionService();
      throw CallOperationException(
        'Ekran paylaşımı başlatılamadı.',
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
      }
    }

    if (_localStream != null) {
      _localRenderer.srcObject = _localStream;
      _hasLocalVideo = backup != null && backup.enabled;
    } else {
      _hasLocalVideo = false;
    }

    await _stopMediaProjectionService();
  }

  RTCRtpSender? _findVideoSender(List<RTCRtpSender> senders) {
    for (final sender in senders) {
      if (sender.track?.kind == 'video') {
        return sender;
      }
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
  Widget? buildLocalVideoView({bool mirror = true}) {
    if (!_renderersInitialized || !_hasLocalVideo) {
      return null;
    }
    return RTCVideoView(
      _localRenderer,
      mirror: mirror && _screenStream == null,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    );
  }

  @override
  Widget? buildRemoteVideoView() {
    if (!_renderersInitialized || !_hasRemoteVideo) {
      return null;
    }
    return RTCVideoView(
      _remoteRenderer,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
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
    _cameraTrackBackup = null;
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
