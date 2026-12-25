import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import 'chat_model.dart';
import 'presence_model.dart';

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
                  color: online ? _onlineGreen : PremiumTheme.midnight,
                  border: Border.all(
                    color: online
                        ? PremiumTheme.midnight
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

/// High-contrast chat bubble with optional one-shot Slide + Scale entrance.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.isMine,
    required this.onLongPress,
    this.animateEntrance = false,
    super.key,
  });

  final ChatMessageRecord message;
  final bool isMine;
  final VoidCallback onLongPress;
  final bool animateEntrance;

  static const _mineDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1A5A6B), Color(0xFF2B3A6B)],
    ),
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(18),
      topRight: Radius.circular(18),
      bottomLeft: Radius.circular(18),
      bottomRight: Radius.circular(5),
    ),
    border: Border.fromBorderSide(BorderSide(color: Color(0x4055E6E0))),
  );

  static const _peerDecoration = BoxDecoration(
    color: Color(0xE6181C36),
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(18),
      topRight: Radius.circular(18),
      bottomLeft: Radius.circular(5),
      bottomRight: Radius.circular(18),
    ),
    border: Border.fromBorderSide(BorderSide(color: Color(0x28FFFFFF))),
  );

  @override
  Widget build(BuildContext context) {
    final timeLabel = ChatFormatting.formatMessageTime(message.createdAt);
    final bubble = Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3.5),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onLongPress: onLongPress,
              borderRadius: BorderRadius.circular(18),
              child: Ink(
                decoration: isMine ? _mineDecoration : _peerDecoration,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 9, 13, 7),
                  child: Column(
                    crossAxisAlignment: isMine
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.text,
                        style: const TextStyle(
                          color: Color(0xFFF5F7FF),
                          fontSize: 14.5,
                          height: 1.38,
                        ),
                      ),
                      if (timeLabel.isNotEmpty || message.isEdited) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (message.isEdited)
                              const Padding(
                                padding: EdgeInsets.only(right: 5),
                                child: Text(
                                  'düzenlendi',
                                  style: TextStyle(
                                    color: Color(0xB3B7BED7),
                                    fontSize: 10.5,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                            if (timeLabel.isNotEmpty)
                              Text(
                                timeLabel,
                                style: const TextStyle(
                                  color: Color(0xCCB7BED7),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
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
          if (value >= 1) return child!;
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
