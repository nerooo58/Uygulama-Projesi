import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/media/media_upload_service.dart';
import '../../core/media/photo_composer_sheet.dart';
import '../../core/media/photo_quota_repository.dart';
import '../../core/theme/premium_theme.dart';
import '../calls/call_controller.dart';
import '../chat/chat_model.dart';
import '../profile/profile_model.dart';
import '../profile/report_user_sheet.dart';
import '../salons/salon_3d_page.dart';
import '../salons/salon_model.dart';
import '../salons/salon_repository.dart';
import '../salons/salon_sheets.dart';
import '../voice/voice_room_controller.dart';
import '../voice/voice_room_model.dart';
import '../voice/voice_room_repository.dart';
import 'server_model.dart';
import 'server_repository.dart';
import 'server_sheets.dart';
import 'server_widgets.dart';

class ServerWorkspacePage extends StatefulWidget {
  const ServerWorkspacePage({
    required this.currentUid,
    required this.initialServer,
    this.initialChannelId,
    this.currentProfile,
    this.serverRepository,
    this.reportRepository,
    this.voiceRepository,
    this.salonRepository,
    this.nowProvider,
    this.mediaService,
    this.photoQuotaRepository,
    super.key,
  });

  final String currentUid;
  final ServerRecord initialServer;
  final String? initialChannelId;
  final ProfileRecord? currentProfile;
  final ServerDataSource? serverRepository;
  final ReportDataSource? reportRepository;
  final VoiceRoomSignalingDataSource? voiceRepository;
  final SalonDataSource? salonRepository;
  final DateTime Function()? nowProvider;
  final MediaUploadDataSource? mediaService;
  final PhotoQuotaDataSource? photoQuotaRepository;

  @override
  State<ServerWorkspacePage> createState() => _ServerWorkspacePageState();
}

class _ServerWorkspacePageState extends State<ServerWorkspacePage> {
  static const double _tabletBreakpoint = 700.0;
  static const double _sidebarWidth = 280.0;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  late final ServerDataSource _repository;
  late final MediaUploadDataSource _mediaService;
  late final PhotoQuotaDataSource _photoQuotaRepository;
  VoiceRoomSignalingDataSource? _voiceRepository;
  SalonDataSource? _salonRepository;

  StreamSubscription<ServerRecord?>? _serverSub;
  StreamSubscription<List<ServerRoleRecord>>? _rolesSub;
  StreamSubscription<List<ServerMemberRecord>>? _membersSub;
  StreamSubscription<List<ServerChannelRecord>>? _channelsSub;
  StreamSubscription<List<ServerChannelMessageRecord>>? _messagesSub;
  StreamSubscription<List<SalonRecord>>? _salonsSub;
  final Map<String, StreamSubscription<List<VoiceParticipantRecord>>>
  _voiceChannelSubs =
      <String, StreamSubscription<List<VoiceParticipantRecord>>>{};
  final Map<String, List<VoiceParticipantRecord>> _rawVoiceParticipants =
      <String, List<VoiceParticipantRecord>>{};

  Timer? _slowmodeTimer;
  DateTime? _lastSentAt;
  int _slowmodeRemaining = 0;

  late ServerRecord _server;
  List<ServerRoleRecord> _roles = const <ServerRoleRecord>[];
  List<ServerMemberRecord> _members = const <ServerMemberRecord>[];
  List<ServerChannelRecord> _channels = const <ServerChannelRecord>[];
  List<SalonRecord> _salons = const <SalonRecord>[];
  String? _activeChannelId;

  List<ServerChannelMessageRecord> _messages =
      const <ServerChannelMessageRecord>[];
  final Set<String> _knownMessageIds = <String>{};
  bool _initialSnapshotLoaded = false;

  bool _isSending = false;
  String? _sendError;
  String? _streamError;
  ServerChannelMessageRecord? _editingMessage;

  VoiceRoomSignalingDataSource? get _resolvedVoiceRepository {
    if (_voiceRepository != null) {
      return _voiceRepository;
    }
    if (Firebase.apps.isNotEmpty) {
      _voiceRepository = VoiceRoomRepository();
      return _voiceRepository;
    }
    return null;
  }

