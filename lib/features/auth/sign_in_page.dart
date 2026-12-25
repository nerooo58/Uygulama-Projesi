import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/auth/auth_service.dart';
import '../../core/theme/premium_theme.dart';

class SignInPage extends StatefulWidget {
  const SignInPage({required this.auth, super.key});

  final AuthService auth;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _obscurePassword = ValueNotifier<bool>(true);
  bool _registering = false;
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _obscurePassword.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty || !email.contains('@') || email.endsWith('@')) {
      return 'Geçerli bir e-posta adresi girin.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    if (value == null || value.isEmpty) return 'Parolanızı girin.';
    if (_registering && value.length < 8) {
      return 'Parola en az 8 karakter olmalıdır.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      if (_registering) {
        await widget.auth.createAccount(
          email: _emailController.text,
          password: _passwordController.text,
        );
        if (mounted) {
          setState(
            () => _message =
                'Hesabınız oluşturuldu. Doğrulama bağlantısı gönderildi.',
          );
        }
      } else {
        await widget.auth.signIn(
          email: _emailController.text,
          password: _passwordController.text,
        );
      }
    } on FirebaseAuthException catch (exception) {
      if (mounted) {
        final message = _registering && widget.auth.currentUser != null
            ? authVerificationErrorMessage(exception)
            : authErrorMessage(exception.code);
        setState(() => _error = message);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              'İşlem tamamlanamadı (Teşhis kodu: ${error.runtimeType}). Bağlantınızı kontrol edip yeniden deneyin.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendPasswordReset() async {
    final emailError = _validateEmail(_emailController.text);
    if (emailError != null) {
      setState(() {
        _error = emailError;
        _message = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.auth.sendPasswordResetEmail(_emailController.text);
      if (mounted) {
        setState(
          () => _message =
              'Adres kayıtlıysa parola sıfırlama e-postası gönderildi.',
        );
      }
    } on FirebaseAuthException catch (exception) {
      if (mounted) {
        setState(() => _error = authErrorMessage(exception.code));
      }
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

  void _changeMode(Set<bool> selection) {
    setState(() {
      _registering = selection.single;
      _error = null;
      _message = null;
    });
  }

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
    ),
    body: Theme(
      data: PremiumTheme.darkTheme,
      child: PremiumBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                child: PremiumEntrance(
                  child: PremiumGlassPanel(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PremiumBrandHeader(
                            icon: Icons.lock_person_rounded,
                            eyebrow: 'GÜVENLİ ERİŞİM',
                            title: _registering
                                ? 'Hesap oluşturun'
                                : 'Giriş yapın',
                            subtitle:
                                'Kişisel alanınıza güvenle devam edin.',
                          ),
                          const SizedBox(height: 26),
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment<bool>(
                                value: false,
                                label: Text('Giriş'),
                                icon: Icon(Icons.login_rounded),
                              ),
                              ButtonSegment<bool>(
                                value: true,
                                label: Text('Kayıt'),
                                icon: Icon(Icons.person_add_alt_1_rounded),
                              ),
                            ],
                            selected: {_registering},
                            onSelectionChanged: _busy ? null : _changeMode,
                          ),
                          const SizedBox(height: 22),
                          TextFormField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'E-posta',
                              prefixIcon: Icon(Icons.alternate_email),
                            ),
                            validator: _validateEmail,
                          ),
                          const SizedBox(height: 14),
                          ValueListenableBuilder<bool>(
                            valueListenable: _obscurePassword,
                            builder: (context, obscure, _) => Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _passwordController,
                                  obscureText: obscure,
                                  textInputAction: _registering
                                      ? TextInputAction.next
                                      : TextInputAction.done,
                                  autofillHints: _registering
                                      ? const [AutofillHints.newPassword]
                                      : const [AutofillHints.password],
                                  decoration: InputDecoration(
                                    labelText: 'Parola',
                                    prefixIcon: const Icon(Icons.key_rounded),
                                    suffixIcon: IconButton(
                                      tooltip: obscure
                                          ? 'Parolayı göster'
                                          : 'Parolayı gizle',
                                      onPressed: () =>
                                          _obscurePassword.value = !obscure,
                                      icon: Icon(
                                        obscure
                                            ? Icons.visibility_rounded
                                            : Icons.visibility_off_rounded,
                                      ),
                                    ),
                                  ),
                                  validator: _validatePassword,
                                  onFieldSubmitted: (_) =>
                                      _busy ? null : _submit(),
                                ),
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.topCenter,
                                  child: _registering
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 14,
                                          ),
                                          child: TextFormField(
                                            controller:
                                                _confirmPasswordController,
                                            obscureText: obscure,
                                            textInputAction:
                                                TextInputAction.done,
                                            decoration: const InputDecoration(
                                              labelText: 'Parolayı doğrulayın',
                                              prefixIcon: Icon(
                                                Icons.verified_user_outlined,
                                              ),
                                            ),
                                            validator: (value) =>
                                                value != _passwordController.text
                                                ? 'Parolalar eşleşmiyor.'
                                                : null,
                                            onFieldSubmitted: (_) =>
                                                _busy ? null : _submit(),
                                          ),
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 190),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.94,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                            child: _error != null
                                ? Padding(
                                    key: ValueKey<String>('err-$_error'),
                                    padding: const EdgeInsets.only(top: 16),
                                    child: _StatusMessage(
                                      text: _error!,
                                      isError: true,
                                    ),
                                  )
                                : (_message != null
                                      ? Padding(
                                          key: ValueKey<String>(
                                            'msg-$_message',
                                          ),
                                          padding: const EdgeInsets.only(
                                            top: 16,
                                          ),
                                          child: _StatusMessage(
                                            text: _message!,
                                          ),
                                        )
                                      : const SizedBox.shrink()),
                          ),
                          const SizedBox(height: 22),
                          PremiumGradientButton(
                            onPressed: _busy ? null : _submit,
                            child: _busy
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: PremiumTheme.midnight,
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _registering
                                            ? Icons.person_add_alt_1_rounded
                                            : Icons.arrow_forward_rounded,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 9),
                                      Text(_registering ? 'Kayıt ol' : 'Giriş yap'),
                                    ],
                                  ),
                          ),
                          if (!_registering)
                            Center(
                              child: EnanoPressable(
                                enabled: !_busy,
                                child: TextButton.icon(
                                  onPressed: _busy ? null : _sendPasswordReset,
                                  icon: const Icon(
                                    Icons.lock_reset_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Parolamı unuttum'),
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'Uygulamaya erişmek için e-posta adresi doğrulanmış olmalıdır.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: PremiumTheme.mutedText,
                              height: 1.45,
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
    ),
  );
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: (isError ? const Color(0xFFFF718A) : PremiumTheme.cyan)
          .withValues(alpha: .10),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: (isError ? const Color(0xFFFF718A) : PremiumTheme.cyan)
            .withValues(alpha: .30),
      ),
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
