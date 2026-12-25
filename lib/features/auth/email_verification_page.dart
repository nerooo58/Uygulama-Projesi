import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/auth/auth_service.dart';
import '../../core/theme/premium_theme.dart';

class EmailVerificationPage extends StatefulWidget {
  const EmailVerificationPage({
    required this.auth,
    this.cooldownDuration = const Duration(seconds: 60),
    super.key,
  });

  final AuthService auth;
  final Duration cooldownDuration;

  @override
  State<EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<EmailVerificationPage> {
  bool _busy = false;
  bool _manualActionStarted = false;
  String? _error;
  String? _message;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    unawaited(widget.auth.ensureTurkishLanguageCode());
    widget.auth.initialVerificationState.addListener(
      _onInitialVerificationChanged,
    );
    _applyInitialVerificationState(
      widget.auth.initialVerificationState.value,
      notifyWithSetState: false,
    );
  }

  @override
  void dispose() {
    widget.auth.initialVerificationState.removeListener(
      _onInitialVerificationChanged,
    );
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _onInitialVerificationChanged() {
    if (!mounted || _manualActionStarted) return;
    _applyInitialVerificationState(
      widget.auth.initialVerificationState.value,
      notifyWithSetState: true,
    );
  }

  void _applyInitialVerificationState(
    InitialVerificationState? state, {
    required bool notifyWithSetState,
  }) {
    if (state == null) return;

    void apply() {
      switch (state.phase) {
        case InitialVerificationPhase.sending:
          _error = null;
          _message = 'Doğrulama bağlantısı gönderiliyor…';
        case InitialVerificationPhase.sent:
          _error = null;
          _message =
              'Doğrulama bağlantısı gönderildi. Gelen kutusu ve Spam/Gereksiz klasörünü kontrol edin.';
          final sentAt = state.sentAt;
          final remaining = sentAt == null
              ? widget.cooldownDuration.inSeconds
              : widget.cooldownDuration.inSeconds -
                    DateTime.now().difference(sentAt).inSeconds;
          if (remaining > 0) {
            _startCooldown(seconds: remaining, notify: false);
          }
        case InitialVerificationPhase.failed:
          _message = null;
          _error =
              state.errorMessage ??
              'Doğrulama e-postası gönderilemedi. Tekrar deneyin.';
          if (state.errorCode == 'too-many-requests') {
            _startCooldown(
              seconds: widget.cooldownDuration.inSeconds,
              notify: false,
            );
          }
      }
    }

    if (notifyWithSetState) {
      setState(apply);
    } else {
      apply();
    }
  }

  void _startCooldown({int? seconds, bool notify = true}) {
    final targetSeconds = seconds ?? widget.cooldownDuration.inSeconds;
    if (targetSeconds <= 0) return;
    _cooldownTimer?.cancel();
    if (notify) {
      setState(() => _cooldownSeconds = targetSeconds);
    } else {
      _cooldownSeconds = targetSeconds;
    }
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        _cooldownTimer = null;
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _refreshStatus() async {
    _manualActionStarted = true;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.auth.refreshCurrentUser();
      if (!mounted) return;
      if (widget.auth.currentUser?.emailVerified == true) {
        setState(() => _message = 'E-posta doğrulandı. Yönlendiriliyorsunuz…');
      } else {
        setState(
          () => _message =
              'Doğrulama henüz tamamlanmadı. Gelen kutusu ve Spam/Gereksiz klasörünü kontrol edin.',
        );
      }
    } on FirebaseAuthException catch (exception) {
      if (!mounted) return;
      setState(() => _error = authVerificationErrorMessage(exception));
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error =
            'Hesap durumu yenilenemedi (Teşhis kodu: ${error.runtimeType}). Bağlantınızı kontrol edip tekrar deneyin.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendVerification() async {
    if (_busy || _cooldownSeconds > 0) return;
    _manualActionStarted = true;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.auth.sendVerificationEmail();
      if (!mounted) return;
      setState(() {
        _message =
            'Doğrulama bağlantısı gönderildi. Gelen kutusu ve Spam/Gereksiz klasörünü kontrol edin.';
      });
      _startCooldown();
    } on FirebaseAuthException catch (exception) {
      if (!mounted) return;
      setState(() => _error = authVerificationErrorMessage(exception));
      if (exception.code == 'too-many-requests' && _cooldownSeconds == 0) {
        _startCooldown();
      }
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error =
            'Doğrulama e-postası gönderilemedi (Teşhis kodu: ${error.runtimeType}). Bağlantınızı kontrol edip tekrar deneyin.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    _manualActionStarted = true;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.auth.signOut();
      if (mounted) setState(() => _message = 'Oturum kapatıldı.');
    } on FirebaseAuthException catch (exception) {
      if (mounted) setState(() => _error = authErrorMessage(exception.code));
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'Oturum kapatılamadı (Teşhis kodu: ${error.runtimeType}).',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.auth.currentUser?.email ?? 'e-posta adresiniz';
    final initialSending =
        !_manualActionStarted &&
        widget.auth.initialVerificationState.value?.phase ==
            InitialVerificationPhase.sending;
    final resendDisabled = _busy || _cooldownSeconds > 0 || initialSending;
    final resendLabel = _cooldownSeconds > 0
        ? 'Tekrar Gönder ($_cooldownSeconds sn)'
        : 'Tekrar Gönder';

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
                          const PremiumBrandHeader(
                            icon: Icons.mark_email_unread_rounded,
                            eyebrow: 'SON BİR ADIM',
                            title: 'E-posta adresinizi doğrulayın',
                            subtitle: 'Hesabınızı etkinleştirmek üzeresiniz.',
                          ),
                          const SizedBox(height: 24),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .045),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: .10),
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
                                    'Gelen kutusu ve Spam/Gereksiz klasörünü kontrol edin. '
                                    'Doğrulama tamamlanana kadar uygulama özelliklerine erişim kapalıdır.',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 16),
                            _VerificationStatus(
                              key: const Key('verification-error-box'),
                              text: _error!,
                              isError: true,
                            ),
                          ],
                          if (_message != null) ...[
                            const SizedBox(height: 16),
                            _VerificationStatus(
                              key: const Key('verification-message-box'),
                              text: _message!,
                            ),
                          ],
                          const SizedBox(height: 24),
                          PremiumGradientButton(
                            key: const Key('check-verification-button'),
                            onPressed: _busy ? null : _refreshStatus,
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
                            key: const Key('resend-verification-button'),
                            onPressed: resendDisabled
                                ? null
                                : _resendVerification,
                            icon: const Icon(Icons.outgoing_mail),
                            label: Text(
                              resendLabel,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _busy ? null : _signOut,
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Çıkış yap'),
                          ),
                          if (_busy || initialSending) ...[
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
  const _VerificationStatus({
    required this.text,
    this.isError = false,
    super.key,
  });

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final accent = isError ? const Color(0xFFFF718A) : PremiumTheme.cyan;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: .30)),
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
