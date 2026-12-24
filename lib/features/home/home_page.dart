import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/theme/premium_theme.dart';
import '../friends/friends_model.dart';
import '../friends/friends_pages.dart';
import '../friends/friends_repository.dart';
import '../profile/profile_image.dart';
import '../profile/profile_model.dart';
import '../profile/profile_pages.dart';
import '../profile/profile_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.uid,
    required this.version,
    required this.email,
    required this.onSignOut,
    this.repository,
    this.friendsRepository,
    this.versionLoader,
    super.key,
  });

  final String uid;
  final String version;
  final String email;
  final Future<void> Function() onSignOut;
  final ProfileDataSource? repository;
  final FriendsDataSource? friendsRepository;
  final Future<String> Function()? versionLoader;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final ProfileDataSource _repository;
  late final FriendsDataSource _friendsRepository;
  StreamSubscription<ProfileRecord?>? _profileSubscription;
  ProfileRecord? _profile;
  bool _profileLoading = true;
  bool _profileHasError = false;
  int _incomingRequestCount = 0;
  late String _appVersion;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? ProfileRepository();
    _friendsRepository = widget.friendsRepository ?? FriendsRepository();
    _appVersion = widget.version;
    _subscribeProfile();
    unawaited(_loadIncomingRequestCount());
    unawaited(_loadAppVersion());
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _profile = null;
      _profileLoading = true;
      _profileHasError = false;
      _incomingRequestCount = 0;
      _subscribeProfile();
      unawaited(_loadIncomingRequestCount());
    }
  }

  @override
  void dispose() {
    _profileSubscription?.cancel();
    super.dispose();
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

  void _showComingSoon() {
    _closeDrawerIfOpen();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Yakında'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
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

  Future<void> _openNotifications() async {
    final navigator = Navigator.of(context);
    _closeDrawerIfOpen();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsPage(
          uid: widget.uid,
          repository: _friendsRepository,
        ),
      ),
    );
    if (!mounted) return;
    await _loadIncomingRequestCount();
  }

  Future<void> _openFriends({int initialTabIndex = 1}) async {
    final navigator = Navigator.of(context);
    _closeDrawerIfOpen();
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => FriendsPage(
          uid: widget.uid,
          repository: _friendsRepository,
          initialTabIndex: initialTabIndex,
        ),
      ),
    );
    if (!mounted) return;
    await _loadIncomingRequestCount();
  }

  void _openSettings() {
    _closeDrawerIfOpen();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileSettingsPage(
          uid: widget.uid,
          email: widget.email,
          onSignOut: widget.onSignOut,
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    _closeDrawerIfOpen();
    await widget.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    final sidePanel = _NavigationPanel(
      profile: _profile,
      isLoading: _profileLoading,
      hasError: _profileHasError,
      version: _appVersion,
      isDocked: isTablet,
      onChatsPressed: _showComingSoon,
      onAddFriendPressed: () => unawaited(_openFriends()),
      onCreateServerPressed: _showComingSoon,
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
                      showMenuButton: false,
                      notificationCount: _incomingRequestCount,
                      onMenuPressed: () {},
                      onNotificationsPressed: () =>
                          unawaited(_openNotifications()),
                      onAddFriendPressed: () => unawaited(_openFriends()),
                      onCreateServerPressed: _showComingSoon,
                      onSettingsPressed: _openSettings,
                    ),
                  ),
                ],
              )
            else
              _HomeWorkspace(
                showMenuButton: true,
                notificationCount: _incomingRequestCount,
                onMenuPressed: () => _scaffoldKey.currentState?.openDrawer(),
                onNotificationsPressed: () => unawaited(_openNotifications()),
                onAddFriendPressed: () => unawaited(_openFriends()),
                onCreateServerPressed: _showComingSoon,
                onSettingsPressed: _openSettings,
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
    required this.showMenuButton,
    required this.notificationCount,
    required this.onMenuPressed,
    required this.onNotificationsPressed,
    required this.onAddFriendPressed,
    required this.onCreateServerPressed,
    required this.onSettingsPressed,
  });

  final bool showMenuButton;
  final int notificationCount;
  final VoidCallback onMenuPressed;
  final VoidCallback onNotificationsPressed;
  final VoidCallback onAddFriendPressed;
  final VoidCallback onCreateServerPressed;
  final VoidCallback onSettingsPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SizedBox(
              height: 50,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 460;
                  final buttonSize = compact ? 40.0 : 46.0;
                  final gap = compact ? 6.0 : 8.0;

                  final rightActions = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _NotificationBellButton(
                        key: const Key('home-notifications-button'),
                        count: notificationCount,
                        size: buttonSize,
                        onPressed: onNotificationsPressed,
                      ),
                      SizedBox(width: gap),
                      _HomeCircleButton(
                        key: const Key('home-add-friend-button'),
                        tooltip: 'Arkadaş ekle',
                        icon: Icons.person_add_alt_1_outlined,
                        size: buttonSize,
                        tintedTopRight: true,
                        onPressed: onAddFriendPressed,
                      ),
                      SizedBox(width: gap),
                      _HomeCircleButton(
                        key: const Key('home-create-server-button'),
                        tooltip: 'Sunucu oluştur',
                        icon: Icons.library_add_outlined,
                        size: buttonSize,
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
                            size: buttonSize,
                            onPressed: onMenuPressed,
                          ),
                          const SizedBox(width: 8),
                        ],
                        const Expanded(
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _EnanoWordmark(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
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
                            size: buttonSize,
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

class _NotificationBellButton extends StatelessWidget {
  const _NotificationBellButton({
    required this.count,
    required this.size,
    required this.onPressed,
    super.key,
  });

  final int count;
  final double size;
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
    this.tintedTopRight = false,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final double size;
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
              child: Icon(icon, size: 22, color: PremiumTheme.cyan),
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
    required this.isLoading,
    required this.hasError,
    required this.version,
    required this.isDocked,
    required this.onChatsPressed,
    required this.onAddFriendPressed,
    required this.onCreateServerPressed,
    required this.onEditProfilePressed,
    required this.onSignOutPressed,
  });

  final ProfileRecord? profile;
  final bool isLoading;
  final bool hasError;
  final String version;
  final bool isDocked;
  final VoidCallback onChatsPressed;
  final VoidCallback onAddFriendPressed;
  final VoidCallback onCreateServerPressed;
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
                  const SizedBox(height: 28),
                  const _PanelHeading('SUNUCULAR VE GRUPLAR'),
                  const Expanded(child: _EmptyServersState()),
                  const SizedBox(height: 12),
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