  SalonDataSource? get _resolvedSalonRepository {
    if (_salonRepository != null) {
      return _salonRepository;
    }
    if (Firebase.apps.isNotEmpty) {
      _salonRepository = FirebaseSalonRepository();
      return _salonRepository;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _repository = widget.serverRepository ?? ServerRepository();
    _mediaService = widget.mediaService ?? MediaUploadService();
    _photoQuotaRepository =
        widget.photoQuotaRepository ??
        PhotoQuotaRepository(nowProvider: widget.nowProvider);
    _voiceRepository = widget.voiceRepository;
    _salonRepository = widget.salonRepository;
    _inputFocusNode.onKeyEvent = _handleComposerKeyEvent;
    _server = widget.initialServer;
    _activeChannelId = widget.initialChannelId;
    _subscribeWorkspace();
  }

  @override
  void dispose() {
    _slowmodeTimer?.cancel();
    _serverSub?.cancel();
    _rolesSub?.cancel();
    _membersSub?.cancel();
    _channelsSub?.cancel();
    _messagesSub?.cancel();
    _salonsSub?.cancel();
    for (final sub in _voiceChannelSubs.values) {
      unawaited(sub.cancel());
    }
    _voiceChannelSubs.clear();
    _inputFocusNode.dispose();
    _inputController.dispose();
    super.dispose();
  }

  DateTime _now() => widget.nowProvider?.call() ?? DateTime.now();

  void _subscribeWorkspace() {
    final serverId = _server.id;
    _serverSub = _repository.watchServer(serverId).listen((record) {
      if (!mounted) return;
      if (record == null) return;
      setState(() => _server = record);
    }, onError: (_) {});

    _rolesSub = _repository.watchRoles(serverId).listen((roles) {
      if (!mounted) return;
      setState(() => _roles = roles);
    }, onError: (_) {});

    _membersSub = _repository.watchMembers(serverId).listen((members) {
      if (!mounted) return;
      setState(() => _members = members);
    }, onError: (_) {});

    _channelsSub = _repository.watchChannels(serverId).listen((channels) {
      if (!mounted) return;
      final textChannels = channels
          .where((c) => c.type == ServerChannelType.text)
          .toList(growable: false);
      String? nextActiveId = _activeChannelId;
      final stillExists =
          nextActiveId != null &&
          textChannels.any((c) => c.id == nextActiveId);
      if (!stillExists) {
        ServerChannelRecord? genel;
        for (final ch in textChannels) {
          if (ch.id == ServerLimits.defaultChannelId || ch.name == 'genel') {
            genel = ch;
            break;
          }
        }
        nextActiveId = genel?.id ?? (textChannels.isEmpty ? null : textChannels.first.id);
      }
      final changedChannel = nextActiveId != _activeChannelId;
      setState(() {
        _channels = channels;
        _activeChannelId = nextActiveId;
      });
      _syncVoiceSubscriptions(channels);
      if (changedChannel || (_messagesSub == null && nextActiveId != null)) {
        _subscribeMessages(nextActiveId);
      }
    }, onError: (_) {});

    final salonRepo = _resolvedSalonRepository;
    if (salonRepo != null) {
      _salonsSub = salonRepo.watchServerSalons(serverId).listen((salons) {
        if (!mounted) return;
        setState(() => _salons = salons);
      }, onError: (_) {});
    }
  }

  void _syncVoiceSubscriptions(List<ServerChannelRecord> channels) {
    final repo = _resolvedVoiceRepository;
    if (repo == null) return;

    final voiceIds = channels
        .where((c) => c.isVoice)
        .map((c) => c.id)
        .toSet();
    final removedIds = _voiceChannelSubs.keys
        .where((id) => !voiceIds.contains(id))
        .toList(growable: false);
    for (final id in removedIds) {
      unawaited(_voiceChannelSubs.remove(id)?.cancel());
      _rawVoiceParticipants.remove(id);
    }

    for (final channelId in voiceIds) {
      if (_voiceChannelSubs.containsKey(channelId)) {
        continue;
      }
      _voiceChannelSubs[channelId] = repo
          .watchParticipants(serverId: _server.id, channelId: channelId)
          .listen((participants) {
            if (!mounted) return;
            setState(() => _rawVoiceParticipants[channelId] = participants);
          }, onError: (_) {});
    }
  }

  void _subscribeMessages(String? channelId) {
    _messagesSub?.cancel();
    _messagesSub = null;
    _knownMessageIds.clear();
    _initialSnapshotLoaded = false;
    _editingMessage = null;
    _sendError = null;
    _streamError = null;
    _messages = const <ServerChannelMessageRecord>[];
    if (channelId == null) return;

    unawaited(
      _repository.purgeExpiredChannelMessages(
        serverId: _server.id,
        channelId: channelId,
      ),
    );

    _messagesSub = _repository
        .watchChannelMessages(
          serverId: _server.id,
          channelId: channelId,
          limit: ServerLimits.liveMessageLimit,
        )
        .listen(
          (msgs) {
            if (!mounted) return;
            setState(() {
              _messages = msgs;
              _streamError = null;
              if (!_initialSnapshotLoaded) {
                _knownMessageIds.addAll(msgs.map((m) => m.id));
                _initialSnapshotLoaded = true;
              }
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _streamError = error is ServerOperationException
                  ? error.diagnosticMessage
                  : 'Kanal mesajları yüklenemedi.';
            });
          },
        );
  }

  ServerMemberRecord? _memberFor(String uid) {
    for (final m in _members) {
      if (m.uid == uid) return m;
    }
    return null;
  }

  ServerRoleRecord? _roleForMember(ServerMemberRecord? member, String uid) {
    if (uid == _server.ownerUid ||
        member?.roleId == ServerLimits.ownerRoleId) {
      return ServerRoleRecord.ownerBadgeRole;
    }
    if (member == null) return null;
    for (final role in _roles) {
      if (role.id == member.roleId) return role;
    }
    return null;
  }

  ServerChannelRecord? get _activeChannel {
    final activeId = _activeChannelId;
    if (activeId == null) return null;
    for (final ch in _channels) {
      if (ch.id == activeId) return ch;
    }
    return null;
  }

  ServerPermissionSet get _permissions => ServerPermissionSet.resolve(
    currentUid: widget.currentUid,
    server: _server,
    member: _memberFor(widget.currentUid),
    roles: _roles,
  );

  void _selectChannel(ServerChannelRecord channel) {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    if (channel.isVoice) {
      unawaited(_joinVoiceChannel(channel));
      return;
    }
    if (channel.id == _activeChannelId) return;
    setState(() {
      _activeChannelId = channel.id;
      _slowmodeRemaining = 0;
      _slowmodeTimer?.cancel();
    });
    _subscribeMessages(channel.id);
  }

  Future<void> _joinVoiceChannel(ServerChannelRecord channel) async {
    final perms = _permissions;
    final myMember = _memberFor(widget.currentUid);
    if (!channel.canJoinVoice(
      isOwner: perms.isOwner,
      canManageChannels: perms.canManageChannels,
      roleId: myMember?.roleId,
    )) {
      _showNotice('Bu ses kanalına katılma izniniz bulunmuyor.');
      return;
    }

    final voiceController = VoiceRoomScope.maybeOf(context);
    if (voiceController == null) {
      _showNotice('Ses odası servisi hazır değil.');
      return;
    }

    if (voiceController.isInChannel(
      serverId: _server.id,
      channelId: channel.id,
    )) {
      voiceController.maximize();
      return;
    }

    final callController = CallScope.maybeOf(context);
    if (callController != null && callController.hasCall) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          key: const Key('voice-switch-from-call-dialog'),
          backgroundColor: const Color(0xFF131830),
          title: const Text(
            'Aktif aramadan çıkılsın mı?',
            style: TextStyle(color: Color(0xFFF6F7FF)),
          ),
          content: Text(
            'Şu anda devam eden bir 1-1 aramanız var. ${channel.name} ses odasına katılmak için mevcut arama sonlandırılsın mı?',
            style: const TextStyle(color: PremiumTheme.mutedText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              key: const Key('voice-confirm-switch-button'),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Aramayı Bitir ve Katıl'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) {
        return;
      }
      await callController.endCall();
      if (!mounted) {
        return;
      }
    }

    final myProfile = widget.currentProfile ?? myMember?.profile;
    await voiceController.joinRoom(
      serverId: _server.id,
      serverName: _server.name,
      channelId: channel.id,
      channelName: channel.name,
      profile: myProfile,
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
    _lastSentAt = _now();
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
      final elapsed = _now().difference(sentAt).inSeconds;
      final remaining = seconds - elapsed;
      if (remaining <= 0) {
        timer.cancel();
        setState(() => _slowmodeRemaining = 0);
      } else {
        setState(() => _slowmodeRemaining = remaining);
      }
    });
  }

