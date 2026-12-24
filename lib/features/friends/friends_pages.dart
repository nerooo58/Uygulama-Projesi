import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/premium_theme.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import 'friends_model.dart';
import 'friends_repository.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    required this.uid,
    this.repository,
    super.key,
  });

  final String uid;
  final FriendsDataSource? repository;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final FriendsDataSource _repository;
  List<FriendPerson> _incoming = const <FriendPerson>[];
  bool _isLoading = true;
  String? _errorMessage;
  String? _busyUid;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? FriendsRepository();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _repository.loadOverview(widget.uid);
      if (!mounted) return;
      setState(() {
        _incoming = snapshot.incoming;
        _isLoading = false;
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Bildirimler yüklenemedi. Tekrar deneyin.';
      });
    }
  }

  Future<void> _respond({
    required FriendPerson person,
    required bool accept,
  }) async {
    if (_busyUid != null) return;
    setState(() => _busyUid = person.uid);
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
      setState(() {
        _incoming = _incoming
            .where((item) => item.uid != person.uid)
            .toList(growable: false);
        _busyUid = null;
      });
      _showNotice(
        context,
        accept
            ? 'Arkadaşlık isteği kabul edildi.'
            : 'Arkadaşlık isteği reddedildi.',
      );
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() => _busyUid = null);
      _showNotice(context, error.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyUid = null);
      _showNotice(
        context,
        'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
        isError: true,
      );
    }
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
            onRefresh: _load,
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
        onAction: _load,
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
        final isBusy = _busyUid == person.uid;
        return _PersonCard(
          key: Key('notification-item-${person.uid}'),
          profile: person.profile,
          subtitleLabel: 'Size arkadaşlık isteği gönderdi',
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              _CompactActionButton(
                key: Key('notification-accept-${person.uid}'),
                label: 'Kabul Et',
                primary: true,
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
        );
      },
    );
  }
}

class FriendsPage extends StatefulWidget {
  const FriendsPage({
    required this.uid,
    this.repository,
    this.initialTabIndex = 0,
    super.key,
  });

  final String uid;
  final FriendsDataSource? repository;
  final int initialTabIndex;

  @override
  State<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends State<FriendsPage>
    with SingleTickerProviderStateMixin {
  late final FriendsDataSource _repository;
  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  FriendsSnapshot _snapshot = const FriendsSnapshot();
  bool _isLoading = true;
  String? _errorMessage;

  FriendPerson? _searchResult;
  bool _hasSearched = false;
  bool _isSearching = false;
  String? _searchError;

  String? _busyUid;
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
    super.dispose();
  }

  Future<void> _loadOverview() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final snapshot = await _repository.loadOverview(widget.uid);
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _isLoading = false;
        if (_searchResult != null) {
          _searchResult = _syncSearchResultState(_searchResult!, snapshot);
        }
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Arkadaş listesi yüklenemedi. Tekrar deneyin.';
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
    setState(() {
      _isSearching = true;
      _hasSearched = true;
      _searchError = null;
      _searchResult = null;
    });

