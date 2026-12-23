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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    extendBodyBehindAppBar: true,
    appBar: AppBar(
      title: const Text('Uygulama Projesi'),
      backgroundColor: Colors.transparent,
      foregroundColor: const Color(0xFFF4F5FF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      actions: [
        IconButton(
          tooltip: 'Çıkış yap',
          onPressed: onSignOut,
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
    ),
    body: Theme(
      data: PremiumTheme.darkTheme,
      child: PremiumBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 36),
                child: PremiumEntrance(
                  child: PremiumGlassPanel(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 32,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const PremiumBrandHeader(
                          icon: Icons.phone_android_rounded,
                          eyebrow: 'GÜVENLİ OTURUM AKTİF',
                          title: 'Temel Android altyapısı hazır',
                          subtitle:
                              'Uygulamanız güvenli biçimde çalışmaya hazır.',
                        ),
                        const SizedBox(height: 28),
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(.045),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Colors.white.withOpacity(.10),
                            ),
                          ),
                          child: Column(
                            children: [
                              _InfoRow(
                                icon: Icons.verified_user_outlined,
                                label: 'Oturum',
                                value: email,
                                accent: PremiumTheme.cyan,
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 14),
                                child: Divider(height: 1),
                              ),
                              _InfoRow(
                                icon: Icons.layers_outlined,
                                label: 'Sürüm',
                                value: version,
                                accent: PremiumTheme.pink,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: PremiumTheme.cyan.withOpacity(.09),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: PremiumTheme.cyan.withOpacity(.20),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                color: PremiumTheme.cyan,
                                size: 19,
                              ),
                              SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  'E-posta doğrulamalı Firebase oturumu etkin.',
                                  textAlign: TextAlign.center,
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
            ),
          ),
        ),
      ),
    ),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: accent.withOpacity(.12),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: accent, size: 21),
      ),
      const SizedBox(width: 13),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: PremiumTheme.mutedText,
              ),
            ),
            const SizedBox(height: 3),
            SelectableText(
              value,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
      ),
    ],
  );
}
