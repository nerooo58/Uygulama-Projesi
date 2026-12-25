import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../chat/chat_model.dart';
import '../chat/chat_page.dart';
import '../chat/chat_widgets.dart';
import '../chat/presence_model.dart';
import '../friends/friends_model.dart';
import '../friends/friends_repository.dart';
import 'profile_image.dart';
import 'profile_model.dart';
import 'profile_pages.dart';
import 'report_user_sheet.dart';

class UserProfilePage extends StatefulWidget {
  const UserProfilePage({
    required this.currentUid,
    required this.profile,
    this.initialState,
    this.initialRelationship,
    this.friendsRepository,
    this.chatRepository,
    this.presenceRepository,
    this.reportRepository,
    this.profileRepository,
    this.nowProvider,
    this.onRelationshipChanged,
    super.key,
  });

  final String currentUid;
  final ProfileRecord profile;
  final FriendRelationshipState? initialState;
  final FriendshipRecord? initialRelationship;
  final FriendsDataSource? friendsRepository;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final ReportDataSource? reportRepository;
  final ProfileDataSource? profileRepository;
  final DateTime Function()? nowProvider;
  final void Function(
    FriendRelationshipState state,
    FriendshipRecord? relationship,
  )? onRelationshipChanged;

  @override
  State<UserProfilePage> createState() => _UserProfilePageState();
}

class _UserProfilePageState extends State<UserProfilePage> {
  late final FriendsDataSource _friendsRepository;
  late final PresenceDataSource _presenceRepository;
  late ProfileRecord _profile;
  late FriendRelationshipState _relationshipState;
  FriendshipRecord? _relationship;
  Stream<PresenceRecord?>? _presenceStream;

  bool _isResolvingRelationship = false;
  bool _isActionInFlight = false;
  String? _errorMessage;

  bool get _isOwnProfile => widget.currentUid == _profile.uid;

  @override
  void initState() {
    super.initState();
    _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    _profile = widget.profile;
    _relationship = widget.initialRelationship;
    _relationshipState = _isOwnProfile
        ? FriendRelationshipState.self
        : (widget.initialState ?? FriendRelationshipState.none);
    _presenceStream = _presenceRepository.watchPresence(_profile.uid);

    if (!_isOwnProfile && widget.initialState == null) {
      unawaited(_resolveRelationship());
    }
    if (widget.profileRepository != null) {
      unawaited(_refreshProfile());
    }
  }

