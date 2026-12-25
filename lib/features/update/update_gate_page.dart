import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/premium_theme.dart';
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

  late UpdateDownloadController _controller;
  bool _installing = false;
  String? _installError;

  @override
  void initState() {
    super.initState();
    _controller = widget.service.downloadController;
    unawaited(_controller.prepareForManifest(widget.manifest));
  }

  @override
  void didUpdateWidget(covariant UpdateGatePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _controller = widget.service.downloadController;
    }
    if (oldWidget.service != widget.service ||
        oldWidget.manifest.versionCode != widget.manifest.versionCode ||
        oldWidget.manifest.sha256 != widget.manifest.sha256) {
      unawaited(_controller.prepareForManifest(widget.manifest));
    }
  }

  Future<void> _download() async {
    if (_installing || _controller.state.isActive) return;
    setState(() => _installError = null);
    try {
      await _controller.startOrAttachDownload(widget.manifest);
    } catch (_) {
      // Failure state and diagnostic text are surfaced via _controller.state.
    }
  }

  Future<void> _install(File apk) async {
    if (_installing || _controller.state.isActive) return;
    setState(() {
      _installing = true;
      _installError = null;
    });
    try {
      final allowed =
          await _installer.invokeMethod<bool>('canInstallPackages') ?? false;
      if (!allowed) {
        await _installer.invokeMethod<void>('openUnknownSourcesSettings');
        if (mounted) {
          setState(
            () => _installError =
                'Android ayarlarında bu uygulama için bilinmeyen uygulama yükleme iznini verin, sonra “Kurulumu Başlat” düğmesine yeniden dokunun.',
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
          () => _installError =
              'Android paket yükleyicisi açılamadı. Yeniden deneyin.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _installError = 'Android yükleyicisi açılamadı: ${error.message}',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _installError = 'Güncelleme kuruluma hazırlanamadı: $error',
        );
      }
      unawaited(_controller.prepareForManifest(widget.manifest));
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  String _phaseHeadline(UpdateDownloadState state) => switch (state.phase) {
    UpdateDownloadPhase.checkingCache => 'Önbellek SHA-256 ile kontrol ediliyor…',
    UpdateDownloadPhase.downloading =>
      'Güncelleme paketi indiriliyor… (Arka planda devam eder)',
    UpdateDownloadPhase.verifying => 'SHA-256 bütünlüğü doğrulanıyor…',
    UpdateDownloadPhase.ready => 'Güncelleme indirildi, kuruluma hazır',
    UpdateDownloadPhase.failed => 'İndirme tamamlanamadı',
    UpdateDownloadPhase.idle => 'Güncelleme indirilmeye hazır',
  };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !widget.mandatory,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          title: Text(
            widget.mandatory ? 'Zorunlu güncelleme' : 'Yeni güncelleme',
          ),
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
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                    child: PremiumEntrance(
                      child: PremiumGlassPanel(
                        padding: const EdgeInsets.all(24),
                        child: AnimatedBuilder(
                          animation: _controller,
                          builder: (context, _) {
                            final state = _controller.state;
                            final isCurrentManifest =
                                state.versionCode == null ||
                                state.versionCode ==
                                    widget.manifest.versionCode;
                            final effectiveState = isCurrentManifest
                                ? state
                                : const UpdateDownloadState.idle();
                            final isBusy =
                                _installing || effectiveState.isActive;
                            final displayError =
                                _installError ??
                                (effectiveState.phase ==
                                        UpdateDownloadPhase.failed
                                    ? 'İndirme/doğrulama başarısız: ${effectiveState.errorMessage ?? ''}'
                                    : null);

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                PremiumBrandHeader(
                                  icon: effectiveState.isReady
                                      ? Icons.verified_rounded
                                      : Icons.system_update_rounded,
                                  eyebrow: widget.mandatory
                                      ? 'GÜVENLİ GÜNCELLEME ZORUNLU'
                                      : 'YENİ SÜRÜM MEVCUT',
                                  title: widget.mandatory
                                      ? 'Devam etmek için güncelleyin'
                                      : 'Yeni sürüm hazır',
                                  subtitle:
                                      'Yüklü: ${widget.currentVersion}  •  Yeni: ${widget.manifest.version} (+${widget.manifest.versionCode})',
                                ),
                                if (widget
                                    .manifest
                                    .releaseNotes
                                    .isNotEmpty) ...[
                                  const SizedBox(height: 18),
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: .045,
                                      ),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: .10,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      widget.manifest.releaseNotes,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodyMedium,
                                    ),
                                  ),
                                ],
                                if (effectiveState.isActive) ...[
                                  const SizedBox(height: 18),
                                  _DownloadProgressCard(
                                    key: const Key('update-progress-card'),
                                    headline: _phaseHeadline(effectiveState),
                                    progress: effectiveState.progress,
                                    percent: effectiveState.percent,
                                    sizeText:
                                        effectiveState.totalBytes != null &&
                                            effectiveState.totalBytes! > 0
                                        ? '${_formatMb(effectiveState.receivedBytes)} / ${_formatMb(effectiveState.totalBytes!)} MB'
                                        : '${_formatMb(effectiveState.receivedBytes)} MB indirildi',
                                  ),
                                ],
                                if (effectiveState.isReady) ...[
                                  const SizedBox(height: 18),
                                  _StatusBanner(
                                    key: const Key('update-ready-box'),
                                    text: effectiveState.fromCache
                                        ? 'Güncelleme indirildi, kuruluma hazır (Önbellekten SHA-256 doğrulandı)'
                                        : 'Güncelleme indirildi, kuruluma hazır',
                                  ),
                                ],
                                if (displayError != null) ...[
                                  const SizedBox(height: 16),
                                  _StatusBanner(
                                    key: const Key('update-error-box'),
                                    text: displayError,
                                    isError: true,
                                  ),
                                ],
                                const SizedBox(height: 22),
                                if (effectiveState.isReady)
                                  PremiumGradientButton(
                                    key: const Key('start-install-button'),
                                    onPressed: _installing
                                        ? null
                                        : () => _install(
                                            effectiveState.apkFile!,
                                          ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_installing)
                                          const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: PremiumTheme.midnight,
                                            ),
                                          )
                                        else
                                          const Icon(
                                            Icons.install_mobile_rounded,
                                            size: 20,
                                          ),
                                        const SizedBox(width: 9),
                                        const Text('Kurulumu Başlat'),
                                      ],
                                    ),
                                  )
                                else
                                  PremiumGradientButton(
                                    key: const Key('start-download-button'),
                                    onPressed: isBusy ? null : _download,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isBusy)
                                          const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: PremiumTheme.midnight,
                                            ),
                                          )
                                        else
                                          const Icon(
                                            Icons.download_rounded,
                                            size: 20,
                                          ),
                                        const SizedBox(width: 9),
                                        Text(
                                          isBusy
                                              ? (effectiveState.phase ==
                                                        UpdateDownloadPhase
                                                            .verifying
                                                    ? 'Doğrulanıyor…'
                                                    : 'İndiriliyor…')
                                              : (effectiveState.phase ==
                                                        UpdateDownloadPhase
                                                            .failed
                                                    ? 'Tekrar İndir'
                                                    : 'Güncellemeyi İndir'),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (!widget.mandatory) ...[
                                  const SizedBox(height: 10),
                                  EnanoPressable(
                                    enabled: !_installing,
                                    child: TextButton(
                                      onPressed: _installing
                                          ? null
                                          : widget.onContinue,
                                      child: const Text('Daha sonra'),
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Text(
                                  'APK dosyası enano-update-${widget.manifest.versionCode}.apk olarak saklanır ve kurulum öncesi SHA-256 ile doğrulanır.',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: PremiumTheme.mutedText),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            );
                          },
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
}

class _DownloadProgressCard extends StatelessWidget {
  const _DownloadProgressCard({
    required this.headline,
    required this.progress,
    required this.percent,
    required this.sizeText,
    super.key,
  });

  final String headline;
  final double? progress;
  final int? percent;
  final String sizeText;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .045),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: PremiumTheme.cyan.withValues(alpha: .28)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          headline,
          style: const TextStyle(
            color: Color(0xFFF4F5FF),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            key: const Key('update-progress-bar'),
            value: progress,
            minHeight: 8,
            backgroundColor: Colors.white.withValues(alpha: .10),
            valueColor: const AlwaysStoppedAnimation<Color>(PremiumTheme.cyan),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              sizeText,
              key: const Key('update-progress-bytes'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: PremiumTheme.mutedText),
            ),
            if (percent != null)
              Text(
                '%$percent',
                key: const Key('update-progress-percent'),
                style: const TextStyle(
                  color: PremiumTheme.cyan,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.text, this.isError = false, super.key});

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
          fontWeight: isError ? FontWeight.w500 : FontWeight.w600,
        ),
      ),
    );
  }
}

