import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/media/chat_photo_attachment.dart';
import '../../core/theme/premium_theme.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import 'chat_model.dart';
import 'linkified_message_text.dart';
import 'presence_model.dart';

/// Lightweight ambient chat backdrop with top-right purple and bottom-left cyan blooms.
///
/// Rendered inside a [RepaintBoundary] without BackdropFilter, Opacity layers,
/// or looping animations so scrolling stays smooth on mid-range Android devices.
class ChatAmbientBackdrop extends StatelessWidget {
  const ChatAmbientBackdrop({super.key});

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
              colors: [
                Color(0xFF0A0D1C),
                Color(0xFF060812),
                Color(0xFF090B18),
              ],
              stops: [0.0, 0.52, 1.0],
            ),
          ),
        ),
        Positioned(
          top: -220,
          right: -200,
          child: _SoftGlowOrb(
            color: Color(0xFFB52CA8),
            intensity: 0.42,
            size: 560,
          ),
        ),
        Positioned(
          top: -80,
          right: -90,
          child: _SoftGlowOrb(
            color: Color(0xFF6B2FA0),
            intensity: 0.24,
            size: 460,
          ),
        ),
        Positioned(
          bottom: -240,
          left: -210,
          child: _SoftGlowOrb(
            color: Color(0xFF14A4BA),
            intensity: 0.40,
            size: 560,
          ),
        ),
        Positioned(
          bottom: -110,
          left: -90,
          child: _SoftGlowOrb(
            color: Color(0xFF0D647D),
            intensity: 0.24,
            size: 430,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x14000000), Color(0x22000000)],
            ),
          ),
        ),
      ],
    ),
  );
}

class _SoftGlowOrb extends StatelessWidget {
  const _SoftGlowOrb({
    required this.color,
    required this.intensity,
    required this.size,
  });

  final Color color;
  final double intensity;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: intensity),
            color.withValues(alpha: intensity * 0.42),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ),
      ),
    ),
  );
}

/// Wraps [ProfileAvatar] with a Discord-style live presence dot.
///
/// Green filled circle when effectively online (within 2 minutes),
/// dark hollow ring when offline, and hidden when no presence exists yet.
class OnlineAvatarBadge extends StatelessWidget {
  const OnlineAvatarBadge({
    required this.profile,
    required this.presence,
    this.size = 46,
    this.now,
    super.key,
  });

  final ProfileRecord profile;
  final PresenceRecord? presence;
  final double size;
  final DateTime? now;

  static const Color _onlineGreen = Color(0xFF34D399);

