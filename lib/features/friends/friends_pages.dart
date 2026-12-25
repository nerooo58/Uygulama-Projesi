import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/premium_theme.dart';
import '../chat/chat_model.dart';
import '../chat/chat_page.dart';
import '../chat/presence_model.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../profile/report_user_sheet.dart';
import '../profile/user_profile_page.dart';
import 'friends_model.dart';
import 'friends_repository.dart';

enum _LocalFriendAction {
  sent,
  accepted,
  declined,
  cancelled,
  removed,
  blocked,
  unblocked,
}

class _FriendSearchViewState {
  const _FriendSearchViewState({
    this.result,
    this.hasSearched = false,
    this.isSearching = false,
    this.error,
  });

  final FriendPerson? result;
  final bool hasSearched;
  final bool isSearching;
  final String? error;
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    required this.uid,
    this.repository,
    this.chatRepository,
    this.presenceRepository,
    this.reportRepository,
    this.profileRepository,
    this.nowProvider,
    this.onIncomingCountChanged,
    super.key,
  });

  final String uid;
  final FriendsDataSource? repository;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final ReportDataSource? reportRepository;
  final ProfileDataSource? profileRepository;
  final DateTime Function()? nowProvider;
  final ValueChanged<int>? onIncomingCountChanged;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final FriendsDataSource _repository;
  List<FriendPerson> _incoming = const <FriendPerson>[];
  bool _isLoading = true;
  String? _errorMessage;
  final Set<String> _inFlightUids = <String>{};

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? FriendsRepository();
    unawaited(_load());
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _repository.loadOverview(
        widget.uid,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _incoming = snapshot.incoming;
        _isLoading = false;
      });
      widget.onIncomingCountChanged?.call(snapshot.incoming.length);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.diagnosticMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _formatFriendsError(
          'Bildirimler yüklenemedi. Tekrar deneyin.',
          error,
        );
      });
    }
  }

  Future<void> _respond({
    required FriendPerson person,
    required bool accept,
  }) async {
    if (_inFlightUids.contains(person.uid)) return;
    setState(() => _inFlightUids.add(person.uid));
    try {
      if (accept) {
        await _repository.acceptRequest(
          currentUid: widget.uid,
          targetUid: person.uid,
        );
      } else {
        await _repository.declineRequest(
          currentUid: widget.uid,
          targetUid: person.uid,
        );
      }
      if (!mounted) return;
      final nextIncoming = _incoming
          .where((item) => item.uid != person.uid)
          .toList(growable: false);
      setState(() {
        _incoming = nextIncoming;
      });
      widget.onIncomingCountChanged?.call(nextIncoming.length);
      _showNotice(
        context,
        accept
            ? 'Arkadaşlık isteği kabul edildi.'
            : 'Arkadaşlık isteği reddedildi.',
      );
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      _showNotice(context, error.diagnosticMessage, isError: true);
    } catch (error) {
      if (!mounted) return;
      _showNotice(
        context,
        _formatFriendsError(
          'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
          error,
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _inFlightUids.remove(person.uid));
      }
    }
  }

  void _openUserProfile(FriendPerson person) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(
          currentUid: widget.uid,
          profile: person.profile,
          initialState: person.state,
          initialRelationship: person.relationship,
          friendsRepository: _repository,
          chatRepository: widget.chatRepository,
          presenceRepository: widget.presenceRepository,
          reportRepository: widget.reportRepository,
          profileRepository: widget.profileRepository,
          nowProvider: widget.nowProvider,
          onRelationshipChanged: (nextState, _) {
            if (!mounted) return;
            if (nextState != FriendRelationshipState.incomingPending) {
              final nextIncoming = _incoming
                  .where((item) => item.uid != person.uid)
                  .toList(growable: false);
              setState(() => _incoming = nextIncoming);
              widget.onIncomingCountChanged?.call(nextIncoming.length);
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: PremiumTheme.darkTheme,
    child: Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Bildirimler')),
      body: PremiumBackground(
        child: SafeArea(
          child: RefreshIndicator(
            color: PremiumTheme.cyan,
            backgroundColor: PremiumTheme.panel,
            onRefresh: () => _load(forceRefresh: true),
            child: _buildBody(),
          ),
        ),
      ),
    ),
  );

  Widget _buildBody() {
    if (_isLoading && _incoming.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 160),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (_errorMessage != null && _incoming.isEmpty) {
      return _CenteredScrollState(
        icon: Icons.error_outline_rounded,
        title: 'Bir sorun oluştu',
        subtitle: _errorMessage!,
        actionLabel: 'Tekrar dene',
        onAction: () => _load(forceRefresh: true),
      );
    }

    if (_incoming.isEmpty) {
      return const _CenteredScrollState(
        key: Key('notifications-empty-state'),
        icon: Icons.notifications_none_rounded,
        title: 'Yeni bildirim yok',
        subtitle: 'Bekleyen arkadaşlık isteğiniz bulunmuyor.',
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _incoming.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final person = _incoming[index];
        final isBusy = _inFlightUids.contains(person.uid);
        return RepaintBoundary(
          key: ValueKey<String>('notification-boundary-${person.uid}'),
          child: _PersonCard(
            key: Key('notification-item-${person.uid}'),
            profile: person.profile,
            subtitleLabel: 'Size arkadaşlık isteği gönderdi',
            onProfileTap: () => _openUserProfile(person),
            trailing: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                _CompactActionButton(
                  key: Key('notification-accept-${person.uid}'),
                  label: 'Kabul Et',
                  primary: true,
                  loading: isBusy,
                  onPressed: isBusy
                      ? null
                      : () => _respond(person: person, accept: true),
                ),
                _CompactActionButton(
                  key: Key('notification-decline-${person.uid}'),
                  label: 'Reddet',
                  onPressed: isBusy
                      ? null
                      : () => _respond(person: person, accept: false),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class FriendsPage extends StatefulWidget {
  const FriendsPage({
    required this.uid,
    this.repository,
    this.chatRepository,
    this.presenceRepository,
    this.reportRepository,
    this.profileRepository,
    this.nowProvider,
    this.initialTabIndex = 0,
    this.onIncomingCountChanged,
    super.key,
  });

  final String uid;
  final FriendsDataSource? repository;
  final ChatDataSource? chatRepository;
  final PresenceDataSource? presenceRepository;
  final ReportDataSource? reportRepository;
  final ProfileDataSource? profileRepository;
  final DateTime Function()? nowProvider;
  final int initialTabIndex;
  final ValueChanged<int>? onIncomingCountChanged;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage>
    with SingleTickerProviderStateMixin {
  late final FriendsDataSource _repository;
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<_FriendSearchViewState> _searchState =
      ValueNotifier<_FriendSearchViewState>(const _FriendSearchViewState());

  FriendsSnapshot _snapshot = const FriendsSnapshot();
  bool _isLoading = true;
  String? _errorMessage;

  final Set<String> _inFlightUids = <String>{};
  bool _showBlockedSection = false;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? FriendsRepository();
    final safeIndex = widget.initialTabIndex.clamp(0, 2);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: safeIndex,
    );
    unawaited(_loadOverview());
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _searchState.dispose();
    super.dispose();
  }

  Future<void> _loadOverview({bool forceRefresh = false}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _repository.loadOverview(
        widget.uid,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      final currentResult = _searchState.value.result;
      setState(() {
        _snapshot = snapshot;
        _isLoading = false;
      });
      if (currentResult != null) {
        _searchState.value = _FriendSearchViewState(
          result: _syncSearchResultState(currentResult, snapshot),
          hasSearched: _searchState.value.hasSearched,
          isSearching: _searchState.value.isSearching,
          error: _searchState.value.error,
        );
      }
      widget.onIncomingCountChanged?.call(snapshot.incoming.length);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.diagnosticMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _formatFriendsError(
          'Arkadaş listesi yüklenemedi. Tekrar deneyin.',
          error,
        );
      });
    }
  }

  FriendPerson _syncSearchResultState(
    FriendPerson current,
    FriendsSnapshot snapshot,
  ) {
    final targetUid = current.uid;
    if (targetUid == widget.uid) {
      return current.copyWith(state: FriendRelationshipState.self);
    }
    for (final blocked in snapshot.blocked) {
      if (blocked.uid == targetUid) {
        return current.copyWith(
          state: FriendRelationshipState.blockedByMe,
          clearRelationship: true,
        );
      }
    }
    for (final friend in snapshot.friends) {
      if (friend.uid == targetUid) {
        return current.copyWith(
          state: FriendRelationshipState.friends,
          relationship: friend.relationship,
        );
      }
    }
    for (final outgoing in snapshot.outgoing) {
      if (outgoing.uid == targetUid) {
        return current.copyWith(
          state: FriendRelationshipState.outgoingPending,
          relationship: outgoing.relationship,
        );
      }
    }
    for (final incoming in snapshot.incoming) {
      if (incoming.uid == targetUid) {
        return current.copyWith(
          state: FriendRelationshipState.incomingPending,
          relationship: incoming.relationship,
        );
      }
    }
    return current.copyWith(
      state: FriendRelationshipState.none,
      clearRelationship: true,
    );
  }

  Future<void> _runSearch() async {
    final normalized = FriendsRules.normalizeSearchTag(_searchController.text);
    if (_searchController.text != normalized) {
      _searchController.value = TextEditingValue(
        text: normalized,
        selection: TextSelection.collapsed(offset: normalized.length),
      );
    }

    FocusScope.of(context).unfocus();

    if (normalized.isEmpty) {
      _searchState.value = const _FriendSearchViewState(
        hasSearched: false,
        isSearching: false,
        error: 'Lütfen aramak için bir kullanıcı adı girin.',
      );
      return;
    }
    if (normalized.length < 3) {
      _searchState.value = const _FriendSearchViewState(
        hasSearched: false,
        isSearching: false,
        error: 'Kullanıcı adı en az 3 karakter olmalıdır.',
      );
      return;
    }
    if (!ProfileUsernamePolicy.isValid(normalized)) {
      _searchState.value = const _FriendSearchViewState(
        hasSearched: false,
        isSearching: false,
        error:
            'Geçerli bir kullanıcı adı girin (3-24 karakter; a-z, 0-9, nokta veya alt çizgi).',
      );
      return;
    }

    _searchState.value = const _FriendSearchViewState(
      hasSearched: true,
      isSearching: true,
    );

    try {
      final result = await _repository.searchByUsername(
        currentUid: widget.uid,
        rawTag: normalized,
      );
      if (!mounted) return;
      _searchState.value = _FriendSearchViewState(
        result: result,
        hasSearched: true,
        isSearching: false,
      );
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      _searchState.value = _FriendSearchViewState(
        hasSearched: true,
        isSearching: false,
        error: error.diagnosticMessage,
      );
    } catch (error) {
      if (!mounted) return;
      _searchState.value = _FriendSearchViewState(
        hasSearched: true,
        isSearching: false,
        error: _formatFriendsError(
          'Arama tamamlanamadı. Lütfen tekrar deneyin.',
          error,
        ),
      );
    }
  }

  void _applyLocalAction(
    FriendPerson person,
    _LocalFriendAction action, {
    FriendshipRecord? relationship,
  }) {
    final targetUid = person.uid;
    final friends = _snapshot.friends.where((p) => p.uid != targetUid).toList();
    final incoming = _snapshot.incoming.where((p) => p.uid != targetUid).toList();
    final outgoing = _snapshot.outgoing.where((p) => p.uid != targetUid).toList();
    final blocked = _snapshot.blocked.where((p) => p.uid != targetUid).toList();
    final suggestions = _snapshot.suggestions
        .where((p) => p.uid != targetUid)
        .toList();

    FriendRelationshipState nextState = FriendRelationshipState.none;
    switch (action) {
      case _LocalFriendAction.sent:
        nextState = FriendRelationshipState.outgoingPending;
        outgoing.insert(
          0,
          person.copyWith(
            state: nextState,
            relationship: relationship,
            clearRelationship: relationship == null,
          ),
        );
      case _LocalFriendAction.accepted:
        nextState = FriendRelationshipState.friends;
        friends.insert(
          0,
          person.copyWith(state: nextState, relationship: relationship),
        );
      case _LocalFriendAction.declined:
        nextState = FriendRelationshipState.none;
      case _LocalFriendAction.cancelled:
        nextState = FriendRelationshipState.none;
      case _LocalFriendAction.removed:
        nextState = FriendRelationshipState.none;
      case _LocalFriendAction.blocked:
        nextState = FriendRelationshipState.blockedByMe;
        blocked.insert(
          0,
          person.copyWith(state: nextState, clearRelationship: true),
        );
      case _LocalFriendAction.unblocked:
        nextState = FriendRelationshipState.none;
    }

    final nextSnapshot = FriendsSnapshot(
      friends: List<FriendPerson>.unmodifiable(friends),
      incoming: List<FriendPerson>.unmodifiable(incoming),
      outgoing: List<FriendPerson>.unmodifiable(outgoing),
      blocked: List<FriendPerson>.unmodifiable(blocked),
      suggestions: List<FriendPerson>.unmodifiable(suggestions),
    );

    final searchVal = _searchState.value;
    final currentResult = searchVal.result;
    setState(() {
      _snapshot = nextSnapshot;
    });
    if (currentResult != null && currentResult.uid == targetUid) {
      _searchState.value = _FriendSearchViewState(
        result: currentResult.copyWith(
          state: nextState,
          relationship: relationship,
          clearRelationship:
              relationship == null &&
              (action == _LocalFriendAction.declined ||
                  action == _LocalFriendAction.cancelled ||
                  action == _LocalFriendAction.removed ||
                  action == _LocalFriendAction.blocked ||
                  action == _LocalFriendAction.unblocked),
        ),
        hasSearched: searchVal.hasSearched,
        isSearching: searchVal.isSearching,
        error: searchVal.error,
      );
    }
    widget.onIncomingCountChanged?.call(nextSnapshot.incoming.length);
  }

  void _applyRequestConflict(
    FriendPerson person,
    FriendRequestConflictException conflict,
  ) {
    final targetUid = person.uid;
    final friends = _snapshot.friends.where((p) => p.uid != targetUid).toList();
    final incoming = _snapshot.incoming.where((p) => p.uid != targetUid).toList();
    final outgoing = _snapshot.outgoing.where((p) => p.uid != targetUid).toList();
    final blocked = _snapshot.blocked.where((p) => p.uid != targetUid).toList();
    final suggestionIndex = _snapshot.suggestions.indexWhere(
      (p) => p.uid == targetUid,
    );
    final suggestions = _snapshot.suggestions
        .where((p) => p.uid != targetUid)
        .toList();

    final updatedPerson = person.copyWith(
      state: conflict.state,
      relationship: conflict.relationship,
    );

    switch (conflict.state) {
      case FriendRelationshipState.incomingPending:
        incoming.insert(0, updatedPerson);
        if (suggestionIndex >= 0) {
          suggestions.insert(
            suggestionIndex.clamp(0, suggestions.length),
            updatedPerson,
          );
        }
      case FriendRelationshipState.outgoingPending:
        outgoing.insert(0, updatedPerson);
      case FriendRelationshipState.friends:
        friends.insert(0, updatedPerson);
      case FriendRelationshipState.blockedByMe:
        blocked.insert(0, updatedPerson);
      case FriendRelationshipState.none:
      case FriendRelationshipState.self:
      case FriendRelationshipState.blockedByOther:
        break;
    }

    final nextSnapshot = FriendsSnapshot(
      friends: List<FriendPerson>.unmodifiable(friends),
      incoming: List<FriendPerson>.unmodifiable(incoming),
      outgoing: List<FriendPerson>.unmodifiable(outgoing),
      blocked: List<FriendPerson>.unmodifiable(blocked),
      suggestions: List<FriendPerson>.unmodifiable(suggestions),
    );

    final searchVal = _searchState.value;
    final currentResult = searchVal.result;
    setState(() {
      _snapshot = nextSnapshot;
    });
    if (currentResult != null && currentResult.uid == targetUid) {
      _searchState.value = _FriendSearchViewState(
        result: currentResult.copyWith(
          state: conflict.state,
          relationship: conflict.relationship,
        ),
        hasSearched: searchVal.hasSearched,
        isSearching: searchVal.isSearching,
        error: searchVal.error,
      );
    }
    widget.onIncomingCountChanged?.call(nextSnapshot.incoming.length);
  }

  void _applyExternalRelationshipState(
    FriendPerson person,
    FriendRelationshipState nextState,
    FriendshipRecord? relationship,
  ) {
    final targetUid = person.uid;
    final friends = _snapshot.friends.where((p) => p.uid != targetUid).toList();
    final incoming = _snapshot.incoming.where((p) => p.uid != targetUid).toList();
    final outgoing = _snapshot.outgoing.where((p) => p.uid != targetUid).toList();
    final blocked = _snapshot.blocked.where((p) => p.uid != targetUid).toList();
    final suggestionIndex = _snapshot.suggestions.indexWhere(
      (p) => p.uid == targetUid,
    );
    final suggestions = _snapshot.suggestions
        .where((p) => p.uid != targetUid)
        .toList();

    final updated = person.copyWith(
      state: nextState,
      relationship: relationship,
      clearRelationship: relationship == null,
    );

    switch (nextState) {
      case FriendRelationshipState.friends:
        friends.insert(0, updated);
      case FriendRelationshipState.outgoingPending:
        outgoing.insert(0, updated);
      case FriendRelationshipState.incomingPending:
        incoming.insert(0, updated);
        if (suggestionIndex >= 0) {
          suggestions.insert(
            suggestionIndex.clamp(0, suggestions.length),
            updated,
          );
        }
      case FriendRelationshipState.blockedByMe:
        blocked.insert(0, updated);
      case FriendRelationshipState.none:
      case FriendRelationshipState.self:
      case FriendRelationshipState.blockedByOther:
        break;
    }

    final nextSnapshot = FriendsSnapshot(
      friends: List<FriendPerson>.unmodifiable(friends),
      incoming: List<FriendPerson>.unmodifiable(incoming),
      outgoing: List<FriendPerson>.unmodifiable(outgoing),
      blocked: List<FriendPerson>.unmodifiable(blocked),
      suggestions: List<FriendPerson>.unmodifiable(suggestions),
    );

    final searchVal = _searchState.value;
    final currentResult = searchVal.result;
    setState(() => _snapshot = nextSnapshot);
    if (currentResult != null && currentResult.uid == targetUid) {
      _searchState.value = _FriendSearchViewState(
        result: currentResult.copyWith(
          state: nextState,
          relationship: relationship,
          clearRelationship: relationship == null,
        ),
        hasSearched: searchVal.hasSearched,
        isSearching: searchVal.isSearching,
        error: searchVal.error,
      );
    }
    widget.onIncomingCountChanged?.call(nextSnapshot.incoming.length);
  }

  void _openUserProfile(FriendPerson person) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UserProfilePage(
          currentUid: widget.uid,
          profile: person.profile,
          initialState: person.state,
          initialRelationship: person.relationship,
          friendsRepository: _repository,
          chatRepository: widget.chatRepository,
          presenceRepository: widget.presenceRepository,
          reportRepository: widget.reportRepository,
          profileRepository: widget.profileRepository,
          nowProvider: widget.nowProvider,
          onRelationshipChanged: (nextState, relationship) {
            if (!mounted) return;
            _applyExternalRelationshipState(person, nextState, relationship);
          },
        ),
      ),
    );
  }

  Future<void> _sendRequest(FriendPerson person) async {
    if (_inFlightUids.contains(person.uid)) return;
    setState(() => _inFlightUids.add(person.uid));
    try {
      await _repository.sendRequest(
        currentUid: widget.uid,
        targetUid: person.uid,
      );
      if (!mounted) return;
      _applyLocalAction(person, _LocalFriendAction.sent);
      _showNotice(context, 'Arkadaşlık isteği gönderildi.');
    } on FriendRequestConflictException catch (conflict) {
      if (!mounted) return;
      _applyRequestConflict(person, conflict);
      _showNotice(context, conflict.message);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      _showNotice(context, error.diagnosticMessage, isError: true);
    } catch (error) {
      if (!mounted) return;
      _showNotice(
        context,
        _formatFriendsError(
          'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
          error,
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _inFlightUids.remove(person.uid));
      }
    }
  }

  Future<void> _runAction({
    required FriendPerson person,
    required Future<void> Function() action,
    required _LocalFriendAction localAction,
    required String successMessage,
  }) async {
    if (_inFlightUids.contains(person.uid)) return;
    setState(() => _inFlightUids.add(person.uid));
    try {
      await action();
      if (!mounted) return;
      _applyLocalAction(person, localAction);
      _showNotice(context, successMessage);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      _showNotice(context, error.diagnosticMessage, isError: true);
    } catch (error) {
      if (!mounted) return;
      _showNotice(
        context,
        _formatFriendsError(
          'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
          error,
        ),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _inFlightUids.remove(person.uid));
      }
    }
  }

  Future<void> _confirmRemoveFriend(FriendPerson person) async {
    if (_inFlightUids.contains(person.uid)) return;
    final name = _displayNameOrTag(person.profile);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Arkadaşı çıkar'),
        content: Text(
          '$name adlı kişiyi arkadaş listenizden çıkarmak istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            key: const Key('confirm-remove-friend-button'),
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
    await _runAction(
      person: person,
      action: () => _repository.removeFriend(
        currentUid: widget.uid,
        targetUid: person.uid,
      ),
      localAction: _LocalFriendAction.removed,
      successMessage: '$name arkadaş listenizden çıkarıldı.',
    );
  }

  Future<void> _confirmBlockUser(FriendPerson person) async {
    if (_inFlightUids.contains(person.uid)) return;
    final name = _displayNameOrTag(person.profile);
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
            key: const Key('confirm-block-user-button'),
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
    await _runAction(
      person: person,
      action: () => _repository.blockUser(
        currentUid: widget.uid,
        targetUid: person.uid,
      ),
      localAction: _LocalFriendAction.blocked,
      successMessage: '$name engellendi.',
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: PremiumTheme.darkTheme,
    child: Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Arkadaşlar'),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: PremiumTheme.cyan,
          labelColor: const Color(0xFFF4F5FF),
          unselectedLabelColor: PremiumTheme.mutedText,
          dividerColor: const Color(0x1FFFFFFF),
          labelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
          tabs: const [
            Tab(key: Key('friends-tab-list'), text: 'Arkadaşlar'),
            Tab(key: Key('friends-tab-add'), text: 'Arkadaş Ekle'),
            Tab(key: Key('friends-tab-outgoing'), text: 'Giden İstekler'),
          ],
        ),
      ),
      body: PremiumBackground(
        child: SafeArea(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildFriendsTab(),
              _buildAddFriendTab(),
              _buildOutgoingTab(),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildFriendsTab() {
    if (_isLoading && _snapshot.friends.isEmpty && _snapshot.blocked.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && _snapshot.friends.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: () => _loadOverview(forceRefresh: true),
        child: _CenteredScrollState(
          icon: Icons.error_outline_rounded,
          title: 'Bir sorun oluştu',
          subtitle: _errorMessage!,
          actionLabel: 'Tekrar dene',
          onAction: () => _loadOverview(forceRefresh: true),
        ),
      );
    }

    final friends = _snapshot.friends;
    final blocked = _snapshot.blocked;

    return RefreshIndicator(
      color: PremiumTheme.cyan,
      backgroundColor: PremiumTheme.panel,
      onRefresh: () => _loadOverview(forceRefresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          const SliverPadding(padding: EdgeInsets.only(top: 14)),
          if (friends.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 36),
              sliver: SliverToBoxAdapter(
                child: _EmptySectionCard(
                  key: Key('friends-empty-state'),
                  icon: Icons.people_outline_rounded,
                  title: 'Henüz arkadaşınız yok',
                  subtitle:
                      'Arkadaş Ekle sekmesinden kullanıcı adıyla arama yapabilirsiniz.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: friends.length,
                itemBuilder: (context, index) {
                  final friend = friends[index];
                  final isBusy = _inFlightUids.contains(friend.uid);
                  return Padding(
                    key: ValueKey<String>('friend-boundary-${friend.uid}'),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: RepaintBoundary(
                      child: _PersonCard(
                        key: Key('friend-item-${friend.uid}'),
                        profile: friend.profile,
                        onProfileTap: () => _openUserProfile(friend),
                        trailing: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            _CompactActionButton(
                              key: Key('friend-message-${friend.uid}'),
                              label: 'Mesaj',
                              primary: true,
                              onPressed: isBusy
                                  ? null
                                  : () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => ChatPage(
                                          currentUid: widget.uid,
                                          peer: friend.profile,
                                          chatRepository: widget.chatRepository,
                                          presenceRepository:
                                              widget.presenceRepository,
                                          friendsRepository: _repository,
                                          reportRepository:
                                              widget.reportRepository,
                                          profileRepository:
                                              widget.profileRepository,
                                          nowProvider: widget.nowProvider,
                                        ),
                                      ),
                                    ),
                            ),
                            _CompactActionButton(
                              key: Key('friend-remove-${friend.uid}'),
                              label: 'Çıkar',
                              loading: isBusy,
                              onPressed: isBusy
                                  ? null
                                  : () => _confirmRemoveFriend(friend),
                            ),
                            _CompactActionButton(
                              key: Key('friend-block-${friend.uid}'),
                              label: 'Engelle',
                              destructive: true,
                              onPressed: isBusy
                                  ? null
                                  : () => _confirmBlockUser(friend),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            sliver: SliverToBoxAdapter(
              child: PremiumGlassPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      key: const Key('toggle-blocked-section'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(
                        () => _showBlockedSection = !_showBlockedSection,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.block_rounded,
                              size: 18,
                              color: PremiumTheme.mutedText,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                blocked.isEmpty
                                    ? 'Engellenenler'
                                    : 'Engellenenler (${blocked.length})',
                                style: const TextStyle(
                                  color: Color(0xFFF4F5FF),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            Icon(
                              _showBlockedSection
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              color: PremiumTheme.mutedText,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showBlockedSection) ...[
                      const SizedBox(height: 8),
                      if (blocked.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Engellediğiniz kullanıcı yok.',
                            style: TextStyle(
                              color: PremiumTheme.mutedText,
                              fontSize: 13,
                            ),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: blocked.length,
                          itemBuilder: (context, index) {
                            final person = blocked[index];
                            final isBusy = _inFlightUids.contains(person.uid);
                            return Column(
                              key: ValueKey<String>(
                                'blocked-boundary-${person.uid}',
                              ),
                              children: [
                                const Divider(
                                  height: 16,
                                  color: Color(0x1FFFFFFF),
                                ),
                                RepaintBoundary(
                                  child: _PersonRow(
                                    key: Key('blocked-item-${person.uid}'),
                                    profile: person.profile,
                                    onProfileTap: () =>
                                        _openUserProfile(person),
                                    trailing: _CompactActionButton(
                                      key: Key('unblock-button-${person.uid}'),
                                      label: 'Engeli Kaldır',
                                      loading: isBusy,
                                      onPressed: isBusy
                                          ? null
                                          : () => _runAction(
                                              person: person,
                                              action: () =>
                                                  _repository.unblockUser(
                                                    currentUid: widget.uid,
                                                    targetUid: person.uid,
                                                  ),
                                              localAction:
                                                  _LocalFriendAction.unblocked,
                                              successMessage:
                                                  'Engel kaldırıldı.',
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddFriendTab() {
    final suggestions = _snapshot.suggestions;
    return RefreshIndicator(
      color: PremiumTheme.cyan,
      backgroundColor: PremiumTheme.panel,
      onRefresh: () => _loadOverview(forceRefresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
            sliver: SliverToBoxAdapter(
              child: _FriendSearchPanel(
                controller: _searchController,
                searchState: _searchState,
                onSearch: _runSearch,
                onProfileTap: _openUserProfile,
                actionBuilder: _buildRelationshipAction,
              ),
            ),
          ),
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 0, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                'ÖNERİLEN KİŞİLER',
                style: TextStyle(
                  color: PremiumTheme.mutedText,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ),
          ),
          if (_isLoading && suggestions.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.symmetric(vertical: 28),
              sliver: SliverToBoxAdapter(
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else if (suggestions.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverToBoxAdapter(
                child: _EmptySectionCard(
                  key: Key('friends-suggestions-empty'),
                  icon: Icons.person_search_outlined,
                  title: 'Şu an öneri yok',
                  subtitle:
                      'Herkese açık yeni profiller göründüğünde burada listelenir.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverList.builder(
                itemCount: suggestions.length,
                itemBuilder: (context, index) {
                  final suggestion = suggestions[index];
                  return Padding(
                    key: ValueKey<String>(
                      'suggestion-boundary-${suggestion.uid}',
                    ),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: RepaintBoundary(
                      child: _PersonCard(
                        key: Key('suggestion-item-${suggestion.uid}'),
                        profile: suggestion.profile,
                        onProfileTap: () => _openUserProfile(suggestion),
                        trailing: _buildRelationshipAction(suggestion),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOutgoingTab() {
    if (_isLoading && _snapshot.outgoing.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && _snapshot.outgoing.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: () => _loadOverview(forceRefresh: true),
        child: _CenteredScrollState(
          icon: Icons.error_outline_rounded,
          title: 'Bir sorun oluştu',
          subtitle: _errorMessage!,
          actionLabel: 'Tekrar dene',
          onAction: () => _loadOverview(forceRefresh: true),
        ),
      );
    }

    if (_snapshot.outgoing.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: () => _loadOverview(forceRefresh: true),
        child: const _CenteredScrollState(
          key: Key('outgoing-empty-state'),
          icon: Icons.send_outlined,
          title: 'Giden istek yok',
          subtitle: 'Bekleyen bir arkadaşlık isteğiniz bulunmuyor.',
        ),
      );
    }

    return RefreshIndicator(
      color: PremiumTheme.cyan,
      backgroundColor: PremiumTheme.panel,
      onRefresh: () => _loadOverview(forceRefresh: true),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        itemCount: _snapshot.outgoing.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final person = _snapshot.outgoing[index];
          final isBusy = _inFlightUids.contains(person.uid);
          return RepaintBoundary(
            key: ValueKey<String>('outgoing-boundary-${person.uid}'),
            child: _PersonCard(
              key: Key('outgoing-item-${person.uid}'),
              profile: person.profile,
              subtitleLabel: 'Onay bekleniyor',
              onProfileTap: () => _openUserProfile(person),
              trailing: _CompactActionButton(
                key: Key('outgoing-cancel-${person.uid}'),
                label: 'İptal Et',
                destructive: true,
                loading: isBusy,
                onPressed: isBusy
                    ? null
                    : () => _runAction(
                        person: person,
                        action: () => _repository.cancelRequest(
                          currentUid: widget.uid,
                          targetUid: person.uid,
                        ),
                        localAction: _LocalFriendAction.cancelled,
                        successMessage: 'Arkadaşlık isteği iptal edildi.',
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRelationshipAction(FriendPerson person) {
    final isBusy = _inFlightUids.contains(person.uid);
    final Widget control = switch (person.state) {
      FriendRelationshipState.none => _CompactActionButton(
        key: Key('add-friend-action-${person.uid}'),
        label: 'Ekle',
        primary: true,
        loading: isBusy,
        onPressed: isBusy ? null : () => _sendRequest(person),
      ),
      FriendRelationshipState.outgoingPending => _StatusBadge(
        key: Key('status-outgoing-${person.uid}'),
        label: 'İstek gönderildi',
        color: PremiumTheme.cyan,
      ),
      FriendRelationshipState.incomingPending => Wrap(
        key: Key('incoming-actions-${person.uid}'),
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        children: [
          _CompactActionButton(
            key: Key('incoming-accept-${person.uid}'),
            label: 'Kabul Et',
            primary: true,
            loading: isBusy,
            onPressed: isBusy
                ? null
                : () => _runAction(
                    person: person,
                    action: () => _repository.acceptRequest(
                      currentUid: widget.uid,
                      targetUid: person.uid,
                    ),
                    localAction: _LocalFriendAction.accepted,
                    successMessage: 'Arkadaşlık isteği kabul edildi.',
                  ),
          ),
          _CompactActionButton(
            key: Key('incoming-decline-${person.uid}'),
            label: 'Reddet',
            onPressed: isBusy
                ? null
                : () => _runAction(
                    person: person,
                    action: () => _repository.declineRequest(
                      currentUid: widget.uid,
                      targetUid: person.uid,
                    ),
                    localAction: _LocalFriendAction.declined,
                    successMessage: 'Arkadaşlık isteği reddedildi.',
                  ),
          ),
        ],
      ),
      FriendRelationshipState.friends => _StatusBadge(
        key: Key('status-friends-${person.uid}'),
        label: 'Arkadaş',
        color: const Color(0xFF7BE7AE),
      ),
      FriendRelationshipState.self => _StatusBadge(
        key: Key('status-self-${person.uid}'),
        label: 'Siz',
        color: PremiumTheme.mutedText,
      ),
      FriendRelationshipState.blockedByMe => _StatusBadge(
        key: Key('status-blocked-${person.uid}'),
        label: 'Engellendi',
        color: const Color(0xFFFF718A),
      ),
      FriendRelationshipState.blockedByOther => _StatusBadge(
        key: Key('status-unavailable-${person.uid}'),
        label: 'Kullanılamıyor',
        color: PremiumTheme.mutedText,
      ),
    };

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) =>
          ScaleTransition(scale: animation, child: child),
      child: control,
    );
  }
}

/// Isolated search panel so typing or searching never rebuilds the suggestions list.
class _FriendSearchPanel extends StatelessWidget {
  const _FriendSearchPanel({
    required this.controller,
    required this.searchState,
    required this.onSearch,
    required this.onProfileTap,
    required this.actionBuilder,
  });

  final TextEditingController controller;
  final ValueNotifier<_FriendSearchViewState> searchState;
  final Future<void> Function() onSearch;
  final void Function(FriendPerson person) onProfileTap;
  final Widget Function(FriendPerson person) actionBuilder;

  static final RegExp _allowedChars = RegExp(r'[a-zA-Z0-9._]');
  static final List<TextInputFormatter> _inputFormatters = [
    _StripLeadingAtFormatter(),
    FilteringTextInputFormatter.allow(_allowedChars),
  ];

  @override
  Widget build(BuildContext context) => PremiumGlassPanel(
    padding: const EdgeInsets.all(18),
    child: ValueListenableBuilder<_FriendSearchViewState>(
      valueListenable: searchState,
      builder: (context, state, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Kullanıcı adı ile ara',
            style: TextStyle(
              color: Color(0xFFF4F5FF),
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Arama yalnızca Ara butonuna bastığınızda yapılır.',
            style: TextStyle(color: PremiumTheme.mutedText, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('friends-search-input'),
                  controller: controller,
                  textInputAction: TextInputAction.search,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: _inputFormatters,
                  onSubmitted: (_) => unawaited(onSearch()),
                  decoration: const InputDecoration(
                    hintText: 'kullanici_adi',
                    prefixIcon: Icon(Icons.alternate_email_rounded),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 52,
                child: EnanoPressable(
                  enabled: !state.isSearching,
                  child: ElevatedButton(
                    key: const Key('friends-search-button'),
                    onPressed: state.isSearching
                        ? null
                        : () => unawaited(onSearch()),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PremiumTheme.cyan,
                      foregroundColor: PremiumTheme.midnight,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    child: state.isSearching
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: PremiumTheme.midnight,
                            ),
                          )
                        : const Text(
                            'Ara',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ),
              ),
            ],
          ),
          if (state.error != null) ...[
            const SizedBox(height: 12),
            Text(
              state.error!,
              key: const Key('friends-search-error'),
              style: const TextStyle(color: Color(0xFFFF718A), fontSize: 13),
            ),
          ] else if (state.hasSearched && !state.isSearching) ...[
            const SizedBox(height: 14),
            if (state.result == null)
              const Text(
                'Kullanıcı bulunamadı veya profil gizli.',
                key: Key('friends-search-empty'),
                style: TextStyle(color: PremiumTheme.mutedText, fontSize: 13),
              )
            else
              _PersonRow(
                key: Key('search-result-${state.result!.uid}'),
                profile: state.result!.profile,
                onProfileTap: () => onProfileTap(state.result!),
                trailing: actionBuilder(state.result!),
              ),
          ],
        ],
      ),
    ),
  );
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.profile,
    required this.trailing,
    this.subtitleLabel,
    this.onProfileTap,
    super.key,
  });

  final ProfileRecord profile;
  final Widget trailing;
  final String? subtitleLabel;
  final VoidCallback? onProfileTap;

  @override
  Widget build(BuildContext context) => PremiumGlassPanel(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: _PersonRow(
      profile: profile,
      subtitleLabel: subtitleLabel,
      onProfileTap: onProfileTap,
      trailing: trailing,
    ),
  );
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.profile,
    required this.trailing,
    this.subtitleLabel,
    this.onProfileTap,
    super.key,
  });

  final ProfileRecord profile;
  final Widget trailing;
  final String? subtitleLabel;
  final VoidCallback? onProfileTap;

  @override
  Widget build(BuildContext context) {
    final displayName = _displayNameOrTag(profile);
    final username = profile.username?.trim() ?? '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final rawIdentity = Row(
          children: [
            ProfileAvatar(
              character: profile.avatarCharacter,
              background: profile.avatarBackground,
              pattern: profile.avatarPattern,
              badge: profile.profileBadge,
              photoUrl: profile.photoUrl,
              size: 46,
              circular: true,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF4F5FF),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (username.isNotEmpty)
                    Text(
                      '@$username',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: PremiumTheme.mutedText,
                        fontSize: 12.5,
                      ),
                    ),
                  if (subtitleLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitleLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PremiumTheme.cyan,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );

        final identity = onProfileTap == null
            ? rawIdentity
            : Material(
                color: Colors.transparent,
                child: InkWell(
                  key: Key('person-profile-tap-${profile.uid}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: onProfileTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 2,
                      horizontal: 2,
                    ),
                    child: rawIdentity,
                  ),
                ),
              );

        if (constraints.maxWidth < 330) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity,
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: trailing),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: identity),
            const SizedBox(width: 12),
            trailing,
          ],
        );
      },
    );
  }
}

class _CompactActionButton extends StatelessWidget {
  const _CompactActionButton({
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.destructive = false,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final background = primary
        ? PremiumTheme.cyan
        : (destructive ? const Color(0x1AFF4F7A) : const Color(0x18FFFFFF));
    final foreground = primary
        ? PremiumTheme.midnight
        : (destructive ? const Color(0xFFFF718A) : const Color(0xFFF4F5FF));
    final borderColor = primary
        ? Colors.transparent
        : (destructive ? const Color(0x4DFF4F7A) : const Color(0x2DFFFFFF));

    return EnanoPressable(
      enabled: onPressed != null && !loading,
      child: Material(
        color: onPressed == null
            ? background.withValues(alpha: .45)
            : background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor),
        ),
        child: InkWell(
          onTap: loading ? null : onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: loading
                ? SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                    ),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      color: onPressed == null
                          ? foreground.withValues(alpha: .6)
                          : foreground,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.color,
    super.key,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: .42)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _EmptySectionCard extends StatelessWidget {
  const _EmptySectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => PremiumGlassPanel(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 38,
          color: PremiumTheme.mutedText.withValues(alpha: .72),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFF4F5FF),
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: PremiumTheme.mutedText, fontSize: 13),
        ),
      ],
    ),
  );
}

class _CenteredScrollState extends StatelessWidget {
  const _CenteredScrollState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final Future<void> Function()? onAction;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 96),
    children: [
      _EmptySectionCard(icon: icon, title: title, subtitle: subtitle),
      if (actionLabel != null && onAction != null) ...[
        const SizedBox(height: 16),
        Center(
          child: _CompactActionButton(
            label: actionLabel!,
            primary: true,
            onPressed: () => unawaited(onAction!()),
          ),
        ),
      ],
    ],
  );
}

class _StripLeadingAtFormatter extends TextInputFormatter {
  static final RegExp _leadingAtAndSpace = RegExp(r'^[\s@]+');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cleaned = newValue.text
        .replaceFirst(_leadingAtAndSpace, '')
        .toLowerCase();
    if (cleaned == newValue.text) return newValue;
    final delta = newValue.text.length - cleaned.length;
    final nextOffset = (newValue.selection.extentOffset - delta).clamp(
      0,
      cleaned.length,
    );
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
  }
}

String _displayNameOrTag(ProfileRecord profile) {
  final name = profile.displayName.trim();
  if (name.isNotEmpty) return name;
  final username = profile.username?.trim() ?? '';
  if (username.isNotEmpty) return '@$username';
  return 'Kullanıcı';
}

String _formatFriendsError(String fallback, Object error) {
  if (error is FriendsOperationException) {
    return error.diagnosticMessage;
  }
  if (error is FirebaseException) {
    final code = error.code.trim();
    if (code.isNotEmpty) {
      final base = switch (code) {
        'permission-denied' =>
          'Bu işlem gerçekleştirilemiyor. Gizlilik veya engel ayarlarını kontrol edin.',
        'failed-precondition' =>
          'Sunucu dizini veya işlem ön koşulu henüz hazır değil.',
        'not-found' => 'Kayıt bulunamadı.',
        'unavailable' ||
        'deadline-exceeded' => 'Bağlantı sorunu oluştu. Lütfen tekrar deneyin.',
        _ => fallback,
      };
      return '$base (Kod: $code)';
    }
  }
  return '$fallback (Kod: ${error.runtimeType})';
}

void _showNotice(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: isError ? const TextStyle(color: Color(0xFFFF718A)) : null,
        ),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: isError ? 4 : 2),
      ),
    );
}
