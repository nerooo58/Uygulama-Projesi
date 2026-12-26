import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/theme/premium_theme.dart';
import '../voice/voice_room_controller.dart';
import 'salon_asset_server.dart';
import 'salon_model.dart';
import 'salon_repository.dart';

class Salon3dPage extends StatefulWidget {
  const Salon3dPage({
    required this.serverId,
    required this.initialSalon,
    required this.currentUid,
    required this.displayName,
    required this.character,
    required this.canManageVideo,
    this.repository,
    super.key,
  });

  final String serverId;
  final SalonRecord initialSalon;
  final String currentUid;
  final String displayName;
  final SalonCharacterOption character;
  final bool canManageVideo;
  final SalonDataSource? repository;

  @override
  State<Salon3dPage> createState() => _Salon3dPageState();
}

class _Salon3dPageState extends State<Salon3dPage> {
  late final SalonDataSource _repository;
  final SalonAssetServer _assetServer = SalonAssetServer();
  late SalonRecord _salon;

  WebViewController? _webController;
  StreamSubscription<SalonRecord?>? _salonSub;
  StreamSubscription<List<SalonAvatarState>>? _avatarsSub;
  VoiceRoomController? _voiceController;

  List<SalonAvatarState> _latestAvatars = const <SalonAvatarState>[];
  bool _sceneReady = false;
  bool _isBootstrapping = true;
  bool _hasLeftCleanup = false;
  String? _bootError;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? FirebaseSalonRepository();
    _salon = widget.initialSalon;
    unawaited(_bootstrap());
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
  void dispose() {
    _voiceController?.removeListener(_onVoiceChanged);
    unawaited(_cleanupOnExit());
    super.dispose();
  }

