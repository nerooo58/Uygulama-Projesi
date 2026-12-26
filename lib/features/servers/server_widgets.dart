import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/media/chat_photo_attachment.dart';
import '../../core/theme/premium_theme.dart';
import '../chat/chat_model.dart';
import '../chat/linkified_message_text.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../salons/salon_model.dart';
import '../voice/voice_room_model.dart';
import 'server_model.dart';

/// Lightweight ambient backdrop rendered inside a [RepaintBoundary] without blur filters or opacity layers.
class ServerAmbientBackdrop extends StatelessWidget {
  const ServerAmbientBackdrop({super.key});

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
          top: -210,
          right: -190,
          child: _RadialGlowDisc(
            color: Color(0xFFB52CA8),
            intensity: 0.40,
            size: 540,
          ),
        ),
        Positioned(
          top: -70,
          right: -90,
          child: _RadialGlowDisc(
            color: Color(0xFF6B2FA0),
            intensity: 0.24,
            size: 440,
          ),
        ),
        Positioned(
          bottom: -240,
          left: -200,
          child: _RadialGlowDisc(
            color: Color(0xFF14A4BA),
            intensity: 0.36,
            size: 540,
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

class _RadialGlowDisc extends StatelessWidget {
  const _RadialGlowDisc({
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
            color.withValues(alpha: intensity * 0.40),
            color.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ),
      ),
    ),
  );
}

/// Gaming-styled server icon badge distinct from personal profile avatars.
class ServerIconBadge extends StatelessWidget {
  const ServerIconBadge({
    required this.iconKey,
    required this.colorKey,
    this.size = 44,
    this.borderRadius,
    super.key,
  });

  final String iconKey;
  final String colorKey;
  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final iconOption = ServerIconCatalog.resolve(iconKey);
    final colorOption = ServerColorCatalog.resolve(colorKey);
    final radius = borderRadius ?? (size * 0.30);

    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colorOption.primary.withValues(alpha: 0.30),
              colorOption.secondary.withValues(alpha: 0.85),
            ],
          ),
          border: Border.all(
            color: colorOption.primary.withValues(alpha: 0.72),
            width: 1.2,
          ),
        ),
        child: Center(
          child: Icon(
            iconOption.icon,
            size: size * 0.52,
            color: colorOption.primary,
          ),
        ),
      ),
    );
  }
}

/// Outlined role badge matching the reference screenshots (`Mod`, `Admin`, custom).
class ServerRoleBadge extends StatelessWidget {
  const ServerRoleBadge({
    required this.role,
    this.compact = false,
    super.key,
  });

