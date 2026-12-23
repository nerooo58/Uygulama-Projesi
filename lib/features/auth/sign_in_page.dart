import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/auth/auth_error_message.dart';
import '../../core/auth/auth_service.dart';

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
  bool _registering = false;
  bool _busy = false;
  bool _obscurePassword = true;
  String? _error;
  String? _message;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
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
                'Hesabınız oluşturuldu. E-posta adresinizi doğrulayın.',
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
    appBar: AppBar(title: const Text('Uygulama Projesi')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_outline, size: 52),
                  const SizedBox(height: 16),
                  Text(
                    _registering ? 'Hesap oluşturun' : 'Giriş yapın',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment<bool>(
                        value: false,
                        label: Text('Giriş'),
                        icon: Icon(Icons.login),
                      ),
                      ButtonSegment<bool>(
                        value: true,
                        label: Text('Kayıt'),
                        icon: Icon(Icons.person_add_alt),
                      ),
                    ],
                    selected: {_registering},
                    onSelectionChanged: _busy ? null : _changeMode,
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'E-posta',
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateEmail,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    textInputAction: _registering
                        ? TextInputAction.next
                        : TextInputAction.done,
                    autofillHints: _registering
                        ? const [AutofillHints.newPassword]
                        : const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: 'Parola',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? 'Parolayı göster'
                            : 'Parolayı gizle',
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility
                              : Icons.visibility_off,
                        ),
                      ),
                    ),
                    validator: _validatePassword,
                    onFieldSubmitted: (_) => _busy ? null : _submit(),
                  ),
                  if (_registering) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _confirmPasswordController,
                      obscureText: _obscurePassword,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        labelText: 'Parolayı doğrulayın',
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) => value != _passwordController.text
                          ? 'Parolalar eşleşmiyor.'
                          : null,
                      onFieldSubmitted: (_) => _busy ? null : _submit(),
                    ),
                  ],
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
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_registering ? 'Kayıt ol' : 'Giriş yap'),
                  ),
                  if (!_registering)
                    TextButton(
                      onPressed: _busy ? null : _sendPasswordReset,
                      child: const Text('Parolamı unuttum'),
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Uygulamaya erişmek için e-posta adresi doğrulanmış olmalıdır.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
