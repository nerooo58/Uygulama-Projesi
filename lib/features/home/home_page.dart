import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/notifications/push_notification_service.dart';
import '../../core/theme/premium_theme.dart';
import '../calls/call_controller.dart';
import '../chat/chat_model.dart';
import '../chat/chat_page.dart';
import '../chat/chat_repository.dart';
import '../chat/chat_widgets.dart';
import '../chat/new_chat_sheet.dart';
import '../chat/presence_model.dart';
import '../friends/friends_model.dart';
import '../friends/friends_pages.dart';
import '../friends/friends_repository.dart';
import '../profile/app_settings_store.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../profile/profile_pages.dart';
import '../profile/profile_repository.dart';
import '../servers/server_model.dart';
import '../servers/server_page.dart';
import '../servers/server_repository.dart';
import '../servers/server_sheets.dart';
import '../servers/server_widgets.dart';
import '../voice/voice_room_controller.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.uid,
    required this.version,
    required this.email,
    required this.onSignOut,
    this.repository,
    this.friendsRepository,
    this.chatRepository,
    this.presenceRepository,
    this.serverRepository,
    this.versionLoader,
    this.nowProvider,
    super.key,
  });

  final String uid;
  final String version;
  final String email;
  final Future<void> Function() onSignOut;
  final ProfileDataSource? repository;
  final FriendsDataSource? friendsRepository;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final ServerDataSource? serverRepository;
  final Future<String> Function()? versionLoader;
  final DateTime Function()? nowProvider;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final ProfileDataSource _repository;
  late final FriendsDataSource _friendsRepository;
  late final ChatDataSource _chatRepository;
  late final PresenceDataSource _presenceRepository;
  late final ServerDataSource _serverRepository;
  late final PresenceHeartbeatController _presenceHeartbeat;
  late final AppSettingsStore _settingsStore;

  static const int _maxTypingStreams = 15;

  StreamSubscription<ProfileRecord?>? _profileSubscription;
  StreamSubscription<List<ChatThreadPreview>>? _threadsSubscription;
  StreamSubscription<List<ServerRecord>>? _serversSubscription;
  final Map<String, StreamSubscription<ChatTypingRecord?>> _typingSubscriptions =
      <String, StreamSubscription<ChatTypingRecord?>>{};
  final Map<String, ChatTypingRecord?> _peerTypingByUid =
      <String, ChatTypingRecord?>{};
  final Set<String> _optimisticallyHiddenPeerUids = <String>{};
  Timer? _typingStalenessTimer;

  ProfileRecord? _profile;
  bool _profileLoading = true;
  bool _profileHasError = false;
  int _incomingRequestCount = 0;

  List<ChatThreadPreview> _threads = const <ChatThreadPreview>[];
  bool _threadsLoading = true;
  String? _threadsError;

  List<ServerRecord> _servers = const <ServerRecord>[];
  bool _serversLoading = true;
  String? _serversError;

  late String _appVersion;
  bool _lastShowOnlineStatus = true;

  List<ChatThreadPreview> get _visibleThreads => _threads
      .where(
        (preview) =>
            !_optimisticallyHiddenPeerUids.contains(preview.peerUid) &&
            !preview.thread.isHiddenFor(widget.uid),
      )
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repository = widget.repository ?? ProfileRepository();
    _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    _chatRepository = widget.chatRepository ?? ChatRepository();
    _presenceRepository = widget.presenceRepository ?? PresenceRepository();
    _serverRepository = widget.serverRepository ?? ServerRepository();
    _settingsStore = AppSettingsStore.shared;
    _lastShowOnlineStatus = _settingsStore.showOnlineStatus;
    _settingsStore.addListener(_handleAppSettingsChanged);
    _presenceHeartbeat = PresenceHeartbeatController(
      repository: _presenceRepository,
      isOnlineVisibilityEnabled: () => _settingsStore.showOnlineStatus,
    );
    _appVersion = widget.version;
    _subscribeProfile();
    _subscribeThreads();
    _subscribeServers();
    PushNotificationService.shared.pendingNavigationIntent.addListener(
      _handlePendingNotificationIntent,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _handlePendingNotificationIntent();
      }
    });
    // Start immediately so presence state (incl. sign-out offline write) is
    // tracked even if settings loading is slow; start() itself respects the
    // online-visibility setting before writing online status.
    _presenceHeartbeat.start(widget.uid);
    if (!_settingsStore.isLoaded) {
      unawaited(_startPresenceAfterSettingsLoad());
    }
    unawaited(_loadIncomingRequestCount());
    unawaited(_loadAppVersion());
  }

  Future<void> _startPresenceAfterSettingsLoad() async {
    await _settingsStore.load();
    if (!mounted) return;
    _lastShowOnlineStatus = _settingsStore.showOnlineStatus;
    _presenceHeartbeat.start(widget.uid);
  }

  void _handleAppSettingsChanged() {
    final nextOnline = _settingsStore.showOnlineStatus;
    if (nextOnline == _lastShowOnlineStatus) return;
    _lastShowOnlineStatus = nextOnline;
    _presenceHeartbeat.setOnlineVisibility(nextOnline);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _presenceHeartbeat.handleLifecycleState(state);
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _cancelTypingSubscriptions();
      _optimisticallyHiddenPeerUids.clear();
      _profile = null;
      _profileLoading = true;
      _profileHasError = false;
      _incomingRequestCount = 0;
      _threads = const <ChatThreadPreview>[];
      _threadsLoading = true;
      _threadsError = null;
      _servers = const <ServerRecord>[];
      _serversLoading = true;
      _serversError = null;
      _subscribeProfile();
      _subscribeThreads();
      _subscribeServers();
      _presenceHeartbeat.start(widget.uid);
      unawaited(_loadIncomingRequestCount());
    }
  }

  @override
  void dispose() {
    PushNotificationService.shared.pendingNavigationIntent.removeListener(
      _handlePendingNotificationIntent,
    );
    WidgetsBinding.instance.removeObserver(this);
    _settingsStore.removeListener(_handleAppSettingsChanged);
    _profileSubscription?.cancel();
    _threadsSubscription?.cancel();
    _serversSubscription?.cancel();
    _cancelTypingSubscriptions();
    _presenceHeartbeat.dispose();
    super.dispose();
  }

  void _subscribeServers() {
    _serversSubscription?.cancel();
    _serversSubscription = _serverRepository
        .watchUserServers(widget.uid)
        .listen(
          (servers) {
            if (!mounted) return;
            setState(() {
              _servers = servers;
              _serversLoading = false;
              _serversError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            final message = error is ServerOperationException
                ? error.diagnosticMessage
                : 'Sunucular yüklenemedi. Lütfen tekrar deneyin.';
            setState(() {
              _serversLoading = false;
              _serversError = message;
            });
          },
        );
  }

  void _retryServers() {
    _serverRepository.clearCache();
    setState(() {
      _serversLoading = true;
      _serversError = null;
    });
    _subscribeServers();
  }

  void _subscribeThreads() {
    _threadsSubscription?.cancel();
    _threadsSubscription = _chatRepository
        .watchThreads(widget.uid)
        .listen(
          (threads) {
            if (!mounted) return;
            for (final preview in threads) {
              // Clear the optimistic hide once the server snapshot carries
              // a hiddenAt entry for this user: either the hide write has
              // landed, or a newer message arrived after hiddenAt (then
              // isHiddenFor is false and the thread must reappear). The
              // previous condition required isHiddenFor == true, which
              // kept the optimistic entry forever after a new message.
              if (_optimisticallyHiddenPeerUids.contains(preview.peerUid) &&
                  preview.thread.hiddenAt.containsKey(widget.uid)) {
                _optimisticallyHiddenPeerUids.remove(preview.peerUid);
              }
            }
            setState(() {
              _threads = threads;
              _threadsLoading = false;
              _threadsError = null;
            });
            _syncTypingSubscriptions();
          },
          onError: (Object error) {
            if (!mounted) return;
            final message = error is ChatOperationException
                ? error.diagnosticMessage
                : 'Sohbetler yüklenemedi. Lütfen tekrar deneyin.';
            setState(() {
              _threadsLoading = false;
              _threadsError = message;
            });
          },
        );
  }

  Future<void> _refreshThreads() async {
    _chatRepository.clearCache();
    setState(() {
      _threadsLoading = _visibleThreads.isEmpty;
      _threadsError = null;
    });
    _subscribeThreads();
    await Future<void>.delayed(const Duration(milliseconds: 220));
  }

  void _syncTypingSubscriptions() {
    if (!mounted) return;
    final targetPeers = _visibleThreads
        .take(_maxTypingStreams)
        .map((preview) => preview.peerUid)
        .where((uid) => uid.isNotEmpty)
        .toSet();

    final removedPeers = _typingSubscriptions.keys
        .where((uid) => !targetPeers.contains(uid))
        .toList(growable: false);
    for (final uid in removedPeers) {
      unawaited(_typingSubscriptions.remove(uid)?.cancel());
      _peerTypingByUid.remove(uid);
    }

    for (final peerUid in targetPeers) {
      if (_typingSubscriptions.containsKey(peerUid)) {
        continue;
      }
      _typingSubscriptions[peerUid] = _chatRepository
          .watchTyping(currentUid: widget.uid, peerUid: peerUid)
          .listen(
            (record) {
              if (!mounted) return;
              final previousActive = _isPeerTyping(peerUid);
              _peerTypingByUid[peerUid] = record;
              final nextActive = _isPeerTyping(peerUid);
              _ensureTypingStalenessTimer();
              // Always rebuild so a fresh typing record (even with the same
              // active flag) refreshes the tile before any staleness timer
              // can run; the active flag itself only flips on transitions.
              if (previousActive != nextActive || nextActive) {
                setState(() {});
              }
            },
            onError: (_) {
              if (!mounted) return;
              _peerTypingByUid.remove(peerUid);
            },
          );
    }
    _ensureTypingStalenessTimer();
  }

  bool _isPeerTyping(String peerUid) {
    final record = _peerTypingByUid[peerUid];
    if (record == null) return false;
    return record.isActive(now: widget.nowProvider?.call());
  }

  void _ensureTypingStalenessTimer() {
    final now = widget.nowProvider?.call();
    final hasAnyActive = _peerTypingByUid.values.any(
      (record) => record != null && record.isActive(now: now),
    );
    if (!hasAnyActive) {
      _typingStalenessTimer?.cancel();
      _typingStalenessTimer = null;
      return;
    }
    _typingStalenessTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) {
        _typingStalenessTimer?.cancel();
        _typingStalenessTimer = null;
        return;
      }
      final currentNow = widget.nowProvider?.call();
      final stillActive = _peerTypingByUid.values.any(
        (record) => record != null && record.isActive(now: currentNow),
      );
      if (!stillActive) {
        _typingStalenessTimer?.cancel();
        _typingStalenessTimer = null;
      }
      setState(() {});
    });
  }

  void _cancelTypingSubscriptions() {
    _typingStalenessTimer?.cancel();
    _typingStalenessTimer = null;
    for (final sub in _typingSubscriptions.values) {
      unawaited(sub.cancel());
    }
    _typingSubscriptions.clear();
    _peerTypingByUid.clear();
  }

  Future<bool> _showHideThreadDialog(ChatThreadPreview preview) async {
    final peer = preview.peer;
    final displayName = peer.displayName.trim().isNotEmpty
        ? peer.displayName.trim()
        : (peer.username?.trim().isNotEmpty == true
              ? '@${peer.username!.trim()}'
              : 'Bu kullanıcı');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('hide-thread-dialog'),
        backgroundColor: PremiumTheme.panel,
        title: const Text(
          'Sohbeti benden sil',
          style: TextStyle(color: Color(0xFFF6F7FF)),
        ),
        content: Text(
          '$displayName ile olan sohbet yalnızca sizin sohbet listenizden kaldırılacak. Yeni mesaj gelirse sohbet yeniden görünür.',
          style: const TextStyle(color: PremiumTheme.mutedText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            key: const Key('confirm-hide-thread-button'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D48),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _performHideThread(ChatThreadPreview preview) async {
    if (!mounted) return;
    setState(() {
      _optimisticallyHiddenPeerUids.add(preview.peerUid);
    });
    _syncTypingSubscriptions();
    try {
      await _chatRepository.hideThread(
        currentUid: widget.uid,
        peerUid: preview.peerUid,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _optimisticallyHiddenPeerUids.remove(preview.peerUid);
      });
      _syncTypingSubscriptions();
      final msg = error is ChatOperationException
          ? error.diagnosticMessage
          : 'Sohbet gizlenemedi. Lütfen tekrar deneyin.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
    }
  }

  Future<void> _confirmAndHideThread(ChatThreadPreview preview) async {
    final confirmed = await _showHideThreadDialog(preview);
    if (!confirmed || !mounted) return;
    await _performHideThread(preview);
  }

  void _subscribeProfile() {
    _profileSubscription?.cancel();
    _profileSubscription = _repository
        .watchProfile(widget.uid)
        .listen(
          (profile) {
            if (!mounted) return;
            setState(() {
              _profile = profile;
              _profileLoading = false;
              _profileHasError = false;
            });
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() {
              _profileLoading = false;
              _profileHasError = true;
            });
          },
        );
  }

  Future<void> _refreshProfile() async {
    try {
      final latest = await _repository.getProfile(widget.uid);
      if (!mounted) return;
      setState(() {
        _profile = latest;
        _profileLoading = false;
        _profileHasError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _profileLoading = false;
        _profileHasError = true;
      });
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final loader = widget.versionLoader;
      final resolved = loader != null
          ? await loader()
          : (await PackageInfo.fromPlatform()).version;
      final trimmed = resolved.trim();
      if (!mounted || trimmed.isEmpty || trimmed == _appVersion) return;
      setState(() => _appVersion = trimmed);
    } catch (_) {
      // Fall back to the version provided by StartupPage.
    }
  }

  Future<void> _loadIncomingRequestCount() async {
    try {
      final count = await _friendsRepository.loadIncomingCount(widget.uid);
      if (!mounted || count == _incomingRequestCount) return;
      setState(() => _incomingRequestCount = count);
    } catch (_) {
      // Keep the badge hidden on error rather than showing fake data.
    }
  }

  void _closeDrawerIfOpen() {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  Future<void> _openCreateServer() async {
    _closeDrawerIfOpen();
    final created = await showCreateServerSheet(
      context: context,
      ownerUid: widget.uid,
      repository: _serverRepository,
    );
    if (!mounted || created == null) return;
    _openServerWorkspace(created);
  }

  Future<void> _openJoinServer() async {
    _closeDrawerIfOpen();
    final joined = await showJoinServerSheet(
      context: context,
      currentUid: widget.uid,
      repository: _serverRepository,
    );
    if (!mounted || joined == null) return;
    _openServerWorkspace(joined);
  }

  void _handlePendingNotificationIntent() {
    if (!mounted) return;
    final intent = PushNotificationService.shared
        .consumePendingNavigationIntent();
    if (intent == null) return;
    unawaited(_navigateToNotificationTarget(intent));
  }

  Future<void> _navigateToNotificationTarget(
    PushNotificationIntent intent,
  ) async {
    if (!mounted) return;
    if (intent.type == PushNotificationType.dm && intent.peerUid.isNotEmpty) {
      ProfileRecord? peer;
      for (final preview in _threads) {
        if (preview.peerUid == intent.peerUid) {
          peer = preview.peer;
          break;
        }
      }
      if (peer == null) {
        try {
          peer = await _repository.getProfile(intent.peerUid);
        } catch (_) {
          // Fall back to metadata carried inside notification payload.
        }
      }
      peer ??= ProfileRecord(
        uid: intent.peerUid,
        displayName: intent.peerName.isNotEmpty ? intent.peerName : 'Kullanıcı',
      );
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _openChatWithPeer(peer);
      return;
    }

    if (intent.type == PushNotificationType.serverMessage &&
        intent.serverId.isNotEmpty) {
      ServerRecord? targetServer;
      for (final srv in _servers) {
        if (srv.id == intent.serverId) {
          targetServer = srv;
          break;
        }
      }
      if (targetServer == null) {
        try {
          targetServer = await _serverRepository
              .watchServer(intent.serverId)
              .first
              .timeout(const Duration(seconds: 3), onTimeout: () => null);
        } catch (_) {
          // Fall back to metadata carried inside notification payload.
        }
      }
      targetServer ??= ServerRecord(
        id: intent.serverId,
        ownerUid: '',
        name: intent.serverName.isNotEmpty ? intent.serverName : 'Sunucu',
        iconKey: ServerIconCatalog.defaultKey,
        colorKey: ServerColorCatalog.defaultKey,
        memberCount: 1,
      );
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _openServerWorkspace(
        targetServer,
        initialChannelId: intent.channelId.isNotEmpty ? intent.channelId : null,
      );
    }
  }

  void _openServerWorkspace(
    ServerRecord server, {
    String? initialChannelId,
  }) {
    _closeDrawerIfOpen();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ServerWorkspacePage(
            currentUid: widget.uid,
            initialServer: server,
            initialChannelId: initialChannelId,
            currentProfile: _profile,
            serverRepository: _serverRepository,
            nowProvider: widget.nowProvider,
          ),
        ),
      ),
    );
  }

  Future<void> _openProfileEdit() async {
    final navigator = Navigator.of(context);
    _closeDrawerIfOpen();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ProfileEditPage(uid: widget.uid, repository: _repository),
      ),
    );
    if (!mounted) return;
    await _refreshProfile();
  }

  void _updateIncomingRequestCount(int count) {
    final safeCount = count < 0 ? 0 : count;
    if (!mounted || safeCount == _incomingRequestCount) return;
    setState(() => _incomingRequestCount = safeCount);
  }

  Future<void> _openNotifications() async {
    final navigator = Navigator.of(context);
    var syncedInRoute = false;
    _closeDrawerIfOpen();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsPage(
          uid: widget.uid,
          repository: _friendsRepository,
          chatRepository: _chatRepository,
          presenceRepository: _presenceRepository,
          profileRepository: _repository,
          nowProvider: widget.nowProvider,
          onIncomingCountChanged: (count) {
            syncedInRoute = true;
            _updateIncomingRequestCount(count);
          },
        ),
      ),
    );
    if (!mounted || syncedInRoute) return;
    await _loadIncomingRequestCount();
  }

  Future<void> _openFriends({int initialTabIndex = 1}) async {
    final navigator = Navigator.of(context);
    var syncedInRoute = false;
    _closeDrawerIfOpen();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => FriendsPage(
          uid: widget.uid,
          repository: _friendsRepository,
          chatRepository: _chatRepository,
          presenceRepository: _presenceRepository,
          profileRepository: _repository,
          nowProvider: widget.nowProvider,
          initialTabIndex: initialTabIndex,
          onIncomingCountChanged: (count) {
            syncedInRoute = true;
            _updateIncomingRequestCount(count);
          },
        ),
      ),
    );
    if (!mounted || syncedInRoute) return;
    await _loadIncomingRequestCount();
  }

  void _openNewChatPicker() {
    _closeDrawerIfOpen();
    unawaited(
      showNewChatFriendPicker(
        context: context,
        currentUid: widget.uid,
        friendsRepository: _friendsRepository,
        chatRepository: _chatRepository,
        presenceRepository: _presenceRepository,
        nowProvider: widget.nowProvider,
        onOpenAddFriends: () => unawaited(_openFriends(initialTabIndex: 1)),
      ),
    );
  }

  void _openChatWithPeer(ProfileRecord peer) {
    _closeDrawerIfOpen();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatPage(
            currentUid: widget.uid,
            peer: peer,
            chatRepository: _chatRepository,
            presenceRepository: _presenceRepository,
            friendsRepository: _friendsRepository,
            profileRepository: _repository,
            nowProvider: widget.nowProvider,
          ),
        ),
      ),
    );
  }

  void _openSettings() {
    _closeDrawerIfOpen();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileSettingsPage(
          uid: widget.uid,
          email: widget.email,
          onSignOut: _signOut,
          profileRepository: _repository,
          friendsRepository: _friendsRepository,
          settingsStore: _settingsStore,
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    _closeDrawerIfOpen();
    _cancelTypingSubscriptions();
    _optimisticallyHiddenPeerUids.clear();
    final callController = CallScope.maybeOf(context);
    final voiceController = VoiceRoomScope.maybeOf(context);
    // Clear local caches before any best-effort presence/network cleanup so
    // a slow or failed remote write can never block sign-out state.
    _friendsRepository.clearCache();
    FriendsRepository.clearSharedCache();
    _chatRepository.clearCache();
    ChatRepository.clearSharedCache();
    _serverRepository.clearCache();
    ServerRepository.clearSharedCache();
    unawaited(_presenceHeartbeat.stopAndGoOffline());
    if (callController != null) {
      unawaited(callController.unbindUser());
    }
    if (voiceController != null) {
      unawaited(voiceController.unbindUser());
    }
    await widget.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    final visibleThreads = _visibleThreads;
    final sidePanel = _NavigationPanel(
      profile: _profile,
      servers: _servers,
      serversLoading: _serversLoading,
      serversError: _serversError,
      onRetryServersPressed: _retryServers,
      isLoading: _profileLoading,
      hasError: _profileHasError,
      version: _appVersion,
      isDocked: isTablet,
      onChatsPressed: _closeDrawerIfOpen,
      onAddFriendPressed: () => unawaited(_openFriends()),
      onCreateServerPressed: () => unawaited(_openCreateServer()),
      onJoinServerPressed: () => unawaited(_openJoinServer()),
      onOpenServerPressed: _openServerWorkspace,
      onEditProfilePressed: _openProfileEdit,
      onSignOutPressed: _signOut,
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
                width: 304,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(
                    right: Radius.circular(28),
                  ),
                ),
                child: sidePanel,
              ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(child: _HomeAmbientBackground()),
            if (isTablet)
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 292, child: sidePanel),
                  Expanded(
                    child: _HomeWorkspace(
                      currentUid: widget.uid,
                      showMenuButton: false,
                      notificationCount: _incomingRequestCount,
                      threads: visibleThreads,
                      threadsLoading: _threadsLoading,
                      threadsError: _threadsError,
                      isPeerTyping: _isPeerTyping,
                      presenceRepository: _presenceRepository,
                      nowProvider: widget.nowProvider,
                      onMenuPressed: () {},
                      onNewChatPressed: _openNewChatPicker,
                      onNotificationsPressed: () =>
                          unawaited(_openNotifications()),
                      onAddFriendPressed: () => unawaited(_openFriends()),
                      onCreateServerPressed: () => unawaited(_openCreateServer()),
                      onSettingsPressed: _openSettings,
                      onOpenThread: (preview) => _openChatWithPeer(preview.peer),
                      onConfirmSwipeHideThread: _showHideThreadDialog,
                      onHideThreadDismissed: (preview) =>
                          unawaited(_performHideThread(preview)),
                      onLongPressHideThread: (preview) =>
                          unawaited(_confirmAndHideThread(preview)),
                      onRefreshThreads: _refreshThreads,
                    ),
                  ),
                ],
              )
            else
              _HomeWorkspace(
                currentUid: widget.uid,
                showMenuButton: true,
                notificationCount: _incomingRequestCount,
                threads: visibleThreads,
                threadsLoading: _threadsLoading,
                threadsError: _threadsError,
                isPeerTyping: _isPeerTyping,
                presenceRepository: _presenceRepository,
                nowProvider: widget.nowProvider,
                onMenuPressed: () => _scaffoldKey.currentState?.openDrawer(),
                onNewChatPressed: _openNewChatPicker,
                onNotificationsPressed: () => unawaited(_openNotifications()),
                onAddFriendPressed: () => unawaited(_openFriends()),
                onCreateServerPressed: () => unawaited(_openCreateServer()),
                onSettingsPressed: _openSettings,
                onOpenThread: (preview) => _openChatWithPeer(preview.peer),
                onConfirmSwipeHideThread: _showHideThreadDialog,
                onHideThreadDismissed: (preview) =>
                    unawaited(_performHideThread(preview)),
                onLongPressHideThread: (preview) =>
                    unawaited(_confirmAndHideThread(preview)),
                onRefreshThreads: _refreshThreads,
              ),
          ],
        ),
      ),
    );
  }
}

