import 'package:flutter/material.dart';

import '../../core/theme/premium_theme.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    required this.version,
    required this.email,
    required this.onSignOut,
    super.key,
  });

  final String version;
  final String email;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.sizeOf(context).shortestSide >= 600;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        drawer: isTablet
            ? null
            : Drawer(
                width: 304,
                backgroundColor: Colors.transparent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: PremiumBackground(
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: _NavigationPanel(
                        email: email,
                        version: version,
                        onSignOut: onSignOut,
                      ),
                    ),
                  ),
                ),
              ),
        drawerScrimColor: Colors.black.withOpacity(.62),
        body: PremiumBackground(
          child: SafeArea(
            child: isTablet
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 272,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
                          child: _NavigationPanel(
                            email: email,
                            version: version,
                            onSignOut: onSignOut,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(child: _ChatWorkspace(showMenuButton: false)),
                    ],
                  )
                : const _ChatWorkspace(showMenuButton: true),
          ),
        ),
      ),
    );
  }
}

class _ChatWorkspace extends StatelessWidget {
  const _ChatWorkspace({required this.showMenuButton});

  final bool showMenuButton;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(showMenuButton ? 12 : 4, 12, 12, 12),
            child: PremiumEntrance(
              child: PremiumGlassPanel(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: [
                    if (showMenuButton) ...[
                      Builder(
                        builder: (scaffoldContext) => _RoundIconButton(
                          tooltip: 'Menüyü aç',
                          icon: Icons.menu_rounded,
                          onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    const _EnanoWordmark(),
                    const Spacer(),
                    const _RoundIconButton(
                      tooltip: 'Arkadaş ekle',
                      icon: Icons.person_add_alt_1_rounded,
                    ),
                    const SizedBox(width: 3),
                    const _RoundIconButton(
                      tooltip: 'Grup oluştur',
                      icon: Icons.group_add_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Expanded(child: SizedBox.expand()),
        ],
      ),
      Positioned(
        right: 16,
        bottom: 16,
        child: _RoundIconButton(
          tooltip: 'Ayarlar',
          icon: Icons.settings_rounded,
          size: 44,
        ),
      ),
    ],
  );
}

class _EnanoWordmark extends StatelessWidget {
  const _EnanoWordmark();

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.srcIn,
    shaderCallback: PremiumTheme.accentGradient.createShader,
    child: const Text(
      'ENANO',
      maxLines: 1,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 22,
        fontWeight: FontWeight.w900,
        letterSpacing: 2.8,
      ),
    ),
  );
}

class _NavigationPanel extends StatelessWidget {
  const _NavigationPanel({
    required this.email,
    required this.version,
    required this.onSignOut,
  });

  final String email;
  final String version;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) => PremiumGlassPanel(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _PanelHeading('GEZİNTİ'),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: null,
          icon: const Icon(Icons.chat_bubble_rounded, size: 19),
          label: const Align(
            alignment: Alignment.centerLeft,
            child: Text('Sohbetler'),
          ),
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: PremiumTheme.cyan,
            disabledForegroundColor: PremiumTheme.cyan,
            backgroundColor: PremiumTheme.cyan.withOpacity(.12),
            disabledBackgroundColor: PremiumTheme.cyan.withOpacity(.12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(15),
            ),
          ),
        ),
        const SizedBox(height: 24),
        const _PanelHeading('SUNUCULAR VE GRUPLAR'),
        const Expanded(child: SizedBox.shrink()),
        Row(
          children: const [
            Expanded(
              child: _SidebarActionTile(
                icon: Icons.person_add_alt_1_rounded,
                label: 'Arkadaş ekle',
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _SidebarActionTile(
                icon: Icons.add_rounded,
                label: 'Sunucu oluştur',
              ),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Divider(height: 1),
        ),
        const _PanelHeading('PROFİL'),
        const SizedBox(height: 10),
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: PremiumTheme.accentGradient,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.person_rounded,
                color: PremiumTheme.midnight,
                size: 23,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: const Color(0xFFF4F5FF),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Sürüm $version',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: PremiumTheme.mutedText,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                onPressed: null,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Profili düzenle'),
                style: TextButton.styleFrom(
                  foregroundColor: PremiumTheme.mutedText,
                  disabledForegroundColor: PremiumTheme.mutedText,
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Çıkış yap',
              onPressed: onSignOut,
              icon: const Icon(Icons.logout_rounded),
              color: PremiumTheme.pink,
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ],
    ),
  );
}

class _SidebarActionTile extends StatelessWidget {
  const _SidebarActionTile({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: null,
    style: OutlinedButton.styleFrom(
      foregroundColor: PremiumTheme.mutedText,
      disabledForegroundColor: PremiumTheme.mutedText,
      side: BorderSide(color: Colors.white.withOpacity(.14)),
      minimumSize: const Size.fromHeight(68),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: PremiumTheme.cyan, size: 19),
        const SizedBox(height: 5),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 10, height: 1.15),
        ),
      ],
    ),
  );
}

class _PanelHeading extends StatelessWidget {
  const _PanelHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: Theme.of(context).textTheme.labelSmall?.copyWith(
      color: PremiumTheme.mutedText,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.25,
    ),
  );
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.tooltip,
    required this.icon,
    this.onPressed,
    this.size = 42,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 19),
    style: IconButton.styleFrom(
      foregroundColor: PremiumTheme.cyan,
      disabledForegroundColor: PremiumTheme.cyan.withOpacity(.76),
      backgroundColor: Colors.white.withOpacity(.055),
      minimumSize: Size(size, size),
      maximumSize: Size(size, size),
      padding: EdgeInsets.zero,
      shape: CircleBorder(
        side: BorderSide(color: Colors.white.withOpacity(.13)),
      ),
    ),
  );
}