  @override
  Widget build(BuildContext context) {
    final hasPresence = presence != null && presence!.lastSeenAt != null;
    final online = PresenceEvaluator.isEffectivelyOnline(presence, now: now);
    final dotSize = (size * 0.28).clamp(11.0, 15.0);

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ProfileAvatar(
            character: profile.avatarCharacter,
            background: profile.avatarBackground,
            pattern: profile.avatarPattern,
            badge: profile.profileBadge,
            photoUrl: profile.photoUrl,
            size: size,
            circular: true,
          ),
          if (hasPresence)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                key: Key(
                  online
                      ? 'presence-dot-online-${profile.uid}'
                      : 'presence-dot-offline-${profile.uid}',
                ),
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: online ? _onlineGreen : const Color(0xFF0B0E1D),
                  border: Border.all(
                    color: online
                        ? const Color(0xFF0B0E1D)
                        : const Color(0xFF6B7394),
                    width: online ? 2.2 : 2.0,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Three soft bouncing dots whose [AnimationController] runs ONLY when [active] is true.
class TypingIndicatorDots extends StatefulWidget {
  const TypingIndicatorDots({
    required this.active,
    this.dotColor = PremiumTheme.cyan,
    this.dotSize = 6.5,
    super.key,
  });

  final bool active;
  final Color dotColor;
  final double dotSize;

  @override
  State<TypingIndicatorDots> createState() => TypingIndicatorDotsState();
}

@visibleForTesting
class TypingIndicatorDotsState extends State<TypingIndicatorDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @visibleForTesting
  bool get isAnimating => _controller.isAnimating;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.active) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant TypingIndicatorDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return const SizedBox.shrink();
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(3, (index) {
            final phase = (_controller.value * 2 * math.pi) - (index * 0.85);
            final wave = (math.sin(phase) + 1) * 0.5;
            final dy = -3.8 * wave;
            final scale = 0.78 + (0.28 * wave);
            return Padding(
              padding: EdgeInsets.only(right: index == 2 ? 0 : 4.5),
              child: Transform.translate(
                offset: Offset(0, dy),
                child: Transform.scale(
                  scale: scale,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.dotColor,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(dimension: widget.dotSize),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// High-contrast chat bubble matching the ENANO neon glass style with
/// real read/sent receipt ticks and optional one-shot Slide + Scale entrance.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.isMine,
    required this.onLongPress,
    this.groupedMessages,
    this.onMessageLongPress,
    this.peerLastReadAt,
    this.maxWidth,
    this.animateEntrance = false,
    this.now,
    super.key,
  });

  final ChatMessageRecord message;
  final List<ChatMessageRecord>? groupedMessages;
  final bool isMine;
  final VoidCallback onLongPress;
  final ValueChanged<ChatMessageRecord>? onMessageLongPress;
  final DateTime? peerLastReadAt;
  final double? maxWidth;
  final bool animateEntrance;
  final DateTime? now;

  static const BorderRadius _mineOuterRadius = BorderRadius.only(
    topLeft: Radius.circular(18),
    topRight: Radius.circular(18),
    bottomLeft: Radius.circular(18),
    bottomRight: Radius.circular(5),
  );

  static const BorderRadius _mineInnerRadius = BorderRadius.only(
    topLeft: Radius.circular(16.7),
    topRight: Radius.circular(16.7),
    bottomLeft: Radius.circular(16.7),
    bottomRight: Radius.circular(3.7),
  );

  static const BorderRadius _peerRadius = BorderRadius.only(
    topLeft: Radius.circular(18),
    topRight: Radius.circular(18),
    bottomLeft: Radius.circular(5),
    bottomRight: Radius.circular(18),
  );

  static const BoxDecoration _mineBorderDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Color(0xFF47E6DF), Color(0xFF8C7DFF), Color(0xFFFF59C7)],
    ),
    borderRadius: _mineOuterRadius,
  );

  static const BoxDecoration _mineFillDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xEB1A5466), Color(0xEB3B3D70), Color(0xEB6B3068)],
      stops: [0.0, 0.56, 1.0],
    ),
    borderRadius: _mineInnerRadius,
  );

  static const BoxDecoration _peerDecoration = BoxDecoration(
    color: Color(0xD91A1F31),
    borderRadius: _peerRadius,
    border: Border.fromBorderSide(
      BorderSide(color: Color(0x479AA5C7), width: 1.0),
    ),
  );

  static bool isReadByPeer({
    required ChatMessageRecord message,
    required bool isMine,
    required DateTime? peerLastReadAt,
  }) {
    if (!isMine) {
      return false;
    }
    final createdAt = message.createdAt;
    if (createdAt == null || peerLastReadAt == null) {
      return false;
    }
    return !peerLastReadAt.isBefore(createdAt);
  }

  Widget _buildSingleItemContent({
    required ChatMessageRecord item,
    required DateTime effectiveNow,
    required double photoMaxWidth,
    required bool showInlineEdited,
  }) {
    final hasCaption = item.text.trim().isNotEmpty;
    if (item.isDeleted) {
      return Row(
        key: Key('msg-deleted-${item.id}'),
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(
            Icons.block_rounded,
            size: 15,
            color: Color(0x99B3BBD4),
          ),
          SizedBox(width: 6),
          Flexible(
            child: Text(
              ChatFormatting.deletedMessageText,
              style: TextStyle(
                color: Color(0xC2CBD2EA),
                fontSize: 14,
                fontStyle: FontStyle.italic,
                height: 1.32,
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (item.hasImage) ...[
          ChatPhotoAttachment(
            messageId: item.id,
            imageUrl: item.imageUrl!,
            isExpired: item.isImageExpiredAt(effectiveNow),
            caption: item.text,
            maxWidth: photoMaxWidth,
          ),
          if (hasCaption) const SizedBox(height: 6),
        ],
        if (hasCaption || !item.hasImage)
          LinkifiedMessageText(
            text: item.text,
            style: const TextStyle(
              color: Color(0xFFF5F7FF),
              fontSize: 15,
              height: 1.35,
            ),
          ),
        if (showInlineEdited && item.isEdited)
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Text(
              'düzenlendi',
              style: TextStyle(
                color: Color(0x9EC5CCE2),
                fontSize: 9.8,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = (groupedMessages != null && groupedMessages!.isNotEmpty)
        ? groupedMessages!
        : <ChatMessageRecord>[message];
    final lastItem = items.last;
    final isGrouped = items.length > 1;
    final timeLabel = ChatFormatting.formatMessageTime(lastItem.createdAt);
    final isRead = isReadByPeer(
      message: lastItem,
      isMine: isMine,
      peerLastReadAt: peerLastReadAt,
    );
    final effectiveMaxWidth =
        maxWidth ?? (math.min(MediaQuery.sizeOf(context).width, 860.0) * 0.78);

    final effectiveNow = now ?? DateTime.now();
    final photoMaxWidth = (effectiveMaxWidth - 28).clamp(150.0, 260.0);

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 13, 8),
      child: Column(
        crossAxisAlignment: isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: (items[i - 1].hasImage || items[i].hasImage)
                      ? 5
                      : 2.5,
                ),
                child: (items[i - 1].hasImage || items[i].hasImage)
                    ? const SizedBox(height: 1)
                    : const SizedBox.shrink(),
              ),
            if (isGrouped)
              InkWell(
                onLongPress: () => onMessageLongPress != null
                    ? onMessageLongPress!(items[i])
                    : onLongPress(),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.5),
                  child: _buildSingleItemContent(
                    item: items[i],
                    effectiveNow: effectiveNow,
                    photoMaxWidth: photoMaxWidth,
                    showInlineEdited: i < items.length - 1,
                  ),
                ),
              )
            else
              _buildSingleItemContent(
                item: items[i],
                effectiveNow: effectiveNow,
                photoMaxWidth: photoMaxWidth,
                showInlineEdited: false,
              ),
          ],
          if (timeLabel.isNotEmpty || lastItem.isEdited || isMine) ...[
            const SizedBox(height: 5),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (lastItem.isEdited)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Text(
                      'düzenlendi',
                      style: TextStyle(
                        color: Color(0xB8C5CCE2),
                        fontSize: 10.5,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                if (timeLabel.isNotEmpty)
                  Text(
                    timeLabel,
                    style: TextStyle(
                      color: isMine
                          ? const Color(0xD9D4DBEE)
                          : const Color(0xFFB3BBD4),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                if (isMine) ...[
                  const SizedBox(width: 4),
                  Icon(
                    isRead ? Icons.done_all_rounded : Icons.done_rounded,
                    key: Key(
                      isRead
                          ? 'msg-read-receipt-${lastItem.id}'
                          : 'msg-sent-receipt-${lastItem.id}',
                    ),
                    size: 15,
                    color: isRead
                        ? PremiumTheme.cyan
                        : const Color(0xB3B7BED7),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );

    final bubbleSurface = isMine
        ? DecoratedBox(
            decoration: _mineBorderDecoration,
            child: Padding(
              padding: const EdgeInsets.all(1.3),
              child: ClipRRect(
                borderRadius: _mineInnerRadius,
                child: DecoratedBox(
                  decoration: _mineFillDecoration,
                  child: Material(
                    color: Colors.transparent,
                    child: isGrouped
                        ? content
                        : InkWell(
                            onLongPress: onLongPress,
                            borderRadius: _mineInnerRadius,
                            child: content,
                          ),
                  ),
                ),
              ),
            ),
          )
        : ClipRRect(
            borderRadius: _peerRadius,
            child: DecoratedBox(
              decoration: _peerDecoration,
              child: Material(
                color: Colors.transparent,
                child: isGrouped
                    ? content
                    : InkWell(
                        onLongPress: onLongPress,
                        borderRadius: _peerRadius,
                        child: content,
                      ),
              ),
            ),
          );

    final bubble = Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: effectiveMaxWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.5),
          child: bubbleSurface,
        ),
      ),
    );

    if (!animateEntrance) {
      return RepaintBoundary(child: bubble);
    }

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: bubble,
        builder: (context, value, child) {
          if (value >= 1) {
            return child!;
          }
          final dy = (1 - value) * 14;
          final scale = 0.94 + (0.06 * value);
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              alignment: isMine ? Alignment.bottomRight : Alignment.bottomLeft,
              child: child,
            ),
          );
        },
      ),
    );
  }
}