class _HomeAmbientBackground extends StatelessWidget {
  const _HomeAmbientBackground();

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: const [
      ColoredBox(color: Color(0xFF070916)),
      Positioned(
        top: -210,
        right: -170,
        child: _AmbientGlow(color: Color(0xFF7B217D), opacity: .72, size: 520),
      ),
      Positioned(
        top: -110,
        right: -120,
        child: _AmbientGlow(color: Color(0xFFD63BB5), opacity: .28, size: 360),
      ),
      Positioned(
        bottom: -230,
        left: -190,
        child: _AmbientGlow(color: Color(0xFF0B6F84), opacity: .68, size: 540),
      ),
      Positioned(
        bottom: -140,
        left: -120,
        child: _AmbientGlow(color: PremiumTheme.cyan, opacity: .16, size: 340),
      ),
    ],
  );
}

class _DrawerAmbientSurface extends StatelessWidget {
  const _DrawerAmbientSurface({required this.child, required this.isDocked});

  final Widget child;
  final bool isDocked;

  static const _drawerRadius = BorderRadius.horizontal(
    right: Radius.circular(28),
  );
  static const _edgeColor = Color(0x1EFFFFFF);

  @override
  Widget build(BuildContext context) {
    final radius = isDocked ? BorderRadius.zero : _drawerRadius;
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: radius,
        child: DecoratedBox(
          decoration: isDocked
              ? const BoxDecoration(
                  color: Color(0xEE0B0E1D),
                  border: Border(right: BorderSide(color: _edgeColor)),
                )
              : BoxDecoration(
                  color: const Color(0xEE0B0E1D),
                  borderRadius: radius,
                  border: Border.all(color: _edgeColor),
                ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const RepaintBoundary(child: _DrawerGlows()),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerGlows extends StatelessWidget {
  const _DrawerGlows();

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: const [
      Positioned(
        top: -20,
        right: 40,
        child: _AmbientGlow(color: Color(0xFFC23AA6), opacity: .16, size: 220),
      ),
      Positioned(
        top: 10,
        left: 90,
        child: _AmbientGlow(color: PremiumTheme.cyan, opacity: .10, size: 200),
      ),
      Positioned(
        bottom: -150,
        left: -120,
        child: _AmbientGlow(color: Color(0xFF0A7D8F), opacity: .50, size: 400),
      ),
    ],
  );
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({
    required this.color,
    required this.opacity,
    required this.size,
  });

  final Color color;
  final double opacity;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: opacity * .40),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .46, 1],
        ),
      ),
    ),
  );
}

