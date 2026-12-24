import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/auth/auth_service.dart';
import '../../core/theme/premium_theme.dart';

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
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('E-posta doğrulama'),
        backgroundColor: Colors.transparent,
        foregroundColor: const Color(0xFFF4F5FF),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Theme(
        data: PremiumTheme.darkTheme,
        child: PremiumBackground(
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                  child: PremiumEntrance(
                    child: PremiumGlassPanel(
                      padding: const EdgeInsets.all(26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PremiumBrandHeader(
                            icon: Icons.mark_email_unread_rounded,
                            eyebrow: 'SON BİR ADIM',
                            title: 'E-posta adresinizi doğrulayın',
                            subtitle: 'Hesabınızı etkinleştirmek üzeresiniz.',
                          ),
                          const SizedBox(height: 24),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(.045),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withOpacity(.10),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.mail_outline_rounded,
                                  color: PremiumTheme.cyan,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    '$email adresine gönderilen doğrulama bağlantısını açın. '
                                    'Doğrulama tamamlanana kadar uygulama özelliklerine erişim kapalıdır.',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _VerificationStatus(text: _error!, isError: true),
                          ],
                          if (_message != null) ...[
                            const SizedBox(height: 16),
                            _VerificationStatus(text: _message!),
                          ],
                          const SizedBox(height: 24),
                          PremiumGradientButton(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    widget.auth.refreshCurrentUser,
                                    'Hesap durumu yenilendi.',
                                  ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.refresh_rounded),
                                SizedBox(width: 9),
                                Flexible(
                                  child: Text(
                                    'Doğruladım, yeniden kontrol et',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 11),
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    widget.auth.sendVerificationEmail,
                                    'Doğrulama e-postası gönderildi. Gelen kutunuzu kontrol edin.',
                                  ),
                            icon: const Icon(Icons.outgoing_mail),
                            label: const Text(
                              'Doğrulama e-postasını yeniden gönder',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () => _run(
                                    widget.auth.signOut,
                                    'Oturum kapatıldı.',
                                  ),
                            icon: const Icon(Icons.logout_rounded),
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
            ),
          ),
        ),
      ),
    );
  }
}

class _VerificationStatus extends StatelessWidget {
  const _VerificationStatus({required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? const Color(0xFFFF718A) : PremiumTheme.cyan;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withOpacity(.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withOpacity(.30)),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: isError ? const Color(0xFFFFA3B2) : const Color(0xFF9EF2E8),
        ),
      ),
    );
  }
}