  @override
  void didUpdateWidget(covariant UserProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.uid != widget.profile.uid ||
        oldWidget.presenceRepository != widget.presenceRepository) {
      _profile = widget.profile;
      _presenceStream = _presenceRepository.watchPresence(_profile.uid);
    }
  }

  Future<void> _refreshProfile() async {
    final repo = widget.profileRepository;
    if (repo == null) return;
    try {
      final fresh = await repo.getProfile(_profile.uid);
      if (!mounted || fresh == null) return;
      setState(() => _profile = fresh);
    } catch (_) {
      // Keep displaying the passed profile snapshot if refresh fails.
    }
  }

  Future<void> _resolveRelationship() async {
    setState(() {
      _isResolvingRelationship = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _friendsRepository.loadOverview(widget.currentUid);
      if (!mounted) return;
      final resolved = _findInSnapshot(snapshot, _profile.uid);
      setState(() {
        _relationshipState = resolved.state;
        _relationship = resolved.relationship;
        _isResolvingRelationship = false;
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isResolvingRelationship = false;
        _errorMessage = error.diagnosticMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isResolvingRelationship = false;
        _errorMessage = _formatError(
          'İlişki durumu alınamadı. Lütfen tekrar deneyin.',
          error,
        );
      });
    }
  }

  _ResolvedRelationship _findInSnapshot(
    FriendsSnapshot snapshot,
    String targetUid,
  ) {
    for (final blocked in snapshot.blocked) {
      if (blocked.uid == targetUid) {
        return const _ResolvedRelationship(
          state: FriendRelationshipState.blockedByMe,
        );
      }
    }
    for (final friend in snapshot.friends) {
      if (friend.uid == targetUid) {
        return _ResolvedRelationship(
          state: FriendRelationshipState.friends,
          relationship: friend.relationship,
        );
      }
    }
    for (final outgoing in snapshot.outgoing) {
      if (outgoing.uid == targetUid) {
        return _ResolvedRelationship(
          state: FriendRelationshipState.outgoingPending,
          relationship: outgoing.relationship,
        );
      }
    }
    for (final incoming in snapshot.incoming) {
      if (incoming.uid == targetUid) {
        return _ResolvedRelationship(
          state: FriendRelationshipState.incomingPending,
          relationship: incoming.relationship,
        );
      }
    }
    return const _ResolvedRelationship(state: FriendRelationshipState.none);
  }

  void _updateState(
    FriendRelationshipState nextState, {
    FriendshipRecord? relationship,
    bool clearRelationship = false,
  }) {
    final nextRel = clearRelationship ? null : (relationship ?? _relationship);
    setState(() {
      _relationshipState = nextState;
      _relationship = nextRel;
      _errorMessage = null;
    });
    widget.onRelationshipChanged?.call(nextState, nextRel);
  }

  Future<void> _runRelationshipAction({
    required Future<void> Function() action,
    required FriendRelationshipState nextState,
    required String successMessage,
    bool clearRelationship = false,
  }) async {
    if (_isActionInFlight) return;
    setState(() {
      _isActionInFlight = true;
      _errorMessage = null;
    });
    try {
      await action();
      if (!mounted) return;
      _updateState(nextState, clearRelationship: clearRelationship);
      _showNotice(successMessage);
    } on FriendRequestConflictException catch (conflict) {
      if (!mounted) return;
      _updateState(conflict.state, relationship: conflict.relationship);
      _showNotice(conflict.message);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.diagnosticMessage);
      _showNotice(error.diagnosticMessage, isError: true);
    } catch (error) {
      if (!mounted) return;
      final formatted = _formatError(
        'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
        error,
      );
      setState(() => _errorMessage = formatted);
      _showNotice(formatted, isError: true);
    } finally {
      if (mounted) {
        setState(() => _isActionInFlight = false);
      }
    }
  }

  Future<void> _confirmRemoveFriend() async {
    if (_isActionInFlight) return;
    final name = _displayNameOrTag(_profile);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Arkadaşlıktan çıkar'),
        content: Text(
          '$name adlı kişiyi arkadaş listenizden çıkarmak istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            key: const Key('profile-confirm-remove-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF718A),
            ),
            child: const Text('Çıkar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runRelationshipAction(
      action: () => _friendsRepository.removeFriend(
        currentUid: widget.currentUid,
        targetUid: _profile.uid,
      ),
      nextState: FriendRelationshipState.none,
      clearRelationship: true,
      successMessage: '$name arkadaş listenizden çıkarıldı.',
    );
  }

  Future<void> _confirmBlockUser() async {
    if (_isActionInFlight) return;
    final name = _displayNameOrTag(_profile);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Kullanıcıyı engelle'),
        content: Text(
          '$name engellensin mi? Aranızdaki mevcut arkadaşlık veya bekleyen istek sonlandırılır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            key: const Key('profile-confirm-block-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFFF718A),
            ),
            child: const Text('Engelle'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runRelationshipAction(
      action: () => _friendsRepository.blockUser(
        currentUid: widget.currentUid,
        targetUid: _profile.uid,
      ),
      nextState: FriendRelationshipState.blockedByMe,
      clearRelationship: true,
      successMessage: '$name engellendi.',
    );
  }

  void _openChat() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatPage(
          currentUid: widget.currentUid,
          peer: _profile,
          chatRepository: widget.chatRepository,
          presenceRepository: _presenceRepository,
          friendsRepository: _friendsRepository,
          reportRepository: widget.reportRepository,
          profileRepository: widget.profileRepository,
          nowProvider: widget.nowProvider,
        ),
      ),
    );
  }

  void _openOwnEdit() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileEditPage(
          uid: widget.currentUid,
          repository: widget.profileRepository,
        ),
      ),
    );
  }

  Future<void> _openReportSheet() async {
    await showReportUserSheet(
      context: context,
      reporterUid: widget.currentUid,
      subjectUid: _profile.uid,
      subjectDisplayName: _displayNameOrTag(_profile),
      repository: widget.reportRepository,
    );
  }

  void _showNotice(String message, {bool isError = false}) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? const Color(0xFF7D233D) : null,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final bioText = _profile.bio.trim();

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Text(_isOwnProfile ? 'Profilim' : 'Profil'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        body: PremiumBackground(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final horizontal = constraints.maxWidth < 520 ? 16.0 : 28.0;
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: StreamBuilder<PresenceRecord?>(
                        stream: _presenceStream,
                        builder: (context, snapshot) {
                          final presence = snapshot.data;
                          final now = widget.nowProvider?.call();
                          final statusLabel = PresenceEvaluator.formatStatus(
                            presence,
                            now: now,
                          );
                          final isOnline =
                              PresenceEvaluator.isEffectivelyOnline(
                                presence,
                                now: now,
                              );

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeaderCard(
                                presence: presence,
                                statusLabel: statusLabel,
                                isOnline: isOnline,
                                now: now,
                              ),
                              const SizedBox(height: 14),
                              _buildBioCard(bioText),
                              if (_errorMessage != null) ...[
                                const SizedBox(height: 12),
                                Container(
                                  key: const Key('user-profile-error-banner'),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: const Color(0x28FF4F7A),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0x52FF4F7A),
                                    ),
                                  ),
                                  child: Text(
                                    _errorMessage!,
                                    style: const TextStyle(
                                      color: Color(0xFFFFB2C2),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              _buildActionsCard(),
                              if (!_isOwnProfile) ...[
                                const SizedBox(height: 14),
                                _buildSafetyCard(),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard({
    required PresenceRecord? presence,
    required String? statusLabel,
    required bool isOnline,
    required DateTime? now,
  }) {
    final displayName = _displayNameOrTag(_profile);
    final username = _profile.username?.trim() ?? '';

    return PremiumGlassPanel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileBanner(
            background: _profile.avatarBackground,
            pattern: _profile.avatarPattern,
            bannerUrl: _profile.bannerUrl,
            height: 118,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Transform.translate(
                  offset: const Offset(0, -40),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFF12162E),
                        width: 4,
                      ),
                    ),
                    child: OnlineAvatarBadge(
                      profile: _profile,
                      presence: presence,
                      size: 84,
                      now: now,
                    ),
                  ),
                ),
                Transform.translate(
                  offset: const Offset(0, -24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        key: const Key('user-profile-display-name'),
                        style: const TextStyle(
                          color: Color(0xFFF6F7FF),
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (username.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '@$username',
                          key: const Key('user-profile-username'),
                          style: const TextStyle(
                            color: PremiumTheme.mutedText,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: statusLabel == null
                            ? const SizedBox.shrink(
                                key: ValueKey<String>('profile-presence-empty'),
                              )
                            : Row(
                                key: ValueKey<String>(statusLabel),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isOnline
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF6B7394),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      statusLabel,
                                      key: const Key('user-profile-status'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isOnline
                                            ? const Color(0xFF34D399)
                                            : PremiumTheme.mutedText,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBioCard(String bioText) => PremiumGlassPanel(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'HAKKINDA',
          style: TextStyle(
            color: PremiumTheme.mutedText,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          bioText.isEmpty ? 'Biyografi eklenmemiş.' : bioText,
          key: const Key('user-profile-bio'),
          style: TextStyle(
            color: bioText.isEmpty
                ? PremiumTheme.mutedText
                : const Color(0xFFE6E9F8),
            fontSize: 14.5,
            height: 1.45,
          ),
        ),
      ],
    ),
  );

  Widget _buildActionsCard() {
    if (_isOwnProfile) {
      return PremiumGlassPanel(
        padding: const EdgeInsets.all(16),
        child: EnanoPressable(
          child: ElevatedButton.icon(
            key: const Key('user-profile-edit-button'),
            onPressed: _openOwnEdit,
            style: ElevatedButton.styleFrom(
              backgroundColor: PremiumTheme.cyan,
              foregroundColor: PremiumTheme.midnight,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.edit_outlined, size: 20),
            label: const Text(
              'Profili Düzenle',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      );
    }

    if (_isResolvingRelationship) {
      return const PremiumGlassPanel(
        padding: EdgeInsets.all(20),
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }

    final Widget controls = switch (_relationshipState) {
      FriendRelationshipState.none => _PrimaryActionButton(
        key: const Key('profile-add-friend-button'),
        icon: Icons.person_add_alt_1_rounded,
        label: 'Arkadaş Ekle',
        loading: _isActionInFlight,
        onPressed: _isActionInFlight
            ? null
            : () => _runRelationshipAction(
                action: () => _friendsRepository.sendRequest(
                  currentUid: widget.currentUid,
                  targetUid: _profile.uid,
                ),
                nextState: FriendRelationshipState.outgoingPending,
                successMessage: 'Arkadaşlık isteği gönderildi.',
              ),
      ),
      FriendRelationshipState.outgoingPending => _SecondaryActionButton(
        key: const Key('profile-cancel-request-button'),
        icon: Icons.close_rounded,
        label: 'İsteği İptal Et',
        destructive: true,
        loading: _isActionInFlight,
        onPressed: _isActionInFlight
            ? null
            : () => _runRelationshipAction(
                action: () => _friendsRepository.cancelRequest(
                  currentUid: widget.currentUid,
                  targetUid: _profile.uid,
                ),
                nextState: FriendRelationshipState.none,
                clearRelationship: true,
                successMessage: 'Arkadaşlık isteği iptal edildi.',
              ),
      ),
      FriendRelationshipState.incomingPending => Column(
        key: const Key('profile-incoming-actions'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PrimaryActionButton(
            key: const Key('profile-accept-request-button'),
            icon: Icons.check_rounded,
            label: 'Kabul Et',
            loading: _isActionInFlight,
            onPressed: _isActionInFlight
                ? null
                : () => _runRelationshipAction(
                    action: () => _friendsRepository.acceptRequest(
                      currentUid: widget.currentUid,
                      targetUid: _profile.uid,
                    ),
                    nextState: FriendRelationshipState.friends,
                    successMessage: 'Arkadaşlık isteği kabul edildi.',
                  ),
          ),
          const SizedBox(height: 10),
          _SecondaryActionButton(
            key: const Key('profile-decline-request-button'),
            icon: Icons.close_rounded,
            label: 'Reddet',
            onPressed: _isActionInFlight
                ? null
                : () => _runRelationshipAction(
                    action: () => _friendsRepository.declineRequest(
                      currentUid: widget.currentUid,
                      targetUid: _profile.uid,
                    ),
                    nextState: FriendRelationshipState.none,
                    clearRelationship: true,
                    successMessage: 'Arkadaşlık isteği reddedildi.',
                  ),
          ),
        ],
      ),
      FriendRelationshipState.friends => Column(
        key: const Key('profile-friend-actions'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PrimaryActionButton(
            key: const Key('profile-message-button'),
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Mesaj Gönder',
            onPressed: _isActionInFlight ? null : _openChat,
          ),
          const SizedBox(height: 10),
          _SecondaryActionButton(
            key: const Key('profile-remove-friend-button'),
            icon: Icons.person_remove_outlined,
            label: 'Arkadaşlıktan Çıkar',
            destructive: true,
            loading: _isActionInFlight,
            onPressed: _isActionInFlight ? null : _confirmRemoveFriend,
          ),
        ],
      ),
      FriendRelationshipState.blockedByMe => _SecondaryActionButton(
        key: const Key('profile-unblock-button'),
        icon: Icons.lock_open_rounded,
        label: 'Engeli Kaldır',
        loading: _isActionInFlight,
        onPressed: _isActionInFlight
            ? null
            : () => _runRelationshipAction(
                action: () => _friendsRepository.unblockUser(
                  currentUid: widget.currentUid,
                  targetUid: _profile.uid,
                ),
                nextState: FriendRelationshipState.none,
                clearRelationship: true,
                successMessage: 'Engel kaldırıldı.',
              ),
      ),
      FriendRelationshipState.blockedByOther => Container(
        key: const Key('profile-blocked-by-other'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0x18FFFFFF),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Text(
          'Bu kullanıcıyla şu anda etkileşim kurulamıyor.',
          textAlign: TextAlign.center,
          style: TextStyle(color: PremiumTheme.mutedText, fontSize: 13.5),
        ),
      ),
      FriendRelationshipState.self => const SizedBox.shrink(),
    };

    return PremiumGlassPanel(
      padding: const EdgeInsets.all(16),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: controls,
      ),
    );
  }

  Widget _buildSafetyCard() => PremiumGlassPanel(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_relationshipState != FriendRelationshipState.blockedByMe) ...[
          _SecondaryActionButton(
            key: const Key('profile-block-button'),
            icon: Icons.block_rounded,
            label: 'Engelle',
            destructive: true,
            onPressed: _isActionInFlight ? null : _confirmBlockUser,
          ),
          const SizedBox(height: 10),
        ],
        _SecondaryActionButton(
          key: const Key('profile-report-button'),
          icon: Icons.flag_outlined,
          label: 'Rapor Et',
          destructive: true,
          onPressed: _isActionInFlight ? null : () => _openReportSheet(),
        ),
      ],
    ),
  );
}

class _ResolvedRelationship {
  const _ResolvedRelationship({required this.state, this.relationship});

  final FriendRelationshipState state;
  final FriendshipRecord? relationship;
}

class _PrimaryActionButton extends StatelessWidget {
  const _PrimaryActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    enabled: onPressed != null && !loading,
    child: ElevatedButton.icon(
      onPressed: loading ? null : onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: PremiumTheme.cyan,
        foregroundColor: PremiumTheme.midnight,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: PremiumTheme.midnight,
              ),
            )
          : Icon(icon, size: 20),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
      ),
    ),
  );
}

class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.destructive = false,
    this.loading = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool destructive;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final background = destructive
        ? const Color(0x1AFF4F7A)
        : const Color(0x14FFFFFF);
    final foreground = destructive
        ? const Color(0xFFFF718A)
        : const Color(0xFFF4F5FF);
    final border = destructive
        ? const Color(0x4DFF4F7A)
        : const Color(0x2DFFFFFF);

    return EnanoPressable(
      enabled: onPressed != null && !loading,
      child: Material(
        color: onPressed == null
            ? background.withValues(alpha: .5)
            : background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: loading ? null : onPressed,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      ),
                    )
                  else
                    Icon(icon, size: 19, color: foreground),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onPressed == null
                            ? foreground.withValues(alpha: .6)
                            : foreground,
                        fontSize: 14,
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
    );
  }
}

String _displayNameOrTag(ProfileRecord profile) {
  final name = profile.displayName.trim();
  if (name.isNotEmpty) return name;
  final tag = profile.username?.trim() ?? '';
  if (tag.isNotEmpty) return '@$tag';
  return 'Kullanıcı';
}

String _formatError(String fallback, Object error) {
  if (error is FirebaseException) {
    final code = error.code.trim();
    if (code.isNotEmpty && !fallback.contains(code)) {
      return '$fallback (Kod: $code)';
    }
  }
  return fallback;
}
