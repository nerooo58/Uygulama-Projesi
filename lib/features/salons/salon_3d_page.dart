import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/theme/premium_theme.dart';
import '../calls/call_controller.dart';
import '../voice/voice_room_controller.dart';
import 'salon_asset_server.dart';
import 'salon_model.dart';
import 'salon_repository.dart';
import 'salon_voice_controller.dart';

class _CinemaProgress {
  const _CinemaProgress({required this.positionSec, required this.durationSec});

  final double positionSec;
  final double durationSec;
}

class Salon3dPage extends StatefulWidget {
  const Salon3dPage({
    required this.serverId,
    required this.initialSalon,
    required this.currentUid,
    required this.displayName,
    required this.character,
    required this.canManageVideo,
    this.memberNames = const <String, String>{},
    this.repository,
    this.voiceController,
    super.key,
  });

  final String serverId;
  final SalonRecord initialSalon;
  final String currentUid;
  final String displayName;
  final SalonCharacterOption character;
  final bool canManageVideo;
  final Map<String, String> memberNames;
  final SalonDataSource? repository;
  final SalonVoiceController? voiceController;

  @override
  State<Salon3dPage> createState() => _Salon3dPageState();
}

class _Salon3dPageState extends State<Salon3dPage> with WidgetsBindingObserver {
  static const Duration _sceneReadyTimeout = Duration(seconds: 14);

  late final SalonDataSource _repository;
  late final SalonVoiceController _salonVoice;
  late final bool _ownsSalonVoice;
  final SalonAssetServer _assetServer = SalonAssetServer();
  late SalonRecord _salon;
  late final ValueNotifier<SalonRecord> _salonNotifier;
  final ValueNotifier<_CinemaProgress> _videoProgress =
      ValueNotifier<_CinemaProgress>(
        const _CinemaProgress(positionSec: 0, durationSec: 0),
      );

  WebViewController? _webController;
  StreamSubscription<SalonRecord?>? _salonSub;
  StreamSubscription<List<SalonAvatarState>>? _avatarsSub;
  StreamSubscription<List<SalonAvatarState>>? _fsAvatarsSub;
  StreamSubscription<List<SalonLogEntry>>? _logsSub;
  StreamSubscription<int>? _timeOffsetSub;
  VoiceRoomController? _voiceController;
  Timer? _sceneReadyTimer;
  Timer? _heartbeatTimer;
  Timer? _firestoreAvatarTrailingTimer;

