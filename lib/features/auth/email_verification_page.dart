import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/auth/auth_service.dart';

class EmailVerificationPage extends StatefulWidget {
  const EmailVerificationPage({required this.auth, super.key});

  final AuthService auth;

  @override
  State<EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<EmailVerificationPage> {
  bool _busy = false;
  String? _error;
  String? _message;

  Future<void> _run(
    Future<void> Function() operation,
    String successMessage,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await operation();
      if (mounted) setState(() => _message = successMessage);
    } on FirebaseAuthException catch (exception) {
      if (mounted) setState(() => _error = authErrorMessage(exception.code));
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'İşlem tamamlanamadı. Bağlantınızı kontrol edip yeniden deneyin.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.auth.currentUser?.email ?? 'e-posta adresiniz';
    return Scaffold(
      appBar: AppBar(title: const Text('E-posta doğrulama')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.mark_email_unread_outlined, size: 56),
                  const SizedBox(height: 20),
                  Text(
                    'E-posta adresinizi doğrulayın',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$email adresine gönderilen doğrulama bağlantısını açın. '
                    'Doğrulama tamamlanana kadar uygulama özelliklerine erişim kapalıdır.',
                    textAlign: TextAlign.center,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (_message != null) ...[
                    const SizedBox(height: 16),
                    Text(_message!, textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            widget.auth.refreshCurrentUser,
                            'Hesap durumu yenilendi.',
                          ),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Doğruladım, yeniden kontrol et'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            widget.auth.sendVerificationEmail,
                            'Doğrulama e-postası gönderildi. Gelen kutunuzu kontrol edin.',
                          ),
                    icon: const Icon(Icons.outgoing_mail),
                    label: const Text('Doğrulama e-postasını yeniden gönder'),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.auth.signOut, 'Oturum kapatıldı.'),
                    icon: const Icon(Icons.logout),
                    label: const Text('Çıkış yap'),
                  ),
                  if (_busy) ...[
                    const SizedBox(height: 12),
                    const Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