    try {
      final result = await _repository.searchByUsername(
        currentUid: widget.uid,
        rawTag: normalized,
      );
      if (!mounted) return;
      setState(() {
        _searchResult = result;
        _isSearching = false;
      });
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() {
        _searchError = error.message;
        _isSearching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searchError = 'Arama tamamlanamadı. Lütfen tekrar deneyin.';
        _isSearching = false;
      });
    }
  }

  Future<void> _runAction({
    required String targetUid,
    required Future<void> Function() action,
    required String successMessage,
  }) async {
    if (_busyUid != null) return;
    setState(() => _busyUid = targetUid);
    try {
      await action();
      if (!mounted) return;
      _showNotice(context, successMessage);
      await _loadOverview();
      if (!mounted) return;
      setState(() => _busyUid = null);
    } on FriendsOperationException catch (error) {
      if (!mounted) return;
      setState(() => _busyUid = null);
      _showNotice(context, error.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyUid = null);
      _showNotice(
        context,
        'İşlem tamamlanamadı. Lütfen tekrar deneyin.',
        isError: true,
      );
    }
  }

  Future<void> _confirmRemoveFriend(FriendPerson person) async {
    final name = _displayNameOrTag(person.profile);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: PremiumTheme.panel,
        title: const Text('Arkadaşı çıkar'),
        content: Text('$name adlı kişiyi arkadaş listenizden çıkarmak istiyor musunuz?'),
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
      targetUid: person.uid,
      action: () => _repository.removeFriend(
        currentUid: widget.uid,
        targetUid: person.uid,
      ),
      successMessage: '$name arkadaş listenizden çıkarıldı.',
    );
  }

  Future<void> _confirmBlockUser(FriendPerson person) async {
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
      targetUid: person.uid,
      action: () => _repository.blockUser(
        currentUid: widget.uid,
        targetUid: person.uid,
      ),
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
        onRefresh: _loadOverview,
        child: _CenteredScrollState(
          icon: Icons.error_outline_rounded,
          title: 'Bir sorun oluştu',
          subtitle: _errorMessage!,
          actionLabel: 'Tekrar dene',
          onAction: _loadOverview,
        ),
      );
    }

    return RefreshIndicator(
      color: PremiumTheme.cyan,
      backgroundColor: PremiumTheme.panel,
      onRefresh: _loadOverview,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (_snapshot.friends.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: _EmptySectionCard(
                key: Key('friends-empty-state'),
                icon: Icons.people_outline_rounded,
                title: 'Henüz arkadaşınız yok',
                subtitle: 'Arkadaş Ekle sekmesinden kullanıcı adıyla arama yapabilirsiniz.',
              ),
            )
          else
            for (final friend in _snapshot.friends) ...[
              _PersonCard(
                key: Key('friend-item-${friend.uid}'),
                profile: friend.profile,
                trailing: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    _CompactActionButton(
                      key: Key('friend-remove-${friend.uid}'),
                      label: 'Çıkar',
                      onPressed: _busyUid == friend.uid
                          ? null
                          : () => _confirmRemoveFriend(friend),
                    ),
                    _CompactActionButton(
                      key: Key('friend-block-${friend.uid}'),
                      label: 'Engelle',
                      destructive: true,
                      onPressed: _busyUid == friend.uid
                          ? null
                          : () => _confirmBlockUser(friend),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          const SizedBox(height: 12),
          PremiumGlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                            _snapshot.blocked.isEmpty
                                ? 'Engellenenler'
                                : 'Engellenenler (${_snapshot.blocked.length})',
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
                  if (_snapshot.blocked.isEmpty)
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
                    for (final blocked in _snapshot.blocked) ...[
                      const Divider(height: 16, color: Color(0x1FFFFFFF)),
                      _PersonRow(
                        key: Key('blocked-item-${blocked.uid}'),
                        profile: blocked.profile,
                        trailing: _CompactActionButton(
                          key: Key('unblock-button-${blocked.uid}'),
                          label: 'Engeli Kaldır',
                          onPressed: _busyUid == blocked.uid
                              ? null
                              : () => _runAction(
                                  targetUid: blocked.uid,
                                  action: () => _repository.unblockUser(
                                    currentUid: widget.uid,
                                    targetUid: blocked.uid,
                                  ),
                                  successMessage: 'Engel kaldırıldı.',
                                ),
                        ),
                      ),
                    ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddFriendTab() => RefreshIndicator(
    color: PremiumTheme.cyan,
    backgroundColor: PremiumTheme.panel,
    onRefresh: _loadOverview,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        PremiumGlassPanel(
          padding: const EdgeInsets.all(18),
          child: Column(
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
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [
                        _StripLeadingAtFormatter(),
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[a-zA-Z0-9._]'),
                        ),
                      ],
                      onSubmitted: (_) => _runSearch(),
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
                      enabled: !_isSearching,
                      child: ElevatedButton(
                        key: const Key('friends-search-button'),
                        onPressed: _isSearching ? null : _runSearch,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: PremiumTheme.cyan,
                          foregroundColor: PremiumTheme.midnight,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                        child: _isSearching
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
              if (_searchError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _searchError!,
                  key: const Key('friends-search-error'),
                  style: const TextStyle(
                    color: Color(0xFFFF718A),
                    fontSize: 13,
                  ),
                ),
              ] else if (_hasSearched && !_isSearching) ...[
                const SizedBox(height: 14),
                if (_searchResult == null)
                  const Text(
                    'Kullanıcı bulunamadı veya profil gizli.',
                    key: Key('friends-search-empty'),
                    style: TextStyle(
                      color: PremiumTheme.mutedText,
                      fontSize: 13,
                    ),
                  )
                else
                  _PersonRow(
                    key: Key('search-result-${_searchResult!.uid}'),
                    profile: _searchResult!.profile,
                    trailing: _buildRelationshipAction(_searchResult!),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 10),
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
        if (_isLoading && _snapshot.suggestions.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_snapshot.suggestions.isEmpty)
          const _EmptySectionCard(
            key: Key('friends-suggestions-empty'),
            icon: Icons.person_search_outlined,
            title: 'Şu an öneri yok',
            subtitle: 'Herkese açık yeni profiller göründüğünde burada listelenir.',
          )
        else
          for (final suggestion in _snapshot.suggestions) ...[
            _PersonCard(
              key: Key('suggestion-item-${suggestion.uid}'),
              profile: suggestion.profile,
              trailing: _buildRelationshipAction(suggestion),
            ),
            const SizedBox(height: 12),
          ],
      ],
    ),
  );

  Widget _buildOutgoingTab() {
    if (_isLoading && _snapshot.outgoing.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null && _snapshot.outgoing.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: _loadOverview,
        child: _CenteredScrollState(
          icon: Icons.error_outline_rounded,
          title: 'Bir sorun oluştu',
          subtitle: _errorMessage!,
          actionLabel: 'Tekrar dene',
          onAction: _loadOverview,
        ),
      );
    }

    if (_snapshot.outgoing.isEmpty) {
      return RefreshIndicator(
        color: PremiumTheme.cyan,
        backgroundColor: PremiumTheme.panel,
        onRefresh: _loadOverview,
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
      onRefresh: _loadOverview,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        itemCount: _snapshot.outgoing.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final person = _snapshot.outgoing[index];
          final isBusy = _busyUid == person.uid;
          return _PersonCard(
            key: Key('outgoing-item-${person.uid}'),
            profile: person.profile,
            subtitleLabel: 'Onay bekleniyor',
            trailing: _CompactActionButton(
              key: Key('outgoing-cancel-${person.uid}'),
              label: 'İptal Et',
              destructive: true,
              onPressed: isBusy
                  ? null
                  : () => _runAction(
                      targetUid: person.uid,
                      action: () => _repository.cancelRequest(
                        currentUid: widget.uid,
                        targetUid: person.uid,
                      ),
                      successMessage: 'Arkadaşlık isteği iptal edildi.',
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRelationshipAction(FriendPerson person) {
    final isBusy = _busyUid == person.uid;
    final Widget control = switch (person.state) {
      FriendRelationshipState.none => _CompactActionButton(
        key: Key('add-friend-action-${person.uid}'),
        label: 'Ekle',
        primary: true,
        onPressed: isBusy
            ? null
            : () => _runAction(
                targetUid: person.uid,
                action: () => _repository.sendRequest(
                  currentUid: widget.uid,
                  targetUid: person.uid,
                ),
                successMessage: 'Arkadaşlık isteği gönderildi.',
              ),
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
            onPressed: isBusy
                ? null
                : () => _runAction(
                    targetUid: person.uid,
                    action: () => _repository.acceptRequest(
                      currentUid: widget.uid,
                      targetUid: person.uid,
                    ),
                    successMessage: 'Arkadaşlık isteği kabul edildi.',
                  ),
          ),
          _CompactActionButton(
            key: Key('incoming-decline-${person.uid}'),
            label: 'Reddet',
            onPressed: isBusy
                ? null
                : () => _runAction(
                    targetUid: person.uid,
                    action: () => _repository.declineRequest(
                      currentUid: widget.uid,
                      targetUid: person.uid,
                    ),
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

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.profile,
    required this.trailing,
    this.subtitleLabel,
    super.key,
  });

  final ProfileRecord profile;
  final Widget trailing;
  final String? subtitleLabel;

  @override
  Widget build(BuildContext context) => PremiumGlassPanel(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: _PersonRow(
      profile: profile,
      subtitleLabel: subtitleLabel,
      trailing: trailing,
    ),
  );
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.profile,
    required this.trailing,
    this.subtitleLabel,
    super.key,
  });

  final ProfileRecord profile;
  final Widget trailing;
  final String? subtitleLabel;

  @override
  Widget build(BuildContext context) {
    final displayName = _displayNameOrTag(profile);
    final username = profile.username?.trim() ?? '';

    return LayoutBuilder(
      builder: (context, constraints) {
        final identity = Row(
          children: [
            ProfileAvatar(
              character: profile.avatarCharacter,
              background: profile.avatarBackground,
              pattern: profile.avatarPattern,
              badge: profile.profileBadge,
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
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;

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
      enabled: onPressed != null,
      child: Material(
        color: onPressed == null
            ? background.withValues(alpha: .45)
            : background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor),
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            child: Text(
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
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cleaned = newValue.text.replaceFirst(RegExp(r'^@+'), '');
    if (cleaned == newValue.text) return newValue;
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(
        offset: cleaned.length.clamp(0, cleaned.length),
      ),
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
        duration: const Duration(seconds: 2),
      ),
    );
}