  Future<void> _bootstrap() async {
    try {
      await _repository.joinSalon(
        serverId: widget.serverId,
        salonId: _salon.id,
        uid: widget.currentUid,
      );
      await _repository.registerAvatarDisconnectCleanup(
        salonId: _salon.id,
        uid: widget.currentUid,
      );
      await _repository.updateMyAvatar(
        salonId: _salon.id,
        state: SalonAvatarState(
          uid: widget.currentUid,
          x: 0.0,
          z: 5.8,
          rotY: 3.1416,
          animState: 'idle',
          characterKey: widget.character.key,
          displayName: widget.displayName,
        ),
      );

      final entryUri = await _assetServer.start();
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

      _subscribeStreams();
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isBootstrapping = false;
        _bootError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isBootstrapping = false;
        _bootError = '3D Sinema Salonu başlatılamadı.';
      });
    }
  }

  void _subscribeStreams() {
    _salonSub = _repository
        .watchSalon(serverId: widget.serverId, salonId: _salon.id)
        .listen((record) {
          if (!mounted) return;
          if (record == null) {
            _showNotice('Bu salon kapatıldı.');
            unawaited(_exitSalon());
            return;
          }
          setState(() => _salon = record);
          _pushRoomState();
        }, onError: (_) {});

    _avatarsSub = _repository.watchAvatars(_salon.id).listen((avatars) {
      if (!mounted) return;
      _latestAvatars = avatars;
      _pushAvatars();
    }, onError: (_) {});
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
        _sceneReady = true;
        _pushSelfIdentity();
        _pushRoomState();
        _pushAvatars();
        _pushSpeakingUids();
      } else if (type == 'avatar_state') {
        final x = decoded['x'];
        final z = decoded['z'];
        final rotY = decoded['rotY'];
        final animState = decoded['animState'];
        final seatIndex = decoded['seatIndex'];
        if (x is num && z is num && rotY is num) {
          unawaited(
            _repository.updateMyAvatar(
              salonId: _salon.id,
              state: SalonAvatarState(
                uid: widget.currentUid,
                x: x.toDouble(),
                z: z.toDouble(),
                rotY: rotY.toDouble(),
                animState: animState is String ? animState : 'idle',
                characterKey: widget.character.key,
                displayName: widget.displayName,
                seatIndex: seatIndex is int ? seatIndex : null,
              ),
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

  void _pushRoomState() {
    final payload = jsonEncode(<String, Object?>{
      'seatOwners': _salon.seatOwners,
      'video': <String, Object?>{
        'videoId': _salon.videoId,
        'isPlaying': _salon.isPlaying,
        'positionSec': _salon.positionSec,
        'updatedAtMs': _salon.updatedAt?.millisecondsSinceEpoch ?? 0,
      },
    });
    _evalJs('window.enanoSalon && window.enanoSalon.updateRoomState($payload);');
  }

  void _pushAvatars() {
    final payload = jsonEncode(
      _latestAvatars.map((a) => a.toJsonForBridge()).toList(growable: false),
    );
    _evalJs('window.enanoSalon && window.enanoSalon.updateAvatars($payload);');
  }

  void _pushSpeakingUids() {
    final participants =
        _voiceController?.activeParticipants ?? const [];
    final speaking = participants
        .where((p) => p.isSpeaking)
        .map((p) => p.uid)
        .toList(growable: false);
    final payload = jsonEncode(speaking);
    _evalJs(
      'window.enanoSalon && window.enanoSalon.updateSpeakingUids($payload);',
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
    } on SalonOperationException catch (error) {
      if (!mounted) return;
      _showNotice(error.diagnosticMessage);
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
        salon: _salon,
        onSaveUrl: (videoId) async {
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: videoId,
            isPlaying: true,
            positionSec: 0,
          );
        },
        onTogglePlayPause: () async {
          if (!_salon.hasVideo) return;
          final elapsed = _salon.isPlaying && _salon.updatedAt != null
              ? DateTime.now().difference(_salon.updatedAt!).inMilliseconds /
                    1000.0
              : 0.0;
          final currentPos = (_salon.positionSec + elapsed).clamp(0.0, 86400.0);
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: _salon.videoId,
            isPlaying: !_salon.isPlaying,
            positionSec: currentPos,
          );
        },
        onRestart: () async {
          if (!_salon.hasVideo) return;
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: _salon.videoId,
            isPlaying: true,
            positionSec: 0,
          );
        },
        onClear: () async {
          await _repository.updateCinemaPlayback(
            serverId: widget.serverId,
            salonId: _salon.id,
            videoId: '',
            isPlaying: false,
            positionSec: 0,
          );
        },
      ),
    );
  }

  Future<void> _cleanupOnExit() async {
    if (_hasLeftCleanup) return;
    _hasLeftCleanup = true;
    await _salonSub?.cancel();
    await _avatarsSub?.cancel();
    _salonSub = null;
    _avatarsSub = null;
    try {
      await _repository.removeMyAvatar(
        salonId: _salon.id,
        uid: widget.currentUid,
      );
    } catch (_) {}
    try {
      await _repository.leaveSalon(
        serverId: widget.serverId,
        salonId: _salon.id,
        uid: widget.currentUid,
      );
    } catch (_) {}
    await _assetServer.stop();
  }

  Future<void> _exitSalon() async {
    await _cleanupOnExit();
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_exitSalon());
        }
      },
      child: Theme(
        data: PremiumTheme.darkTheme,
        child: Scaffold(
          backgroundColor: const Color(0xFF070916),
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_bootError != null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 46,
                          color: Color(0xFFFF718A),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _bootError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFF4F5FF),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton(
                          onPressed: () => unawaited(_exitSalon()),
                          child: const Text('Geri Dön'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (_isBootstrapping || _webController == null)
                const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: PremiumTheme.cyan),
                      SizedBox(height: 14),
                      Text(
                        '3D Sinema Salonu hazırlanıyor...',
                        style: TextStyle(
                          color: Color(0xFFE6E9F8),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                )
              else
                WebViewWidget(controller: _webController!),

              // Minimal Top Overlay Bar
              SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                    child: Row(
                      children: [
                        EnanoPressable(
                          child: Material(
                            color: const Color(0xD90D1126),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: const BorderSide(color: Color(0x38FFFFFF)),
                            ),
                            child: InkWell(
                              key: const Key('salon-exit-button'),
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => unawaited(_exitSalon()),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.arrow_back_rounded,
                                      size: 18,
                                      color: Color(0xFFF4F5FF),
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Çık',
                                      style: TextStyle(
                                        color: Color(0xFFF4F5FF),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC0D1126),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0x33FFFFFF),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.movie_creation_outlined,
                                  size: 16,
                                  color: PremiumTheme.cyan,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _salon.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFF4F5FF),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0x2855E6E0),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0x5555E6E0),
                                    ),
                                  ),
                                  child: Text(
                                    '${_salon.occupancy}/${SalonLimits.maxOccupancy}',
                                    style: const TextStyle(
                                      color: PremiumTheme.cyan,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (widget.canManageVideo) ...[
                          const SizedBox(width: 10),
                          EnanoPressable(
                            child: Material(
                              color: const Color(0xD90D1126),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: PremiumTheme.cyan.withValues(alpha: 0.55),
                                ),
                              ),
                              child: InkWell(
                                key: const Key('salon-video-controls-button'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => unawaited(_openCinemaControls()),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.smart_display_rounded,
                                        size: 18,
                                        color: PremiumTheme.cyan,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        'Video',
                                        style: TextStyle(
                                          color: Color(0xFFF4F5FF),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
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

class _CinemaOwnerControlsSheet extends StatefulWidget {
  const _CinemaOwnerControlsSheet({
    required this.salon,
    required this.onSaveUrl,
    required this.onTogglePlayPause,
    required this.onRestart,
    required this.onClear,
  });

  final SalonRecord salon;
  final Future<void> Function(String videoId) onSaveUrl;
  final Future<void> Function() onTogglePlayPause;
  final Future<void> Function() onRestart;
  final Future<void> Function() onClear;

  @override
  State<_CinemaOwnerControlsSheet> createState() =>
      _CinemaOwnerControlsSheetState();
}

class _CinemaOwnerControlsSheetState extends State<_CinemaOwnerControlsSheet> {
  late final TextEditingController _urlController;
  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: widget.salon.hasVideo
          ? 'https://youtu.be/${widget.salon.videoId}'
          : '',
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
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

  Future<void> _runAction(Future<void> Function() action) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      await action();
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

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasVideo = widget.salon.hasVideo;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0x40FFFFFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Text(
                'Sinema Perdesi Kontrolü',
                style: TextStyle(
                  color: Color(0xFFF4F5FF),
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'YouTube bağlantısı açtığında tüm salondaki izleyicilerde senkronize oynatılır.',
                style: TextStyle(color: PremiumTheme.mutedText, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const Key('cinema-youtube-url-input'),
                controller: _urlController,
                enabled: !_isBusy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'YouTube bağlantısı',
                  hintText: 'https://youtu.be/...',
                ),
                onSubmitted: (_) => unawaited(_openVideo()),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFFF8AA1),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              PremiumGradientButton(
                onPressed: _isBusy ? null : () => unawaited(_openVideo()),
                child: const Text('Aç'),
              ),
              if (hasVideo) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isBusy
                            ? null
                            : () => unawaited(_runAction(widget.onTogglePlayPause)),
                        icon: Icon(
                          widget.salon.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                        label: Text(
                          widget.salon.isPlaying ? 'Duraklat' : 'Oynat',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isBusy
                            ? null
                            : () => unawaited(_runAction(widget.onRestart)),
                        icon: const Icon(Icons.replay_rounded),
                        label: const Text('Başa Sar'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _isBusy
                      ? null
                      : () => unawaited(_runAction(widget.onClear)),
                  icon: const Icon(
                    Icons.clear_rounded,
                    color: Color(0xFFFF718A),
                  ),
                  label: const Text(
                    'Videoyu Temizle',
                    style: TextStyle(color: Color(0xFFFF718A)),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Kapat'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