  final ServerRoleRecord role;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = role.colorOption.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.65), width: 0.9),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 7,
          vertical: compact ? 1.5 : 2.5,
        ),
        child: Text(
          role.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: compact ? 10 : 10.5,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

/// Pinned message bar shown at the top of a DM or server channel.
class PinnedMessageBanner extends StatelessWidget {
  const PinnedMessageBanner({
    required this.text,
    this.canUnpin = false,
    this.onTap,
    this.onUnpin,
    super.key,
  });

  final String text;
  final bool canUnpin;
  final VoidCallback? onTap;
  final VoidCallback? onUnpin;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xD9161D35),
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x4D55E6E0), width: 0.9),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.push_pin_rounded,
              size: 16,
              color: PremiumTheme.cyan,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Sabitlenmiş mesaj',
                    style: TextStyle(
                      color: PremiumTheme.cyan,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            if (canUnpin && onUnpin != null)
              IconButton(
                key: const Key('pinned-banner-unpin-button'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                tooltip: 'Sabitlemeyi kaldır',
                onPressed: onUnpin,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: PremiumTheme.mutedText,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Channel message bubble matching the reference screenshots:
/// peer avatar + sender name + outlined role badge above bubble; own neon-bordered bubble.
class ServerChannelMessageBubble extends StatelessWidget {
  const ServerChannelMessageBubble({
    required this.message,
    required this.senderDisplayName,
    required this.senderProfile,
    required this.senderRole,
    required this.isMine,
    required this.onLongPress,
    this.groupedMessages,
    this.onMessageLongPress,
    this.maxWidth,
    this.animateEntrance = false,
    this.now,
    super.key,
  });

  final ServerChannelMessageRecord message;
  final List<ServerChannelMessageRecord>? groupedMessages;
  final String senderDisplayName;
  final ProfileRecord? senderProfile;
  final ServerRoleRecord? senderRole;
  final bool isMine;
  final VoidCallback onLongPress;
  final ValueChanged<ServerChannelMessageRecord>? onMessageLongPress;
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

  Widget _buildSingleItemContent({
    required ServerChannelMessageRecord item,
    required DateTime effectiveNow,
    required double photoMaxWidth,
    required bool showInlineMeta,
  }) {
    final hasCaption = item.text.trim().isNotEmpty;
    if (item.isDeleted) {
      return Row(
        key: Key('server-msg-deleted-${item.id}'),
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(
            Icons.block_rounded,
            size: 14.5,
            color: Color(0x99B3BBD4),
          ),
          SizedBox(width: 6),
          Flexible(
            child: Text(
              ChatFormatting.deletedMessageText,
              style: TextStyle(
                color: Color(0xC2CBD2EA),
                fontSize: 13.8,
                fontStyle: FontStyle.italic,
                height: 1.32,
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment:
          isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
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
              fontSize: 14.5,
              height: 1.34,
            ),
          ),
        if (showInlineMeta && (item.isEdited || item.pinned))
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.pinned)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.push_pin_rounded,
                      size: 10.5,
                      color: PremiumTheme.cyan,
                    ),
                  ),
                if (item.isEdited)
                  const Text(
                    'düzenlendi',
                    style: TextStyle(
                      color: Color(0x9EC5CCE2),
                      fontSize: 9.8,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = (groupedMessages != null && groupedMessages!.isNotEmpty)
        ? groupedMessages!
        : <ServerChannelMessageRecord>[message];
    final lastItem = items.last;
    final isGrouped = items.length > 1;
    final timeLabel = ChatFormatting.formatMessageTime(lastItem.createdAt);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final effectiveMaxWidth =
        maxWidth ??
        (math.min(screenWidth, 860.0) * 0.74).clamp(120.0, screenWidth);
    final effectiveNow = now ?? DateTime.now();
    final photoMaxWidth = (effectiveMaxWidth - 26).clamp(150.0, 260.0);

    final bubbleTextContent = Padding(
      padding: const EdgeInsets.fromLTRB(13, 8.5, 12, 7),
      child: Column(
        crossAxisAlignment:
            isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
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
                    showInlineMeta: i < items.length - 1,
                  ),
                ),
              )
            else
              _buildSingleItemContent(
                item: items[i],
                effectiveNow: effectiveNow,
                photoMaxWidth: photoMaxWidth,
                showInlineMeta: false,
              ),
          ],
          if (timeLabel.isNotEmpty || lastItem.isEdited || lastItem.pinned) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (lastItem.pinned)
                  const Padding(
                    padding: EdgeInsets.only(right: 5),
                    child: Icon(
                      Icons.push_pin_rounded,
                      size: 11.5,
                      color: PremiumTheme.cyan,
                    ),
                  ),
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
                      fontSize: 10.8,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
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
                        ? bubbleTextContent
                        : InkWell(
                            onLongPress: onLongPress,
                            borderRadius: _mineInnerRadius,
                            child: bubbleTextContent,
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
                    ? bubbleTextContent
                    : InkWell(
                        onLongPress: onLongPress,
                        borderRadius: _peerRadius,
                        child: bubbleTextContent,
                      ),
              ),
            ),
          );

    final rowWidget = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment:
            isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          if (!isMine) ...[
            Padding(
              padding: const EdgeInsets.only(right: 9, bottom: 2),
              child: ProfileAvatar(
                character:
                    senderProfile?.avatarCharacter ??
                    ProfileAvatarCatalog.defaultCharacter,
                background:
                    senderProfile?.avatarBackground ??
                    ProfileAvatarCatalog.defaultBackground,
                pattern:
                    senderProfile?.avatarPattern ??
                    ProfileAvatarCatalog.defaultPattern,
                badge:
                    senderProfile?.profileBadge ??
                    ProfileAvatarCatalog.defaultBadge,
                photoUrl: senderProfile?.photoUrl,
                size: 34,
                circular: true,
              ),
            ),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment:
                  isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 4, left: 2, right: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          senderDisplayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: senderRole != null && !isMine
                                ? senderRole!.colorOption.primary
                                : const Color(0xFFF4F5FF),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (senderRole != null && !isMine) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: ServerRoleBadge(
                            role: senderRole!,
                            compact: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: effectiveMaxWidth),
                  child: bubbleSurface,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!animateEntrance) {
      return RepaintBoundary(child: rowWidget);
    }

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: rowWidget,
        builder: (context, value, child) {
          if (value >= 1) return child!;
          return Transform.translate(
            offset: Offset(0, (1 - value) * 12),
            child: Transform.scale(
              scale: 0.95 + (0.05 * value),
              alignment: isMine ? Alignment.bottomRight : Alignment.bottomLeft,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Docked tablet sidebar / phone drawer matching the ENANO reference screenshots.
/// Contains zero fake voice participants or fake badge numbers.
class ServerSidebarPanel extends StatelessWidget {
  const ServerSidebarPanel({
    required this.server,
    required this.channels,
    required this.activeChannelId,
    required this.permissions,
    required this.currentProfile,
    required this.currentRole,
    required this.isDocked,
    required this.onHomePressed,
    required this.onSelectChannel,
    required this.onCreateChannelPressed,
    required this.onEditChannelPressed,
    required this.onOpenSettingsPressed,
    required this.onOpenInvitePressed,
    required this.onOpenMembersPressed,
    this.voiceParticipantsByChannel =
        const <String, List<VoiceParticipantRecord>>{},
    this.activeVoiceChannelId,
    this.isVoiceMuted = false,
    this.isVoiceDeafened = false,
    this.onToggleVoiceMute,
    this.onToggleVoiceDeafen,
    this.salons = const <SalonRecord>[],
    this.onSelectSalon,
    this.onCreateSalonPressed,
    this.onDeleteSalonPressed,
    super.key,
  });

  final ServerRecord server;
  final List<ServerChannelRecord> channels;
  final String? activeChannelId;
  final ServerPermissionSet permissions;
  final ProfileRecord? currentProfile;
  final ServerRoleRecord? currentRole;
  final bool isDocked;
  final VoidCallback onHomePressed;
  final ValueChanged<ServerChannelRecord> onSelectChannel;
  final ValueChanged<ServerChannelType> onCreateChannelPressed;
  final ValueChanged<ServerChannelRecord> onEditChannelPressed;
  final VoidCallback onOpenSettingsPressed;
  final VoidCallback onOpenInvitePressed;
  final VoidCallback onOpenMembersPressed;
  final Map<String, List<VoiceParticipantRecord>> voiceParticipantsByChannel;
  final String? activeVoiceChannelId;
  final bool isVoiceMuted;
  final bool isVoiceDeafened;
  final VoidCallback? onToggleVoiceMute;
  final VoidCallback? onToggleVoiceDeafen;
  final List<SalonRecord> salons;
  final ValueChanged<SalonRecord>? onSelectSalon;
  final VoidCallback? onCreateSalonPressed;
  final ValueChanged<SalonRecord>? onDeleteSalonPressed;

  @override
  Widget build(BuildContext context) {
    final textChannels = channels
        .where((c) => c.type == ServerChannelType.text)
        .toList(growable: false);
    final voiceChannels = channels
        .where((c) => c.type == ServerChannelType.voice)
        .toList(growable: false);
    final displayName = currentProfile?.displayName.trim().isNotEmpty == true
        ? currentProfile!.displayName.trim()
        : 'Kullanıcı';
    final username = currentProfile?.username?.trim() ?? '';
    final radius = isDocked
        ? BorderRadius.zero
        : const BorderRadius.horizontal(right: Radius.circular(26));

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xEE0B0E1D),
            borderRadius: isDocked ? null : radius,
            border: isDocked
                ? const Border(right: BorderSide(color: Color(0x1EFFFFFF)))
                : Border.all(color: const Color(0x1EFFFFFF)),
          ),
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isDocked) ...[
                        Center(
                          child: RepaintBoundary(
                            child: ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback:
                                  PremiumTheme.accentGradient.createShader,
                              child: const Text(
                                'ENANO',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: EnanoPressable(
                              child: Material(
                                color: const Color(0x1AFFFFFF),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: const BorderSide(
                                    color: Color(0x2EFFFFFF),
                                  ),
                                ),
                                child: InkWell(
                                  key: const Key('server-sidebar-home-button'),
                                  onTap: onHomePressed,
                                  borderRadius: BorderRadius.circular(14),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.home_outlined,
                                          size: 18,
                                          color: PremiumTheme.cyan,
                                        ),
                                        SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            'Ana Sayfa',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Color(0xFFF4F5FF),
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!isDocked) ...[
                            const SizedBox(width: 10),
                            RepaintBoundary(
                              child: ShaderMask(
                                blendMode: BlendMode.srcIn,
                                shaderCallback:
                                    PremiumTheme.accentGradient.createShader,
                                child: const Text(
                                  'ENANO',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xB8161B33),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x2EFFFFFF)),
                        ),
                        child: Row(
                          children: [
                            ServerIconBadge(
                              iconKey: server.iconKey,
                              colorKey: server.colorKey,
                              size: 38,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    server.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFF4F5FF),
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${server.memberCount} üye',
                                    maxLines: 1,
                                    style: const TextStyle(
                                      color: PremiumTheme.mutedText,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: const Key('server-sidebar-settings-button'),
                              tooltip: 'Sunucu ayarları',
                              visualDensity: VisualDensity.compact,
                              onPressed: onOpenSettingsPressed,
                              icon: const Icon(
                                Icons.settings_outlined,
                                size: 20,
                                color: PremiumTheme.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                    children: [
                      _ChannelSectionHeader(
                        label: 'SOHBET KANALLARI',
                        canAdd: permissions.canManageChannels &&
                            channels.length < ServerLimits.maxChannelsPerServer,
                        addKey: const Key('server-add-text-channel-button'),
                        onAdd: () =>
                            onCreateChannelPressed(ServerChannelType.text),
                      ),
                      const SizedBox(height: 6),
                      if (textChannels.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Text(
                            'Henüz sohbet kanalı yok',
                            style: TextStyle(
                              color: PremiumTheme.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      else
                        for (final ch in textChannels)
                          _ChannelTile(
                            key: Key('server-channel-tile-${ch.id}'),
                            channel: ch,
                            selected: ch.id == activeChannelId,
                            canManage: permissions.canManageChannels,
                            onTap: () => onSelectChannel(ch),
                            onEdit: () => onEditChannelPressed(ch),
                          ),
                      const SizedBox(height: 18),
                      _ChannelSectionHeader(
                        label: 'SES KANALLARI',
                        canAdd: permissions.canManageChannels &&
                            channels.length < ServerLimits.maxChannelsPerServer,
                        addKey: const Key('server-add-voice-channel-button'),
                        onAdd: () =>
                            onCreateChannelPressed(ServerChannelType.voice),
                      ),
                      const SizedBox(height: 6),
                      if (voiceChannels.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Text(
                            'Henüz ses kanalı yok',
                            style: TextStyle(
                              color: PremiumTheme.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      else
                        for (final ch in voiceChannels)
                          _ChannelTile(
                            key: Key('server-channel-tile-${ch.id}'),
                            channel: ch,
                            selected: ch.id == activeVoiceChannelId,
                            canManage: permissions.canManageChannels,
                            voiceParticipants:
                                voiceParticipantsByChannel[ch.id] ??
                                const <VoiceParticipantRecord>[],
                            onTap: () => onSelectChannel(ch),
                            onEdit: () => onEditChannelPressed(ch),
                          ),
                      const SizedBox(height: 18),
                      _ChannelSectionHeader(
                        label: '3D SALONLAR',
                        canAdd: (permissions.isOwner ||
                                permissions.canManageChannels) &&
                            onCreateSalonPressed != null &&
                            salons.length < SalonLimits.maxSalonsPerServer,
                        addKey: const Key('server-add-salon-button'),
                        onAdd: onCreateSalonPressed ?? () {},
                      ),
                      const SizedBox(height: 6),
                      if (salons.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Text(
                            'Henüz 3D salon yok',
                            style: TextStyle(
                              color: PremiumTheme.mutedText,
                              fontSize: 12.5,
                            ),
                          ),
                        )
                      else
                        for (final salon in salons)
                          _SalonTile(
                            key: Key('server-salon-tile-${salon.id}'),
                            salon: salon,
                            canManage: permissions.isOwner ||
                                salon.ownerUid == currentProfile?.uid,
                            onTap: () => onSelectSalon?.call(salon),
                            onDelete: onDeleteSalonPressed != null
                                ? () => onDeleteSalonPressed!(salon)
                                : null,
                          ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SidebarActionPill(
                          key: const Key('server-sidebar-invite-button'),
                          icon: Icons.link_rounded,
                          iconColor: PremiumTheme.cyan,
                          label: 'Davet Linki',
                          onTap: onOpenInvitePressed,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SidebarActionPill(
                          key: const Key('server-sidebar-members-button'),
                          icon: Icons.people_outline_rounded,
                          iconColor: PremiumTheme.pink,
                          label: 'Üyeler',
                          onTap: onOpenMembersPressed,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xB8161B33),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0x26FFFFFF)),
                  ),
                  child: Row(
                    children: [
                      ProfileAvatar(
                        character:
                            currentProfile?.avatarCharacter ??
                            ProfileAvatarCatalog.defaultCharacter,
                        background:
                            currentProfile?.avatarBackground ??
                            ProfileAvatarCatalog.defaultBackground,
                        pattern:
                            currentProfile?.avatarPattern ??
                            ProfileAvatarCatalog.defaultPattern,
                        badge:
                            currentProfile?.profileBadge ??
                            ProfileAvatarCatalog.defaultBadge,
                        photoUrl: currentProfile?.photoUrl,
                        size: 38,
                        circular: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFFF4F5FF),
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (currentRole != null) ...[
                                  const SizedBox(width: 6),
                                  ServerRoleBadge(
                                    role: currentRole!,
                                    compact: true,
                                  ),
                                ],
                              ],
                            ),
                            if (username.isNotEmpty)
                              Text(
                                '@$username',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: PremiumTheme.mutedText,
                                  fontSize: 11.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (activeVoiceChannelId != null) ...[
                        if (onToggleVoiceMute != null)
                          IconButton(
                            key: const Key('sidebar-voice-mute-button'),
                            tooltip: isVoiceMuted
                                ? 'Mikrofonu aç'
                                : 'Mikrofonu kapat',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 30,
                              height: 30,
                            ),
                            onPressed: onToggleVoiceMute,
                            icon: Icon(
                              isVoiceMuted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              size: 18,
                              color: isVoiceMuted
                                  ? const Color(0xFFFF718A)
                                  : PremiumTheme.cyan,
                            ),
                          ),
                        if (onToggleVoiceDeafen != null)
                          IconButton(
                            key: const Key('sidebar-voice-deafen-button'),
                            tooltip: isVoiceDeafened
                                ? 'Sağırlaştırmayı kapat'
                                : 'Sağırlaştır',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 30,
                              height: 30,
                            ),
                            onPressed: onToggleVoiceDeafen,
                            icon: Icon(
                              isVoiceDeafened
                                  ? Icons.headset_off_rounded
                                  : Icons.headset_rounded,
                              size: 18,
                              color: isVoiceDeafened
                                  ? const Color(0xFFFF718A)
                                  : PremiumTheme.mutedText,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelSectionHeader extends StatelessWidget {
  const _ChannelSectionHeader({
    required this.label,
    required this.canAdd,
    required this.addKey,
    required this.onAdd,
  });

  final String label;
  final bool canAdd;
  final Key addKey;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: PremiumTheme.mutedText,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
      ),
      if (canAdd)
        IconButton(
          key: addKey,
          tooltip: 'Kanal ekle',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          onPressed: onAdd,
          icon: const Icon(
            Icons.add_rounded,
            size: 19,
            color: PremiumTheme.cyan,
          ),
        ),
    ],
  );
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile({
    required this.channel,
    required this.selected,
    required this.canManage,
    required this.onTap,
    required this.onEdit,
    this.voiceParticipants = const <VoiceParticipantRecord>[],
    super.key,
  });

  final ServerChannelRecord channel;
  final bool selected;
  final bool canManage;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final List<VoiceParticipantRecord> voiceParticipants;

  @override
  Widget build(BuildContext context) {
    final visibleParticipants = voiceParticipants
        .take(3)
        .toList(growable: false);
    final stackWidth = visibleParticipants.isEmpty
        ? 0.0
        : 18.0 + ((visibleParticipants.length - 1) * 12.0);

    final rowContent = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                channel.isVoice ? Icons.volume_up_rounded : Icons.tag_rounded,
                size: 18,
                color: selected
                    ? PremiumTheme.cyan
                    : (channel.isVoice
                          ? const Color(0xFFB48CFF)
                          : PremiumTheme.mutedText),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected
                        ? const Color(0xFFF6F7FF)
                        : const Color(0xFFC8CFE6),
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (channel.isVoice && voiceParticipants.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: DecoratedBox(
                    key: Key('server-voice-count-${channel.id}'),
                    decoration: BoxDecoration(
                      color: const Color(0x2855E6E0),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x5255E6E0)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      child: Text(
                        '${voiceParticipants.length}/${VoiceRoomLimits.maxParticipants}',
                        style: const TextStyle(
                          color: PremiumTheme.cyan,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              if (channel.accessMode == ChannelAccessMode.readonly)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    size: 13.5,
                    color: PremiumTheme.mutedText,
                  ),
                ),
              if (canManage)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 26,
                    height: 26,
                  ),
                  tooltip: 'Kanalı düzenle',
                  onPressed: onEdit,
                  icon: const Icon(
                    Icons.tune_rounded,
                    size: 15,
                    color: Color(0x99B7BED7),
                  ),
                ),
            ],
          ),
          if (channel.isVoice && visibleParticipants.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              key: Key('server-voice-participants-${channel.id}'),
              padding: const EdgeInsets.only(left: 27),
              child: Row(
                children: [
                  SizedBox(
                    width: stackWidth,
                    height: 18,
                    child: Stack(
                      children: [
                        for (var i = 0; i < visibleParticipants.length; i++)
                          Positioned(
                            left: i * 12.0,
                            child: Builder(
                              builder: (_) {
                                final visuals = visibleParticipants[i]
                                    .decodeAvatarVisuals();
                                return DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: const Color(0xFF0B0E1D),
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(1),
                                    child: ProfileAvatar(
                                      character: visuals.character,
                                      background: visuals.background,
                                      pattern: visuals.pattern,
                                      badge: visuals.badge,
                                      size: 16,
                                      circular: true,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      voiceParticipants.map((p) => p.displayName).join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PremiumTheme.mutedText,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: selected
          ? DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xFF47E6DF),
                    Color(0xFF8C7DFF),
                    Color(0xFFFF59C7),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(1.15),
                child: Material(
                  color: const Color(0xFF17203A),
                  borderRadius: BorderRadius.circular(10.8),
                  child: InkWell(
                    onTap: onTap,
                    onLongPress: canManage ? onEdit : null,
                    borderRadius: BorderRadius.circular(10.8),
                    child: rowContent,
                  ),
                ),
              ),
            )
          : Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                onTap: onTap,
                onLongPress: canManage ? onEdit : null,
                borderRadius: BorderRadius.circular(12),
                child: rowContent,
              ),
            ),
    );
  }
}

class _SidebarActionPill extends StatelessWidget {
  const _SidebarActionPill({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Material(
      color: const Color(0x16FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0x2AFFFFFF)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: iconColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _SalonTile extends StatelessWidget {
  const _SalonTile({
    required this.salon,
    required this.canManage,
    required this.onTap,
    this.onDelete,
    super.key,
  });

  final SalonRecord salon;
  final bool canManage;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final isFull = salon.isFull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          onLongPress: (canManage && onDelete != null) ? onDelete : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  salon.venueType.icon,
                  size: 18,
                  color: PremiumTheme.cyan,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    salon.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFE6E9F8),
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                DecoratedBox(
                  key: Key('server-salon-count-${salon.id}'),
                  decoration: BoxDecoration(
                    color: isFull
                        ? const Color(0x2EFF718A)
                        : const Color(0x2855E6E0),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isFull
                          ? const Color(0x66FF718A)
                          : const Color(0x5255E6E0),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    child: Text(
                      '${salon.occupancy}/${SalonLimits.maxOccupancy}',
                      style: TextStyle(
                        color: isFull
                            ? const Color(0xFFFF8AA1)
                            : PremiumTheme.cyan,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (canManage && onDelete != null) ...[
                  const SizedBox(width: 2),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 26,
                      height: 26,
                    ),
                    tooltip: 'Salonu sil',
                    onPressed: onDelete,
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 15,
                      color: Color(0x99B7BED7),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
