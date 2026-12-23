import 'package:flutter/material.dart';

class HomePage extends StatelessWidget {
  const HomePage({required this.version, super.key});

  final String version;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Uygulama Projesi')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.phone_android, size: 56),
                const SizedBox(height: 16),
                Text('Temel Android altyapısı hazır',
                    style: Theme.of(context).textTheme.titleLarge,
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text('Sürüm $version', style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: 8),
                const Text('Asıl uygulama işlevleri bu çalışmanın kapsamı dışındadır.',
                    textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      );
}