  Future<void> _submitMessage() async {
    final channel = _activeChannel;
    if (channel == null || _isSending) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    final perms = _permissions;
    final myMember = _memberFor(widget.currentUid);
    if (_editingMessage == null &&
        !channel.canPost(
          isOwner: perms.isOwner,
          canManageChannels: perms.canManageChannels,
          roleId: myMember?.roleId,
        )) {
      setState(() => _sendError = 'Bu kanala yazma izniniz bulunmuyor.');
      return;
    }

    if (_editingMessage == null && _slowmodeRemaining > 0) {
      setState(() => _sendError = 'Yavaş mod aktif: $_slowmodeRemaining sn bekleyin.');
      return;
    }

    setState(() {
      _isSending = true;
      _sendError = null;
    });
    unawaited(HapticFeedback.lightImpact());

    final editing = _editingMessage;
    try {
      if (editing != null) {
        await _repository.editChannelMessage(
          serverId: _server.id,
          channelId: channel.id,
          messageId: editing.id,
          text: text,
        );
      } else {
        await _repository.sendChannelMessage(
          serverId: _server.id,
          channelId: channel.id,
          senderUid: widget.currentUid,
          text: text,
          retentionSeconds: channel.retentionSeconds,
        );
        if (channel.slowmodeSeconds > 0 && !perms.isOwner) {
          _startSlowmodeCooldown(channel.slowmodeSeconds);
        }
      }
      if (!mounted) return;
      _inputController.clear();
      setState(() {
        _editingMessage = null;
        _isSending = false;
      });
      _keepInputFocus();
    } on ServerOperationException catch (error) {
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
    final channel = _activeChannel;
    if (channel != null) {
      unawaited(_submitMessage());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _keepInputFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _activeChannel == null) {
        return;
      }
      if (!_inputFocusNode.hasFocus) {
        _inputFocusNode.requestFocus();
      }
    });
  }

  void _goHome() {
    final scaffoldState = _scaffoldKey.currentState;
    if (scaffoldState != null && scaffoldState.isDrawerOpen) {
      scaffoldState.closeDrawer();
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  Future<void> _openPhotoSheet() async {
    final channel = _activeChannel;
    if (channel == null || _isSending || _editingMessage != null) return;
    final perms = _permissions;
    final myMember = _memberFor(widget.currentUid);
    if (!channel.canPost(
      isOwner: perms.isOwner,
      canManageChannels: perms.canManageChannels,
      roleId: myMember?.roleId,
    )) {
      _showNotice('Bu kanala yazma izniniz bulunmuyor.');
      return;
    }
    if (_slowmodeRemaining > 0) {
      _showNotice('Yavaş mod aktif: $_slowmodeRemaining sn bekleyin.');
      return;
    }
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
        await _repository.sendChannelMessage(
          serverId: _server.id,
          channelId: channel.id,
          senderUid: widget.currentUid,
          text: caption,
          retentionSeconds: channel.retentionSeconds,
          imageUrl: imageUrl,
          imageExpiresAt: imageExpiresAt,
        );
      },
    );
    if (!mounted || !sent) return;
    if (initialCaption.isNotEmpty) {
      _inputController.clear();
    }
    if (channel.slowmodeSeconds > 0 && !perms.isOwner) {
      _startSlowmodeCooldown(channel.slowmodeSeconds);
    }
  }

  void _showMessageActions(ServerChannelMessageRecord message) {
    if (message.isDeleted) {
      return;
    }
    final channel = _activeChannel;
    if (channel == null) return;
    final perms = _permissions;
    final isMine = message.senderUid == widget.currentUid;
    final canEditOrDelete = isMine || perms.canManageMessages;
    final canPin = perms.canPinMessages;
    final isPinned = channel.pinnedMessageId == message.id;

    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xF511152D),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (sheetCtx) => SafeArea(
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
                  key: const Key('server-msg-action-copy'),
                  leading: const Icon(
                    Icons.copy_rounded,
                    color: PremiumTheme.cyan,
                  ),
                  title: const Text('Kopyala'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(
                      Clipboard.setData(ClipboardData(text: message.text)),
                    );
                    _showNotice('Mesaj kopyalandı.');
                  },
                ),
              if (canPin)
                ListTile(
                  key: const Key('server-msg-action-pin'),
                  leading: const Icon(
                    Icons.push_pin_rounded,
                    color: PremiumTheme.cyan,
                  ),
                  title: Text(isPinned ? 'Sabitlemeyi kaldır' : 'Sabitle'),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(
                      _repository.togglePinChannelMessage(
                        serverId: _server.id,
                        channelId: channel.id,
                        actorUid: widget.currentUid,
                        message: isPinned ? null : message,
                      ),
                    );
                  },
                ),
              if (canEditOrDelete) ...[
                if (!message.hasImage || message.text.trim().isNotEmpty)
                  ListTile(
                    key: const Key('server-msg-action-edit'),
                    leading: const Icon(
                      Icons.edit_outlined,
                      color: PremiumTheme.cyan,
                    ),
                    title: const Text('Düzenle'),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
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
                  key: const Key('server-msg-action-delete'),
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFFF718A),
                  ),
                  title: const Text(
                    'Sil',
                    style: TextStyle(color: Color(0xFFFF718A)),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    unawaited(
                      _repository.deleteChannelMessage(
                        serverId: _server.id,
                        channelId: channel.id,
                        messageId: message.id,
                      ),
                    );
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

  void _openSettings() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    unawaited(
      showServerSettingsSheet(
        context: context,
        server: _server,
        currentUid: widget.currentUid,
        members: _members,
        roles: _roles,
        permissions: _permissions,
        repository: _repository,
        reportRepository: widget.reportRepository,
        onServerLeft: _goHome,
      ),
    );
  }

  void _openInvites() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    unawaited(
      showInviteManagerSheet(
        context: context,
        server: _server,
        currentUid: widget.currentUid,
        canManageInvites: _permissions.canManageInvites,
        repository: _repository,
      ),
    );
  }

  void _openMembers() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    unawaited(
      showMembersSheet(
        context: context,
        server: _server,
        members: _members,
        roles: _roles,
        permissions: _permissions,
        repository: _repository,
      ),
    );
  }

  void _openCreateChannel(ServerChannelType type) {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    unawaited(
      showChannelEditorSheet(
        context: context,
        server: _server,
        actorUid: widget.currentUid,
        allChannels: _channels,
        roles: _roles,
        repository: _repository,
        initialType: type,
      ),
    );
  }

  void _openEditChannel(ServerChannelRecord channel) {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    unawaited(
      showChannelEditorSheet(
        context: context,
        server: _server,
        actorUid: widget.currentUid,
        allChannels: _channels,
        roles: _roles,
        repository: _repository,
        existingChannel: channel,
      ),
    );
  }

  void _openCreateSalon() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    final salonRepo = _resolvedSalonRepository;
    if (salonRepo == null) {
      _showNotice('3D Salon servisi hazır değil.');
      return;
    }
    unawaited(
      showCreateSalonSheet(
        context: context,
        serverId: _server.id,
        ownerUid: widget.currentUid,
        repository: salonRepo,
      ).then((created) {
        if (created != null && mounted) {
          _showNotice('"${created.name}" oluşturuldu.');
        }
      }),
    );
  }

  Future<void> _enterSalon(SalonRecord salon) async {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
    final salonRepo = _resolvedSalonRepository;
    if (salonRepo == null) {
      _showNotice('3D Salon servisi hazır değil.');
      return;
    }
    if (salon.isFull && !salon.containsUid(widget.currentUid)) {
      _showNotice('Bu salon dolu (${SalonLimits.maxOccupancy}/${SalonLimits.maxOccupancy}).');
      return;
    }
    final myMember = _memberFor(widget.currentUid);
    final myProfile = widget.currentProfile ?? myMember?.profile;
    final defaultCharacter =
        myProfile?.avatarCharacter ?? SalonCharacterCatalog.defaultKey;
    final memberNames = <String, String>{
      for (final member in _members)
        if (member.displayName.trim().isNotEmpty)
          member.uid: member.displayName.trim(),
    };
    final chosen = await showSalonCharacterPickerSheet(
      context: context,
      salon: salon,
      currentUid: widget.currentUid,
      initialKey: defaultCharacter,
      salonStream: salonRepo.watchSalon(
        serverId: _server.id,
        salonId: salon.id,
      ),
      memberNames: memberNames,
    );
    if (chosen == null || !mounted) return;

    final displayName = myMember?.displayName ??
        (myProfile?.displayName.trim().isNotEmpty == true
            ? myProfile!.displayName.trim()
            : 'Kullanıcı');
    final canManageVideo =
        salon.ownerUid == widget.currentUid ||
        _server.ownerUid == widget.currentUid;

    final exitAction = await Navigator.of(context).push<String?>(
      MaterialPageRoute<String?>(
        builder: (_) => Salon3dPage(
          serverId: _server.id,
          initialSalon: salon,
          currentUid: widget.currentUid,
          displayName: displayName,
          character: chosen,
          canManageVideo: canManageVideo,
          memberNames: memberNames,
          repository: salonRepo,
        ),
      ),
    );
    if (exitAction == 'change_character' && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;
      final latestSalon = _salons.firstWhere(
        (s) => s.id == salon.id,
        orElse: () => salon,
      );
      unawaited(_enterSalon(latestSalon));
    }
  }

  Future<void> _confirmDeleteSalon(SalonRecord salon) async {
    final salonRepo = _resolvedSalonRepository;
    if (salonRepo == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('3D Salonu Sil'),
        content: Text('"${salon.name}" salonu silinecek. Emin misiniz?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text(
              'Sil',
              style: TextStyle(color: Color(0xFFFF718A)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await salonRepo.deleteSalon(serverId: _server.id, salonId: salon.id);
      if (mounted) _showNotice('"${salon.name}" silindi.');
    } on SalonOperationException catch (error) {
      if (mounted) _showNotice(error.diagnosticMessage);
    }
  }

  void _showNotice(String text) {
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
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTablet = screenWidth >= _tabletBreakpoint;
    final perms = _permissions;
    final myMember = _memberFor(widget.currentUid);
    final myProfile = widget.currentProfile ?? myMember?.profile;
    final myRole = _roleForMember(myMember, widget.currentUid);
    final voiceController = VoiceRoomScope.maybeOf(context);
    final now = _now();
    final activeVoiceChannelId =
        voiceController != null &&
            voiceController.isInRoom &&
            voiceController.session?.serverId == _server.id
        ? voiceController.session!.channelId
        : null;

    final voiceParticipantsByChannel =
        <String, List<VoiceParticipantRecord>>{};
    for (final entry in _rawVoiceParticipants.entries) {
      final fresh = entry.value
          .where((p) => !p.isStaleAt(now))
          .toList(growable: false);
      if (fresh.isNotEmpty) {
        voiceParticipantsByChannel[entry.key] = fresh;
      }
    }
    if (activeVoiceChannelId != null) {
      final liveParticipants = voiceController!.activeParticipants;
      if (liveParticipants.isNotEmpty) {
        voiceParticipantsByChannel[activeVoiceChannelId] = liveParticipants;
      }
    }

    final sidebar = ServerSidebarPanel(
      server: _server,
      channels: _channels,
      activeChannelId: _activeChannelId,
      permissions: perms,
      currentProfile: myProfile,
      currentRole: myRole,
      isDocked: isTablet,
      onHomePressed: _goHome,
      onSelectChannel: _selectChannel,
      onCreateChannelPressed: _openCreateChannel,
      onEditChannelPressed: _openEditChannel,
      onOpenSettingsPressed: _openSettings,
      onOpenInvitePressed: _openInvites,
      onOpenMembersPressed: _openMembers,
      voiceParticipantsByChannel: voiceParticipantsByChannel,
      activeVoiceChannelId: activeVoiceChannelId,
      isVoiceMuted: voiceController?.isMuted ?? false,
      isVoiceDeafened: voiceController?.isDeafened ?? false,
      onToggleVoiceMute: voiceController != null
          ? () => unawaited(voiceController.toggleMute())
          : null,
      onToggleVoiceDeafen: voiceController != null
          ? () => unawaited(voiceController.toggleDeafen())
          : null,
      salons: _salons,
      onSelectSalon: (salon) => unawaited(_enterSalon(salon)),
      onCreateSalonPressed: _openCreateSalon,
      onDeleteSalonPressed: (salon) => unawaited(_confirmDeleteSalon(salon)),
    );

    final chatPane = _buildChannelChatPane(
      isTablet: isTablet,
      perms: perms,
      myMember: myMember,
      availableWidth: isTablet ? screenWidth - _sidebarWidth : screenWidth,
    );

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: PremiumTheme.midnight,
        drawerScrimColor: const Color(0xA603040C),
        drawer: isTablet
            ? null
            : Drawer(
                width: 300,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                child: sidebar,
              ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const ServerAmbientBackdrop(),
            if (isTablet)
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: _sidebarWidth, child: sidebar),
                  Expanded(child: chatPane),
                ],
              )
            else
              chatPane,
          ],
        ),
      ),
    );
  }

  Widget _buildChannelChatPane({
    required bool isTablet,
    required ServerPermissionSet perms,
    required ServerMemberRecord? myMember,
    required double availableWidth,
  }) {
    final channel = _activeChannel;
    final now = _now();
    final visibleMessages = _messages
        .where((m) => !m.isExpiredAt(now))
        .toList(growable: false);
    final canPost = channel != null &&
        channel.canPost(
          isOwner: perms.isOwner,
          canManageChannels: perms.canManageChannels,
          roleId: myMember?.roleId,
        );
    final horizontalInset = isTablet ? 22.0 : 14.0;
    final maxBubbleWidth = (availableWidth - (horizontalInset * 2)) *
        (isTablet ? 0.66 : 0.74);

    return SafeArea(
      child: Column(
        children: [
          _buildHeader(isTablet: isTablet, channel: channel),
          if (channel != null && channel.hasPinnedMessage)
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalInset,
                6,
                horizontalInset,
                2,
              ),
              child: PinnedMessageBanner(
                key: const Key('server-pinned-banner'),
                text: channel.pinnedMessageText ?? '',
                canUnpin: perms.canPinMessages,
                onUnpin: perms.canPinMessages
                    ? () => unawaited(
                        _repository.togglePinChannelMessage(
                          serverId: _server.id,
                          channelId: channel.id,
                          actorUid: widget.currentUid,
                          message: null,
                        ),
                      )
                    : null,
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
              child: Text(
                _streamError!,
                style: const TextStyle(color: Color(0xFFFF8AA1), fontSize: 12),
              ),
            ),
          Expanded(
            child: channel == null
                ? const Center(
                    child: Text(
                      'Bir sohbet kanalı seçin.',
                      style: TextStyle(color: PremiumTheme.mutedText),
                    ),
                  )
                : (visibleMessages.isEmpty
                      ? const Center(
                          child: Text(
                            'Bu kanalda henüz mesaj yok. İlk mesajı gönderin.',
                            key: Key('server-channel-empty'),
                            style: TextStyle(color: PremiumTheme.mutedText),
                          ),
                        )
                      : Builder(
                          builder: (context) {
                            final messageGroups =
                                ChatFormatting.groupMessagesNewestFirst<
                                  ServerChannelMessageRecord
                                >(
                                  messagesNewestFirst: visibleMessages,
                                  senderUidOf: (m) => m.senderUid,
                                  createdAtOf: (m) => m.createdAt,
                                  isDeletedOf: (m) => m.isDeleted,
                                  now: now,
                                );
                            return ListView.builder(
                              reverse: true,
                              padding: EdgeInsets.fromLTRB(
                                horizontalInset,
                                10,
                                horizontalInset,
                                8,
                              ),
                              itemCount: messageGroups.length,
                              itemBuilder: (_, idx) {
                                final group = messageGroups[idx];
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
                                final member = _memberFor(lastMsg.senderUid);
                                final role = _roleForMember(
                                  member,
                                  lastMsg.senderUid,
                                );
                                final isMine =
                                    lastMsg.senderUid == widget.currentUid;
                                final senderName = isMine
                                    ? (widget.currentProfile?.displayName
                                                  .trim()
                                                  .isNotEmpty ==
                                              true
                                          ? widget.currentProfile!.displayName
                                                .trim()
                                          : (member?.displayName ?? 'Ben'))
                                    : (member?.displayName ?? 'Kullanıcı');
                                return ServerChannelMessageBubble(
                                  key: ValueKey<String>(
                                    'srv-msg-group-${group.first.id}',
                                  ),
                                  message: lastMsg,
                                  groupedMessages: group,
                                  senderDisplayName: senderName,
                                  senderProfile: member?.profile,
                                  senderRole: role,
                                  isMine: isMine,
                                  maxWidth: math.min(maxBubbleWidth, 560),
                                  animateEntrance: isNew,
                                  now: now,
                                  onLongPress: () =>
                                      _showMessageActions(lastMsg),
                                  onMessageLongPress: _showMessageActions,
                                );
                              },
                            );
                          },
                        )),
          ),
          if (_sendError != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                horizontalInset,
                2,
                horizontalInset,
                4,
              ),
              child: Text(
                _sendError!,
                key: const Key('server-send-error'),
                style: const TextStyle(color: Color(0xFFFF8AA1), fontSize: 12),
              ),
            ),
          if (_editingMessage != null)
            Container(
              margin: EdgeInsets.fromLTRB(
                horizontalInset,
                2,
                horizontalInset,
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
                  const Icon(
                    Icons.edit_outlined,
                    size: 16,
                    color: PremiumTheme.cyan,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Mesaj düzenleniyor',
                      style: TextStyle(color: Color(0xFFE6E9F8), fontSize: 12.5),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _inputController.clear();
                      setState(() => _editingMessage = null);
                    },
                    icon: const Icon(Icons.close_rounded, size: 17),
                  ),
                ],
              ),
            ),
          _buildComposer(
            isTablet: isTablet,
            channel: channel,
            canPost: canPost,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader({
    required bool isTablet,
    required ServerChannelRecord? channel,
  }) {
    final horizontalPadding = isTablet ? 22.0 : 12.0;
    final btnSize = isTablet ? 40.0 : 38.0;

    return Container(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        isTablet ? 12 : 8,
        horizontalPadding,
        10,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x1EFFFFFF))),
      ),
      child: Row(
        children: [
          if (!isTablet) ...[
            _CircleHeaderButton(
              key: const Key('server-menu-button'),
              icon: Icons.menu_rounded,
              tooltip: 'Kanallar',
              size: btnSize,
              onTap: () => _scaffoldKey.currentState?.openDrawer(),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.tag_rounded,
                      size: 19,
                      color: PremiumTheme.mutedText,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        channel?.name ?? _server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFF6F7FF),
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (channel != null && channel.topic.trim().isNotEmpty)
                  Text(
                    channel.topic.trim(),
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
          const SizedBox(width: 8),
          _CircleHeaderButton(
            key: const Key('server-header-members-button'),
            icon: Icons.people_outline_rounded,
            tooltip: 'Üyeler',
            size: btnSize,
            onTap: _openMembers,
          ),
          if (isTablet) ...[
            const SizedBox(width: 8),
            _CircleHeaderButton(
              key: const Key('server-header-invite-button'),
              icon: Icons.link_rounded,
              tooltip: 'Davet Linki',
              size: btnSize,
              onTap: _openInvites,
            ),
          ],
          const SizedBox(width: 8),
          _CircleHeaderButton(
            key: const Key('server-header-settings-button'),
            icon: Icons.settings_outlined,
            tooltip: 'Sunucu ayarları',
            size: btnSize,
            onTap: _openSettings,
          ),
        ],
      ),
    );
  }

  Widget _buildComposer({
    required bool isTablet,
    required ServerChannelRecord? channel,
    required bool canPost,
  }) {
    final disabled = channel == null || (!canPost && _editingMessage == null);
    final hint = channel == null
        ? 'Kanal seçin'
        : (!canPost && _editingMessage == null
              ? 'Bu kanalda yazma izniniz yok'
              : (_slowmodeRemaining > 0
                    ? 'Yavaş mod: $_slowmodeRemaining sn bekleyin'
                    : 'Mesaj yaz...'));

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isTablet ? 22 : 12,
        6,
        isTablet ? 22 : 12,
        isTablet ? 14 : 10,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xB8181D30),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: const Color(0x4D94A1C2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: SizedBox.square(
                      dimension: 40,
                      child: IconButton(
                        key: const Key('server-attach-button'),
                        tooltip: 'Fotoğraf ekle',
                        onPressed: (disabled || _editingMessage != null)
                            ? null
                            : () => unawaited(_openPhotoSheet()),
                        icon: Icon(
                          Icons.add_rounded,
                          size: 22,
                          color: (disabled || _editingMessage != null)
                              ? const Color(0x6655E6E0)
                              : PremiumTheme.cyan,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('server-message-input'),
                      controller: _inputController,
                      focusNode: _inputFocusNode,
                      enabled: !disabled,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: ChatFormatting.maxMessageLength,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(_submitMessage()),
                      style: const TextStyle(
                        color: Color(0xFFF5F7FF),
                        fontSize: 15,
                      ),
                      decoration: InputDecoration(
                        hintText: hint,
                        hintStyle: const TextStyle(
                          color: Color(0xFF9EA6C2),
                          fontSize: 14.5,
                        ),
                        counterText: '',
                        filled: false,
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.fromLTRB(2, 12, 12, 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          EnanoPressable(
            enabled: !disabled && !_isSending && _slowmodeRemaining <= 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xBF162033),
                border: Border.all(
                  color: disabled
                      ? const Color(0x3355E6E0)
                      : const Color(0x8855E6E0),
                  width: 1.2,
                ),
              ),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('server-send-button'),
                  onTap: (disabled || _isSending || _slowmodeRemaining > 0)
                      ? null
                      : () => unawaited(_submitMessage()),
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: 46,
                    child: _isSending
                        ? const Padding(
                            padding: EdgeInsets.all(12),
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
                                  size: 20,
                                  color: disabled
                                      ? const Color(0x6655E6E0)
                                      : PremiumTheme.cyan,
                                )),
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

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({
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

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Tooltip(
      message: tooltip,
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
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: 19, color: const Color(0xFFD8DDF0)),
            ),
          ),
        ),
      ),
    ),
  );
}
