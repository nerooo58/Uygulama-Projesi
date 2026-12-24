import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/update/update_manifest.dart';
import '../../core/update/update_service.dart';

class UpdateGatePage extends StatefulWidget {
  const UpdateGatePage({
    required this.manifest,
    required this.mandatory,
    required this.currentVersion,
    required this.service,
    required this.onContinue,
    super.key,
  });

  final UpdateManifest manifest;
  final bool mandatory;
  final String currentVersion;
  final UpdateService service;
  final VoidCallback onContinue;

  @override
  State<UpdateGatePage> createState() => _UpdateGatePageState();
}

class _UpdateGatePageState extends State<UpdateGatePage> {
  static const _installer = MethodChannel(
    'com.nerooo58.mobileapp/package_installer',
  );
  bool _busy = false;
  bool _downloaded = false;
  String? _message;
  File? _apk;

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      _apk = await widget.service.downloadAndVerify(widget.manifest);
      if (mounted) setState(() => _downloaded = true);
    } catch (error) {
      if (mounted) {
        setState(() => _message = 'İndirme/doğrulama başarısız: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    final apk = _apk;
    if (apk == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final allowed =
          await _installer.invokeMethod<bool>('canInstallPackages') ?? false;
      if (!allowed) {
        await _installer.invokeMethod<void>('openUnknownSourcesSettings');
        if (mounted) {
          setState(
            () => _message =
                'Android ayarlarında bu uygulama için bilinmeyen uygulama yükleme iznini verin, sonra “Kurulumu aç” düğmesine yeniden dokunun.',
          );
        }
        return;
      }
      await widget.service.recordPendingInstall(widget.manifest, apk);
      final opened = await _installer.invokeMethod<bool>('installApk', {
        'path': apk.path,
      });
      if (opened != true && mounted) {
        setState(
          () => _message =
              'Android paket yükleyicisi açılamadı. Yeniden deneyin.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _message = 'Android yükleyicisi açılamadı: ${error.message}',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = 'Güncelleme kuruluma hazırlanamadı: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !widget.mandatory,
      child: Scaffold(
        appBar: AppBar(title: const Text('Güncelleme gerekli')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.system_update_alt,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      widget.mandatory
                          ? 'Devam etmek için güncelleyin'
                          : 'Yeni sürüm hazır',
                      style: theme.textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Yüklü: ${widget.currentVersion}  •  Yeni: ${widget.manifest.version}',
                      textAlign: TextAlign.center,
                    ),
                    if (widget.manifest.releaseNotes.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        widget.manifest.releaseNotes,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (_busy) const Center(child: CircularProgressIndicator()),
                    if (_message != null) ...[
                      Text(
                        _message!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (!_downloaded)
                      FilledButton.icon(
                        onPressed: _busy ? null : _download,
                        icon: const Icon(Icons.download),
                        label: const Text('APK’yi indir ve doğrula'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _busy ? null : _install,
                        icon: const Icon(Icons.install_mobile),
                        label: const Text('Kurulumu aç'),
                      ),
                    if (!widget.mandatory) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy ? null : widget.onContinue,
                        child: const Text('Daha sonra'),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'APK SHA-256 ile doğrulanır. Kurulum Android’in kullanıcı onaylı paket yükleyicisi üzerinden yapılır.',
                      style: theme.textTheme.bodySmall,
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
}

class UpdateCheckFailure extends StatelessWidget {
  const UpdateCheckFailure({
    required this.error,
    required this.onRetry,
    super.key,
  });

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 56),
              const SizedBox(height: 16),
              Text(
                'Sürüm sunucusuna erişilemiyor',
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              const Text(
                'Güncelleme gerekip gerekmediği güvenli biçimde doğrulanamadı. İnternet bağlantınızı kontrol edip yeniden deneyin.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                error,
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Yeniden dene'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