class _HomeWorkspace extends StatelessWidget {
  const _HomeWorkspace({
    required this.currentUid,
    required this.showMenuButton,
    required this.notificationCount,
    required this.threads,
    required this.threadsLoading,
    required this.threadsError,
    required this.isPeerTyping,
    required this.presenceRepository,
    required this.onMenuPressed,
    required this.onNewChatPressed,
    required this.onNotificationsPressed,
    required this.onAddFriendPressed,
    required this.onCreateServerPressed,
    required this.onSettingsPressed,
    required this.onOpenThread,
    required this.onConfirmSwipeHideThread,
    required this.onHideThreadDismissed,
    required this.onLongPressHideThread,
    required this.onRefreshThreads,
    this.nowProvider,
  });

  final String currentUid;
  final bool showMenuButton;
  final int notificationCount;
  final List<ChatThreadPreview> threads;
  final bool threadsLoading;
  final String? threadsError;
  final bool Function(String peerUid) isPeerTyping;
  final PresenceDataSource presenceRepository;
  final VoidCallback onMenuPressed;
  final VoidCallback onNewChatPressed;
  final VoidCallback onNotificationsPressed;
  final VoidCallback onAddFriendPressed;
  final VoidCallback onCreateServerPressed;
  final VoidCallback onSettingsPressed;
  final ValueChanged<ChatThreadPreview> onOpenThread;
  final Future<bool> Function(ChatThreadPreview preview)
      onConfirmSwipeHideThread;
  final ValueChanged<ChatThreadPreview> onHideThreadDismissed;
  final ValueChanged<ChatThreadPreview> onLongPressHideThread;
  final Future<void> Function() onRefreshThreads;
  final DateTime Function()? nowProvider;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                height: 48,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 460;
                    final buttonSize = compact ? 35.0 : 44.0;
                    final menuSize = compact ? 36.0 : 44.0;
                    final iconSize = compact ? 18.5 : 21.0;
                    final gap = compact ? 4.0 : 8.0;

