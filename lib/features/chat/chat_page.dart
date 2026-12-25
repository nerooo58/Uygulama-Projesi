import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/premium_theme.dart';
import '../friends/friends_model.dart';
import '../profile/profile_model.dart';
import '../profile/report_user_sheet.dart';
import '../profile/user_profile_page.dart';
import 'chat_model.dart';
import 'chat_repository.dart';
import 'chat_widgets.dart';
import 'presence_model.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    required this.currentUid,
    required this.peer,
    this.chatRepository,
    this.presenceRepository,
    this.friendsRepository,
    this.reportRepository,
    this.profileRepository,
    this.nowProvider,
    super.key,
  });

  final String currentUid;
  final ProfileRecord peer;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final FriendsDataSource? friendsRepository;
  final ReportDataSource? reportRepository;
  final ProfileDataSource? profileRepository;
  final DateTime Function()? nowProvider;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  late final ChatDataSource _chatRepository;
  late final PresenceDataSource _presenceRepository;
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  StreamSubscription<List<ChatMessageRecord>>? _messagesSub;
  StreamSubscription<PresenceRecord?>? _presenceSub;
  StreamSubscription<ChatTypingRecord?>? _typingSub;

  Timer? _typingIdleTimer;
  Timer? _typingStaleTimer;
  DateTime? _lastTypingWriteAt;
  bool _selfTypingActive = false;

  List<ChatMessageRecord> _liveMessages = const <ChatMessageRecord>[];
  List<ChatMessageRecord> _olderMessages = const <ChatMessageRecord>[];
  final Set<String> _knownMessageIds = <String>{};
  bool _initialSnapshotLoaded = false;

  bool _isInitializing = true;
  String? _initError;
  String? _streamError;
  String? _sendError;

  bool _isSending = false;
  bool _isLoadingOlder = false;
  bool _hasMoreOlder = true;

  PresenceRecord? _peerPresence;
  ChatTypingRecord? _peerTyping;
  bool _peerTypingEffective = false;

  ChatMessageRecord? _editingMessage;
  FriendRelationshipState? _peerRelationshipState;

  @override
  void initState() {
    super.initState();
    _chatRepository = widget.chatRepository ?? ChatRepository();
    _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    _scrollController.addListener(_handleScroll);
    _inputController.addListener(_handleInputChanged);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    _typingStaleTimer?.cancel();
    _inputController.removeListener(_handleInputChanged);
    _scrollController.removeListener(_handleScroll);
    if (_selfTypingActive) {
      unawaited(
        _chatRepository.setTyping(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          isTyping: false,
        ),
      );
    }
    _messagesSub?.cancel();
    _presenceSub?.cancel();
    _typingSub?.cancel();
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    setState(() {
      _isInitializing = true;
      _initError = null;
      _streamError = null;
    });
    try {
      await _chatRepository.getOrCreateThread(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
      );
      if (!mounted) return;
      _subscribeStreams();
      unawaited(
        _chatRepository.markThreadRead(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
        ),
      );
      setState(() => _isInitializing = false);
    } on ChatOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _initError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _initError = 'Sohbet açılamadı. Lütfen tekrar deneyin.';
      });
    }
  }

  void _subscribeStreams() {
    _messagesSub?.cancel();
    _presenceSub?.cancel();
    _typingSub?.cancel();

    _messagesSub = _chatRepository
        .watchMessages(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          limit: ChatFormatting.liveMessageLimit,
        )
        .listen(
          (messages) {
            if (!mounted) return;
            final hadIncoming =
                _initialSnapshotLoaded &&
                messages.any(
                  (msg) =>
                      !_knownMessageIds.contains(msg.id) &&
                      msg.senderUid != widget.currentUid,
                );
            final liveIds = messages.map((m) => m.id).toSet();
            setState(() {
              _liveMessages = messages;
              _olderMessages = _olderMessages
                  .where((old) => !liveIds.contains(old.id))
                  .toList(growable: false);
              _streamError = null;
              if (!_initialSnapshotLoaded) {
                _knownMessageIds.addAll(liveIds);
                _initialSnapshotLoaded = true;
                _hasMoreOlder = messages.length >= ChatFormatting.liveMessageLimit;
              }
            });
            if (hadIncoming) {
              unawaited(
                _chatRepository.markThreadRead(
                  currentUid: widget.currentUid,
                  peerUid: widget.peer.uid,
                ),
              );
            }
          },
          onError: (Object error) {
            if (!mounted) return;
            final message = error is ChatOperationException
                ? error.diagnosticMessage
                : 'Mesajlar yüklenemedi. Tekrar deneyin.';
            setState(() => _streamError = message);
          },
        );

    _presenceSub = _presenceRepository
        .watchPresence(widget.peer.uid)
        .listen((record) {
          if (!mounted) return;
          setState(() => _peerPresence = record);
        });

    _typingSub = _chatRepository
        .watchTyping(currentUid: widget.currentUid, peerUid: widget.peer.uid)
        .listen((record) {
          if (!mounted) return;
          _applyPeerTyping(record);
        });
  }

  void _applyPeerTyping(ChatTypingRecord? record) {
    _typingStaleTimer?.cancel();
    final now = widget.nowProvider?.call() ?? DateTime.now();
    final active = record?.isActive(now: now) ?? false;
    setState(() {
      _peerTyping = record;
      _peerTypingEffective = active;
    });
    if (active && record?.updatedAt != null) {
      final elapsed = now.difference(record!.updatedAt!);
      final remaining = ChatTypingRecord.staleAfter - elapsed;
      if (remaining > Duration.zero) {
        _typingStaleTimer = Timer(remaining, () {
          if (!mounted) return;
          final currentNow = widget.nowProvider?.call() ?? DateTime.now();
          if (!(_peerTyping?.isActive(now: currentNow) ?? false)) {
            setState(() => _peerTypingEffective = false);
          }
        });
      }
    }
  }

  void _handleScroll() {
    if (!_scrollController.hasClients || _isLoadingOlder || !_hasMoreOlder) {
      return;
    }
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 180) {
      unawaited(_loadOlder());
    }
  }

  Future<void> _loadOlder() async {
    final combined = _combinedMessages();
    if (combined.isEmpty) return;
    final oldest = combined.last;
    setState(() => _isLoadingOlder = true);
    try {
      final page = await _chatRepository.loadOlderMessages(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
        before: oldest,
        limit: ChatFormatting.liveMessageLimit,
      );
      if (!mounted) return;
      final existingIds = combined.map((m) => m.id).toSet();
      final freshOlder = page
          .where((m) => !existingIds.contains(m.id))
          .toList(growable: false);
      setState(() {
        _knownMessageIds.addAll(freshOlder.map((m) => m.id));
        _olderMessages = <ChatMessageRecord>[..._olderMessages, ...freshOlder];
        _hasMoreOlder = page.length >= ChatFormatting.liveMessageLimit;
        _isLoadingOlder = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingOlder = false);
    }
  }

  void _handleInputChanged() {
    if (_isInitializing || _initError != null || _editingMessage != null) {
      return;
    }
    final hasText = _inputController.text.trim().isNotEmpty;
    if (!hasText) {
      _clearSelfTyping();
      return;
    }
    final now = widget.nowProvider?.call() ?? DateTime.now();
    final lastWrite = _lastTypingWriteAt;
    if (!_selfTypingActive ||
        lastWrite == null ||
        now.difference(lastWrite) >= ChatFormatting.typingThrottle) {
      _selfTypingActive = true;
      _lastTypingWriteAt = now;
      unawaited(
        _chatRepository.setTyping(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          isTyping: true,
        ),
      );
    }
    _typingIdleTimer?.cancel();
    _typingIdleTimer = Timer(ChatFormatting.typingIdleClear, _clearSelfTyping);
  }

  void _clearSelfTyping() {
    _typingIdleTimer?.cancel();
    _typingIdleTimer = null;
    if (!_selfTypingActive) return;
    _selfTypingActive = false;
    _lastTypingWriteAt = null;
    unawaited(
      _chatRepository.setTyping(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
        isTyping: false,
      ),
    );
  }

  Future<void> _submit() async {
    if (_isSending) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _isSending = true;
      _sendError = null;
    });
    unawaited(HapticFeedback.lightImpact());
    _clearSelfTyping();

    final editing = _editingMessage;
    try {
      if (editing != null) {
        await _chatRepository.editMessage(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          messageId: editing.id,
          text: text,
        );
      } else {
        await _chatRepository.sendMessage(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          text: text,
        );
      }
      if (!mounted) return;
      _inputController.clear();
      setState(() {
        _editingMessage = null;
        _isSending = false;
      });
    } on ChatOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _sendError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _sendError = 'Mesaj gönderilemedi. Lütfen tekrar deneyin.';
      });
    }
  }

  void _showMessageActions(ChatMessageRecord message) {
    final isMine = message.senderUid == widget.currentUid;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xF511152D),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (sheetContext) => SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0x40FFFFFF),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                key: const Key('message-action-copy'),
                leading: const Icon(
                  Icons.copy_rounded,
                  color: PremiumTheme.cyan,
                ),
                title: const Text('Kopyala'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    Clipboard.setData(ClipboardData(text: message.text)),
                  );
                  ScaffoldMessenger.maybeOf(context)
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Mesaj kopyalandı.'),
                        behavior: SnackBarBehavior.floating,
                        duration: Duration(seconds: 2),
                      ),
                    );
                },
              ),
              if (isMine) ...[
                ListTile(
                  key: const Key('message-action-edit'),
                  leading: const Icon(
                    Icons.edit_outlined,
                    color: PremiumTheme.cyan,
                  ),
                  title: const Text('Düzenle'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    setState(() {
                      _editingMessage = message;
                      _sendError = null;
                    });
                    _inputController.value = TextEditingValue(
                      text: message.text,
                      selection: TextSelection.collapsed(
                        offset: message.text.length,
                      ),
                    );
                  },
                ),
                ListTile(
                  key: const Key('message-action-delete'),
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFFF718A),
                  ),
                  title: const Text(
                    'Sil',
                    style: TextStyle(color: Color(0xFFFF718A)),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_deleteMessage(message));
                  },
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteMessage(ChatMessageRecord message) async {
    try {
      await _chatRepository.deleteMessage(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
        messageId: message.id,
      );
      if (!mounted) return;
      if (_editingMessage?.id == message.id) {
        _inputController.clear();
        setState(() => _editingMessage = null);
      }
    } on ChatOperationException catch (error) {
      if (!mounted) return;
      setState(() => _sendError = error.diagnosticMessage);
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendError = 'Mesaj silinemedi. Tekrar deneyin.');
    }
  }

  List<ChatMessageRecord> _combinedMessages() {
    if (_olderMessages.isEmpty) return _liveMessages;
    return <ChatMessageRecord>[..._liveMessages, ..._olderMessages];
  }

  String get _peerDisplayName {
    final name = widget.peer.displayName.trim();
    if (name.isNotEmpty) return name;
    final tag = widget.peer.username?.trim() ?? '';
    if (tag.isNotEmpty) return '@$tag';
    return 'Kullanıcı';
  }

  String? _statusSubtitle() {
    if (_peerTypingEffective) return 'yazıyor...';
    return PresenceEvaluator.formatStatus(
      _peerPresence,
      now: widget.nowProvider?.call(),
    );
  }

  void _openPeerProfile() {
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    final initialState =
        _peerRelationshipState ??
        (_initError == null ? FriendRelationshipState.friends : null);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(
          currentUid: widget.currentUid,
          profile: widget.peer,
          initialState: initialState,
          friendsRepository: widget.friendsRepository,
          chatRepository: _chatRepository,
          presenceRepository: _presenceRepository,
          reportRepository: widget.reportRepository,
          profileRepository: widget.profileRepository,
          nowProvider: widget.nowProvider,
          onRelationshipChanged: (nextState, _) {
            _peerRelationshipState = nextState;
          },
        ),
      ),
    );
  }

  void _showCallComingSoon(String label) {
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$label bir sonraki güncellemede aktif olacak.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = _statusSubtitle();
    final online = PresenceEvaluator.isEffectivelyOnline(
      _peerPresence,
      now: widget.nowProvider?.call(),
    );

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        backgroundColor: PremiumTheme.midnight,
        appBar: AppBar(
          backgroundColor: const Color(0xCC0D1024),
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
          titleSpacing: 0,
          title: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('chat-peer-profile-button'),
              borderRadius: BorderRadius.circular(12),
              onTap: _openPeerProfile,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  children: [
                    OnlineAvatarBadge(
                      profile: widget.peer,
                      presence: _peerPresence,
                      size: 34,
                      now: widget.nowProvider?.call(),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _peerDisplayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFF4F5FF),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 180),
                            child: subtitle == null
                                ? const SizedBox.shrink(
                                    key: ValueKey<String>('status-empty'),
                                  )
                                : Text(
                                    subtitle,
                                    key: ValueKey<String>(subtitle),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _peerTypingEffective
                                          ? PremiumTheme.cyan
                                          : (online
                                                ? const Color(0xFF34D399)
                                                : PremiumTheme.mutedText),
                                      fontSize: 11.5,
                                      fontWeight: _peerTypingEffective
                                          ? FontWeight.w600
                                          : FontWeight.w400,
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
          actions: [
            _HeaderIconButton(
              key: const Key('chat-voice-call-button'),
              icon: Icons.call_outlined,
              tooltip: 'Sesli arama',
              onTap: () => _showCallComingSoon('Sesli arama'),
            ),
            const SizedBox(width: 4),
            _HeaderIconButton(
              key: const Key('chat-video-call-button'),
              icon: Icons.videocam_outlined,
              tooltip: 'Görüntülü arama',
              onTap: () => _showCallComingSoon('Görüntülü arama'),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(child: _buildMessageArea()),
              if (_sendError != null) _buildSendErrorBanner(),
              if (_editingMessage != null) _buildEditingBanner(),
              _buildComposer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageArea() {
    if (_isInitializing) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_initError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: PremiumGlassPanel(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline_rounded,
                  color: Color(0xFFFF718A),
                  size: 36,
                ),
                const SizedBox(height: 12),
                Text(
                  _initError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFE6E9F8)),
                ),
                const SizedBox(height: 14),
                OutlinedButton(
                  key: const Key('chat-retry-init-button'),
                  onPressed: () => unawaited(_bootstrap()),
                  child: const Text('Tekrar dene'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final messages = _combinedMessages();

    return Column(
      children: [
        if (_streamError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Material(
              color: const Color(0x2EFF4F7A),
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _streamError!,
                        style: const TextStyle(
                          color: Color(0xFFFFB2C2),
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _subscribeStreams,
                      child: const Text('Tekrar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: messages.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Henüz mesaj yok. İlk mesajı gönderin.',
                      key: Key('chat-empty-state'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: PremiumTheme.mutedText),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                  itemCount: messages.length + (_isLoadingOlder ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == messages.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }
                    final msg = messages[index];
                    final isNew =
                        _initialSnapshotLoaded &&
                        !_knownMessageIds.contains(msg.id);
                    if (isNew) {
                      _knownMessageIds.add(msg.id);
                    }
                    return MessageBubble(
                      key: ValueKey<String>('msg-${msg.id}'),
                      message: msg,
                      isMine: msg.senderUid == widget.currentUid,
                      animateEntrance: isNew,
                      onLongPress: () => _showMessageActions(msg),
                    );
                  },
                ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          child: _peerTypingEffective
              ? Align(
                  key: const Key('chat-typing-indicator'),
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xE6181C36),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0x28FFFFFF)),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: TypingIndicatorDots(active: true),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(key: Key('chat-typing-hidden')),
        ),
      ],
    );
  }

  Widget _buildSendErrorBanner() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
    child: Material(
      color: const Color(0x2EFF4F7A),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _sendError!,
                key: const Key('chat-send-error'),
                style: const TextStyle(color: Color(0xFFFFB2C2), fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: () => unawaited(_submit()),
              child: const Text('Tekrar'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildEditingBanner() => Container(
    margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0x2455E6E0),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0x4055E6E0)),
    ),
    child: Row(
      children: [
        const Icon(Icons.edit_outlined, size: 16, color: PremiumTheme.cyan),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'Mesaj düzenleniyor',
            style: TextStyle(color: Color(0xFFE6E9F8), fontSize: 12.5),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Vazgeç',
          onPressed: () {
            _inputController.clear();
            setState(() => _editingMessage = null);
          },
          icon: const Icon(
            Icons.close_rounded,
            size: 18,
            color: PremiumTheme.mutedText,
          ),
        ),
      ],
    ),
  );

  Widget _buildComposer() {
    final disabled = _isInitializing || _initError != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: const BoxDecoration(
        color: Color(0xCC0D1024),
        border: Border(top: BorderSide(color: Color(0x1EFFFFFF))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const Key('chat-message-input'),
              controller: _inputController,
              enabled: !disabled,
              minLines: 1,
              maxLines: 4,
              maxLength: ChatFormatting.maxMessageLength,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => unawaited(_submit()),
              decoration: const InputDecoration(
                hintText: 'Mesaj yaz...',
                counterText: '',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          EnanoPressable(
            enabled: !disabled && !_isSending,
            child: Material(
              color: disabled
                  ? const Color(0x3D55E6E0)
                  : PremiumTheme.cyan,
              shape: const CircleBorder(),
              child: InkWell(
                key: const Key('chat-send-button'),
                onTap: (disabled || _isSending) ? null : () => unawaited(_submit()),
                customBorder: const CircleBorder(),
                child: SizedBox.square(
                  dimension: 44,
                  child: _isSending
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: PremiumTheme.midnight,
                          ),
                        )
                      : Icon(
                          _editingMessage != null
                              ? Icons.check_rounded
                              : Icons.send_rounded,
                          size: 20,
                          color: PremiumTheme.midnight,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: EnanoPressable(
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: const Color(0x14FFFFFF),
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: 36,
              child: Icon(
                icon,
                size: 19,
                color: const Color(0xFFE6E9F8),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
