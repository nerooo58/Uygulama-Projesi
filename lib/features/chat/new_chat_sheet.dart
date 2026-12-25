import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';
import '../friends/friends_model.dart';
import '../friends/friends_repository.dart';
import '../profile/profile_model.dart';
import 'chat_model.dart';
import 'chat_page.dart';
import 'chat_repository.dart';
import 'chat_widgets.dart';
import 'presence_model.dart';

/// Opens a friends-only picker sheet to start or resume a 1-1 DM thread.
Future<void> showNewChatFriendPicker({
  required BuildContext context,
  required String currentUid,
  FriendsDataSource? friendsRepository,
  ChatDataSource? chatRepository,
  PresenceDataSource? presenceRepository,
  VoidCallback? onOpenAddFriends,
  DateTime Function()? nowProvider,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0xA603040C),
  builder: (sheetContext) => NewChatFriendPickerSheet(
    currentUid: currentUid,
    friendsRepository: friendsRepository,
    chatRepository: chatRepository,
    presenceRepository: presenceRepository,
    onOpenAddFriends: onOpenAddFriends,
    nowProvider: nowProvider,
  ),
);

class NewChatFriendPickerSheet extends StatefulWidget {
  const NewChatFriendPickerSheet({
    required this.currentUid,
    this.friendsRepository,
    this.chatRepository,
    this.presenceRepository,
    this.onOpenAddFriends,
    this.nowProvider,
    super.key,
  });

  final String currentUid;
  final FriendsDataSource? friendsRepository;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final VoidCallback? onOpenAddFriends;
  final DateTime Function()? nowProvider;

  @override
  State<NewChatFriendPickerSheet> createState() =>
      _NewChatFriendPickerSheetState();
}

class _NewChatFriendPickerSheetState extends State<NewChatFriendPickerSheet> {
  late FriendsDataSource _friendsRepository;
  late ChatDataSource _chatRepository;
  late PresenceDataSource _presenceRepository;

  List<FriendPerson> _friends = const <FriendPerson>[];
  bool _isLoading = true;
  String? _errorMessage;
  String? _openingUid;

  @override
  void initState() {
    super.initState();
    _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    _chatRepository = widget.chatRepository ?? ChatRepository();
    _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    unawaited(_loadFriends());
  }

  @override
  void didUpdateWidget(covariant NewChatFriendPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final friendsChanged =
        oldWidget.currentUid != widget.currentUid ||
        oldWidget.friendsRepository != widget.friendsRepository;
    if (oldWidget.friendsRepository != widget.friendsRepository) {
      _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    }
    if (oldWidget.chatRepository != widget.chatRepository) {
      _chatRepository = widget.chatRepository ?? ChatRepository();
    }
    if (oldWidget.presenceRepository != widget.presenceRepository) {
      _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    }
    if (friendsChanged) {
      unawaited(_loadFriends());
    }
  }