                    final rightActions = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _HomeCircleButton(
                          key: const Key('home-new-chat-button'),
                          tooltip: 'Yeni sohbet',
                          icon: Icons.maps_ugc_outlined,
                          size: buttonSize,
                          iconSize: iconSize,
                          tintedTopRight: true,
                          onPressed: onNewChatPressed,
                        ),
                        SizedBox(width: gap),
                        _NotificationBellButton(
                          key: const Key('home-notifications-button'),
                          count: notificationCount,
                          size: buttonSize,
                          iconSize: iconSize,
                          onPressed: onNotificationsPressed,
                        ),
                        SizedBox(width: gap),
                        _HomeCircleButton(
                          key: const Key('home-add-friend-button'),
                          tooltip: 'Arkadaş ekle',
                          icon: Icons.person_add_alt_1_outlined,
                          size: buttonSize,
                          iconSize: iconSize,
                          tintedTopRight: true,
                          onPressed: onAddFriendPressed,
                        ),
                        SizedBox(width: gap),
                        _HomeCircleButton(
                          key: const Key('home-create-server-button'),
                          tooltip: 'Sunucu oluştur',
                          icon: Icons.library_add_outlined,
                          size: buttonSize,
                          iconSize: iconSize,
                          tintedTopRight: true,
                          onPressed: onCreateServerPressed,
                        ),
                      ],
                    );

                    if (compact) {
                      return Row(
                        children: [
                          if (showMenuButton) ...[
                            _HomeCircleButton(
                              key: const Key('home-menu-button'),
                              tooltip: 'Menüyü aç',
                              icon: Icons.menu_rounded,
                              size: menuSize,
                              iconSize: 20,
                              onPressed: onMenuPressed,
                            ),
                            const SizedBox(width: 6),
                          ],
                          const Expanded(
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: _EnanoWordmark(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          rightActions,
                        ],
                      );
                    }

                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        const _EnanoWordmark(),
                        if (showMenuButton)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _HomeCircleButton(
                              key: const Key('home-menu-button'),
                              tooltip: 'Menüyü aç',
                              icon: Icons.menu_rounded,
                              size: menuSize,
                              onPressed: onMenuPressed,
                            ),
                          ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: rightActions,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            Expanded(
              child: _DirectChatsBody(
                currentUid: currentUid,
                threads: threads,
                isLoading: threadsLoading,
                errorMessage: threadsError,
                isPeerTyping: isPeerTyping,
                presenceRepository: presenceRepository,
                nowProvider: nowProvider,
                onOpenThread: onOpenThread,
                onConfirmSwipeHideThread: onConfirmSwipeHideThread,
                onHideThreadDismissed: onHideThreadDismissed,
                onLongPressHideThread: onLongPressHideThread,
                onStartNewChat: onNewChatPressed,
                onRefresh: onRefreshThreads,
              ),
            ),
          ],
        ),
        Positioned(
          right: 18,
          bottom: 18,
          child: _HomeCircleButton(
            key: const Key('home-settings-button'),
            tooltip: 'Ayarlar',
            icon: Icons.settings_outlined,
            size: 50,
            onPressed: onSettingsPressed,
          ),
        ),
      ],
    ),
  );
}