class UpdateCheckDiagnosticBanner extends StatelessWidget {
  const UpdateCheckDiagnosticBanner({
    required this.error,
    required this.onRetry,
    required this.onDismiss,
    super.key,
  });

  final String error;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: PremiumTheme.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFFB74D).withValues(alpha: .45),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFFFFD180),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Güncelleme kontrolü başarısız oldu: $error',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFFFE5B4), fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: const Text('Yenile'),
          ),
          IconButton(
            tooltip: 'Kapat',
            onPressed: onDismiss,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: PremiumTheme.mutedText,
            ),
          ),
        ],
      ),
    ),
  );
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
    backgroundColor: Colors.transparent,
    body: Theme(
      data: PremiumTheme.darkTheme,
      child: PremiumBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: PremiumGlassPanel(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const PremiumBrandHeader(
                        icon: Icons.cloud_off_rounded,
                        eyebrow: 'SÜRÜM KONTROLÜ',
                        title: 'Sürüm sunucusuna erişilemiyor',
                        subtitle:
                            'Güncelleme gerekip gerekmediği doğrulanamadı. İnternet bağlantınızı kontrol edip yeniden deneyin.',
                      ),
                      const SizedBox(height: 14),
                      Text(
                        error,
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      PremiumGradientButton(
                        onPressed: onRetry,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.refresh_rounded, size: 20),
                            SizedBox(width: 8),
                            Text('Yeniden dene'),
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
  );
}
