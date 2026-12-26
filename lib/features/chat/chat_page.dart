import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/media/media_upload_service.dart';
import '../../core/media/photo_composer_sheet.dart';
import '../../core/media/photo_quota_repository.dart';
import '../../core/theme/premium_theme.dart';
import '../calls/call_controller.dart';
import '../calls/call_model.dart';
import '../friends/friends_model.dart';
import '../profile/profile_model.dart';
import '../profile/report_user_sheet.dart';
import '../profile/user_profile_page.dart';
import '../servers/server_widgets.dart';
import '../voice/voice_room_controller.dart';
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
    this.peerLastReadAtStream,
    this.nowProvider,
    this.mediaService,
    this.photoQuotaRepository,
    super.key,
  });

  final String currentUid;
  final ProfileRecord peer;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final FriendsDataSource? friendsRepository;
  final ReportDataSource? reportRepository;
  final ProfileDataSource? profileRepository;
  final Stream<DateTime?>? peerLastReadAtStream;
  final DateTime Function()? nowProvider;
  final MediaUploadDataSource? mediaService;
  final PhotoQuotaDataSource? photoQuotaRepository;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  static const double _tabletBreakpoint = 700.0;
  static const double _maxContentWidth = 860.0;

  late final ChatDataSource _chatRepository;
  late final PresenceDataSource _presenceRepository;
  late final MediaUploadDataSource _mediaService;
  late final PhotoQuotaDataSource _photoQuotaRepository;
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  StreamSubscription<List<ChatMessageRecord>>? _messagesSub;
  StreamSubscription<PresenceRecord?>? _presenceSub;
  StreamSubscription<ChatTypingRecord?>? _typingSub;
  StreamSubscription<DateTime?>? _threadReadSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _threadDocSub;

  Timer? _typingIdleTimer;
  Timer? _typingStaleTimer;
  Timer? _slowmodeTimer;
  DateTime? _lastTypingWriteAt;
  DateTime? _lastSentAt;
  int _slowmodeRemaining = 0;
  bool _selfTypingActive = false;

  List<ChatMessageRecord> _liveMessages = const <ChatMessageRecord>[];
  List<ChatMessageRecord> _olderMessages = const <ChatMessageRecord>[];
  final Set<String> _knownMessageIds = <String>{};
  bool _initialSnapshotLoaded = false;

  ChatThreadRecord? _thread;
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
  DateTime? _peerLastReadAt;

  ChatMessageRecord? _editingMessage;
  FriendRelationshipState? _peerRelationshipState;

  @override
  void initState() {
    super.initState();
    _chatRepository = widget.chatRepository ?? ChatRepository();
    _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    _mediaService = widget.mediaService ?? MediaUploadService();
    _photoQuotaRepository =
        widget.photoQuotaRepository ??
        PhotoQuotaRepository(nowProvider: widget.nowProvider);
    _inputFocusNode.onKeyEvent = _handleComposerKeyEvent;
    _scrollController.addListener(_handleScroll);
    _inputController.addListener(_handleInputChanged);
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    _typingStaleTimer?.cancel();
    _slowmodeTimer?.cancel();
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
    _threadReadSub?.cancel();
    _threadDocSub?.cancel();
    _inputFocusNode.dispose();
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
      final thread = await _chatRepository.getOrCreateThread(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
      );
      if (!mounted) {
        return;
      }
      _thread = thread;
      _peerLastReadAt = thread.lastReadAt[widget.peer.uid];
      _subscribeStreams(thread);
      unawaited(
        _chatRepository.purgeExpiredMessages(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
        ),
      );
      unawaited(
        _chatRepository.markThreadRead(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
        ),
      );
      setState(() => _isInitializing = false);
    } on ChatOperationException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isInitializing = false;
        _initError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isInitializing = false;
        _initError = 'Sohbet açılamadı. Lütfen tekrar deneyin.';
      });
    }
  }

  void _subscribeStreams([ChatThreadRecord? thread]) {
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
            if (!mounted) {
              return;
            }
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
                _hasMoreOlder =
                    messages.length >= ChatFormatting.liveMessageLimit;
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
            if (!mounted) {
              return;
            }
            final message = error is ChatOperationException
                ? error.diagnosticMessage
                : 'Mesajlar yüklenemedi. Tekrar deneyin.';
            setState(() => _streamError = message);
          },
        );

    _presenceSub = _presenceRepository
        .watchPresence(widget.peer.uid)
        .listen((record) {
          if (!mounted) {
            return;
          }
          setState(() => _peerPresence = record);
        });

    _typingSub = _chatRepository
        .watchTyping(currentUid: widget.currentUid, peerUid: widget.peer.uid)
        .listen((record) {
          if (!mounted) {
            return;
          }
          _applyPeerTyping(record);
        });

    if (thread != null || widget.peerLastReadAtStream != null) {
      _subscribeThreadReadReceipts(thread);
    }
  }

  void _subscribeThreadReadReceipts(ChatThreadRecord? thread) {
    _threadReadSub?.cancel();
    _threadDocSub?.cancel();
    final externalStream = widget.peerLastReadAtStream;
    if (externalStream != null) {
      _threadReadSub = externalStream.listen(
        (readAt) {
          if (!mounted || readAt == _peerLastReadAt) {
            return;
          }
          setState(() => _peerLastReadAt = readAt);
        },
        onError: (_) {},
      );
      return;
    }

    if (_chatRepository is! ChatRepository ||
        thread == null ||
        thread.path.isEmpty) {
      return;
    }

    try {
      _threadDocSub = FirebaseFirestore.instance
          .doc(thread.path)
          .snapshots()
          .listen(
            (snapshot) {
              if (!mounted || !snapshot.exists) return;
              final parsed = ChatThreadRecord.fromSnapshot(snapshot);
              if (parsed == null) return;
              final peerRead = parsed.lastReadAt[widget.peer.uid];
              setState(() {
                _thread = parsed;
                _peerLastReadAt = peerRead;
              });
            },
            onError: (_) {},
          );
    } catch (_) {
      // Read receipts and live settings are best-effort and must not disrupt messaging.
    }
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
          if (!mounted) {
            return;
          }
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
    if (combined.isEmpty) {
      return;
    }
    final oldest = combined.last;
    setState(() => _isLoadingOlder = true);
    try {
      final page = await _chatRepository.loadOlderMessages(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
        before: oldest,
        limit: ChatFormatting.liveMessageLimit,
      );
      if (!mounted) {
        return;
      }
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
      if (!mounted) {
        return;
      }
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
    if (!_selfTypingActive) {
      return;
    }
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

  void _startSlowmodeCooldown(int seconds) {
    _slowmodeTimer?.cancel();
    if (seconds <= 0) {
      if (_slowmodeRemaining != 0 && mounted) {
        setState(() => _slowmodeRemaining = 0);
      }
      return;
    }
    _lastSentAt = widget.nowProvider?.call() ?? DateTime.now();
    setState(() => _slowmodeRemaining = seconds);
    _slowmodeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final sentAt = _lastSentAt;
      if (sentAt == null) {
        timer.cancel();
        setState(() => _slowmodeRemaining = 0);
        return;
      }
      final now = widget.nowProvider?.call() ?? DateTime.now();
      final remaining = seconds - now.difference(sentAt).inSeconds;
      if (remaining <= 0) {
        timer.cancel();
        setState(() => _slowmodeRemaining = 0);
      } else {
        setState(() => _slowmodeRemaining = remaining);
      }
    });
  }

  Future<void> _submit() async {
    if (_isSending) {
      return;
    }
    final text = _inputController.text.trim();
    if (text.isEmpty) {
      return;
    }
    final editing = _editingMessage;
    if (editing == null && _slowmodeRemaining > 0) {
      setState(() {
        _sendError = 'Yavaş mod aktif: $_slowmodeRemaining sn bekleyin.';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _sendError = null;
    });
    unawaited(HapticFeedback.lightImpact());
    _clearSelfTyping();

    final retentionSeconds = _thread?.retentionSeconds ?? 0;
    final slowmodeSeconds = _thread?.slowmodeSeconds ?? 0;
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
          retentionSeconds: retentionSeconds,
        );
        if (slowmodeSeconds > 0) {
          _startSlowmodeCooldown(slowmodeSeconds);
        }
      }
      if (!mounted) {
        return;
      }
      _inputController.clear();
      setState(() {
        _editingMessage = null;
        _isSending = false;
      });
      _keepInputFocus();
    } on ChatOperationException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSending = false;
        _sendError = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isSending = false;
        _sendError = 'Mesaj gönderilemedi. Lütfen tekrar deneyin.';
      });
    }
  }

  KeyEventResult _handleComposerKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      final value = _inputController.value;
      final selection = value.selection;
      final start = selection.isValid ? selection.start : value.text.length;
      final end = selection.isValid ? selection.end : value.text.length;
      final safeStart = math.max(0, math.min(start, value.text.length));
      final safeEnd = math.max(safeStart, math.min(end, value.text.length));
      final updated = value.text.replaceRange(safeStart, safeEnd, '\n');
      _inputController.value = TextEditingValue(
        text: updated,
        selection: TextSelection.collapsed(offset: safeStart + 1),
      );
      return KeyEventResult.handled;
    }
    if (!_isInitializing && _initError == null) {
      unawaited(_submit());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _keepInputFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isInitializing || _initError != null) {
        return;
      }
      if (!_inputFocusNode.hasFocus) {
        _inputFocusNode.requestFocus();
      }
    });
  }

  Future<void> _togglePin(ChatMessageRecord? message) async {
    try {
      await _chatRepository.togglePinMessage(
        currentUid: widget.currentUid,
        peerUid: widget.peer.uid,
        message: message,
      );
      if (!mounted) return;
      final current = _thread;
      if (current != null) {
        setState(() {
          _thread = message == null
              ? current.copyWith(
                  pinnedMessageId: null,
                  pinnedMessageText: null,
                  pinnedByUid: null,
                  pinnedAt: null,
                )
              : current.copyWith(
                  pinnedMessageId: message.id,
                  pinnedMessageText: ChatFormatting.previewText(
                    message.text.trim().isNotEmpty
                        ? message.text
                        : (message.hasImage ? '📷 Fotoğraf' : ''),
                    maxLength: ChatFormatting.maxPinnedPreviewLength,
                  ),
                  pinnedByUid: widget.currentUid,
                );
        });
      }
    } on ChatOperationException catch (error) {
      if (!mounted) return;
      _showNotice(error.diagnosticMessage);
    } catch (_) {
      if (!mounted) return;
      _showNotice('Sabitleme işlemi tamamlanamadı.');
    }
  }

  void _openThreadSettingsSheet() {
    final current = _thread;
    if (current == null) return;
    var slowmode = current.slowmodeSeconds;
    var retention = current.retentionSeconds;
    var isSaving = false;

    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xF711152D),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (ctx, setSheetState) => Theme(
            data: PremiumTheme.darkTheme,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0x40FFFFFF),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Sohbet Ayarları',
                      style: TextStyle(
                        color: Color(0xFFF4F5FF),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Temizlenme süresi',
                      style: TextStyle(
                        color: Color(0xFFE6E9F8),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in MessageRetentionOption.values)
                          ChoiceChip(
                            key: Key('dm-retention-${opt.seconds}'),
                            label: Text(opt.label),
                            selected: retention == opt.seconds,
                            onSelected: (_) =>
                                setSheetState(() => retention = opt.seconds),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Slowmode (Yavaş mod)',
                      style: TextStyle(
                        color: Color(0xFFE6E9F8),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final opt in MessageSlowmodeOption.values)
                          ChoiceChip(
                            key: Key('dm-slowmode-${opt.seconds}'),
                            label: Text(opt.label),
                            selected: slowmode == opt.seconds,
                            onSelected: (_) =>
                                setSheetState(() => slowmode = opt.seconds),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    PremiumGradientButton(
                      onPressed: isSaving
                          ? null
                          : () async {
                              setSheetState(() => isSaving = true);
                              try {
                                await _chatRepository.updateThreadSettings(
                                  currentUid: widget.currentUid,
                                  peerUid: widget.peer.uid,
                                  slowmodeSeconds: slowmode,
                                  retentionSeconds: retention,
                                );
                                if (!mounted) return;
                                setState(() {
                                  _thread = _thread?.copyWith(
                                    slowmodeSeconds: slowmode,
                                    retentionSeconds: retention,
                                  );
                                });
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop();
                                }
                                _showNotice('Sohbet ayarları güncellendi.');
                              } on ChatOperationException catch (error) {
                                if (ctx.mounted) {
                                  setSheetState(() => isSaving = false);
                                }
                                if (mounted) {
                                  _showNotice(error.diagnosticMessage);
                                }
                              } catch (_) {
                                if (ctx.mounted) {
                                  setSheetState(() => isSaving = false);
                                }
                                if (mounted) {
                                  _showNotice('Ayarlar kaydedilemedi.');
                                }
                              }
                            },
                      child: isSaving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: PremiumTheme.midnight,
                              ),
                            )
                          : const Text('Kaydet'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showMessageActions(ChatMessageRecord message) {
    if (message.isDeleted) {
      return;
    }
    final isMine = message.senderUid == widget.currentUid;
    final isPinned = _thread?.pinnedMessageId == message.id;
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
              if (message.text.trim().isNotEmpty)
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
                    _showNotice(
                      'Mesaj kopyalandı.',
                      duration: const Duration(seconds: 2),
                    );
                  },
                ),
              ListTile(
                key: const Key('message-action-pin'),
                leading: const Icon(
                  Icons.push_pin_rounded,
                  color: PremiumTheme.cyan,
                ),
                title: Text(isPinned ? 'Sabitlemeyi kaldır' : 'Sabitle'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(_togglePin(isPinned ? null : message));
                },
              ),
              if (isMine) ...[
                if (!message.hasImage || message.text.trim().isNotEmpty)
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
                      _keepInputFocus();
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
      if (!mounted) {
        return;
      }
      if (_editingMessage?.id == message.id) {
        _inputController.clear();
        setState(() => _editingMessage = null);
      }
    } on ChatOperationException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _sendError = error.diagnosticMessage);
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _sendError = 'Mesaj silinemedi. Tekrar deneyin.');
    }
  }

  List<ChatMessageRecord> _combinedMessages() {
    if (_olderMessages.isEmpty) {
      return _liveMessages;
    }
    return <ChatMessageRecord>[..._liveMessages, ..._olderMessages];
  }

  String get _peerDisplayName {
    final name = widget.peer.displayName.trim();
    if (name.isNotEmpty) {
      return name;
    }
    final tag = widget.peer.username?.trim() ?? '';
    if (tag.isNotEmpty) {
      return '@$tag';
    }
    return 'Kullanıcı';
  }

  String? _statusSubtitle() {
    if (_peerTypingEffective) {
      return 'yazıyor...';
    }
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

  void _startCall(CallType type) {
    final callController = CallScope.maybeOf(context);
    if (callController == null) {
      _showNotice('Arama servisi hazır değil.');
      return;
    }
    final voiceController = VoiceRoomScope.maybeOf(context);
    if (voiceController != null && voiceController.isInRoom) {
      unawaited(
        _confirmLeaveVoiceAndStartCall(
          type: type,
          callController: callController,
          voiceController: voiceController,
        ),
      );
      return;
    }
    unawaited(callController.startCall(peer: widget.peer, type: type));
  }

  Future<void> _confirmLeaveVoiceAndStartCall({
    required CallType type,
    required CallController callController,
    required VoiceRoomController voiceController,
  }) async {
    final channelName = voiceController.session?.channelName ?? 'Ses odası';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        key: const Key('dm-call-switch-from-voice-dialog'),
        backgroundColor: const Color(0xFF131830),
        title: const Text(
          'Ses odasından çıkılsın mı?',
          style: TextStyle(color: Color(0xFFF6F7FF)),
        ),
        content: Text(
          '1-1 arama başlatmak için "$channelName" ses odasından ayrılmak istiyor musunuz?',
          style: const TextStyle(color: PremiumTheme.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const Key('dm-call-confirm-switch-button'),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Odadan Çık ve Ara'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    await voiceController.leaveRoom();
    if (!mounted) {
      return;
    }
    await callController.startCall(peer: widget.peer, type: type);
  }

  Future<void> _openPhotoSheet() async {
    if (_isSending || _editingMessage != null) return;
    if (_slowmodeRemaining > 0) {
      _showNotice('Yavaş mod aktif: $_slowmodeRemaining sn bekleyin.');
      return;
    }
    final retentionSeconds = _thread?.retentionSeconds ?? 0;
    final slowmodeSeconds = _thread?.slowmodeSeconds ?? 0;
    final initialCaption = _inputController.text.trim();
    final sent = await showPhotoComposerSheet(
      context: context,
      currentUid: widget.currentUid,
      mediaService: _mediaService,
      quotaRepository: _photoQuotaRepository,
      initialCaption: initialCaption,
      nowProvider: widget.nowProvider,
      onSendPhoto: ({
        required String caption,
        required String imageUrl,
        required DateTime imageExpiresAt,
      }) async {
        await _chatRepository.sendMessage(
          currentUid: widget.currentUid,
          peerUid: widget.peer.uid,
          text: caption,
          retentionSeconds: retentionSeconds,
          imageUrl: imageUrl,
          imageExpiresAt: imageExpiresAt,
        );
      },
    );
    if (!mounted || !sent) return;
    if (initialCaption.isNotEmpty) {
      _inputController.clear();
    }
    if (slowmodeSeconds > 0) {
      _startSlowmodeCooldown(slowmodeSeconds);
    }
  }

  void _showNotice(
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xF0181D36),
          behavior: SnackBarBehavior.floating,
          duration: duration,
        ),
      );
  }

  Widget _buildCenteredFrame(Widget child) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _maxContentWidth),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTablet = screenWidth >= _tabletBreakpoint;
    final isCompact = screenWidth < 380;
    final subtitle = _statusSubtitle();
    final online = PresenceEvaluator.isEffectivelyOnline(
      _peerPresence,
      now: widget.nowProvider?.call(),
    );

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        backgroundColor: PremiumTheme.midnight,
        body: Stack(
          fit: StackFit.expand,
          children: [
            const ChatAmbientBackdrop(),
            SafeArea(
              child: Column(
                children: [
                  _buildHeader(
                    isTablet: isTablet,
                    isCompact: isCompact,
                    subtitle: subtitle,
                    online: online,
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _maxContentWidth,
                        ),
                        child: _buildMessageArea(
                          isTablet: isTablet,
                          availableWidth: math.min(
                            screenWidth,
                            _maxContentWidth,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_sendError != null)
                    _buildCenteredFrame(_buildSendErrorBanner(isTablet)),
                  if (_editingMessage != null)
                    _buildCenteredFrame(_buildEditingBanner(isTablet)),
                  _buildCenteredFrame(
                    _buildComposer(isTablet: isTablet, isCompact: isCompact),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader({
    required bool isTablet,
    required bool isCompact,
    required String? subtitle,
    required bool online,
  }) {
    final buttonSize = isTablet ? 44.0 : (isCompact ? 35.0 : 40.0);
    final avatarSize = isTablet ? 44.0 : (isCompact ? 34.0 : 40.0);
    final horizontalPadding = isTablet ? 24.0 : (isCompact ? 10.0 : 14.0);
    final actionGap = isTablet ? 10.0 : (isCompact ? 5.0 : 7.0);

    final profileTile = Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('chat-peer-profile-button'),
        borderRadius: BorderRadius.circular(24),
        onTap: _openPeerProfile,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OnlineAvatarBadge(
                profile: widget.peer,
                presence: _peerPresence,
                size: avatarSize,
                now: widget.nowProvider?.call(),
              ),
              SizedBox(width: isCompact ? 7 : 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _peerDisplayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFFF6F7FF),
                        fontSize: isTablet ? 17 : 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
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
                                fontSize: isTablet ? 12.5 : 11.2,
                                fontWeight: _peerTypingEffective
                                    ? FontWeight.w600
                                    : FontWeight.w500,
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
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        isTablet ? 12 : 8,
        horizontalPadding,
        isTablet ? 10 : 6,
      ),
      child: Row(
        children: [
          _HeaderBackButton(
            key: const Key('chat-back-button'),
            size: buttonSize,
            onTap: () => Navigator.of(context).maybePop(),
          ),
          SizedBox(width: isTablet ? 14 : 6),
          Expanded(
            child: Align(
              alignment: isTablet ? Alignment.centerLeft : Alignment.center,
              child: profileTile,
            ),
          ),
          SizedBox(width: isTablet ? 14 : 6),
          _CallActionButton(
            key: const Key('chat-voice-call-button'),
            icon: Icons.call_outlined,
            tooltip: 'Sesli arama',
            size: buttonSize,
            onTap: () => _startCall(CallType.audio),
          ),
          SizedBox(width: actionGap),
          _CallActionButton(
            key: const Key('chat-video-call-button'),
            icon: Icons.videocam_outlined,
            tooltip: 'Görüntülü arama',
            size: buttonSize,
            onTap: () => _startCall(CallType.video),
          ),
          SizedBox(width: actionGap),
          EnanoPressable(
            child: Tooltip(
              message: 'Sohbet ayarları',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0x801C2235),
                  border: Border.all(color: const Color(0x4792A0C2)),
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const Key('chat-settings-button'),
                    onTap: _thread == null ? null : _openThreadSettingsSheet,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: buttonSize,
                      child: const Icon(
                        Icons.more_vert_rounded,
                        size: 19,
                        color: Color(0xFFD8DDF0),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageArea({
    required bool isTablet,
    required double availableWidth,
  }) {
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

    final now = widget.nowProvider?.call() ?? DateTime.now();
    final messages = _combinedMessages()
        .where((m) => !m.isExpiredAt(now))
        .toList(growable: false);
    final horizontalInset = isTablet ? 24.0 : 14.0;
    final maxBubbleWidth = (availableWidth - (horizontalInset * 2)) *
        (isTablet ? 0.68 : 0.80);
    final pinnedText = _thread?.pinnedMessageText ?? '';
    final hasPinned = _thread?.hasPinnedMessage == true && pinnedText.isNotEmpty;

    return Column(
      children: [
        if (hasPinned)
          Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalInset,
              4,
              horizontalInset,
              2,
            ),
            child: PinnedMessageBanner(
              key: const Key('chat-pinned-banner'),
              text: pinnedText,
              canUnpin: true,
              onUnpin: () => unawaited(_togglePin(null)),
            ),
          ),
        if (_streamError != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalInset,
              6,
              horizontalInset,
              0,
            ),
            child: Material(
              color: const Color(0x2EFF4F7A),
              borderRadius: BorderRadius.circular(14),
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
              : Builder(
                  builder: (context) {
                    final messageGroups =
                        ChatFormatting.groupMessagesNewestFirst<
                          ChatMessageRecord
                        >(
                          messagesNewestFirst: messages,
                          senderUidOf: (m) => m.senderUid,
                          createdAtOf: (m) => m.createdAt,
                          isDeletedOf: (m) => m.isDeleted,
                          now: now,
                        );
                    return ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: EdgeInsets.fromLTRB(
                        horizontalInset,
                        12,
                        horizontalInset,
                        10,
                      ),
                      itemCount:
                          messageGroups.length + (_isLoadingOlder ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == messageGroups.length) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }
                        final group = messageGroups[index];
                        var isNew = false;
                        if (_initialSnapshotLoaded) {
                          for (final m in group) {
                            if (!_knownMessageIds.contains(m.id)) {
                              _knownMessageIds.add(m.id);
                              isNew = true;
                            }
                          }
                        }
                        final lastMsg = group.last;
                        return MessageBubble(
                          key: ValueKey<String>('msg-group-${group.first.id}'),
                          message: lastMsg,
                          groupedMessages: group,
                          isMine: lastMsg.senderUid == widget.currentUid,
                          peerLastReadAt: _peerLastReadAt,
                          maxWidth: maxBubbleWidth,
                          animateEntrance: isNew,
                          now: now,
                          onLongPress: () => _showMessageActions(lastMsg),
                          onMessageLongPress: _showMessageActions,
                        );
                      },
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
                    padding: EdgeInsets.fromLTRB(
                      horizontalInset,
                      0,
                      horizontalInset,
                      6,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xD91A1F31),
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(18),
                          topRight: Radius.circular(18),
                          bottomLeft: Radius.circular(5),
                          bottomRight: Radius.circular(18),
                        ),
                        border: Border.all(color: const Color(0x479AA5C7)),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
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

  Widget _buildSendErrorBanner(bool isTablet) => Padding(
    padding: EdgeInsets.fromLTRB(
      isTablet ? 24 : 14,
      4,
      isTablet ? 24 : 14,
      4,
    ),
    child: Material(
      color: const Color(0x2EFF4F7A),
      borderRadius: BorderRadius.circular(14),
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

  Widget _buildEditingBanner(bool isTablet) => Container(
    margin: EdgeInsets.fromLTRB(
      isTablet ? 24 : 14,
      2,
      isTablet ? 24 : 14,
      4,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0x2455E6E0),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x4755E6E0)),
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

  Widget _buildComposer({required bool isTablet, required bool isCompact}) {
    final disabled = _isInitializing || _initError != null;
    final horizontalInset = isTablet ? 24.0 : (isCompact ? 12.0 : 14.0);
    final sendSize = isCompact ? 44.0 : 48.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalInset,
        8,
        horizontalInset,
        isTablet ? 16 : 12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xB8181D30),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: const Color(0x4D94A1C2), width: 1.0),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: EnanoPressable(
                      enabled: !disabled,
                      child: Tooltip(
                        message: 'Fotoğraf ekle',
                        child: Material(
                          color: Colors.transparent,
                          shape: const CircleBorder(),
                          child: InkWell(
                            key: const Key('chat-attach-button'),
                            onTap: (disabled || _editingMessage != null)
                                ? null
                                : () => unawaited(_openPhotoSheet()),
                            customBorder: const CircleBorder(),
                            child: SizedBox.square(
                              dimension: isCompact ? 40 : 44,
                              child: Icon(
                                Icons.add_rounded,
                                size: 24,
                                color: disabled
                                    ? const Color(0x6655E6E0)
                                    : PremiumTheme.cyan,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('chat-message-input'),
                      controller: _inputController,
                      focusNode: _inputFocusNode,
                      enabled: !disabled,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: ChatFormatting.maxMessageLength,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(_submit()),
                      style: const TextStyle(
                        color: Color(0xFFF5F7FF),
                        fontSize: 15,
                      ),
                      cursorColor: PremiumTheme.cyan,
                      decoration: InputDecoration(
                        hintText: _slowmodeRemaining > 0
                            ? 'Yavaş mod: $_slowmodeRemaining sn bekleyin'
                            : 'Mesaj yaz...',
                        hintStyle: const TextStyle(
                          color: Color(0xFF9EA6C2),
                          fontSize: 15,
                        ),
                        counterText: '',
                        filled: false,
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        errorBorder: InputBorder.none,
                        focusedErrorBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.fromLTRB(2, 13, 14, 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: isCompact ? 8 : 10),
          EnanoPressable(
            enabled: !disabled && !_isSending && _slowmodeRemaining <= 0,
            child: Tooltip(
              message: _editingMessage != null ? 'Kaydet' : 'Gönder',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: disabled
                      ? const Color(0x66151C2F)
                      : const Color(0xBF162033),
                  border: Border.all(
                    color: disabled
                        ? const Color(0x3355E6E0)
                        : const Color(0x7A55E6E0),
                    width: 1.15,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const Key('chat-send-button'),
                    onTap: (disabled || _isSending || _slowmodeRemaining > 0)
                        ? null
                        : () => unawaited(_submit()),
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: sendSize,
                      child: _isSending
                          ? const Padding(
                              padding: EdgeInsets.all(13),
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: PremiumTheme.cyan,
                              ),
                            )
                          : (_slowmodeRemaining > 0
                                ? Center(
                                    child: Text(
                                      '$_slowmodeRemaining',
                                      style: const TextStyle(
                                        color: PremiumTheme.cyan,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    _editingMessage != null
                                        ? Icons.check_rounded
                                        : Icons.send_outlined,
                                    size: isCompact ? 20 : 22,
                                    color: disabled
                                        ? const Color(0x6655E6E0)
                                        : PremiumTheme.cyan,
                                  )),
                    ),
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

class _HeaderBackButton extends StatelessWidget {
  const _HeaderBackButton({
    required this.size,
    required this.onTap,
    super.key,
  });

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Tooltip(
      message: 'Geri',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x801C2235),
          border: Border.all(color: const Color(0x5292A0C2), width: 1.0),
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: const Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: PremiumTheme.cyan,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CallActionButton extends StatelessWidget {
  const _CallActionButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback onTap;

  static const _gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x59C85BC9), Color(0x527B52D4)],
  );

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Tooltip(
      message: tooltip,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: _gradient,
          border: Border.all(color: const Color(0xA6C974EC), width: 1.1),
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: 20, color: PremiumTheme.cyan),
            ),
          ),
        ),
      ),
    ),
  );
}
