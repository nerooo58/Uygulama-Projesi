import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../voice/voice_room_controller.dart';
import 'call_controller.dart';
import 'call_model.dart';

/// Root overlay wrapping the Navigator so calls survive route switches,
/// display the WhatsApp-style top green bar when minimized, and render
/// full-screen incoming/active call UI cleanly on phone and tablet.
class CallOverlayHost extends StatelessWidget {
  const CallOverlayHost({
    required this.controller,
    required this.child,
    super.key,
  });

  final CallController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final showMiniBar = controller.shouldShowMiniBar;
      final showIncoming = controller.shouldShowIncomingScreen;
      final showActive = controller.shouldShowActiveScreen;
      final topError = !controller.hasCall ? controller.errorMessage : null;
      // A single Overlay whose entry is keyed by screen kind: switching
      // from incoming to active replaces the entry in place instead of
      // stacking two Overlays, which kept the stale incoming screen (and
      // its accept button) mounted above the active screen.
      final overlayKey = showIncoming
          ? const ValueKey<String>('incoming')
          : (showActive ? const ValueKey<String>('active') : null);

      return Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              if (showMiniBar) _ActiveCallMiniBar(controller: controller),
              if (topError != null)
                _CallErrorBanner(
                  message: topError,
                  onDismiss: controller.dismissError,
                ),
              Expanded(child: child),
            ],
          ),
          if (overlayKey != null)
            Positioned.fill(
              child: Overlay(
                key: overlayKey,
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => showIncoming
                        ? IncomingCallScreen(controller: controller)
                        : ActiveCallScreen(controller: controller),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _ActiveCallMiniBar extends StatelessWidget {
  const _ActiveCallMiniBar({required this.controller});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final name = _peerName(controller.peerProfile);
    final statusText = controller.phase == CallPhase.active
        ? formatCallDuration(controller.elapsed)
        : (controller.phase == CallPhase.outgoing
              ? 'Aranıyor...'
              : 'Bağlanıyor...');

    return Material(
      key: const Key('active-call-mini-bar'),
      color: const Color(0xFF15803D),
      child: SafeArea(
        bottom: false,
        child: InkWell(
          key: const Key('mini-call-restore-area'),
          onTap: controller.maximize,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.call_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Görüşme devam ediyor • $name • $statusText',
                      key: const Key('mini-call-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  EnanoPressable(
                    child: InkWell(
                      key: const Key('mini-call-end-button'),
                      onTap: () => unawaited(controller.endCall()),
                      customBorder: const CircleBorder(),
                      child: const SizedBox.square(
                        dimension: 28,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xFFE11D48),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.call_end_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallErrorBanner extends StatelessWidget {
  const _CallErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('call-global-error-banner'),
    color: const Color(0xFF5A162D),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFFFB2C2),
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFFFE4EA),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Kapat',
              onPressed: onDismiss,
              icon: const Icon(
                Icons.close_rounded,
                size: 18,
                color: Color(0xFFFFB2C2),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class IncomingCallScreen extends StatelessWidget {
  const IncomingCallScreen({required this.controller, super.key});

  final CallController controller;

  @override
  Widget build(BuildContext context) {
    final peer =
        controller.peerProfile ??
        const ProfileRecord(uid: '', displayName: 'Kullanıcı');
    final name = _peerName(peer);
    final isCompact = MediaQuery.sizeOf(context).width < 380;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: const Key('incoming-call-screen'),
        backgroundColor: PremiumTheme.midnight,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _CallAmbientBackdrop(),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompact ? 20 : 32,
                  vertical: 28,
                ),
                child: Column(
                  children: [
                    Text(
                      controller.callType.label.toUpperCase(),
                      style: const TextStyle(
                        color: PremiumTheme.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.8,
                      ),
                    ),
                    const Spacer(),
                    _PulselessActiveAvatarRing(
                      profile: peer,
                      size: isCompact ? 116 : 138,
                      highlighted: true,
                    ),
                    const SizedBox(height: 22),
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFFF6F7FF),
                        fontSize: isCompact ? 24 : 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Gelen arama...',
                      style: TextStyle(
                        color: PremiumTheme.mutedText,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _LargeDecisionButton(
                          key: const Key('incoming-call-decline'),
                          icon: Icons.call_end_rounded,
                          label: 'Reddet',
                          color: const Color(0xFFE11D48),
                          onTap: () =>
                              unawaited(controller.declineIncomingCall()),
                        ),
                        _LargeDecisionButton(
                          key: const Key('incoming-call-accept'),
                          icon: controller.callType == CallType.video
                              ? Icons.videocam_rounded
                              : Icons.call_rounded,
                          label: 'Cevapla',
                          color: const Color(0xFF16A34A),
                          onTap: () => unawaited(_handleAccept(context)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleAccept(BuildContext context) async {
    final voiceController = VoiceRoomScope.maybeOf(context);
    if (voiceController != null && voiceController.isInRoom) {
      final channelName =
          voiceController.session?.channelName ?? 'Ses odası';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          key: const Key('call-switch-from-voice-dialog'),
          backgroundColor: const Color(0xFF131830),
          title: const Text(
            'Ses odasından çıkılsın mı?',
            style: TextStyle(color: Color(0xFFF6F7FF)),
          ),
          content: Text(
            '1-1 aramayı cevaplamak için "$channelName" ses odasından ayrılmak istiyor musunuz?',
            style: const TextStyle(color: PremiumTheme.mutedText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              key: const Key('call-confirm-switch-button'),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Odadan Çık ve Cevapla'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
      await voiceController.leaveRoom();
    }
    await controller.acceptIncomingCall();
  }
}

class ActiveCallScreen extends StatefulWidget {
  const ActiveCallScreen({required this.controller, super.key});

  final CallController controller;

  @override
  State<ActiveCallScreen> createState() => _ActiveCallScreenState();
}

class _ActiveCallScreenState extends State<ActiveCallScreen> {
  String? _focusedTarget;
  bool _fillScreen = true;
  bool _immersiveHudHidden = false;
  bool _isZoomed = false;
  final TransformationController _zoomController = TransformationController();
  TapDownDetails? _doubleTapDetails;

  CallController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _zoomController.addListener(_handleZoomChanged);
  }

  @override
  void dispose() {
    _zoomController.removeListener(_handleZoomChanged);
    _zoomController.dispose();
    super.dispose();
  }

  void _handleZoomChanged() {
    final zoomed = _zoomController.value.getMaxScaleOnAxis() > 1.04;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _resetZoom() {
    _zoomController.value = Matrix4.identity();
    if (_isZoomed && mounted) {
      setState(() => _isZoomed = false);
    }
  }

  void _focusTarget(String target) {
    _resetZoom();
    setState(() {
      _focusedTarget = _focusedTarget == target ? null : target;
      _immersiveHudHidden = false;
      _fillScreen = true;
    });
  }

  void _exitFocus() {
    _resetZoom();
    setState(() {
      _focusedTarget = null;
      _immersiveHudHidden = false;
    });
  }

  void _toggleDoubleTapZoom(Size viewport) {
    if (_zoomController.value.getMaxScaleOnAxis() > 1.04) {
      _resetZoom();
      return;
    }
    final focal =
        _doubleTapDetails?.localPosition ??
        Offset(viewport.width / 2, viewport.height / 2);
    const scale = 2.2;
    final dx = -focal.dx * (scale - 1);
    final dy = -focal.dy * (scale - 1);
    _zoomController.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  ProfileRecord _resolveLocalProfile() =>
      controller.localProfile ??
      ProfileRecord(
        uid: controller.currentUid ?? 'local',
        displayName: 'Sen',
        avatarCharacter: 'astronaut',
        avatarBackground: 'cyan',
      );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final isTablet = width >= 700;
    final isCompact = width < 380;
    final peer =
        controller.peerProfile ??
        const ProfileRecord(uid: '', displayName: 'Kullanıcı');
    final name = _peerName(peer);
    final statusLabel = switch (controller.phase) {
      CallPhase.outgoing => 'Aranıyor...',
      CallPhase.connecting => 'Bağlanıyor...',
      CallPhase.active => formatCallDuration(controller.elapsed),
      CallPhase.incoming => 'Gelen arama...',
      CallPhase.idle => '',
    };

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: const Key('active-call-screen'),
        backgroundColor: _focusedTarget != null
            ? Colors.black
            : PremiumTheme.midnight,
        body: _focusedTarget != null
            ? _buildFocusedFullscreenStage(
                peer: peer,
                peerName: name,
                isTablet: isTablet,
                isCompact: isCompact,
                viewport: size,
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  const _CallAmbientBackdrop(),
                  SafeArea(
                    child: Column(
                      children: [
                        _buildTopBar(
                          name: name,
                          statusLabel: statusLabel,
                          isCompact: isCompact,
                          isTablet: isTablet,
                        ),
                        if (controller.errorMessage != null ||
                            controller.noticeMessage != null)
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isTablet ? 28 : 16,
                              vertical: 4,
                            ),
                            child: _InlineCallAlert(
                              message:
                                  controller.errorMessage ??
                                  controller.noticeMessage!,
                              isError: controller.errorMessage != null,
                              onDismiss: controller.dismissError,
                            ),
                          ),
                        Expanded(
                          child: isTablet
                              ? _buildTabletBody(peer: peer, peerName: name)
                              : _buildPhoneBody(
                                  peer: peer,
                                  isCompact: isCompact,
                                ),
                        ),
                        _buildControlsDock(
                          isTablet: isTablet,
                          isCompact: isCompact,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildFocusedFullscreenStage({
    required ProfileRecord peer,
    required String peerName,
    required bool isTablet,
    required bool isCompact,
    required Size viewport,
  }) {
    final isLocal = _focusedTarget == 'local';
    final localProfile = _resolveLocalProfile();
    final targetProfile = isLocal ? localProfile : peer;
    final targetName = isLocal
        ? (controller.isScreenSharing ? 'Sen (Ekran)' : 'Sen')
        : peerName;
    final videoView = isLocal
        ? controller.buildLocalVideoViewWithFit(
            mirror: !controller.isScreenSharing,
            fillScreen: _fillScreen,
          )
        : controller.buildRemoteVideoViewWithFit(fillScreen: _fillScreen);
    final swapTarget = isLocal ? 'remote' : 'local';
    final swapLabel = isLocal ? peerName : 'Sen';
    final swapProfile = isLocal ? peer : localProfile;
    final hasVideo = videoView != null;
    final badge = isLocal
        ? (controller.isScreenSharing
              ? 'Ekran Paylaşımı'
              : (controller.isCameraEnabled ? 'Kamera' : 'Profil'))
        : (hasVideo ? 'Canlı Görüntü' : 'Profil');
    final btnSize = isCompact ? 38.0 : 42.0;

    return Stack(
      key: const Key('call-fullscreen-stage'),
      fit: StackFit.expand,
      children: [
        if (!hasVideo) const _CallAmbientBackdrop(),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () =>
              setState(() => _immersiveHudHidden = !_immersiveHudHidden),
          onDoubleTapDown: (details) => _doubleTapDetails = details,
          onDoubleTap: () => _toggleDoubleTapZoom(viewport),
          child: InteractiveViewer(
            transformationController: _zoomController,
            minScale: 1.0,
            maxScale: 4.0,
            panEnabled: _isZoomed,
            boundaryMargin: EdgeInsets.zero,
            child: SizedBox.expand(
              child: hasVideo
                  ? ColoredBox(color: Colors.black, child: videoView)
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _PulselessActiveAvatarRing(
                              profile: targetProfile,
                              size: isTablet ? 220 : (isCompact ? 168 : 196),
                              highlighted: controller.phase == CallPhase.active,
                            ),
                            const SizedBox(height: 22),
                            Text(
                              targetName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: const Color(0xFFF6F7FF),
                                fontSize: isTablet ? 28 : 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
        ),
        if (!_immersiveHudHidden) ...[
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xCC060812), Color(0x00060812)],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isTablet ? 20 : 12,
                    8,
                    isTablet ? 20 : 12,
                    12,
                  ),
                  child: Row(
                    children: [
                      _CallStageCircleButton(
                        key: const Key('call-fullscreen-back'),
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Geri dön',
                        size: btnSize,
                        onTap: _exitFocus,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              targetName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              badge,
                              style: const TextStyle(
                                color: PremiumTheme.cyan,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_isZoomed) ...[
                        _CallStageCircleButton(
                          key: const Key('call-fullscreen-reset-zoom'),
                          icon: Icons.zoom_out_map_rounded,
                          tooltip: 'Yakınlaştırmayı sıfırla',
                          size: btnSize,
                          onTap: _resetZoom,
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (hasVideo) ...[
                        _CallStageCircleButton(
                          key: const Key('call-fullscreen-fit-toggle'),
                          icon: _fillScreen
                              ? Icons.fit_screen_rounded
                              : Icons.fullscreen_rounded,
                          tooltip: _fillScreen
                              ? 'Tümünü sığdır'
                              : 'Ekranı doldur',
                          active: !_fillScreen,
                          size: btnSize,
                          onTap: () =>
                              setState(() => _fillScreen = !_fillScreen),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (isLocal &&
                          controller.isCameraEnabled &&
                          !controller.isScreenSharing) ...[
                        _CallStageCircleButton(
                          key: const Key('call-switch-camera'),
                          icon: Icons.cameraswitch_outlined,
                          tooltip: 'Kamerayı değiştir',
                          size: btnSize,
                          onTap: () => unawaited(controller.switchCamera()),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _CallStageCircleButton(
                        key: const Key('call-minimize-button'),
                        icon: Icons.keyboard_arrow_down_rounded,
                        tooltip: 'Küçült',
                        size: btnSize,
                        onTap: controller.minimize,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Color(0xD9060812), Color(0x00060812)],
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 16, bottom: 4),
                        child: GestureDetector(
                          key: const Key('call-fullscreen-swap'),
                          onTap: () => _focusTarget(swapTarget),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xC212172A),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0x6655E6E0),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ProfileAvatar(
                                    character: swapProfile.avatarCharacter,
                                    background: swapProfile.avatarBackground,
                                    pattern: swapProfile.avatarPattern,
                                    badge: swapProfile.profileBadge,
                                    photoUrl: swapProfile.photoUrl,
                                    size: 26,
                                    circular: true,
                                  ),
                                  const SizedBox(width: 7),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 96,
                                    ),
                                    child: Text(
                                      swapLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 16,
                                    color: PremiumTheme.cyan,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _buildControlsDock(
                      isTablet: isTablet,
                      isCompact: isCompact,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTopBar({
    required String name,
    required String statusLabel,
    required bool isCompact,
    required bool isTablet,
  }) => Padding(
    padding: EdgeInsets.fromLTRB(
      isTablet ? 24 : (isCompact ? 12 : 16),
      10,
      isTablet ? 24 : (isCompact ? 12 : 16),
      8,
    ),
    child: Row(
      children: [
        EnanoPressable(
          child: Semantics(
            label: 'Küçült',
            button: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0x801C2235),
                border: Border.all(color: const Color(0x5292A0C2)),
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('call-minimize-button'),
                  onTap: controller.minimize,
                  customBorder: const CircleBorder(),
                  hoverColor: const Color(0x2655E6E0),
                  highlightColor: const Color(0x3355E6E0),
                  splashColor: const Color(0x3D55E6E0),
                  child: SizedBox.square(
                    dimension: isCompact ? 38 : 42,
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 24,
                      color: PremiumTheme.cyan,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFFF6F7FF),
                  fontSize: isTablet ? 18 : 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                statusLabel,
                key: const Key('call-duration-label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: controller.phase == CallPhase.active
                      ? const Color(0xFF34D399)
                      : PremiumTheme.mutedText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        _ConnectionQualityBadge(
          key: const Key('call-quality-indicator'),
          quality: controller.connectionQuality,
          size: isCompact ? 38 : 42,
        ),
      ],
    ),
  );

  Widget _buildPhoneBody({
    required ProfileRecord peer,
    required bool isCompact,
  }) {
    final remoteVideo = controller.buildRemoteVideoViewWithFit(
      fillScreen: _fillScreen,
    );
    final localVideo = controller.buildLocalVideoViewWithFit(
      mirror: !controller.isScreenSharing,
      fillScreen: true,
    );

    if (remoteVideo != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: () => _focusTarget('remote'),
                child: remoteVideo,
              ),
              const Positioned(
                right: 12,
                top: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0x990A0D1C),
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(7),
                      child: Icon(
                        Icons.open_in_full_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
              if (localVideo != null)
                Positioned(
                  right: 12,
                  bottom: 12,
                  width: isCompact ? 96 : 114,
                  height: isCompact ? 132 : 156,
                  child: GestureDetector(
                    onTap: () => _focusTarget('local'),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: PremiumTheme.cyan,
                            width: 1.4,
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: localVideo,
                      ),
                    ),
                  ),
                ),
              if (controller.isCameraEnabled && !controller.isScreenSharing)
                Positioned(
                  left: 12,
                  top: 12,
                  child: _SwitchCameraChip(
                    onTap: () => unawaited(controller.switchCamera()),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () => _focusTarget('remote'),
              child: _PulselessActiveAvatarRing(
                profile: peer,
                size: isCompact ? 128 : 156,
                highlighted: controller.phase == CallPhase.active,
              ),
            ),
            if (localVideo != null) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: isCompact ? 116 : 140,
                height: isCompact ? 156 : 184,
                child: GestureDetector(
                  onTap: () => _focusTarget('local'),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        localVideo,
                        if (controller.isCameraEnabled &&
                            !controller.isScreenSharing)
                          Positioned(
                            right: 6,
                            top: 6,
                            child: _SwitchCameraChip(
                              onTap: () => unawaited(controller.switchCamera()),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            if (controller.isScreenSharing) ...[
              const SizedBox(height: 14),
              const Text(
                'Ekranınız paylaşılıyor',
                style: TextStyle(
                  color: PremiumTheme.cyan,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTabletBody({
    required ProfileRecord peer,
    required String peerName,
  }) {
    final remoteVideo = controller.buildRemoteVideoViewWithFit(
      fillScreen: true,
    );
    final localVideo = controller.buildLocalVideoViewWithFit(
      mirror: !controller.isScreenSharing,
      fillScreen: true,
    );
    final connected = controller.phase == CallPhase.active;
    final localProfile = _resolveLocalProfile();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 12, 28, 16),
          child: Row(
            children: [
              Expanded(
                child: _TabletParticipantCard(
                  key: const Key('call-tablet-peer-card'),
                  label: peerName,
                  profile: peer,
                  videoView: remoteVideo,
                  isMuted: false,
                  highlighted: connected,
                  onTap: () => _focusTarget('remote'),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: _TabletParticipantCard(
                  key: const Key('call-tablet-local-card'),
                  label: controller.isScreenSharing ? 'Sen (Ekran)' : 'Sen',
                  profile: localProfile,
                  videoView: localVideo,
                  isMuted: controller.isMuted,
                  highlighted: connected,
                  onTap: () => _focusTarget('local'),
                  trailing:
                      controller.isCameraEnabled && !controller.isScreenSharing
                      ? _SwitchCameraChip(
                          onTap: () => unawaited(controller.switchCamera()),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlsDock({required bool isTablet, required bool isCompact}) {
    final buttonSize = isTablet ? 58.0 : (isCompact ? 46.0 : 54.0);
    final labelFontSize = isCompact ? 10.5 : 11.5;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isTablet ? 24 : (isCompact ? 8 : 14),
        8,
        isTablet ? 24 : (isCompact ? 8 : 14),
        isTablet ? 24 : 20,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xCC12172A),
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: const Color(0x3D94A1C2)),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 8 : 14,
                vertical: isCompact ? 10 : 12,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallDockButton(
                    key: const Key('call-toggle-mute'),
                    icon: controller.isMuted
                        ? Icons.mic_off_rounded
                        : Icons.mic_rounded,
                    label: 'Sessiz',
                    active: controller.isMuted,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleMute()),
                  ),
                  _CallDockButton(
                    key: const Key('call-toggle-speaker'),
                    icon: controller.isSpeakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded,
                    label: 'Hoparlör',
                    active: controller.isSpeakerOn,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleSpeaker()),
                  ),
                  _CallDockButton(
                    key: const Key('call-toggle-camera'),
                    icon: controller.isCameraEnabled
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                    label: 'Kamera',
                    active: controller.isCameraEnabled,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleCamera()),
                  ),
                  _CallDockButton(
                    key: const Key('call-toggle-screen'),
                    icon: controller.isScreenSharing
                        ? Icons.stop_screen_share_rounded
                        : Icons.screen_share_rounded,
                    label: 'Ekran',
                    active: controller.isScreenSharing,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleScreenShare()),
                  ),
                  _CallDockButton(
                    key: const Key('call-end-button'),
                    icon: Icons.call_end_rounded,
                    label: 'Kapat',
                    destructive: true,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.endCall()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallAmbientBackdrop extends StatelessWidget {
  const _CallAmbientBackdrop();

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A0D1C), Color(0xFF060812), Color(0xFF090B18)],
              stops: [0.0, 0.52, 1.0],
            ),
          ),
        ),
        Positioned(
          top: -220,
          right: -200,
          child: _GlowDisc(color: Color(0xFFB52CA8), alpha: 0.42, size: 540),
        ),
        Positioned(
          bottom: -240,
          left: -210,
          child: _GlowDisc(color: Color(0xFF14A4BA), alpha: 0.38, size: 540),
        ),
      ],
    ),
  );
}

class _GlowDisc extends StatelessWidget {
  const _GlowDisc({
    required this.color,
    required this.alpha,
    required this.size,
  });

  final Color color;
  final double alpha;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.4),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.48, 1.0],
        ),
      ),
    ),
  );
}

class _PulselessActiveAvatarRing extends StatelessWidget {
  const _PulselessActiveAvatarRing({
    required this.profile,
    required this.size,
    required this.highlighted,
  });

  final ProfileRecord profile;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: highlighted
          ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF47E6DF),
                Color(0xFF8C7DFF),
                Color(0xFFFF59C7),
              ],
            )
          : null,
      color: highlighted ? null : const Color(0x3D94A1C2),
      boxShadow: highlighted
          ? const [
              BoxShadow(
                color: Color(0x3855E6E0),
                blurRadius: 24,
                offset: Offset(-4, 6),
              ),
              BoxShadow(
                color: Color(0x33FF4FCB),
                blurRadius: 24,
                offset: Offset(4, 6),
              ),
            ]
          : null,
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFF0A0D1C),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: ProfileAvatar(
            character: profile.avatarCharacter,
            background: profile.avatarBackground,
            pattern: profile.avatarPattern,
            badge: profile.profileBadge,
            photoUrl: profile.photoUrl,
            size: size,
            circular: true,
          ),
        ),
      ),
    ),
  );
}

class _TabletParticipantCard extends StatelessWidget {
  const _TabletParticipantCard({
    required this.label,
    required this.profile,
    required this.highlighted,
    required this.isMuted,
    this.videoView,
    this.trailing,
    this.onTap,
    super.key,
  });

  final String label;
  final ProfileRecord profile;
  final bool highlighted;
  final bool isMuted;
  final Widget? videoView;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: highlighted
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xCC47E6DF),
                  Color(0xCC8C7DFF),
                  Color(0xCCFF59C7),
                ],
              )
            : null,
        color: highlighted ? null : const Color(0x3D94A1C2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26.5),
          child: DecoratedBox(
            decoration: const BoxDecoration(color: Color(0xEB11162A)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (videoView != null)
                  videoView!
                else
                  Center(
                    child: _PulselessActiveAvatarRing(
                      profile: profile,
                      size: 118,
                      highlighted: highlighted,
                    ),
                  ),
                if (trailing != null)
                  Positioned(right: 14, top: 14, child: trailing!)
                else if (videoView != null)
                  const Positioned(
                    right: 14,
                    top: 14,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0x990A0D1C),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(7),
                          child: Icon(
                            Icons.open_in_full_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Row(
                    children: [
                      Flexible(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: const Color(0xB8090C1A),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0x33FFFFFF)),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFF6F7FF),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (isMuted) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.mic_off_rounded,
                                    size: 15,
                                    color: Color(0xFFFF718A),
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
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _CallStageCircleButton extends StatelessWidget {
  const _CallStageCircleButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onTap,
    this.active = false,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Tooltip(
      message: tooltip,
      child: Material(
        color: active ? const Color(0xD91F6E7A) : const Color(0xB30D1224),
        shape: CircleBorder(
          side: BorderSide(
            color: active ? PremiumTheme.cyan : const Color(0x52FFFFFF),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: size,
            child: Icon(
              icon,
              size: 20,
              color: active ? Colors.white : const Color(0xFFF6F7FF),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ConnectionQualityBadge extends StatelessWidget {
  const _ConnectionQualityBadge({
    required this.quality,
    required this.size,
    super.key,
  });

  final CallConnectionQuality quality;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (icon, color, tooltip) = switch (quality) {
      CallConnectionQuality.good => (
        Icons.signal_cellular_alt_rounded,
        const Color(0xFF34D399),
        'Bağlantı iyi',
      ),
      CallConnectionQuality.fair => (
        Icons.signal_cellular_alt_2_bar_rounded,
        const Color(0xFFFBBF24),
        'Bağlantı orta',
      ),
      CallConnectionQuality.poor => (
        Icons.signal_cellular_alt_1_bar_rounded,
        const Color(0xFFFF718A),
        'Bağlantı zayıf',
      ),
      CallConnectionQuality.unknown => (
        Icons.signal_cellular_alt_rounded,
        PremiumTheme.mutedText,
        'Bağlantı ölçülüyor',
      ),
    };

    return Semantics(
      label: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x801C2235),
          border: Border.all(color: const Color(0x4792A0C2)),
        ),
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: 19, color: color),
        ),
      ),
    );
  }
}

class _CallDockButton extends StatelessWidget {
  const _CallDockButton({
    required this.icon,
    required this.label,
    required this.size,
    required this.fontSize,
    required this.onTap,
    this.active = false,
    this.destructive = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final double size;
  final double fontSize;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final background = destructive
        ? const Color(0xFFE11D48)
        : (active ? const Color(0xFF1F6E7A) : const Color(0x1EFFFFFF));
    final border = destructive
        ? const Color(0xFFFF718A)
        : (active ? PremiumTheme.cyan : const Color(0x3DFFFFFF));
    final foreground = destructive
        ? Colors.white
        : (active ? Colors.white : const Color(0xFFE6E9F8));

    return Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EnanoPressable(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: background,
                border: Border.all(color: border, width: 1.1),
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  hoverColor: const Color(0x24FFFFFF),
                  highlightColor: const Color(0x33FFFFFF),
                  splashColor: const Color(0x3DFFFFFF),
                  child: SizedBox.square(
                    dimension: size,
                    child: Icon(icon, size: size * 0.44, color: foreground),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: destructive
                  ? const Color(0xFFFFB2C2)
                  : PremiumTheme.mutedText,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LargeDecisionButton extends StatelessWidget {
  const _LargeDecisionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    // The key stays on the Column (single match for finders). Taps must
    // target the InkWell surface instead: the Column's center falls in the
    // gap between the circle and the label, so tests tap the descendant
    // InkWell. Duplicating the key on Material made finders match twice.
    key: key,
    mainAxisSize: MainAxisSize.min,
    children: [
      EnanoPressable(
        child: Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 68,
              child: Icon(icon, size: 28, color: Colors.white),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        label,
        style: const TextStyle(
          color: Color(0xFFF6F7FF),
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _SwitchCameraChip extends StatelessWidget {
  const _SwitchCameraChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Semantics(
      label: 'Kamerayı değiştir',
      button: true,
      child: Material(
        color: const Color(0xB80A0D1C),
        shape: const CircleBorder(
          side: BorderSide(color: Color(0x52FFFFFF)),
        ),
        child: InkWell(
          key: const Key('call-switch-camera'),
          onTap: onTap,
          customBorder: const CircleBorder(),
          hoverColor: const Color(0x2655E6E0),
          highlightColor: const Color(0x3355E6E0),
          splashColor: const Color(0x3D55E6E0),
          child: const SizedBox.square(
            dimension: 34,
            child: Icon(
              Icons.cameraswitch_outlined,
              size: 18,
              color: PremiumTheme.cyan,
            ),
          ),
        ),
      ),
    ),
  );
}

class _InlineCallAlert extends StatelessWidget {
  const _InlineCallAlert({
    required this.message,
    required this.isError,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: isError ? const Color(0xD94E162B) : const Color(0xD91A2540),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: isError ? const Color(0x80FF718A) : const Color(0x6655E6E0),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 17,
            color: isError ? const Color(0xFFFFB2C2) : PremiumTheme.cyan,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFF6F7FF), fontSize: 12),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onDismiss,
            icon: const Icon(
              Icons.close_rounded,
              size: 17,
              color: PremiumTheme.mutedText,
            ),
          ),
        ],
      ),
    ),
  );
}

String _peerName(ProfileRecord? profile) {
  final trimmed = profile?.displayName.trim() ?? '';
  if (trimmed.isNotEmpty) {
    return trimmed;
  }
  final tag = profile?.username?.trim() ?? '';
  if (tag.isNotEmpty) {
    return '@$tag';
  }
  return 'Kullanıcı';
}