  Future<void> _loadFriends({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _friendsRepository.loadOverview(
        widget.currentUid,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _friends = snapshot.friends;
        _isLoading = false;
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Arkadaş listesi yüklenemedi. Tekrar deneyin.';
      });
    }
  }

  Future<void> _openChat(FriendPerson friend) async {
    if (_openingUid != null) return;
    setState(() => _openingUid = friend.uid);
    try {
      await _chatRepository.getOrCreateThread(
        currentUid: widget.currentUid,
        peerUid: friend.uid,
      );
      if (!mounted) return;
      final navigator = Navigator.of(context);
      navigator.pop();
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => ChatPage(
              currentUid: widget.currentUid,
              peer: friend.profile,
              chatRepository: _chatRepository,
              presenceRepository: _presenceRepository,
              friendsRepository: _friendsRepository,
              nowProvider: widget.nowProvider,
            ),
          ),
        ),
      );
    } on ChatOperationException catch (error) {
      if (!mounted) return;
      setState(() => _openingUid = null);
      _showSheetError(error.diagnosticMessage);
    } catch (_) {
      if (!mounted) return;
      setState(() => _openingUid = null);
      _showSheetError('Sohbet başlatılamadı. Lütfen tekrar deneyin.');
    }
  }

  void _showSheetError(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFF4B152A),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;
    return Theme(
      data: PremiumTheme.darkTheme,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xF50E1125),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: Color(0x32FFFFFF))),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x45FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 12, 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Yeni Sohbet',
                          style: TextStyle(
                            color: Color(0xFFF4F5FF),
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Kapat',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: PremiumTheme.mutedText,
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text(
                    'Yalnızca ekli arkadaşlarınızla birebir sohbet başlatabilirsiniz.',
                    style: TextStyle(
                      color: PremiumTheme.mutedText,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const Divider(height: 1, color: Color(0x1EFFFFFF)),
                Flexible(child: _buildBody()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFFF718A),
              size: 34,
            ),
            const SizedBox(height: 10),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: PremiumTheme.mutedText),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () => unawaited(_loadFriends(forceRefresh: true)),
              child: const Text('Tekrar dene'),
            ),
          ],
        ),
      );
    }

    if (_friends.isEmpty) {
      return Padding(
        key: const Key('new-chat-empty-friends'),
        padding: const EdgeInsets.fromLTRB(24, 34, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.people_outline_rounded,
              size: 40,
              color: PremiumTheme.mutedText.withValues(alpha: .72),
            ),
            const SizedBox(height: 12),
            const Text(
              'Henüz ekli arkadaşınız yok',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFFF4F5FF),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Sohbet başlatmak için önce arkadaş ekleyin.',
              textAlign: TextAlign.center,
              style: TextStyle(color: PremiumTheme.mutedText, fontSize: 13),
            ),
            if (widget.onOpenAddFriends != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const Key('new-chat-add-friends-button'),
                onPressed: () {
                  Navigator.of(context).pop();
                  widget.onOpenAddFriends!();
                },
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Arkadaş Ekle'),
              ),
            ],
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      itemCount: _friends.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final friend = _friends[index];
        final isOpening = _openingUid == friend.uid;
        return RepaintBoundary(
          key: ValueKey<String>('new-chat-friend-${friend.uid}'),
          child: _FriendPickerRow(
            profile: friend.profile,
            presenceRepository: _presenceRepository,
            nowProvider: widget.nowProvider,
            isOpening: isOpening,
            disabled: _openingUid != null && !isOpening,
            onTap: () => unawaited(_openChat(friend)),
          ),
        );
      },
    );
  }
}

class _FriendPickerRow extends StatefulWidget {
  const _FriendPickerRow({
    required this.profile,
    required this.presenceRepository,
    required this.isOpening,
    required this.disabled,
    required this.onTap,
    this.nowProvider,
  });

  final ProfileRecord profile;
  final PresenceDataSource presenceRepository;
  final bool isOpening;
  final bool disabled;
  final VoidCallback onTap;
  final DateTime Function()? nowProvider;

  @override
  State<_FriendPickerRow> createState() => _FriendPickerRowState();
}

class _FriendPickerRowState extends State<_FriendPickerRow> {
  late Stream<PresenceRecord?> _presenceStream;

  @override
  void initState() {
    super.initState();
    _presenceStream = widget.presenceRepository.watchPresence(
      widget.profile.uid,
    );
  }

  @override
  void didUpdateWidget(covariant _FriendPickerRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.uid != widget.profile.uid ||
        oldWidget.presenceRepository != widget.presenceRepository) {
      _presenceStream = widget.presenceRepository.watchPresence(
        widget.profile.uid,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final name = profile.displayName.trim().isNotEmpty
        ? profile.displayName.trim()
        : (profile.username?.isNotEmpty == true
              ? '@${profile.username}'
              : 'Kullanıcı');
    final username = profile.username?.trim() ?? '';

    return StreamBuilder<PresenceRecord?>(
      stream: _presenceStream,
      builder: (context, snapshot) {
        final presence = snapshot.data;
        final statusLabel = PresenceEvaluator.formatStatus(
          presence,
          now: widget.nowProvider?.call(),
        );
        final online = PresenceEvaluator.isEffectivelyOnline(
          presence,
          now: widget.nowProvider?.call(),
        );

        return Material(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: Key('new-chat-select-${profile.uid}'),
            onTap: (widget.disabled || widget.isOpening) ? null : widget.onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  OnlineAvatarBadge(
                    profile: profile,
                    presence: presence,
                    size: 44,
                    now: widget.nowProvider?.call(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFF4F5FF),
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          statusLabel ??
                              (username.isNotEmpty ? '@$username' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: online
                                ? const Color(0xFF34D399)
                                : PremiumTheme.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.isOpening)
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 19,
                      color: PremiumTheme.cyan,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