  final ValueNotifier<List<SalonLogEntry>> _salonLogs =
      ValueNotifier<List<SalonLogEntry>>(const <SalonLogEntry>[]);
  final ScrollController _logScrollController = ScrollController();
  final List<SalonLogEntry> _localFallbackLogs = <SalonLogEntry>[];
  final Set<String> _evictingUids = <String>{};
  final Map<String, int> _rtdbLastSeenLocalMs = <String, int>{};
  final Map<String, int> _lastAcceptedSeqByUid = <String, int>{};
  List<SalonAvatarState> _latestAvatars = const <SalonAvatarState>[];
  List<SalonAvatarState> _latestFirestoreAvatars = const <SalonAvatarState>[];
  SalonAvatarState? _pendingRtdbState;
  SalonAvatarState? _pendingFsState;
  bool _rtdbWriteInFlight = false;
  bool _fsWriteInFlight = false;
  String _lastPushedAvatarsJson = '';
  String? _lastFsSyncedAnimState;
  int? _lastFsSyncedSeatIndex;
  int _lastFirestoreAvatarSyncMs = 0;
  int _localAvatarSeq = 0;
  int _serverTimeOffsetMs = 0;
  int _localLogSeq = 0;
  String _lastVideoKey = '';
  String _lastLightingKey = '';
  int _videoAnchorMs = 0;
  bool _rtdbHealthy = true;
  bool _logsFallbackActive = false;
  bool _isLogsExpanded = true;
  bool _joinedLogSent = false;
  bool _sceneReady = false;
  bool _isBootstrapping = true;
  bool _hasLeftCleanup = false;
  bool _orientationRestored = false;
  bool _isFocusMode = false;
  bool _isHudHidden = false;
  bool _isLocalMuted = false;
  String _loadingStage = 'Salona bağlanılıyor...';
  String? _bootError;
  String? _bootErrorCode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = widget.repository ?? FirebaseSalonRepository();
    _salon = widget.initialSalon;
    _salonNotifier = ValueNotifier<SalonRecord>(_salon);
    _lastVideoKey = _buildVideoKey(_salon);
    _lastLightingKey = _buildLightingKey(_salon);
    _videoAnchorMs =
        _salon.updatedAt?.millisecondsSinceEpoch ??
        DateTime.now().millisecondsSinceEpoch;
    if (widget.voiceController != null) {
      _salonVoice = widget.voiceController!;
      _ownsSalonVoice = false;
    } else {
      _salonVoice = SalonVoiceController(
        salonId: _salon.id,
        currentUid: widget.currentUid,
        serverId: widget.serverId,
      );
      _ownsSalonVoice = true;
    }
    _salonVoice.addListener(_onSalonVoiceChanged);
    unawaited(_enterLandscapeMode());
    unawaited(_bootstrap());
  }

  String _buildVideoKey(SalonRecord record) =>
      '${record.videoId}|${record.isPlaying}|${record.positionSec.toStringAsFixed(2)}|${record.videoSeq}';

  String _buildLightingKey(SalonRecord record) =>
      '${record.lightsOn}|${record.lightColor}|${record.lightBrightness.toStringAsFixed(2)}';

  int _serverNowMs() =>
      DateTime.now().millisecondsSinceEpoch + _serverTimeOffsetMs;

  double _estimatedVideoPosition(SalonRecord record) {
    if (!record.hasVideo) return 0;
    var pos = record.positionSec;
    if (record.isPlaying && _videoAnchorMs > 0) {
      final elapsedSec = (_serverNowMs() - _videoAnchorMs) / 1000.0;
      if (elapsedSec > 0) {
        pos += elapsedSec;
      }
    }
    final dur = _videoProgress.value.durationSec;
    if (dur > 0) {
      return pos.clamp(0.0, dur);
    }
    return pos.clamp(0.0, 86400.0);
  }

  Future<void> _enterLandscapeMode() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {}
  }

  Future<void> _restoreOrientation() async {
    if (_orientationRestored) return;
    _orientationRestored = true;
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    } catch (_) {}
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextVoice = VoiceRoomScope.maybeOf(context);
    if (_voiceController != nextVoice) {
      _voiceController?.removeListener(_onVoiceChanged);
      _voiceController = nextVoice;
      _voiceController?.addListener(_onVoiceChanged);
      _pushSpeakingUids();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!_sceneReady) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _evalJs('window.enanoSalon && window.enanoSalon.setAppPaused(true);');
      case AppLifecycleState.resumed:
        _evalJs('window.enanoSalon && window.enanoSalon.setAppPaused(false);');
        unawaited(
          _repository.sendHeartbeat(
            serverId: widget.serverId,
            salonId: _salon.id,
            uid: widget.currentUid,
            serverTimeOffsetMs: _serverTimeOffsetMs,
          ),
        );
        _pushRoomState(includeVideo: true, includeLighting: true);
        _pushAvatars();
        _pushSpeakingUids();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sceneReadyTimer?.cancel();
    _heartbeatTimer?.cancel();
    _firestoreAvatarTrailingTimer?.cancel();
    _voiceController?.removeListener(_onVoiceChanged);
    _salonVoice.removeListener(_onSalonVoiceChanged);
    if (_ownsSalonVoice) {
      _salonVoice.dispose();
    }
    _salonNotifier.dispose();
    _videoProgress.dispose();
    _salonLogs.dispose();
    _logScrollController.dispose();
    unawaited(_restoreOrientation());
    unawaited(_cleanupOnExit());
    super.dispose();
  }

  void _onSalonVoiceChanged() {
    if (mounted) {
      setState(() {});
    }
    _pushSpeakingUids();
  }

  void _startSceneReadyWatchdog() {
    _sceneReadyTimer?.cancel();
    _sceneReadyTimer = Timer(_sceneReadyTimeout, () {
      if (!mounted || _sceneReady || _bootError != null) return;
      setState(() {
        _isBootstrapping = false;
        _bootErrorCode = 'scene-timeout';
        _bootError =
            '3D sahne zamanında açılamadı. Cihaz grafik desteğini veya bağlantıyı kontrol edip tekrar deneyin.';
      });
    });
  }

  void _startHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(SalonLimits.heartbeatInterval, (_) {
      if (!mounted) return;
      unawaited(
        _repository.sendHeartbeat(
          serverId: widget.serverId,
          salonId: _salon.id,
          uid: widget.currentUid,
          serverTimeOffsetMs: _serverTimeOffsetMs,
        ),
      );
      _evictAnyStaleMembers(_salon);
    });
  }

  String _memberNameFor(String uid) {
    if (uid == widget.currentUid) {
      final selfName = widget.displayName.trim();
      return selfName.isNotEmpty ? selfName : 'Sen';
    }
    final fromMap = widget.memberNames[uid]?.trim();
    if (fromMap != null && fromMap.isNotEmpty) return fromMap;
    for (final a in _latestAvatars) {
      if (a.uid == uid && a.displayName.trim().isNotEmpty) {
        return a.displayName.trim();
      }
    }
    for (final a in _latestFirestoreAvatars) {
      if (a.uid == uid && a.displayName.trim().isNotEmpty) {
        return a.displayName.trim();
      }
    }
    return 'Oyuncu';
  }

  String get _actorName {
    final trimmed = widget.displayName.trim();
    return trimmed.isNotEmpty ? trimmed : 'Oyuncu';
  }

  void _pushLocalFallbackLog({
    required String actorUid,
    required String actorName,
    required SalonLogEventType eventType,
    required String message,
  }) {
    _localLogSeq += 1;
    _localFallbackLogs.add(
      SalonLogEntry(
        id: 'local-$_localLogSeq',
        actorUid: actorUid,
        actorName: actorName,
        eventType: eventType,
        message: message,
        createdAt: DateTime.now(),
      ),
    );
    if (_localFallbackLogs.length > 25) {
      _localFallbackLogs.removeAt(0);
    }
    _salonLogs.value = List<SalonLogEntry>.unmodifiable(_localFallbackLogs);
    _scrollLogsToBottom();
  }

  void _emitSalonLog(SalonLogEventType eventType, String message) {
    final actorName = _actorName;
    if (_logsFallbackActive) {
      _pushLocalFallbackLog(
        actorUid: widget.currentUid,
        actorName: actorName,
        eventType: eventType,
        message: message,
      );
      return;
    }
    unawaited(
      _repository
          .appendSalonLog(
            serverId: widget.serverId,
            salonId: _salon.id,
            actorUid: widget.currentUid,
            actorName: actorName,
            eventType: eventType,
            message: message,
          )
          .then((ok) {
            if (!ok && mounted) {
              _logsFallbackActive = true;
              _pushLocalFallbackLog(
                actorUid: widget.currentUid,
                actorName: actorName,
                eventType: eventType,
                message: message,
              );
            }
          }),
    );
  }

  void _scrollLogsToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_logScrollController.hasClients) return;
      _logScrollController.jumpTo(
        _logScrollController.position.maxScrollExtent,
      );
    });
  }

  void _recordDiffLogsIfFallback(SalonRecord prev, SalonRecord next) {
    if (!_logsFallbackActive) return;

    for (final uid in next.activeUids) {
      if (!prev.activeUids.contains(uid) && uid != widget.currentUid) {
        final name = _memberNameFor(uid);
        _pushLocalFallbackLog(
          actorUid: uid,
          actorName: name,
          eventType: SalonLogEventType.join,
          message: '$name salona katıldı',
        );
      }
    }
    for (final uid in prev.activeUids) {
      if (!next.activeUids.contains(uid) && uid != widget.currentUid) {
        final name = _memberNameFor(uid);
        _pushLocalFallbackLog(
          actorUid: uid,
          actorName: name,
          eventType: SalonLogEventType.leave,
          message: '$name salondan ayrıldı',
        );
      }
    }

    if (prev.videoId != next.videoId) {
      final ownerName = _memberNameFor(next.ownerUid);
      if (next.videoId.isEmpty) {
        _pushLocalFallbackLog(
          actorUid: next.ownerUid,
          actorName: ownerName,
          eventType: SalonLogEventType.videoClear,
          message: '$ownerName videoyu sildi',
        );
      } else {
        _pushLocalFallbackLog(
          actorUid: next.ownerUid,
          actorName: ownerName,
          eventType: SalonLogEventType.videoOpen,
          message: '$ownerName yeni video başlattı',
        );
      }
    } else if (next.hasVideo && prev.isPlaying != next.isPlaying) {
      final ownerName = _memberNameFor(next.ownerUid);
      _pushLocalFallbackLog(
        actorUid: next.ownerUid,
        actorName: ownerName,
        eventType: next.isPlaying
            ? SalonLogEventType.videoPlay
            : SalonLogEventType.videoPause,
        message: next.isPlaying
            ? '$ownerName videoyu oynattı'
            : '$ownerName videoyu durdurdu',
      );
    }

    if (prev.lightsOn != next.lightsOn) {
      _pushLocalFallbackLog(
        actorUid: next.ownerUid,
        actorName: 'Salon',
        eventType: next.lightsOn
            ? SalonLogEventType.lightsOn
            : SalonLogEventType.lightsOff,
        message: next.lightsOn
            ? 'Salon ışıkları açıldı'
            : 'Salon ışıkları kapatıldı',
      );
    }
  }

  void _evictAnyStaleMembers(SalonRecord record) {
    final staleUids = record.staleUidsAt(
      _serverNowMs(),
      excludeUid: widget.currentUid,
    );
    for (final staleUid in staleUids) {
      if (!_evictingUids.add(staleUid)) continue;
      final staleName = _memberNameFor(staleUid);
      unawaited(
        _repository
            .evictStaleMember(
              serverId: widget.serverId,
              salonId: record.id,
              actorUid: widget.currentUid,
              staleUid: staleUid,
              serverTimeOffsetMs: _serverTimeOffsetMs,
            )
            .then((_) {
              if (mounted) {
                _emitSalonLog(
                  SalonLogEventType.leave,
                  '$staleName salondan ayrıldı',
                );
              }
            })
            .whenComplete(() => _evictingUids.remove(staleUid)),
      );
    }
  }

  Future<void> _retryBootstrap() async {
    _sceneReadyTimer?.cancel();
    _heartbeatTimer?.cancel();
    _firestoreAvatarTrailingTimer?.cancel();
    await _salonSub?.cancel();
    await _avatarsSub?.cancel();
    await _fsAvatarsSub?.cancel();
    await _logsSub?.cancel();
    await _timeOffsetSub?.cancel();
    _salonSub = null;
    _avatarsSub = null;
    _fsAvatarsSub = null;
    _logsSub = null;
    _timeOffsetSub = null;
    _rtdbLastSeenLocalMs.clear();
    _lastAcceptedSeqByUid.clear();
    _lastPushedAvatarsJson = '';
    _pendingRtdbState = null;
    _pendingFsState = null;
    if (!mounted) return;
    setState(() {
      _sceneReady = false;
      _isBootstrapping = true;
      _bootError = null;
      _bootErrorCode = null;
      _loadingStage = 'Salona tekrar bağlanılıyor...';
    });
    await _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      if (mounted) {
        setState(() {
          _loadingStage = 'Karakter ayrılıyor...';
          _bootError = null;
          _bootErrorCode = null;
        });
      }
      final wasInside = _salon.containsUid(widget.currentUid);
      if (widget.repository == null && Firebase.apps.isNotEmpty) {
        await FirebaseSalonRepository.resolveDatabaseUrlAsync(Firebase.app());
      }
      await _repository.joinSalon(
        serverId: widget.serverId,
        salonId: _salon.id,
        uid: widget.currentUid,
        characterKey: widget.character.key,
      );
      if (!wasInside && !_joinedLogSent) {
        _joinedLogSent = true;
        _emitSalonLog(SalonLogEventType.join, '$_actorName salona katıldı');
      }

      if (!mounted) return;
      setState(() {
        _loadingStage = '3D sinema sahnesi yükleniyor...';
      });

      final entryUri = await _assetServer.start().timeout(
        const Duration(seconds: 6),
        onTimeout: () => throw const SalonOperationException(
          'Yerel 3D sahne sunucusu başlatılamadı.',
          code: 'asset-server-timeout',
        ),
      );
      if (!mounted) {
        await _assetServer.stop();
        return;
      }

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF070916))
        ..setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              if (!request.isMainFrame) {
                return NavigationDecision.navigate;
              }
              final uri = Uri.tryParse(request.url);
              if (uri != null &&
                  (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
                return NavigationDecision.navigate;
              }
              return NavigationDecision.prevent;
            },
            onWebResourceError: (error) {
              if (error.isForMainFrame == true && mounted && !_sceneReady) {
                _sceneReadyTimer?.cancel();
                setState(() {
                  _isBootstrapping = false;
                  _bootErrorCode = 'webview-error';
                  _bootError = '3D sahne yüklenemedi (${error.description}).';
                });
              }
            },
          ),
        )
        ..addJavaScriptChannel(
          'EnanoBridge',
          onMessageReceived: (msg) => _handleJsMessage(msg.message),
        );

      if (defaultTargetPlatform == TargetPlatform.android &&
          controller.platform is AndroidWebViewController) {
        final androidCtrl = controller.platform as AndroidWebViewController;
        await androidCtrl.setMediaPlaybackRequiresUserGesture(false);
      }

      await controller.loadRequest(entryUri);

      if (!mounted) return;
      setState(() {
        _webController = controller;
        _isBootstrapping = false;
      });

      _startSceneReadyWatchdog();
      _subscribeStreams();
      _startHeartbeatTimer();
      // Never block opening the 3D scene on Realtime Database connectivity.
      unawaited(_initializeRealtimeAvatar());
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      _sceneReadyTimer?.cancel();
      setState(() {
        _isBootstrapping = false;
        _bootErrorCode = error.code;
        _bootError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      _sceneReadyTimer?.cancel();
      setState(() {
        _isBootstrapping = false;
        _bootErrorCode = 'init-failed';
        _bootError = '3D Sinema Salonu başlatılamadı.';
      });
    }
  }

  Future<void> _initializeRealtimeAvatar() async {
    final seedState = SalonAvatarState(
      uid: widget.currentUid,
      x: 0.0,
      z: 5.8,
      rotY: 3.1416,
      animState: 'idle',
      characterKey: widget.character.key,
      displayName: _actorName,
    );
    try {
      await _repository.registerAvatarDisconnectCleanup(
        salonId: _salon.id,
        uid: widget.currentUid,
      );
      final rtdbOk = await _repository.updateMyAvatar(
        salonId: _salon.id,
        state: seedState,
      );
      _rtdbHealthy = rtdbOk;
    } catch (_) {
      _rtdbHealthy = false;
    }
    // Always write initial standing pose to Firestore fallback subcollection so
    // standing/walking peers remain visible immediately even if RTDB rules lag.
    unawaited(
      _repository.updateMyFirestoreAvatar(
        serverId: widget.serverId,
        salonId: _salon.id,
        state: seedState,
      ),
    );
  }

  bool _hasRemoteMemberMissingFromRtdb() {
    for (final uid in _salon.activeUids) {
      if (uid == widget.currentUid) continue;
      if (!_latestAvatars.any((a) => a.uid == uid)) {
        return true;
      }
    }
    return false;
  }

  void _flushRtdbAvatarWrite() {
    if (_rtdbWriteInFlight) return;
    final next = _pendingRtdbState;
    if (next == null) return;
    _pendingRtdbState = null;
    _rtdbWriteInFlight = true;
    unawaited(
      _repository
          .updateMyAvatar(salonId: _salon.id, state: next)
          .then((ok) {
            if (mounted) {
              _rtdbHealthy = ok;
            }
          })
          .catchError((_) {
            if (mounted) {
              _rtdbHealthy = false;
            }
          })
          .whenComplete(() {
            _rtdbWriteInFlight = false;
            if (!mounted) return;
            if (_pendingRtdbState != null) {
              _flushRtdbAvatarWrite();
            }
          }),
    );
  }

  void _flushFirestoreAvatarWrite() {
    if (_fsWriteInFlight) return;
    final next = _pendingFsState;
    if (next == null) return;
    _pendingFsState = null;
    _fsWriteInFlight = true;
    _lastFirestoreAvatarSyncMs = DateTime.now().millisecondsSinceEpoch;
    _lastFsSyncedAnimState = next.animState;
    _lastFsSyncedSeatIndex = next.seatIndex;
    unawaited(
      _repository
          .updateMyFirestoreAvatar(
            serverId: widget.serverId,
            salonId: _salon.id,
            state: next,
          )
          .catchError((_) {})
          .whenComplete(() {
            _fsWriteInFlight = false;
            if (!mounted) return;
            if (_pendingFsState != null) {
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              final waitMs = 180 - (nowMs - _lastFirestoreAvatarSyncMs);
              if (waitMs <= 0) {
                _flushFirestoreAvatarWrite();
              } else {
                _firestoreAvatarTrailingTimer?.cancel();
                _firestoreAvatarTrailingTimer = Timer(
                  Duration(milliseconds: waitMs),
                  () {
                    if (mounted) _flushFirestoreAvatarWrite();
                  },
                );
              }
            }
          }),
    );
  }

  void _publishLocalAvatarState(SalonAvatarState state) {
    _pendingRtdbState = state;
    _flushRtdbAvatarWrite();

    final discreteChanged =
        state.animState != _lastFsSyncedAnimState ||
        state.seatIndex != _lastFsSyncedSeatIndex;
    final needsFirestoreLiveSync =
        !_rtdbHealthy || _hasRemoteMemberMissingFromRtdb() || discreteChanged;
    if (!needsFirestoreLiveSync) return;

    _pendingFsState = state;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final minIntervalMs = discreteChanged ? 80 : 180;
    if (nowMs - _lastFirestoreAvatarSyncMs >= minIntervalMs) {
      _firestoreAvatarTrailingTimer?.cancel();
      _flushFirestoreAvatarWrite();
    } else {
      _firestoreAvatarTrailingTimer?.cancel();
      _firestoreAvatarTrailingTimer = Timer(
        Duration(milliseconds: minIntervalMs),
        () {
          if (!mounted) return;
          _flushFirestoreAvatarWrite();
        },
      );
    }
  }

  void _subscribeStreams() {
    _timeOffsetSub = _repository.watchServerTimeOffsetMs().listen((offsetMs) {
      if (!mounted) return;
      _serverTimeOffsetMs = offsetMs;
      _evalJs(
        'window.enanoSalon && window.enanoSalon.setServerTimeOffset($_serverTimeOffsetMs);',
      );
    }, onError: (_) {});

    _salonSub = _repository
        .watchSalon(serverId: widget.serverId, salonId: _salon.id)
        .listen((record) {
          if (!mounted) return;
          if (record == null) {
            _showNotice('Bu salon kapatıldı.');
            unawaited(_exitSalon());
            return;
          }

          final prevSalon = _salon;
          final nextVideoKey = _buildVideoKey(record);
          final nextLightingKey = _buildLightingKey(record);
          final shouldPushVideo = nextVideoKey != _lastVideoKey;
          final shouldPushLighting = nextLightingKey != _lastLightingKey;
          if (shouldPushVideo) {
            _lastVideoKey = nextVideoKey;
            _videoAnchorMs =
                record.updatedAt?.millisecondsSinceEpoch ?? _serverNowMs();
          }
          if (shouldPushLighting) {
            _lastLightingKey = nextLightingKey;
          }

          setState(() => _salon = record);
          _salonNotifier.value = record;
          _recordDiffLogsIfFallback(prevSalon, record);
          _pushRoomState(
            includeVideo: shouldPushVideo,
            includeLighting: shouldPushLighting,
          );
          _pushAvatars();
          _evictAnyStaleMembers(record);
        }, onError: (_) {});

    _avatarsSub = _repository.watchAvatars(_salon.id).listen(
      (avatars) {
        if (!mounted) return;
        _rtdbHealthy = true;
        final nowLocalMs = DateTime.now().millisecondsSinceEpoch;
        final prevByUid = <String, SalonAvatarState>{
          for (final a in _latestAvatars) a.uid: a,
        };
        for (final a in avatars) {
          if (a.uid == widget.currentUid) continue;
          final prev = prevByUid[a.uid];
          final changed =
              prev == null ||
              prev.seq != a.seq ||
              prev.updatedAtMs != a.updatedAtMs ||
              prev.x != a.x ||
              prev.z != a.z ||
              prev.rotY != a.rotY ||
              prev.animState != a.animState ||
              prev.seatIndex != a.seatIndex;
          if (changed) {
            _rtdbLastSeenLocalMs[a.uid] = nowLocalMs;
          }
        }
        _latestAvatars = avatars;
        _pushAvatars();
      },
      onError: (_) {
        if (!mounted) return;
        _rtdbHealthy = false;
        _pushAvatars();
      },
    );

    _fsAvatarsSub = _repository
        .watchFirestoreAvatars(serverId: widget.serverId, salonId: _salon.id)
        .listen((avatars) {
          if (!mounted) return;
          _latestFirestoreAvatars = avatars;
          _pushAvatars();
        }, onError: (_) {});

    _logsSub = _repository
        .watchSalonLogs(serverId: widget.serverId, salonId: _salon.id)
        .listen(
          (entries) {
            if (!mounted) return;
            _logsFallbackActive = false;
            _salonLogs.value = entries;
            _scrollLogsToBottom();
          },
          onError: (_) {
            if (!mounted) return;
            _logsFallbackActive = true;
          },
        );
  }

  void _onVoiceChanged() {
    _pushSpeakingUids();
  }

  void _handleJsMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'];
      if (type == 'scene_ready') {
        _sceneReadyTimer?.cancel();
        if (mounted && !_sceneReady) {
          setState(() {
            _sceneReady = true;
            _bootError = null;
            _bootErrorCode = null;
          });
        } else {
          _sceneReady = true;
        }
        _pushSelfIdentity();
        _evalJs(
          'window.enanoSalon && window.enanoSalon.setServerTimeOffset($_serverTimeOffsetMs);',
        );
        _evalJs('window.enanoSalon && window.enanoSalon.setMuted($_isLocalMuted);');
        _pushRoomState(includeVideo: true, includeLighting: true);
        _pushAvatars();
        _pushSpeakingUids();
      } else if (type == 'scene_error') {
        _sceneReadyTimer?.cancel();
        final detail = decoded['message'] is String
            ? (decoded['message'] as String).trim()
            : '';
        if (mounted && !_sceneReady) {
          setState(() {
            _isBootstrapping = false;
            _bootErrorCode = 'scene-error';
            _bootError = detail.isNotEmpty
                ? '3D sahne hatası: $detail'
                : '3D sahne başlatılırken bir hata oluştu.';
          });
        }
      } else if (type == 'avatar_state') {
        final x = decoded['x'];
        final z = decoded['z'];
        final rotY = decoded['rotY'];
        final animState = decoded['animState'];
        final seatIndex = decoded['seatIndex'];
        final rawSeq = decoded['seq'];
        final rawVx = decoded['vx'];
        final rawVz = decoded['vz'];
        if (x is num && z is num && rotY is num) {
          final nextSeq = rawSeq is num && rawSeq.toInt() > _localAvatarSeq
              ? rawSeq.toInt()
              : ++_localAvatarSeq;
          if (nextSeq > _localAvatarSeq) {
            _localAvatarSeq = nextSeq;
          }
          final vx = rawVx is num && rawVx.isFinite
              ? rawVx.toDouble().clamp(-8.0, 8.0)
              : 0.0;
          final vz = rawVz is num && rawVz.isFinite
              ? rawVz.toDouble().clamp(-8.0, 8.0)
              : 0.0;
          _publishLocalAvatarState(
            SalonAvatarState(
              uid: widget.currentUid,
              x: x.toDouble(),
              z: z.toDouble(),
              rotY: rotY.toDouble(),
              animState: animState is String ? animState : 'idle',
              characterKey: widget.character.key,
              displayName: _actorName,
              seatIndex: seatIndex is int ? seatIndex : null,
              seq: nextSeq,
              vx: vx,
              vz: vz,
            ),
          );
        }
      } else if (type == 'claim_seat') {
        final seatIndex = decoded['seatIndex'];
        if (seatIndex is int) {
          unawaited(_claimSeat(seatIndex));
        }
      } else if (type == 'stand_seat') {
        unawaited(_standSeat());
      } else if (type == 'open_screen_controls') {
        unawaited(_openCinemaControls());
      } else if (type == 'open_light_controls') {
        unawaited(_openLightControls());
      } else if (type == 'hud_show_requested') {
        if (mounted && _isHudHidden) {
          setState(() => _isHudHidden = false);
        }
      } else if (type == 'video_progress') {
        final pos = decoded['positionSec'];
        final dur = decoded['durationSec'];
        if (pos is num && dur is num) {
          _videoProgress.value = _CinemaProgress(
            positionSec: pos.toDouble().clamp(0.0, 86400.0),
            durationSec: dur.toDouble().clamp(0.0, 86400.0),
          );
        }
      } else if (type == 'video_error') {
        final msg = decoded['message'];
        if (msg is String && msg.trim().isNotEmpty) {
          _showNotice(msg.trim());
        }
      }
    } catch (_) {}
  }

  void _evalJs(String script) {
    if (!_sceneReady) return;
    final ctrl = _webController;
    if (ctrl == null) return;
    unawaited(ctrl.runJavaScript(script).catchError((_) {}));
  }

  void _pushSelfIdentity() {
    final payload = jsonEncode(<String, Object?>{
      'uid': widget.currentUid,
      'displayName': widget.displayName,
      'characterKey': widget.character.key,
    });
    _evalJs('window.enanoSalon && window.enanoSalon.initSelf($payload);');
  }

  void _pushRoomState({
    bool includeVideo = false,
    bool includeLighting = false,
  }) {
    final map = <String, Object?>{
      'seatOwners': _salon.seatOwners,
      'characterOwners': _salon.characterOwners,
    };
    if (includeLighting) {
      map['lighting'] = <String, Object?>{
        'lightsOn': _salon.lightsOn,
        'lightColor': _salon.lightColor,
        'lightBrightness': _salon.lightBrightness,
      };
    }
    if (includeVideo) {
      map['video'] = <String, Object?>{
        'videoId': _salon.videoId,
        'isPlaying': _salon.isPlaying,
        'positionSec': _salon.positionSec,
        'videoSeq': _salon.videoSeq,
        'updatedAtMs': _videoAnchorMs,
      };
    }
    final payload = jsonEncode(map);
    _evalJs('window.enanoSalon && window.enanoSalon.updateRoomState($payload);');
  }

  void _pushAvatars() {
    final rtdbByUid = <String, SalonAvatarState>{
      for (final a in _latestAvatars) a.uid: a,
    };
    final fsByUid = <String, SalonAvatarState>{
      for (final a in _latestFirestoreAvatars) a.uid: a,
    };

    final candidateUids = <String>{
      ..._salon.activeUids,
      ...rtdbByUid.keys,
    }..remove(widget.currentUid);

    final nowLocalMs = DateTime.now().millisecondsSinceEpoch;
    final merged = <Map<String, Object?>>[];
    var standingSlot = 0;

    for (final uid in candidateUids) {
      final isConfirmedActive = _salon.activeUids.contains(uid);
      final rtdb = rtdbByUid[uid];
      final fs = fsByUid[uid];
      if (!isConfirmedActive && rtdb == null) continue;

      final assignedChar = _salon.characterKeyForUid(uid) ??
          rtdb?.characterKey ??
          fs?.characterKey ??
          SalonCharacterCatalog.defaultKey;
      final label = _memberNameFor(uid);
      final seatIdx = _salon.seatIndexForUid(uid);

      if (seatIdx != null) {
        merged.add(<String, Object?>{
          'uid': uid,
          'displayName': label,
          'characterKey': assignedChar,
          'seatIndex': seatIdx,
          'animState': 'sit',
          'useSeatAnchor': true,
          'vx': 0.0,
          'vz': 0.0,
        });
        continue;
      }

      // Standing or walking: trust RTDB exclusively whenever it has updated
      // within the last 4 seconds so RTDB and stale Firestore docs never
      // ping-pong teleport avatars back and forth.
      final rtdbSeenAt = _rtdbLastSeenLocalMs[uid] ?? 0;
      final rtdbIsFresh =
          rtdb != null && (nowLocalMs - rtdbSeenAt <= 4000 || fs == null);
      final SalonAvatarState? livePose = rtdbIsFresh ? rtdb : (fs ?? rtdb);

      if (livePose != null) {
        if (rtdbIsFresh && livePose.seq > 0) {
          final lastSeq = _lastAcceptedSeqByUid[uid] ?? 0;
          if (livePose.seq < lastSeq && lastSeq - livePose.seq <= 5) {
            continue;
          }
          _lastAcceptedSeqByUid[uid] = livePose.seq;
        }
        final safeAnim = livePose.animState == 'sit' ? 'idle' : livePose.animState;
        merged.add(<String, Object?>{
          'uid': uid,
          'x': livePose.x,
          'z': livePose.z,
          'rotY': livePose.rotY,
          'vx': safeAnim == 'walk' ? livePose.vx : 0.0,
          'vz': safeAnim == 'walk' ? livePose.vz : 0.0,
          'seq': livePose.seq,
          'animState': safeAnim,
          'characterKey': assignedChar,
          'displayName': label,
          'seatIndex': null,
        });
      } else if (isConfirmedActive) {
        final offsetIndex = standingSlot++;
        final spawnX = ((offsetIndex % 5) - 2) * 0.85;
        merged.add(<String, Object?>{
          'uid': uid,
          'x': spawnX,
          'z': 5.6,
          'rotY': 3.1416,
          'vx': 0.0,
          'vz': 0.0,
          'animState': 'idle',
          'characterKey': assignedChar,
          'displayName': label,
          'seatIndex': null,
        });
      }
    }

    final payload = jsonEncode(merged);
    if (payload == _lastPushedAvatarsJson) return;
    _lastPushedAvatarsJson = payload;
    _evalJs('window.enanoSalon && window.enanoSalon.updateAvatars($payload);');
  }

  void _pushSpeakingUids() {
    final speaking = <String>{..._salonVoice.speakingUids};
    final serverParticipants = _voiceController?.activeParticipants ?? const [];
    for (final p in serverParticipants) {
      if (p.isSpeaking) {
        speaking.add(p.uid);
      }
    }
    final payload = jsonEncode(speaking.toList(growable: false));
    _evalJs(
      'window.enanoSalon && window.enanoSalon.updateSpeakingUids($payload);',
    );
  }

  Future<void> _toggleSalonMic() async {
    final callCtrl = CallScope.maybeOf(context);
    if (callCtrl != null && callCtrl.hasCall) {
      _showNotice('Aktif bir 1-1 aramanız varken salon mikrofonu açılamaz.');
      return;
    }
    if (!_salonVoice.isJoined &&
        _voiceController != null &&
        _voiceController!.isInRoom) {
      await _voiceController!.leaveRoom();
    }
    final ok = await _salonVoice.toggleMicrophone();
    if (!mounted) return;
    if (!ok && _salonVoice.lastError != null) {
      _showNotice(_salonVoice.lastError!);
    }
  }

  void _toggleLocalMute() {
    setState(() => _isLocalMuted = !_isLocalMuted);
    _evalJs('window.enanoSalon && window.enanoSalon.setMuted($_isLocalMuted);');
  }

  void _toggleFocusMode() {
    final next = !_isFocusMode;
    setState(() {
      _isFocusMode = next;
      if (next) _isHudHidden = false;
    });
    if (next) {
      _evalJs('window.enanoSalon && window.enanoSalon.setHudHidden(false);');
    }
    _evalJs(
      'window.enanoSalon && window.enanoSalon.setFocusMode($_isFocusMode);',
    );
  }

  void _setHudHidden(bool hidden) {
    if (_isHudHidden == hidden) return;
    setState(() => _isHudHidden = hidden);
    _evalJs(
      'window.enanoSalon && window.enanoSalon.setHudHidden($_isHudHidden);',
    );
  }

  Future<void> _claimSeat(int seatIndex) async {
    try {
      await _repository.claimSeat(
        serverId: widget.serverId,
        salonId: _salon.id,
        uid: widget.currentUid,
        seatIndex: seatIndex,
      );
      _emitSalonLog(
        SalonLogEventType.seatClaim,
        '$_actorName Koltuk ${seatIndex + 1}\'e oturdu',
      );
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      _showNotice(error.diagnosticMessage);
    }
  }

  Future<void> _standSeat() async {
    try {
      await _repository.releaseSeat(
        serverId: widget.serverId,
        salonId: _salon.id,
        uid: widget.currentUid,
      );
      _emitSalonLog(
        SalonLogEventType.seatLeave,
        '$_actorName koltuktan kalktı',
      );
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      _showNotice(error.diagnosticMessage);
    }
  }

  String _formatShortClock(double rawSeconds) {
    final total = rawSeconds.isFinite && rawSeconds > 0
        ? rawSeconds.floor()
        : 0;
    final hours = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    final secs = total % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  Future<void> _seekVideo(
    double seconds, {
    SalonLogEventType? logEventType,
  }) async {
    if (!_salon.hasVideo) return;
    final dur = _videoProgress.value.durationSec;
    final maxSec = dur > 0 ? dur : 86400.0;
    final target = seconds.clamp(0.0, maxSec);
    _videoAnchorMs = _serverNowMs();
    _videoProgress.value = _CinemaProgress(
      positionSec: target,
      durationSec: dur,
    );
    _evalJs(
      'window.enanoSalon && window.enanoSalon.seekTo(${target.toStringAsFixed(2)});',
    );
    await _repository.updateCinemaPlayback(
      serverId: widget.serverId,
      salonId: _salon.id,
      videoId: _salon.videoId,
      isPlaying: _salon.isPlaying,
      positionSec: target,
    );
    switch (logEventType) {
      case SalonLogEventType.videoForward10:
        _emitSalonLog(
          SalonLogEventType.videoForward10,
          '$_actorName videoyu 10 sn ileri aldı',
        );
      case SalonLogEventType.videoRewind10:
        _emitSalonLog(
          SalonLogEventType.videoRewind10,
          '$_actorName videoyu 10 sn geri aldı',
        );
      case SalonLogEventType.videoRestart:
        _emitSalonLog(
          SalonLogEventType.videoRestart,
          '$_actorName videoyu başa sardı',
        );
      default:
        _emitSalonLog(
          SalonLogEventType.videoSeek,
          '$_actorName videoyu ${_formatShortClock(target)} konumuna sardı',
        );
    }
  }

  Future<void> _openCinemaControls() async {
    if (!mounted) return;
    if (!widget.canManageVideo) {
      _showNotice('Yalnızca salon sahibi videoyu değiştirebilir.');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xF711152D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CinemaOwnerControlsSheet(
        salonListenable: _salonNotifier,
        progressListenable: _videoProgress,
        onSaveUrl: (videoId) async {
          _videoAnchorMs = _serverNowMs();
          _videoProgress.value = const _CinemaProgress(
            positionSec: 0,
            durationSec: 0,
          );
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: videoId,
            isPlaying: true,
            positionSec: 0,
          );
          _emitSalonLog(
            SalonLogEventType.videoOpen,
            '$_actorName yeni video başlattı',
          );
        },
        onTogglePlayPause: () async {
          if (!_salon.hasVideo) return;
          final currentPos = _videoProgress.value.positionSec > 0
              ? _videoProgress.value.positionSec
              : _estimatedVideoPosition(_salon);
          final nextPlaying = !_salon.isPlaying;
          _videoAnchorMs = _serverNowMs();
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: _salon.videoId,
            isPlaying: nextPlaying,
            positionSec: currentPos,
          );
          _emitSalonLog(
            nextPlaying
                ? SalonLogEventType.videoPlay
                : SalonLogEventType.videoPause,
            nextPlaying
                ? '$_actorName videoyu oynattı'
                : '$_actorName videoyu durdurdu',
          );
        },
        onRestart: () async {
          if (!_salon.hasVideo) return;
          _videoAnchorMs = _serverNowMs();
          _videoProgress.value = _CinemaProgress(
            positionSec: 0,
            durationSec: _videoProgress.value.durationSec,
          );
          _evalJs('window.enanoSalon && window.enanoSalon.seekTo(0);');
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: _salon.videoId,
            isPlaying: true,
            positionSec: 0,
          );
          _emitSalonLog(
            SalonLogEventType.videoRestart,
            '$_actorName videoyu başa sardı',
          );
        },
        onForward10: () => _seekVideo(
          _videoProgress.value.positionSec + 10,
          logEventType: SalonLogEventType.videoForward10,
        ),
        onRewind10: () => _seekVideo(
          (_videoProgress.value.positionSec - 10).clamp(0.0, 86400.0),
          logEventType: SalonLogEventType.videoRewind10,
        ),
        onSeek: (val) => _seekVideo(val),
        onClear: () async {
          _videoAnchorMs = _serverNowMs();
          _videoProgress.value = const _CinemaProgress(
            positionSec: 0,
            durationSec: 0,
          );
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: '',
            isPlaying: false,
            positionSec: 0,
          );
          _emitSalonLog(
            SalonLogEventType.videoClear,
            '$_actorName videoyu sildi',
          );
        },
      ),
    );
  }

  Future<void> _openLightControls() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xF711152D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SalonLightControlsSheet(
        salonListenable: _salonNotifier,
        onUpdateLighting: ({
          required bool lightsOn,
          required String lightColor,
          required double lightBrightness,
        }) async {
          final prevLightsOn = _salon.lightsOn;
          final prevColor = _salon.lightColor;
          await _repository.updateLighting(
            serverId: widget.serverId,
            salonId: _salon.id,
            lightsOn: lightsOn,
            lightColor: lightColor,
            lightBrightness: lightBrightness,
          );
          if (lightsOn != prevLightsOn) {
            _emitSalonLog(
              lightsOn ? SalonLogEventType.lightsOn : SalonLogEventType.lightsOff,
              lightsOn
                  ? '$_actorName salon ışıklarını açtı'
                  : '$_actorName salon ışıklarını kapattı',
            );
          } else if (SalonLightColorCatalog.normalizeHex(lightColor) !=
              prevColor) {
            final matched = SalonLightColorCatalog.options.where(
              (o) => o.hex == SalonLightColorCatalog.normalizeHex(lightColor),
            );
            final label = matched.isNotEmpty ? matched.first.label : 'yeni';
            _emitSalonLog(
              SalonLogEventType.lightsColor,
              '$_actorName ışık rengini $label yaptı',
            );
          }
        },
      ),
    );
  }

  Future<void> _cleanupOnExit() async {
    if (_hasLeftCleanup) return;
    _hasLeftCleanup = true;
    _sceneReadyTimer?.cancel();
    _heartbeatTimer?.cancel();
    _firestoreAvatarTrailingTimer?.cancel();
    _evalJs('window.enanoSalon && window.enanoSalon.dispose();');
    unawaited(_salonSub?.cancel());
    unawaited(_avatarsSub?.cancel());
    unawaited(_fsAvatarsSub?.cancel());
    unawaited(_logsSub?.cancel());
    unawaited(_timeOffsetSub?.cancel());
    _salonSub = null;
    _avatarsSub = null;
    _fsAvatarsSub = null;
    _logsSub = null;
    _timeOffsetSub = null;
    _pendingRtdbState = null;
    _pendingFsState = null;
    _rtdbLastSeenLocalMs.clear();
    _lastAcceptedSeqByUid.clear();
    _lastPushedAvatarsJson = '';
    final sendLeaveLog = _joinedLogSent
        ? _repository
              .appendSalonLog(
                serverId: widget.serverId,
                salonId: _salon.id,
                actorUid: widget.currentUid,
                actorName: _actorName,
                eventType: SalonLogEventType.leave,
                message: '$_actorName salondan ayrıldı',
              )
              .then((_) {})
              .catchError((_) {})
        : Future<void>.value();
    await Future.wait<void>(<Future<void>>[
      sendLeaveLog,
      _salonVoice.leave().catchError((_) {}),
      _repository
          .removeMyAvatar(salonId: _salon.id, uid: widget.currentUid)
          .catchError((_) {}),
      _repository
          .removeMyFirestoreAvatar(
            serverId: widget.serverId,
            salonId: _salon.id,
            uid: widget.currentUid,
          )
          .catchError((_) {}),
      _repository
          .leaveSalon(
            serverId: widget.serverId,
            salonId: _salon.id,
            uid: widget.currentUid,
          )
          .catchError((_) {}),
      _assetServer.stop().catchError((_) {}),
    ]).timeout(const Duration(seconds: 4), onTimeout: () => const <void>[]);
  }

  Future<void> _exitSalon({String? result}) async {
    await _restoreOrientation();
    unawaited(_cleanupOnExit());
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop<String?>(result);
    }
  }

  void _showNotice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: const Color(0xF0181D36),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final showLoader = _bootError == null && (_isBootstrapping || !_sceneReady);
    final isMicActive = _salonVoice.isMicActive;
    final isSpeaking = _salonVoice.isLocalSpeaking;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_isHudHidden) {
            _setHudHidden(false);
          } else if (_isFocusMode) {
            _toggleFocusMode();
          } else {
            unawaited(_exitSalon());
          }
        }
      },
      child: Theme(
        data: PremiumTheme.darkTheme,
        child: Scaffold(
          backgroundColor: const Color(0xFF070916),
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_webController != null && _bootError == null)
                WebViewWidget(controller: _webController!),

              if (showLoader)
                IgnorePointer(
                  ignoring: false,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -0.15),
                        radius: 1.1,
                        colors: [Color(0xFF141A3B), Color(0xFF070916)],
                      ),
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0x2855E6E0),
                                border: Border.all(
                                  color: widget.character.accentColor
                                      .withValues(alpha: 0.72),
                                ),
                              ),
                              child: const CircularProgressIndicator(
                                strokeWidth: 2.8,
                                color: PremiumTheme.cyan,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _loadingStage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${widget.character.label} ile yatay oyun moduna geçiliyor',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: PremiumTheme.mutedText,
                                fontSize: 12.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              if (_bootError != null)
                ColoredBox(
                  color: const Color(0xFF070916),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 42,
                              color: Color(0xFFFF718A),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _bootError!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                if (_bootErrorCode == 'character-taken')
                                  FilledButton.icon(
                                    key: const Key(
                                      'salon-change-character-button',
                                    ),
                                    onPressed: () => unawaited(
                                      _exitSalon(result: 'change_character'),
                                    ),
                                    icon: const Icon(
                                      Icons.switch_account_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Karakter Değiştir'),
                                  )
                                else
                                  FilledButton.icon(
                                    onPressed: () =>
                                        unawaited(_retryBootstrap()),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Tekrar Dene'),
                                  ),
                                OutlinedButton(
                                  onPressed: () => unawaited(_exitSalon()),
                                  child: const Text('Geri Dön'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Left-Side Live Salon Activity Log Overlay (never overlaps bottom-left joystick)
              if (!_isHudHidden && !_isFocusMode && _sceneReady && _bootError == null)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 52, left: 12),
                      child: _SalonActivityLogPanel(
                        logsListenable: _salonLogs,
                        scrollController: _logScrollController,
                        expanded: _isLogsExpanded,
                        onToggleExpanded: () {
                          setState(() => _isLogsExpanded = !_isLogsExpanded);
                          if (_isLogsExpanded) {
                            _scrollLogsToBottom();
                          }
                        },
                      ),
                    ),
                  ),
                ),

              // Compact Landscape Game Top HUD Bar (completely hidden in pure HUD-hide mode)
              if (!_isHudHidden)
                SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: _isFocusMode
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                              _HudActionPill(
                                key: const Key('salon-exit-focus-button'),
                                icon: Icons.fullscreen_exit_rounded,
                                label: 'Odaktan Çık',
                                accentColor: PremiumTheme.cyan,
                                onTap: _toggleFocusMode,
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              _HudActionPill(
                                key: const Key('salon-exit-button'),
                                icon: Icons.arrow_back_rounded,
                                label: 'Çık',
                                onTap: () => unawaited(_exitSalon()),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xBD0D1126),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0x33FFFFFF),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.movie_creation_outlined,
                                        size: 15,
                                        color: PremiumTheme.cyan,
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          _salon.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFF4F5FF),
                                            fontSize: 12.8,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0x2855E6E0),
                                          borderRadius: BorderRadius.circular(7),
                                          border: Border.all(
                                            color: const Color(0x5555E6E0),
                                          ),
                                        ),
                                        child: Text(
                                          '${_salon.occupancy}/${SalonLimits.maxOccupancy}',
                                          style: const TextStyle(
                                            color: PremiumTheme.cyan,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: widget.character.accentColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        widget.character.label,
                                        style: const TextStyle(
                                          color: Color(0xFFE6E9F8),
                                          fontSize: 11.2,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              _HudIconButton(
                                key: const Key('salon-mic-toggle-button'),
                                icon: isMicActive
                                    ? Icons.mic_rounded
                                    : Icons.mic_off_rounded,
                                tooltip: isMicActive
                                    ? 'Mikrofonu kapat'
                                    : 'Mikrofonu aç',
                                active: isMicActive,
                                glowing: isSpeaking,
                                busy: _salonVoice.isBusy,
                                onTap: () => unawaited(_toggleSalonMic()),
                              ),
                              if (_salon.hasVideo) ...[
                                const SizedBox(width: 6),
                                _HudIconButton(
                                  key: const Key('salon-mute-video-button'),
                                  icon: _isLocalMuted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  tooltip: _isLocalMuted
                                      ? 'Video sesini aç'
                                      : 'Video sesini kapat',
                                  active: _isLocalMuted,
                                  activeColor: const Color(0xFFFF9F43),
                                  onTap: _toggleLocalMute,
                                ),
                              ],
                              if (_sceneReady) ...[
                                const SizedBox(width: 6),
                                _HudIconButton(
                                  key: const Key('salon-hide-hud-button'),
                                  icon: Icons.visibility_off_rounded,
                                  tooltip: 'HUD gizle (Tam odak)',
                                  onTap: () => _setHudHidden(true),
                                ),
                                const SizedBox(width: 6),
                                _HudIconButton(
                                  key: const Key('salon-focus-mode-button'),
                                  icon: Icons.fullscreen_rounded,
                                  tooltip: 'Odak modu',
                                  onTap: _toggleFocusMode,
                                ),
                              ],
                              if (widget.canManageVideo) ...[
                                const SizedBox(width: 6),
                                _HudActionPill(
                                  key: const Key('salon-video-controls-button'),
                                  icon: Icons.smart_display_rounded,
                                  label: 'Video',
                                  accentColor: PremiumTheme.cyan,
                                  borderColor: PremiumTheme.cyan.withValues(
                                    alpha: 0.55,
                                  ),
                                  onTap: () => unawaited(_openCinemaControls()),
                                ),
                              ],
                            ],
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalonActivityLogPanel extends StatelessWidget {
  const _SalonActivityLogPanel({
    required this.logsListenable,
    required this.scrollController,
    required this.expanded,
    required this.onToggleExpanded,
  });

  final ValueListenable<List<SalonLogEntry>> logsListenable;
  final ScrollController scrollController;
  final bool expanded;
  final VoidCallback onToggleExpanded;

  (IconData, Color) _styleForEvent(SalonLogEventType type) => switch (type) {
    SalonLogEventType.join => (Icons.login_rounded, PremiumTheme.cyan),
    SalonLogEventType.leave => (Icons.logout_rounded, const Color(0xFFFF718A)),
    SalonLogEventType.seatClaim => (Icons.event_seat_rounded, PremiumTheme.cyan),
    SalonLogEventType.seatLeave => (
      Icons.accessibility_new_rounded,
      const Color(0xFFB7BED7),
    ),
    SalonLogEventType.videoOpen => (
      Icons.smart_display_rounded,
      const Color(0xFFB45DFF),
    ),
    SalonLogEventType.videoPlay => (
      Icons.play_arrow_rounded,
      const Color(0xFF34D399),
    ),
    SalonLogEventType.videoPause => (
      Icons.pause_rounded,
      const Color(0xFFFFB347),
    ),
    SalonLogEventType.videoClear => (
      Icons.delete_outline_rounded,
      const Color(0xFFFF718A),
    ),
    SalonLogEventType.videoForward10 => (
      Icons.forward_10_rounded,
      PremiumTheme.cyan,
    ),
    SalonLogEventType.videoRewind10 => (
      Icons.replay_10_rounded,
      const Color(0xFFB45DFF),
    ),
    SalonLogEventType.videoRestart => (
      Icons.replay_rounded,
      const Color(0xFFFFB347),
    ),
    SalonLogEventType.videoSeek => (
      Icons.fast_forward_rounded,
      PremiumTheme.cyan,
    ),
    SalonLogEventType.lightsOn => (
      Icons.lightbulb_rounded,
      const Color(0xFFFFD166),
    ),
    SalonLogEventType.lightsOff => (
      Icons.lightbulb_outline_rounded,
      const Color(0xFF9CA6C9),
    ),
    SalonLogEventType.lightsColor => (
      Icons.palette_outlined,
      const Color(0xFFFF4FCB),
    ),
  };

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    final maxListHeight = (screenH - 216).clamp(72.0, 152.0);

    return ValueListenableBuilder<List<SalonLogEntry>>(
      valueListenable: logsListenable,
      builder: (context, logs, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            color: const Color(0xBD0D1126),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: Color(0x36FFFFFF)),
            ),
            child: InkWell(
              key: const Key('salon-logs-toggle-button'),
              borderRadius: BorderRadius.circular(10),
              onTap: onToggleExpanded,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4.5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 13.5,
                      color: PremiumTheme.cyan,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Salon Logları${logs.isNotEmpty ? ' (${logs.length})' : ''}',
                      style: const TextStyle(
                        color: Color(0xFFF4F5FF),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 14,
                      color: const Color(0xFFB7BED7),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 5),
            IgnorePointer(
              child: Container(
                width: 244,
                constraints: BoxConstraints(maxHeight: maxListHeight),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0x9E0B0E20),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: const Color(0x28FFFFFF)),
                ),
                child: logs.isEmpty
                    ? const Text(
                        'Henüz etkinlik yok',
                        style: TextStyle(
                          color: Color(0xFF9EA6C7),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: logs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 4),
                        itemBuilder: (_, index) {
                          final entry = logs[index];
                          final (icon, accent) = _styleForEvent(
                            entry.eventType,
                          );
                          final timeLabel = _formatTime(entry.createdAt);
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1.5),
                                child: Icon(icon, size: 12.5, color: accent),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  entry.message,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFEAEFFF),
                                    fontSize: 10.6,
                                    height: 1.24,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (timeLabel.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                Text(
                                  timeLabel,
                                  style: const TextStyle(
                                    color: Color(0xFF8C94B8),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HudActionPill extends StatelessWidget {
  const _HudActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accentColor = const Color(0xFFF4F5FF),
    this.borderColor = const Color(0x38FFFFFF),
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color accentColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Material(
      color: const Color(0xC90D1126),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: accentColor),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFFF4F5FF),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _HudIconButton extends StatelessWidget {
  const _HudIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.glowing = false,
    this.busy = false,
    this.activeColor = PremiumTheme.cyan,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final bool glowing;
  final bool busy;
  final Color activeColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: EnanoPressable(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: active
              ? activeColor.withValues(alpha: 0.22)
              : const Color(0xC90D1126),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: glowing
                ? activeColor
                : active
                ? activeColor.withValues(alpha: 0.72)
                : const Color(0x38FFFFFF),
            width: glowing ? 1.6 : 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: busy ? null : onTap,
            child: Padding(
              padding: const EdgeInsets.all(7.5),
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: PremiumTheme.cyan,
                      ),
                    )
                  : Icon(
                      icon,
                      size: 16.5,
                      color: active ? activeColor : const Color(0xFFF4F5FF),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CinemaOwnerControlsSheet extends StatefulWidget {
  const _CinemaOwnerControlsSheet({
    required this.salonListenable,
    required this.progressListenable,
    required this.onSaveUrl,
    required this.onTogglePlayPause,
    required this.onRestart,
    required this.onForward10,
    required this.onRewind10,
    required this.onSeek,
    required this.onClear,
  });

  final ValueListenable<SalonRecord> salonListenable;
  final ValueListenable<_CinemaProgress> progressListenable;
  final Future<void> Function(String videoId) onSaveUrl;
  final Future<void> Function() onTogglePlayPause;
  final Future<void> Function() onRestart;
  final Future<void> Function() onForward10;
  final Future<void> Function() onRewind10;
  final Future<void> Function(double seconds) onSeek;
  final Future<void> Function() onClear;

  @override
  State<_CinemaOwnerControlsSheet> createState() =>
      _CinemaOwnerControlsSheetState();
}

class _CinemaOwnerControlsSheetState extends State<_CinemaOwnerControlsSheet> {
  late final TextEditingController _urlController;
  bool _isBusy = false;
  double? _dragPositionSec;
  String? _error;

  @override
  void initState() {
    super.initState();
    final salon = widget.salonListenable.value;
    _urlController = TextEditingController(
      text: salon.hasVideo ? 'https://youtu.be/${salon.videoId}' : '',
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  String _formatClock(double rawSeconds) {
    final total = rawSeconds.isFinite && rawSeconds > 0
        ? rawSeconds.floor()
        : 0;
    final hours = total ~/ 3600;
    final mins = (total % 3600) ~/ 60;
    final secs = total % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  Future<void> _openVideo() async {
    if (_isBusy) return;
    final videoId = parseYouTubeVideoId(_urlController.text);
    if (videoId == null) {
      setState(
        () => _error =
            'Geçerli bir YouTube bağlantısı girin (watch, youtu.be, shorts).',
      );
      return;
    }
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await widget.onSaveUrl(videoId);
      if (!mounted) return;
      Navigator.of(context).pop();
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    bool closeAfter = false,
  }) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      if (closeAfter) {
        Navigator.of(context).pop();
      } else {
        setState(() => _isBusy = false);
      }
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _error = error.diagnosticMessage;
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    if (_isBusy) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty || !mounted) return;
    setState(() {
      _urlController.text = raw;
      _urlController.selection = TextSelection.collapsed(offset: raw.length);
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: ValueListenableBuilder<SalonRecord>(
          valueListenable: widget.salonListenable,
          builder: (context, salon, _) {
            final hasVideo = salon.hasVideo;
            final isPlaying = hasVideo && salon.isPlaying;
            final statusColor = isPlaying
                ? const Color(0xFF34D399)
                : hasVideo
                ? const Color(0xFFFFB347)
                : PremiumTheme.cyan;
            final statusLabel = isPlaying
                ? 'Oynatılıyor'
                : hasVideo
                ? 'Duraklatıldı'
                : 'Hazır';

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(18, 10, 18, 16 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0x45FFFFFF),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0x40FF4FCB), Color(0x4055E6E0)],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0x5555E6E0)),
                        ),
                        child: const Icon(
                          Icons.smart_display_rounded,
                          color: PremiumTheme.cyan,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 11),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sinema Perdesi',
                              style: TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 1),
                            Text(
                              'Tüm salon için senkronize YouTube yayını',
                              style: TextStyle(
                                color: PremiumTheme.mutedText,
                                fontSize: 11.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x22B45DFF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0x66B45DFF)),
                        ),
                        child: const Text(
                          '1080p',
                          style: TextStyle(
                            color: Color(0xFFE3C8FF),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: statusColor.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: statusColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              statusLabel,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (hasVideo) ...[
                    const SizedBox(height: 12),
                    ValueListenableBuilder<_CinemaProgress>(
                      valueListenable: widget.progressListenable,
                      builder: (context, progress, _) {
                        final duration = progress.durationSec > 0
                            ? progress.durationSec
                            : 0.0;
                        final currentPos =
                            _dragPositionSec ?? progress.positionSec;
                        final clampedVal = duration > 0
                            ? currentPos.clamp(0.0, duration)
                            : 0.0;
                        return Container(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF171D3C), Color(0xFF11152D)],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isPlaying
                                  ? const Color(0x4555E6E0)
                                  : const Color(0x28FFFFFF),
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _formatClock(currentPos),
                                    style: const TextStyle(
                                      color: PremiumTheme.cyan,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    duration > 0
                                        ? _formatClock(duration)
                                        : '--:--',
                                    style: const TextStyle(
                                      color: PremiumTheme.mutedText,
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: PremiumTheme.cyan,
                                  inactiveTrackColor: const Color(0x2BFFFFFF),
                                  thumbColor: const Color(0xFFF4F5FF),
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6.5,
                                  ),
                                  trackHeight: 4,
                                  overlayColor: const Color(0x2855E6E0),
                                ),
                                child: Slider(
                                  value: clampedVal,
                                  min: 0,
                                  max: duration > 0 ? duration : 1,
                                  onChanged: duration > 0 && !_isBusy
                                      ? (val) => setState(
                                          () => _dragPositionSec = val,
                                        )
                                      : null,
                                  onChangeEnd: duration > 0 && !_isBusy
                                      ? (val) {
                                          setState(
                                            () => _dragPositionSec = null,
                                          );
                                          unawaited(
                                            _runAction(
                                              () => widget.onSeek(val),
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _TransportIconButton(
                                    icon: Icons.replay_rounded,
                                    tooltip: 'Başa Sar',
                                    onTap: _isBusy
                                        ? null
                                        : () => unawaited(
                                            _runAction(widget.onRestart),
                                          ),
                                  ),
                                  const SizedBox(width: 10),
                                  _TransportIconButton(
                                    icon: Icons.replay_10_rounded,
                                    tooltip: '10 sn geri',
                                    onTap: _isBusy
                                        ? null
                                        : () => unawaited(
                                            _runAction(widget.onRewind10),
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(18),
                                      onTap: _isBusy
                                          ? null
                                          : () => unawaited(
                                              _runAction(
                                                widget.onTogglePlayPause,
                                              ),
                                            ),
                                      child: Ink(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 20,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [
                                              Color(0xFFFF4FCB),
                                              Color(0xFFB45DFF),
                                              Color(0xFF55E6E0),
                                            ],
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              salon.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              size: 20,
                                              color: const Color(0xFF090B1B),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              salon.isPlaying
                                                  ? 'Duraklat'
                                                  : 'Oynat',
                                              style: const TextStyle(
                                                color: Color(0xFF090B1B),
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  _TransportIconButton(
                                    icon: Icons.forward_10_rounded,
                                    tooltip: '10 sn ileri',
                                    onTap: _isBusy
                                        ? null
                                        : () => unawaited(
                                            _runAction(widget.onForward10),
                                          ),
                                  ),
                                  const SizedBox(width: 10),
                                  _TransportIconButton(
                                    icon: Icons.delete_outline_rounded,
                                    tooltip: 'Videoyu Kaldır',
                                    iconColor: const Color(0xFFFF718A),
                                    borderColor: const Color(0x45FF718A),
                                    onTap: _isBusy
                                        ? null
                                        : () => unawaited(
                                            _runAction(
                                              widget.onClear,
                                              closeAfter: true,
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141936),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x28FFFFFF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          key: const Key('cinema-youtube-url-input'),
                          controller: _urlController,
                          enabled: !_isBusy,
                          keyboardType: TextInputType.url,
                          style: const TextStyle(
                            color: Color(0xFFF4F5FF),
                            fontSize: 13.2,
                          ),
                          decoration: InputDecoration(
                            labelText: 'YouTube bağlantısı',
                            hintText: 'https://youtu.be/...',
                            prefixIcon: const Icon(
                              Icons.link_rounded,
                              color: PremiumTheme.cyan,
                              size: 19,
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_urlController.text.isNotEmpty)
                                  IconButton(
                                    tooltip: 'Temizle',
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: PremiumTheme.mutedText,
                                    ),
                                    onPressed: _isBusy
                                        ? null
                                        : () => setState(() {
                                            _urlController.clear();
                                            _error = null;
                                          }),
                                  ),
                                TextButton.icon(
                                  onPressed: _isBusy
                                      ? null
                                      : () => unawaited(_pasteFromClipboard()),
                                  icon: const Icon(
                                    Icons.content_paste_rounded,
                                    size: 15,
                                    color: PremiumTheme.cyan,
                                  ),
                                  label: const Text(
                                    'Yapıştır',
                                    style: TextStyle(
                                      color: PremiumTheme.cyan,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          onChanged: (_) => setState(() => _error = null),
                          onSubmitted: (_) => unawaited(_openVideo()),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0x22FF718A),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0x55FF718A),
                              ),
                            ),
                            child: Text(
                              _error!,
                              style: const TextStyle(
                                color: Color(0xFFFF9FB1),
                                fontSize: 11.8,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PremiumGradientButton(
                          onPressed: _isBusy
                              ? null
                              : () => unawaited(_openVideo()),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.play_circle_fill_rounded, size: 18),
                              const SizedBox(width: 6),
                              Text(hasVideo ? 'Videoyu Güncelle' : 'Aç'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          side: const BorderSide(color: Color(0x38FFFFFF)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Text('Kapat'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TransportIconButton extends StatelessWidget {
  const _TransportIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor = const Color(0xFFF4F5FF),
    this.borderColor = const Color(0x30FFFFFF),
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color iconColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: const Color(0xFF1D2447),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9.5),
          child: Icon(icon, size: 19, color: iconColor),
        ),
      ),
    ),
  );
}

class _SalonLightControlsSheet extends StatefulWidget {
  const _SalonLightControlsSheet({
    required this.salonListenable,
    required this.onUpdateLighting,
  });

  final ValueListenable<SalonRecord> salonListenable;
  final Future<void> Function({
    required bool lightsOn,
    required String lightColor,
    required double lightBrightness,
  })
  onUpdateLighting;

  @override
  State<_SalonLightControlsSheet> createState() =>
      _SalonLightControlsSheetState();
}

class _SalonLightControlsSheetState extends State<_SalonLightControlsSheet> {
  double? _dragBrightness;
  String? _error;

  Future<void> _apply({
    required bool lightsOn,
    required String lightColor,
    required double lightBrightness,
  }) async {
    try {
      setState(() => _error = null);
      await widget.onUpdateLighting(
        lightsOn: lightsOn,
        lightColor: lightColor,
        lightBrightness: lightBrightness,
      );
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.diagnosticMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: ValueListenableBuilder<SalonRecord>(
          valueListenable: widget.salonListenable,
          builder: (context, salon, _) {
            final activeColor = SalonLightColorCatalog.resolveColor(
              salon.lightColor,
            );
            final brightness =
                _dragBrightness ??
                salon.lightBrightness.clamp(
                  SalonLightColorCatalog.minBrightness,
                  SalonLightColorCatalog.maxBrightness,
                );
            final glowStrength = salon.lightsOn ? brightness : 0.0;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(18, 10, 18, 16 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: const Color(0x45FFFFFF),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  // Live Cinema Mood Preview Banner
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.75, -0.4),
                        radius: 1.5,
                        colors: [
                          salon.lightsOn
                              ? activeColor.withValues(
                                  alpha: 0.20 + glowStrength * 0.32,
                                )
                              : const Color(0xFF14182D),
                          const Color(0xFF0E1228),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: salon.lightsOn
                            ? activeColor.withValues(alpha: 0.55)
                            : const Color(0x2AFFFFFF),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: salon.lightsOn
                                ? activeColor.withValues(alpha: 0.22)
                                : const Color(0x22FFFFFF),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: salon.lightsOn
                                  ? activeColor
                                  : const Color(0x38FFFFFF),
                            ),
                            boxShadow: salon.lightsOn
                                ? [
                                    BoxShadow(
                                      color: activeColor.withValues(
                                        alpha: 0.38 * glowStrength,
                                      ),
                                      blurRadius: 14,
                                      spreadRadius: 1,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Icon(
                            salon.lightsOn
                                ? Icons.lightbulb_rounded
                                : Icons.lightbulb_outline_rounded,
                            color: salon.lightsOn
                                ? activeColor
                                : PremiumTheme.mutedText,
                            size: 21,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Salon Işık Şalteri',
                                style: TextStyle(
                                  color: Color(0xFFF4F5FF),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                salon.lightsOn
                                    ? 'Açık • ${(brightness * 100).round()}% parlaklık'
                                    : 'Kapalı • Sinema karanlık modu',
                                style: TextStyle(
                                  color: salon.lightsOn
                                      ? const Color(0xFFDDE3FF)
                                      : PremiumTheme.mutedText,
                                  fontSize: 11.6,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          key: const Key('salon-light-switch-toggle'),
                          value: salon.lightsOn,
                          activeThumbColor: activeColor,
                          activeTrackColor: activeColor.withValues(alpha: 0.45),
                          onChanged: (nextOn) => unawaited(
                            _apply(
                              lightsOn: nextOn,
                              lightColor: salon.lightColor,
                              lightBrightness: brightness,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Hızlı Sahneler',
                    style: TextStyle(
                      color: Color(0xFFF4F5FF),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _LightScenePresetChip(
                          icon: Icons.movie_filter_rounded,
                          label: 'Sinema',
                          color: const Color(0xFFFFB347),
                          selected:
                              salon.lightsOn &&
                              salon.lightColor == 'ffb347' &&
                              brightness <= 0.35,
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: true,
                              lightColor: 'ffb347',
                              lightBrightness: 0.28,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _LightScenePresetChip(
                          icon: Icons.auto_awesome_rounded,
                          label: 'Neon Mor',
                          color: const Color(0xFFB45DFF),
                          selected:
                              salon.lightsOn &&
                              salon.lightColor == 'b45dff' &&
                              brightness >= 0.75,
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: true,
                              lightColor: 'b45dff',
                              lightBrightness: 0.85,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _LightScenePresetChip(
                          icon: Icons.ac_unit_rounded,
                          label: 'Buz Mavi',
                          color: const Color(0xFF55E6E0),
                          selected:
                              salon.lightsOn &&
                              salon.lightColor == '55e6e0' &&
                              brightness >= 0.70,
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: true,
                              lightColor: '55e6e0',
                              lightBrightness: 0.80,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _LightScenePresetChip(
                          icon: Icons.wb_sunny_rounded,
                          label: 'Sıcak Altın',
                          color: const Color(0xFFFFB347),
                          selected:
                              salon.lightsOn &&
                              salon.lightColor == 'ffb347' &&
                              brightness >= 0.70,
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: true,
                              lightColor: 'ffb347',
                              lightBrightness: 0.90,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _LightScenePresetChip(
                          icon: Icons.nights_stay_rounded,
                          label: 'Kapat',
                          color: const Color(0xFF9CA6C9),
                          selected: !salon.lightsOn,
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: false,
                              lightColor: salon.lightColor,
                              lightBrightness: brightness,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Işık Rengi',
                    style: TextStyle(
                      color: Color(0xFFF4F5FF),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: [
                      for (final option in SalonLightColorCatalog.options)
                        GestureDetector(
                          key: Key('salon-light-color-${option.hex}'),
                          onTap: () => unawaited(
                            _apply(
                              lightsOn: true,
                              lightColor: option.hex,
                              lightBrightness: brightness,
                            ),
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7.5,
                            ),
                            decoration: BoxDecoration(
                              color: salon.lightColor == option.hex
                                  ? option.color.withValues(alpha: 0.22)
                                  : const Color(0xFF171D3B),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: salon.lightColor == option.hex
                                    ? option.color
                                    : const Color(0x28FFFFFF),
                                width: salon.lightColor == option.hex ? 1.6 : 1,
                              ),
                              boxShadow: salon.lightColor == option.hex &&
                                      salon.lightsOn
                                  ? [
                                      BoxShadow(
                                        color: option.color.withValues(
                                          alpha: 0.28,
                                        ),
                                        blurRadius: 10,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: option.color,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: option.color.withValues(
                                          alpha: 0.55,
                                        ),
                                        blurRadius: 6,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  option.label,
                                  style: const TextStyle(
                                    color: Color(0xFFF4F5FF),
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141936),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x28FFFFFF)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Parlaklık',
                              style: TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${(brightness * 100).round()}%',
                              style: TextStyle(
                                color: salon.lightsOn
                                    ? activeColor
                                    : PremiumTheme.mutedText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.brightness_low_rounded,
                              size: 18,
                              color: salon.lightsOn
                                  ? PremiumTheme.mutedText
                                  : const Color(0x45FFFFFF),
                            ),
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor: activeColor,
                                  inactiveTrackColor: const Color(0x2BFFFFFF),
                                  thumbColor: salon.lightsOn
                                      ? const Color(0xFFF4F5FF)
                                      : const Color(0xFF6B728F),
                                  trackHeight: 4,
                                  overlayColor: activeColor.withValues(
                                    alpha: 0.22,
                                  ),
                                ),
                                child: Slider(
                                  key: const Key(
                                    'salon-light-brightness-slider',
                                  ),
                                  value: brightness,
                                  min: SalonLightColorCatalog.minBrightness,
                                  max: SalonLightColorCatalog.maxBrightness,
                                  onChanged: salon.lightsOn
                                      ? (val) =>
                                            setState(() => _dragBrightness = val)
                                      : null,
                                  onChangeEnd: salon.lightsOn
                                      ? (val) {
                                          setState(() => _dragBrightness = null);
                                          unawaited(
                                            _apply(
                                              lightsOn: salon.lightsOn,
                                              lightColor: salon.lightColor,
                                              lightBrightness: val,
                                            ),
                                          );
                                        }
                                      : null,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.brightness_high_rounded,
                              size: 19,
                              color: salon.lightsOn
                                  ? activeColor
                                  : const Color(0x45FFFFFF),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFFF8AA1),
                        fontSize: 12.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 11,
                        ),
                        side: const BorderSide(color: Color(0x38FFFFFF)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Kapat'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LightScenePresetChip extends StatelessWidget {
  const _LightScenePresetChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? color.withValues(alpha: 0.22)
        : const Color(0xFF171D3B),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(
        color: selected ? color : const Color(0x28FFFFFF),
        width: selected ? 1.4 : 1,
      ),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: selected ? color : const Color(0xFFB7BED7)),
            const SizedBox(width: 5.5),
            Text(
              label,
              style: TextStyle(
                color: selected ? const Color(0xFFF4F5FF) : const Color(0xFFD5DBEF),
                fontSize: 11.8,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
