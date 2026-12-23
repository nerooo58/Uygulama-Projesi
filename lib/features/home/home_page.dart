import 'package:flutter/material.dart';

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
    appBar: AppBar(
      title: const Text('Uygulama Projesi'),
      actions: [
        IconButton(
          tooltip: 'Çıkış yap',
          onPressed: onSignOut,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.phone_android, size: 56),
            const SizedBox(height: 16),
            Text(
              'Temel Android altyapısı hazır',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Sürüm $version',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text('Oturum: $email', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            const Text(
              'E-posta doğrulamalı Firebase oturumu etkin.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}