class _DirectChatsBody extends StatelessWidget {
  const _DirectChatsBody({
    required this.currentUid,
    required this.threads,
    required this.isLoading,
    required this.errorMessage,
    required this.isPeerTyping,
    required this.presenceRepository,
    required this.onOpenThread,
    required this.onConfirmSwipeHideThread,
    required this.onHideThreadDismissed,
    required this.onLongPressHideThread,
    required this.onStartNewChat,
    required this.onRefresh,
    this.nowProvider,
  });

  final String currentUid;
  final List<ChatThreadPreview> threads;
  final bool isLoading;
  final String? errorMessage;
  final bool Function(String peerUid) isPeerTyping;
  final PresenceDataSource presenceRepository;
  final ValueChanged<ChatThreadPreview> onOpenThread;
  final Future<bool> Function(ChatThreadPreview preview)
      onConfirmSwipeHideThread;
  final ValueChanged<ChatThreadPreview> onHideThreadDismissed;
  final ValueChanged<ChatThreadPreview> onLongPressHideThread;
  final VoidCallback onStartNewChat;
  final Future<void> Function() onRefresh;
  final DateTime Function()? nowProvider;

  @override
  Widget build(BuildContext context) {
    if (isLoading && threads.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (errorMessage != null && threads.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 88),
          children: [
            PremiumGlassPanel(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 38,
                    color: Color(0xFFFF718A),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    errorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFE6E9F8)),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton(
                    onPressed: () => unawaited(onRefresh()),
                    child: const Text('Tekrar dene'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (threads.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 96, 24, 96),
          children: [
            PremiumGlassPanel(
              key: const Key('home-chats-empty-state'),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 42,
                    color: PremiumTheme.mutedText.withValues(alpha: .72),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Henüz sohbet yok',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFFF4F5FF),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Arkadaşlarınızdan biriyle birebir sohbet başlatın.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: PremiumTheme.mutedText,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 16),
                  EnanoPressable(
                    child: OutlinedButton.icon(
                      key: const Key('home-start-chat-button'),
                      onPressed: onStartNewChat,
                      icon: const Icon(Icons.maps_ugc_outlined, size: 18),
                      label: const Text('Yeni sohbet başlat'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: PremiumTheme.cyan,
      backgroundColor: PremiumTheme.panel,
      onRefresh: onRefresh,
      child: ListView.builder(
        key: const Key('home-chats-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 84),
        itemCount: threads.length,
        itemBuilder: (context, index) {
          final preview = threads[index];
          return Padding(
            key: ValueKey<String>('thread-boundary-${preview.peerUid}'),
            padding: const EdgeInsets.only(bottom: 8),
            child: RepaintBoundary(
              child: Dismissible(
                key: ValueKey<String>('dismiss-thread-${preview.peerUid}'),
                direction: DismissDirection.endToStart,
                confirmDismiss: (_) => onConfirmSwipeHideThread(preview),
                onDismissed: (_) => onHideThreadDismissed(preview),
                background: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF881337),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0x66FF4F7A)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  alignment: Alignment.centerRight,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Benden sil',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                child: _DirectThreadTile(
                  currentUid: currentUid,
                  preview: preview,
                  isPeerTyping: isPeerTyping(preview.peerUid),
                  presenceRepository: presenceRepository,
                  nowProvider: nowProvider,
                  onTap: () => onOpenThread(preview),
                  onLongPress: () => onLongPressHideThread(preview),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DirectThreadTile extends StatefulWidget {
  const _DirectThreadTile({
    required this.currentUid,
    required this.preview,
    required this.presenceRepository,
    required this.onTap,
    required this.onLongPress,
    this.isPeerTyping = false,
    this.nowProvider,
  });

  final String currentUid;
  final ChatThreadPreview preview;
  final PresenceDataSource presenceRepository;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool isPeerTyping;
  final DateTime Function()? nowProvider;

  @override
  State<_DirectThreadTile> createState() => _DirectThreadTileState();
}

class _DirectThreadTileState extends State<_DirectThreadTile> {
  late Stream<PresenceRecord?> _presenceStream;

  @override
  void initState() {
    super.initState();
    _presenceStream = widget.presenceRepository.watchPresence(
      widget.preview.peer.uid,
    );
  }

  @override
  void didUpdateWidget(covariant _DirectThreadTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.preview.peer.uid != widget.preview.peer.uid ||
        oldWidget.presenceRepository != widget.presenceRepository) {
      _presenceStream = widget.presenceRepository.watchPresence(
        widget.preview.peer.uid,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final peer = widget.preview.peer;
    final thread = widget.preview.thread;
    final displayName = peer.displayName.trim().isNotEmpty
        ? peer.displayName.trim()
        : (peer.username?.trim().isNotEmpty == true
              ? '@${peer.username!.trim()}'
              : 'Kullanıcı');
    final previewText = thread.lastMessageText?.trim() ?? '';
    final subtitleText = previewText.isNotEmpty
        ? (thread.lastMessageSenderUid == widget.currentUid
              ? 'Siz: $previewText'
              : previewText)
        : 'Sohbeti aç';
    final hasUnread = thread.hasUnreadFor(widget.currentUid);
    final timeLabel = ChatFormatting.formatThreadTimestamp(
      thread.lastMessageAt ?? thread.updatedAt,
      now: widget.nowProvider?.call(),
    );

    return StreamBuilder<PresenceRecord?>(
      stream: _presenceStream,
      builder: (context, snapshot) => Material(
        color: hasUnread
            ? const Color(0x1C55E6E0)
            : const Color(0x14171A35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: hasUnread
                ? const Color(0x4555E6E0)
                : const Color(0x20FFFFFF),
          ),
        ),
        child: InkWell(
          key: Key('chat-thread-${peer.uid}'),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                OnlineAvatarBadge(
                  profile: peer,
                  presence: snapshot.data,
                  size: 48,
                  now: widget.nowProvider?.call(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFF4F5FF),
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (timeLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(
                              timeLabel,
                              style: TextStyle(
                                color: hasUnread
                                    ? PremiumTheme.cyan
                                    : PremiumTheme.mutedText,
                                fontSize: 11.5,
                                fontWeight: hasUnread
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: widget.isPeerTyping
                                ? Text(
                                    'yazıyor...',
                                    key: Key('home-thread-typing-${peer.uid}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: PremiumTheme.cyan,
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                : Text(
                                    subtitleText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: hasUnread
                                          ? const Color(0xFFE6E9F8)
                                          : PremiumTheme.mutedText,
                                      fontSize: 13,
                                      fontWeight: hasUnread
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                          ),
                          if (hasUnread) ...[
                            const SizedBox(width: 8),
                            Container(
                              key: Key('chat-unread-badge-${peer.uid}'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: PremiumTheme.cyan,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Yeni',
                                style: TextStyle(
                                  color: PremiumTheme.midnight,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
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

class _NotificationBellButton extends StatelessWidget {
  const _NotificationBellButton({
    required this.count,
    required this.size,
    required this.onPressed,
    this.iconSize = 21,
    super.key,
  });

  final int count;
  final double size;
  final double iconSize;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final badgeLabel = count > 99 ? '99+' : '$count';

    return Stack(
      clipBehavior: Clip.none,
      children: [
        _HomeCircleButton(
          tooltip: 'Bildirimler',
          icon: Icons.notifications_outlined,
          size: size,
          iconSize: iconSize,
          tintedTopRight: true,
          onPressed: onPressed,
        ),
        Positioned(
          right: -2,
          top: -2,
          child: IgnorePointer(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: count > 0
                  ? Container(
                      key: const Key('home-notifications-badge'),
                      constraints: const BoxConstraints(
                        minWidth: 18,
                        minHeight: 18,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: PremiumTheme.pink,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: PremiumTheme.midnight,
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        badgeLabel,
                        key: ValueKey<String>(badgeLabel),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

class _EnanoWordmark extends StatelessWidget {
  const _EnanoWordmark();

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: PremiumTheme.accentGradient.createShader,
      child: const Text(
        'ENANO',
        maxLines: 1,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.6,
        ),
      ),
    ),
  );
}

class _HomeCircleButton extends StatelessWidget {
  const _HomeCircleButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.size = 48,
    this.iconSize = 22,
    this.tintedTopRight = false,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;
  final bool tintedTopRight;

  @override
  Widget build(BuildContext context) {
    final fillColor = tintedTopRight
        ? const Color(0x3D5E3C70)
        : const Color(0x281B233C);
    final borderColor = tintedTopRight
        ? const Color(0x45FFFFFF)
        : const Color(0x32FFFFFF);

    return EnanoPressable(
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: fillColor,
          shape: CircleBorder(side: BorderSide(color: borderColor, width: 1.1)),
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: SizedBox.square(
              dimension: size,
              child: Icon(icon, size: iconSize, color: PremiumTheme.cyan),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationPanel extends StatelessWidget {
  const _NavigationPanel({
    required this.profile,
    required this.servers,
    required this.serversLoading,
    required this.serversError,
    required this.onRetryServersPressed,
    required this.isLoading,
    required this.hasError,
    required this.version,
    required this.isDocked,
    required this.onChatsPressed,
    required this.onAddFriendPressed,
    required this.onCreateServerPressed,
    required this.onJoinServerPressed,
    required this.onOpenServerPressed,
    required this.onEditProfilePressed,
    required this.onSignOutPressed,
  });

  final ProfileRecord? profile;
  final List<ServerRecord> servers;
  final bool serversLoading;
  final String? serversError;
  final VoidCallback onRetryServersPressed;
  final bool isLoading;
  final bool hasError;
  final String version;
  final bool isDocked;
  final VoidCallback onChatsPressed;
  final VoidCallback onAddFriendPressed;
  final VoidCallback onCreateServerPressed;
  final VoidCallback onJoinServerPressed;
  final ValueChanged<ServerRecord> onOpenServerPressed;
  final VoidCallback onEditProfilePressed;
  final VoidCallback onSignOutPressed;

  @override
  Widget build(BuildContext context) => _DrawerAmbientSurface(
    isDocked: isDocked,
    child: SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _PanelHeading('GEZİNTİ'),
                  const SizedBox(height: 12),
                  _ChatsNavButton(
                    key: const Key('drawer-chats-button'),
                    onPressed: onChatsPressed,
                  ),
                  const SizedBox(height: 24),
                  const _PanelHeading('SUNUCULAR VE GRUPLAR'),
                  const SizedBox(height: 10),
                  if (serversError != null && servers.isEmpty)
                    Expanded(
                      child: _ServersErrorState(
                        message: serversError!,
                        onRetry: onRetryServersPressed,
                      ),
                    )
                  else if (serversLoading && servers.isEmpty)
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: SizedBox.square(
                            dimension: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          ),
                        ),
                      ),
                    )
                  else if (servers.isEmpty)
                    const Expanded(child: _EmptyServersState())
                  else
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (serversError != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _ServersErrorState(
                                message: serversError!,
                                compact: true,
                                onRetry: onRetryServersPressed,
                              ),
                            ),
                          for (final server in servers)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: const Color(0xA6191E36),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: const BorderSide(
                                    color: Color(0x28FFFFFF),
                                  ),
                                ),
                                child: InkWell(
                                  key: Key('drawer-server-${server.id}'),
                                  onTap: () => onOpenServerPressed(server),
                                  borderRadius: BorderRadius.circular(14),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 9,
                                    ),
                                    child: Row(
                                      children: [
                                        ServerIconBadge(
                                          iconKey: server.iconKey,
                                          colorKey: server.colorKey,
                                          size: 36,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                server.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: Color(0xFFF4F5FF),
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                '${server.memberCount} üye',
                                                style: const TextStyle(
                                                  color: PremiumTheme.mutedText,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: PremiumTheme.mutedText,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  _DrawerActionButton(
                    key: const Key('drawer-join-server-button'),
                    icon: Icons.link_rounded,
                    iconColor: PremiumTheme.cyan,
                    label: 'Davet Kodu ile Katıl',
                    onPressed: onJoinServerPressed,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _DrawerActionButton(
                          key: const Key('drawer-add-friend-button'),
                          icon: Icons.person_add_alt_1_outlined,
                          iconColor: PremiumTheme.cyan,
                          label: 'Arkadaş ekle',
                          onPressed: onAddFriendPressed,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _DrawerActionButton(
                          key: const Key('drawer-create-server-button'),
                          icon: Icons.add_box_outlined,
                          iconColor: PremiumTheme.pink,
                          label: 'Sunucu oluştur',
                          onPressed: onCreateServerPressed,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: Colors.white.withValues(alpha: .10),
                  ),
                  const SizedBox(height: 22),
                  const _PanelHeading('PROFİL'),
                  const SizedBox(height: 14),
                  _ProfileIdentityTile(
                    key: const Key('drawer-profile-tile'),
                    profile: profile,
                    isLoading: isLoading,
                    hasError: hasError,
                    onTap: onEditProfilePressed,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _EditProfileButton(
                          key: const Key('drawer-edit-profile-button'),
                          onPressed: onEditProfilePressed,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _SignOutSquareButton(
                        key: const Key('drawer-sign-out-button'),
                        onPressed: onSignOutPressed,
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Sürüm $version',
                    key: const Key('drawer-version-text'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: PremiumTheme.mutedText.withValues(alpha: .85),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ChatsNavButton extends StatelessWidget {
  const _ChatsNavButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2055E6E0),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: const Color(0xA620253A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0x36FFFFFF), width: 1.1),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 21,
                  color: PremiumTheme.cyan,
                ),
                SizedBox(width: 12),
                Flexible(
                  child: Text(
                    'Sohbetler',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Color(0xFFF4F5FF),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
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

class _EmptyServersState extends StatelessWidget {
  const _EmptyServersState();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.groups_outlined,
            size: 46,
            color: PremiumTheme.mutedText.withValues(alpha: .55),
          ),
          const SizedBox(height: 12),
          Text(
            'Henüz sunucu veya grup yok',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: PremiumTheme.mutedText.withValues(alpha: .85),
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ServersErrorState extends StatelessWidget {
  const _ServersErrorState({
    required this.message,
    required this.onRetry,
    this.compact = false,
  });

  final String message;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      vertical: compact ? 6 : 18,
      horizontal: compact ? 0 : 8,
    ),
    child: Center(
      child: DecoratedBox(
        key: const Key('drawer-servers-error'),
        decoration: BoxDecoration(
          color: const Color(0x385A162D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x66FF718A)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 22,
                color: Color(0xFFFF718A),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFE4EA),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('drawer-servers-retry-button'),
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: PremiumTheme.cyan,
                  side: const BorderSide(color: Color(0x6655E6E0)),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DrawerActionButton extends StatelessWidget {
  const _DrawerActionButton({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Material(
      color: const Color(0x16FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0x28FFFFFF)),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: iconColor),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 11.5,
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

class _ProfileIdentityTile extends StatelessWidget {
  const _ProfileIdentityTile({
    required this.profile,
    required this.isLoading,
    required this.hasError,
    required this.onTap,
    super.key,
  });

  final ProfileRecord? profile;
  final bool isLoading;
  final bool hasError;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final displayName = profile?.displayName.trim() ?? '';
    final username = profile?.username?.trim() ?? '';
    final title = hasError
        ? 'Profil yüklenemedi'
        : (displayName.isEmpty ? 'Profilini oluştur' : displayName);
    final subtitle = hasError
        ? 'Tekrar denemek için dokunun'
        : (isLoading && profile == null
              ? 'Yükleniyor…'
              : (username.isEmpty ? 'Kullanıcı adı ekle' : '@$username'));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            ProfileAvatar(
              key: const Key('drawer-profile-avatar'),
              character:
                  profile?.avatarCharacter ??
                  ProfileAvatarCatalog.defaultCharacter,
              background:
                  profile?.avatarBackground ??
                  ProfileAvatarCatalog.defaultBackground,
              pattern:
                  profile?.avatarPattern ?? ProfileAvatarCatalog.defaultPattern,
              badge: profile?.profileBadge ?? ProfileAvatarCatalog.defaultBadge,
              photoUrl: profile?.photoUrl,
              size: 46,
              circular: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: const Color(0xFFF4F5FF),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: PremiumTheme.mutedText,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProfileButton extends StatelessWidget {
  const _EditProfileButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Material(
      color: const Color(0x16FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0x2CFFFFFF)),
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: const SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.edit_outlined, size: 17, color: PremiumTheme.mutedText),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Profili düzenle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Color(0xFFF4F5FF),
                    fontSize: 13.5,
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

class _SignOutSquareButton extends StatelessWidget {
  const _SignOutSquareButton({required this.onPressed, super.key});

  final VoidCallback onPressed;

  static const _dangerColor = Color(0xFFFF4F7A);

  @override
  Widget build(BuildContext context) => EnanoPressable(
    child: Tooltip(
      message: 'Çıkış yap',
      child: Material(
        color: const Color(0x1AFF4F7A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0x45FF4F7A)),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: const SizedBox.square(
            dimension: 46,
            child: Icon(Icons.logout_rounded, size: 20, color: _dangerColor),
          ),
        ),
      ),
    ),
  );
}

class _PanelHeading extends StatelessWidget {
  const _PanelHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: PremiumTheme.mutedText,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    ),
  );
}
