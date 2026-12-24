import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import '../../firebase_options.dart';
import 'auth_gate.dart';

class FirebaseAuthBootstrap extends StatefulWidget {
  const FirebaseAuthBootstrap({required this.version, super.key});

  final String version;

  @override
  State<FirebaseAuthBootstrap> createState() => _FirebaseAuthBootstrapState();
}

class _FirebaseAuthBootstrapState extends State<FirebaseAuthBootstrap> {
  late Future<FirebaseApp> _initialization;

  @override
  void initState() {
    super.initState();
    _initialization = _initializeFirebase();
  }

  Future<FirebaseApp> _initializeFirebase() =>
      Firebase.initializeApp(options: DefaultFirebaseOptions.android);

  void _retry() {
    setState(() => _initialization = _initializeFirebase());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<FirebaseApp>(
    future: _initialization,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.hasError) {
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off, size: 48),
                  const SizedBox(height: 16),
                  const Text(
                    'Firebase başlatılamadı. Bağlantınızı kontrol edip yeniden deneyin.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Yeniden dene'),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return StartupVersionScope(
        version: widget.version,
        child: const AuthGate(),
      );
    },
  );
}
