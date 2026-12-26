import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../calls/call_model.dart';
import '../profile/profile_image.dart';
import 'voice_room_controller.dart';
import 'voice_room_model.dart';

/// Root overlay wrapping Navigator routes so multi-party server voice rooms
/// survive screen changes, render the WhatsApp-style green top bar when
/// minimized, and present full-screen tablet/phone mesh grids cleanly.
class VoiceRoomOverlayHost extends StatelessWidget {
  const VoiceRoomOverlayHost({
    required this.controller,
    required this.child,
    super.key,
  });

  final VoiceRoomController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final showMiniBar = controller.shouldShowMiniBar;
      final showFull = controller.shouldShowFullScreen;
      final topError = !controller.isInRoom ? controller.errorMessage : null;

      return Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              if (showMiniBar) _ActiveVoiceMiniBar(controller: controller),
              if (topError != null)
                _VoiceErrorBanner(
                  message: topError,
                  onDismiss: controller.dismissError,
                ),
              Expanded(child: child),
            ],
          ),
          if (showFull)
            Positioned.fill(
              // The host normally lives in MaterialApp.builder, i.e. above
              // the Navigator's Overlay. The full-screen room contains
              // Tooltips, which require an Overlay ancestor, so provide
              // one explicitly (harmless when already inside an Overlay).
              child: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (context) =>
                        VoiceRoomScreen(controller: controller),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _ActiveVoiceMiniBar extends StatelessWidget {
  const _ActiveVoiceMiniBar({required this.controller});

  final VoiceRoomController controller;

  @override
  Widget build(BuildContext context) {
    final channelName = controller.session?.channelName ?? 'Ses Odası';
    final statusText = controller.phase == VoiceRoomPhase.active
        ? formatCallDuration(controller.elapsed)
        : 'Bağlanıyor...';

    return Material(
      key: const Key('active-voice-mini-bar'),
      color: const Color(0xFF15803D),
      child: SafeArea(
        bottom: false,
        child: InkWell(
          key: const Key('mini-voice-restore-area'),
          onTap: controller.maximize,
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.volume_up_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$channelName • $statusText',
                      key: const Key('mini-voice-label'),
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
                      key: const Key('mini-voice-leave-button'),
                      onTap: () => unawaited(controller.leaveRoom()),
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

class _VoiceErrorBanner extends StatelessWidget {
  const _VoiceErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Material(
    key: const Key('voice-global-error-banner'),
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

class VoiceRoomScreen extends StatefulWidget {
  const VoiceRoomScreen({required this.controller, super.key});

  final VoiceRoomController controller;

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen> {
  String? _focusedUid;
  bool _fillScreen = true;
  bool _immersiveHudHidden = false;
  bool _isZoomed = false;
  final TransformationController _zoomController = TransformationController();
  TapDownDetails? _doubleTapDetails;

  VoiceRoomController get controller => widget.controller;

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

  void _focusParticipant(String uid) {
    _resetZoom();
    setState(() {
      _focusedUid = _focusedUid == uid ? null : uid;
      _immersiveHudHidden = false;
      _fillScreen = true;
    });
  }

  void _exitFocus() {
    _resetZoom();
    setState(() {
      _focusedUid = null;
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

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final isTablet = width >= 700;
    final isCompact = width < 380;
    final session = controller.session;
    final participants = controller.activeParticipants;
    final statusLabel = controller.phase == VoiceRoomPhase.active
        ? '${session?.serverName ?? 'Sunucu'} • ${formatCallDuration(controller.elapsed)}'
        : 'Bağlanıyor...';

    VoiceParticipantRecord? focusedParticipant;
    if (_focusedUid != null) {
      for (final p in participants) {
        if (p.uid == _focusedUid) {
          focusedParticipant = p;
          break;
        }
      }
      if (focusedParticipant == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _focusedUid != null) {
            _exitFocus();
          }
        });
      }
    }

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: const Key('voice-room-screen'),
        backgroundColor: focusedParticipant != null
            ? Colors.black
            : PremiumTheme.midnight,
        body: focusedParticipant != null
            ? _buildFocusedFullscreenStage(
                context: context,
                participant: focusedParticipant,
                participants: participants,
                isTablet: isTablet,
                isCompact: isCompact,
                viewport: size,
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  const _VoiceAmbientBackdrop(),
                  SafeArea(
                    child: Column(
                      children: [
                        _buildTopBar(
                          channelName: session?.channelName ?? 'Ses Odası',
                          statusLabel: statusLabel,
                          participantCount: participants.length,
                          isTablet: isTablet,
                          isCompact: isCompact,
                        ),
                        if (controller.errorMessage != null ||
                            controller.noticeMessage != null)
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: isTablet ? 28 : 16,
                              vertical: 4,
                            ),
                            child: _InlineVoiceAlert(
                              message:
                                  controller.errorMessage ??
                                  controller.noticeMessage!,
                              isError: controller.errorMessage != null,
                              onDismiss: controller.dismissError,
                            ),
                          ),
                        Expanded(
                          child: _buildParticipantsGrid(
                            participants: participants,
                            isTablet: isTablet,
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
    required BuildContext context,
    required VoiceParticipantRecord participant,
    required List<VoiceParticipantRecord> participants,
    required bool isTablet,
    required bool isCompact,
    required Size viewport,
  }) {
    final isLocal = participant.uid == controller.currentUid;
    final videoView = isLocal
        ? controller.buildLocalVideoViewWithFit(
            mirror: !controller.isScreenSharing,
            fillScreen: _fillScreen,
          )
        : (controller.hasRemoteVideoFor(participant.uid)
              ? controller.buildRemoteVideoViewWithFit(
                  participant.uid,
                  fillScreen: _fillScreen,
                )
              : null);
    final hasVideo = videoView != null;
    final visuals = participant.decodeAvatarVisuals();
    final speaking = participant.effectiveSpeaking;
    final mediaBadge = participant.isScreenSharing
        ? 'Ekran Paylaşımı'
        : (participant.isVideoOn || hasVideo ? 'Kamera' : 'Profil');
    final btnSize = isCompact ? 38.0 : 42.0;

    return Stack(
      key: const Key('voice-fullscreen-stage'),
      fit: StackFit.expand,
      children: [
        if (!hasVideo) const _VoiceAmbientBackdrop(),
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
                            DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: speaking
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
                                color: speaking
                                    ? null
                                    : const Color(0x3D94A1C2),
                                boxShadow: speaking
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x4755E6E0),
                                          blurRadius: 28,
                                          spreadRadius: 2,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF0A0D1C),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: ProfileAvatar(
                                      character: visuals.character,
                                      background: visuals.background,
                                      pattern: visuals.pattern,
                                      badge: visuals.badge,
                                      size: isTablet ? 210 : (isCompact ? 156 : 186),
                                      circular: true,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              isLocal
                                  ? '${participant.displayName} (Sen)'
                                  : participant.displayName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: const Color(0xFFF6F7FF),
                                fontSize: isTablet ? 26 : 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              speaking
                                  ? 'Konuşuyor...'
                                  : (participant.isMuted
                                        ? 'Mikrofon kapalı'
                                        : 'Ses odasında'),
                              style: TextStyle(
                                color: speaking
                                    ? PremiumTheme.cyan
                                    : PremiumTheme.mutedText,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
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
                      _StageCircleButton(
                        key: const Key('voice-fullscreen-back'),
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Izgaraya dön',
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
                              isLocal
                                  ? '${participant.displayName} (Sen)'
                                  : participant.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              mediaBadge,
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
                        _StageCircleButton(
                          key: const Key('voice-fullscreen-reset-zoom'),
                          icon: Icons.zoom_out_map_rounded,
                          tooltip: 'Yakınlaştırmayı sıfırla',
                          size: btnSize,
                          onTap: _resetZoom,
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (hasVideo) ...[
                        _StageCircleButton(
                          key: const Key('voice-fullscreen-fit-toggle'),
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
                        _StageCircleButton(
                          key: const Key('voice-fullscreen-switch-camera'),
                          icon: Icons.cameraswitch_outlined,
                          tooltip: 'Kamerayı değiştir',
                          size: btnSize,
                          onTap: () => unawaited(controller.switchCamera()),
                        ),
                        const SizedBox(width: 8),
                      ],
                      _StageCircleButton(
                        key: const Key('voice-minimize-button'),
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
                    if (participants.length > 1)
                      SizedBox(
                        height: 62,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          itemCount: participants.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, index) {
                            final p = participants[index];
                            final selected = p.uid == participant.uid;
                            final pVisuals = p.decodeAvatarVisuals();
                            final hasMedia =
                                p.uid == controller.currentUid
                                ? (controller.isScreenSharing ||
                                      controller.isCameraEnabled)
                                : controller.hasRemoteVideoFor(p.uid);
                            return GestureDetector(
                              key: ValueKey<String>('voice-strip-${p.uid}'),
                              onTap: () => _focusParticipant(p.uid),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xCC1F6E7A)
                                      : const Color(0xB312172A),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected
                                        ? PremiumTheme.cyan
                                        : const Color(0x47FFFFFF),
                                    width: selected ? 1.5 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ProfileAvatar(
                                      character: pVisuals.character,
                                      background: pVisuals.background,
                                      pattern: pVisuals.pattern,
                                      badge: pVisuals.badge,
                                      size: 32,
                                      circular: true,
                                    ),
                                    const SizedBox(width: 7),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 88,
                                      ),
                                      child: Text(
                                        p.uid == controller.currentUid
                                            ? 'Sen'
                                            : p.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (hasMedia) ...[
                                      const SizedBox(width: 4),
                                      Icon(
                                        p.isScreenSharing
                                            ? Icons.screen_share_rounded
                                            : Icons.videocam_rounded,
                                        size: 13,
                                        color: PremiumTheme.cyan,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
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
    required String channelName,
    required String statusLabel,
    required int participantCount,
    required bool isTablet,
    required bool isCompact,
  }) {
    final btnSize = isCompact ? 38.0 : 42.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isTablet ? 24 : (isCompact ? 12 : 16),
        10,
        isTablet ? 24 : (isCompact ? 12 : 16),
        8,
      ),
      child: Row(
        children: [
          EnanoPressable(
            child: Tooltip(
              message: 'Küçült',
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
                    key: const Key('voice-minimize-button'),
                    onTap: controller.minimize,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: btnSize,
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.volume_up_rounded,
                      size: 18,
                      color: Color(0xFFB48CFF),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        channelName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: const Color(0xFFF6F7FF),
                          fontSize: isTablet ? 18 : 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0x2E55E6E0),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x6655E6E0)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '$participantCount/${VoiceRoomLimits.maxParticipants}',
                          style: const TextStyle(
                            color: PremiumTheme.cyan,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  statusLabel,
                  key: const Key('voice-duration-label'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: controller.phase == VoiceRoomPhase.active
                        ? const Color(0xFF34D399)
                        : PremiumTheme.mutedText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          EnanoPressable(
            child: Tooltip(
              message: controller.isSpeakerOn ? 'Hoparlör açık' : 'Ahize modu',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: controller.isSpeakerOn
                      ? const Color(0xFF1F6E7A)
                      : const Color(0x801C2235),
                  border: Border.all(
                    color: controller.isSpeakerOn
                        ? PremiumTheme.cyan
                        : const Color(0x4792A0C2),
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const Key('voice-speaker-toggle'),
                    onTap: () => unawaited(controller.toggleSpeakerphone()),
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: btnSize,
                      child: Icon(
                        controller.isSpeakerOn
                            ? Icons.volume_up_rounded
                            : Icons.hearing_rounded,
                        size: 19,
                        color: controller.isSpeakerOn
                            ? Colors.white
                            : PremiumTheme.mutedText,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _VoiceQualityBadge(
            key: const Key('voice-quality-indicator'),
            quality: controller.connectionQuality,
            size: btnSize,
          ),
        ],
      ),
    );
  }

  Widget _buildParticipantsGrid({
    required List<VoiceParticipantRecord> participants,
    required bool isTablet,
    required bool isCompact,
  }) {
    if (participants.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: PremiumTheme.cyan),
            SizedBox(height: 14),
            Text(
              'Ses odasına bağlanılıyor...',
              style: TextStyle(color: PremiumTheme.mutedText, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final count = participants.length;
        final crossAxisCount = isTablet ? (count <= 4 ? 2 : 3) : 2;
        final rowCount = (count / crossAxisCount).ceil();
        final horizontalPad = isTablet ? 28.0 : (isCompact ? 12.0 : 16.0);
        final verticalPad = isTablet ? 12.0 : 8.0;
        final spacing = isTablet ? 14.0 : 10.0;

        final maxGridWidth = isTablet ? 1020.0 : constraints.maxWidth;
        final effectiveWidth = (constraints.maxWidth < maxGridWidth
                ? constraints.maxWidth
                : maxGridWidth) -
            (horizontalPad * 2);
        final tileWidth =
            (effectiveWidth - (spacing * (crossAxisCount - 1))) /
                crossAxisCount;

        final double aspectRatio;
        if (isTablet) {
          final availableHeight = constraints.maxHeight - (verticalPad * 2);
          final targetRowHeight =
              (availableHeight - (spacing * (rowCount - 1))) / rowCount;
          final clampedHeight = targetRowHeight.clamp(190.0, 340.0);
          aspectRatio = (tileWidth / clampedHeight).clamp(0.85, 1.55);
        } else {
          aspectRatio = isCompact ? 0.86 : 0.94;
        }

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxGridWidth),
            child: GridView.builder(
              key: const Key('voice-participants-grid'),
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: verticalPad,
              ),
              itemCount: participants.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                childAspectRatio: aspectRatio,
              ),
              itemBuilder: (context, index) {
                final participant = participants[index];
                final isLocal = participant.uid == controller.currentUid;
                final videoView = isLocal
                    ? controller.buildLocalVideoViewWithFit(
                        mirror: !controller.isScreenSharing,
                        fillScreen: true,
                      )
                    : (controller.hasRemoteVideoFor(participant.uid)
                          ? controller.buildRemoteVideoViewWithFit(
                              participant.uid,
                              fillScreen: true,
                            )
                          : null);

                return _VoiceParticipantCard(
                  key: ValueKey<String>('voice-card-${participant.uid}'),
                  participant: participant,
                  isLocal: isLocal,
                  isCompact: isCompact,
                  videoView: videoView,
                  onTap: () => _focusParticipant(participant.uid),
                  onSwitchCamera:
                      isLocal &&
                              controller.isCameraEnabled &&
                              !controller.isScreenSharing
                          ? () => unawaited(controller.switchCamera())
                          : null,
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildControlsDock({
    required bool isTablet,
    required bool isCompact,
  }) {
    final buttonSize = isTablet ? 58.0 : (isCompact ? 44.0 : 52.0);
    final labelFontSize = isCompact ? 10.5 : 11.5;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isTablet ? 24 : (isCompact ? 8 : 14),
        8,
        isTablet ? 24 : (isCompact ? 8 : 14),
        isTablet ? 22 : 16,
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
                  _VoiceDockButton(
                    key: const Key('voice-toggle-mute'),
                    icon: controller.isMuted
                        ? Icons.mic_off_rounded
                        : Icons.mic_rounded,
                    label: 'Sessiz',
                    active: controller.isMuted,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleMute()),
                  ),
                  _VoiceDockButton(
                    key: const Key('voice-toggle-deafen'),
                    icon: controller.isDeafened
                        ? Icons.headset_off_rounded
                        : Icons.headset_rounded,
                    label: 'Sağır',
                    active: controller.isDeafened,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleDeafen()),
                  ),
                  _VoiceDockButton(
                    key: const Key('voice-toggle-camera'),
                    icon: controller.isCameraEnabled
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                    label: 'Kamera',
                    active: controller.isCameraEnabled,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleCamera()),
                  ),
                  _VoiceDockButton(
                    key: const Key('voice-toggle-screen'),
                    icon: controller.isScreenSharing
                        ? Icons.stop_screen_share_rounded
                        : Icons.screen_share_rounded,
                    label: 'Ekran',
                    active: controller.isScreenSharing,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.toggleScreenShare()),
                  ),
                  _VoiceDockButton(
                    key: const Key('voice-leave-button'),
                    icon: Icons.call_end_rounded,
                    label: 'Kapat',
                    destructive: true,
                    size: buttonSize,
                    fontSize: labelFontSize,
                    onTap: () => unawaited(controller.leaveRoom()),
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

class _VoiceParticipantCard extends StatelessWidget {
  const _VoiceParticipantCard({
    required this.participant,
    required this.isLocal,
    required this.isCompact,
    this.videoView,
    this.onTap,
    this.onSwitchCamera,
    super.key,
  });

  final VoiceParticipantRecord participant;
  final bool isLocal;
  final bool isCompact;
  final Widget? videoView;
  final VoidCallback? onTap;
  final VoidCallback? onSwitchCamera;

  @override
  Widget build(BuildContext context) {
    final speaking = participant.effectiveSpeaking;
    final visuals = participant.decodeAvatarVisuals();

    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: speaking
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
          color: speaking ? null : const Color(0x3D94A1C2),
          boxShadow: speaking
              ? const [
                  BoxShadow(
                    color: Color(0x3855E6E0),
                    blurRadius: 18,
                    offset: Offset(-3, 5),
                  ),
                  BoxShadow(
                    color: Color(0x30FF4FCB),
                    blurRadius: 18,
                    offset: Offset(3, 5),
                  ),
                ]
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.all(speaking ? 2.0 : 1.1),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22.5),
            child: DecoratedBox(
              decoration: const BoxDecoration(color: Color(0xEB11162A)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (videoView != null)
                    videoView!
                  else
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                          gradient: speaking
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
                          color: speaking ? null : const Color(0x2E94A1C2),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: ProfileAvatar(
                            character: visuals.character,
                            background: visuals.background,
                            pattern: visuals.pattern,
                            badge: visuals.badge,
                            size: isCompact ? 62 : 76,
                            circular: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (speaking)
                  Positioned(
                    left: 10,
                    top: 10,
                    child: DecoratedBox(
                      key: Key('voice-speaking-badge-${participant.uid}'),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0D2331),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: PremiumTheme.cyan),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        child: Text(
                          'Konuşuyor...',
                          style: TextStyle(
                            color: PremiumTheme.cyan,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (onSwitchCamera != null)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: EnanoPressable(
                      child: Tooltip(
                        message: 'Kamerayı değiştir',
                        child: Material(
                          color: const Color(0xB80A0D1C),
                          shape: const CircleBorder(
                            side: BorderSide(color: Color(0x52FFFFFF)),
                          ),
                          child: InkWell(
                            key: const Key('voice-switch-camera'),
                            onTap: onSwitchCamera,
                            customBorder: const CircleBorder(),
                            child: const SizedBox.square(
                              dimension: 32,
                              child: Icon(
                                Icons.cameraswitch_outlined,
                                size: 17,
                                color: PremiumTheme.cyan,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xC2090C1A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x2EFFFFFF)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              isLocal
                                  ? '${participant.displayName} (Sen)'
                                  : participant.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFF6F7FF),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (participant.isScreenSharing)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.screen_share_rounded,
                                size: 14,
                                color: PremiumTheme.cyan,
                              ),
                            )
                          else if (participant.isVideoOn)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.videocam_rounded,
                                size: 14,
                                color: PremiumTheme.cyan,
                              ),
                            ),
                          if (participant.isDeafened)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.headset_off_rounded,
                                size: 14,
                                color: Color(0xFFFF718A),
                              ),
                            ),
                          if (participant.isMuted)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.mic_off_rounded,
                                size: 14,
                                color: Color(0xFFFF718A),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (videoView != null && onSwitchCamera == null)
                  const Positioned(
                    right: 10,
                    top: 10,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0x990A0D1C),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            Icons.open_in_full_rounded,
                            size: 14,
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

class _StageCircleButton extends StatelessWidget {
  const _StageCircleButton({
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

class _VoiceQualityBadge extends StatelessWidget {
  const _VoiceQualityBadge({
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

    return Tooltip(
      message: tooltip,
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

class _VoiceDockButton extends StatelessWidget {
  const _VoiceDockButton({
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

class _InlineVoiceAlert extends StatelessWidget {
  const _InlineVoiceAlert({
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

class _VoiceAmbientBackdrop extends StatelessWidget {
  const _VoiceAmbientBackdrop();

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
          child: _VoiceGlowDisc(
            color: Color(0xFFB52CA8),
            alpha: 0.42,
            size: 540,
          ),
        ),
        Positioned(
          bottom: -240,
          left: -210,
          child: _VoiceGlowDisc(
            color: Color(0xFF14A4BA),
            alpha: 0.38,
            size: 540,
          ),
        ),
      ],
    ),
  );
}

class _VoiceGlowDisc extends StatelessWidget {
  const _VoiceGlowDisc({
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
