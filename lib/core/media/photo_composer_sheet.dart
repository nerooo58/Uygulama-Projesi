import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/premium_theme.dart';
import 'cloudinary_config.dart';
import 'media_upload_service.dart';
import 'photo_quota_repository.dart';

typedef PhotoMessageSender =
    Future<void> Function({
      required String caption,
      required String imageUrl,
      required DateTime imageExpiresAt,
    });

/// Bottom sheet used by both DM and Server channel `+` buttons to pick, preview,
/// check daily 15-photo quota, upload to Cloudinary (`enano/chat_24h`), and send.
Future<bool> showPhotoComposerSheet({
  required BuildContext context,
  required String currentUid,
  required MediaUploadDataSource mediaService,
  required PhotoQuotaDataSource quotaRepository,
  required PhotoMessageSender onSendPhoto,
  String initialCaption = '',
  DateTime Function()? nowProvider,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xF711152D),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _PhotoComposerSheet(
      currentUid: currentUid,
      mediaService: mediaService,
      quotaRepository: quotaRepository,
      onSendPhoto: onSendPhoto,
      initialCaption: initialCaption,
      nowProvider: nowProvider,
    ),
  );
  return sent == true;
}

class _PhotoComposerSheet extends StatefulWidget {
  const _PhotoComposerSheet({
    required this.currentUid,
    required this.mediaService,
    required this.quotaRepository,
    required this.onSendPhoto,
    this.initialCaption = '',
    this.nowProvider,
  });

  final String currentUid;
  final MediaUploadDataSource mediaService;
  final PhotoQuotaDataSource quotaRepository;
  final PhotoMessageSender onSendPhoto;
  final String initialCaption;
  final DateTime Function()? nowProvider;

  @override
  State<_PhotoComposerSheet> createState() => _PhotoComposerSheetState();
}

class _PhotoComposerSheetState extends State<_PhotoComposerSheet> {
  late final TextEditingController _captionController;

  PhotoQuotaState? _quota;
  bool _loadingQuota = true;
  bool _picking = false;
  bool _sending = false;
  PickedPhotoData? _selectedPhoto;
  String? _error;

  @override
  void initState() {
    super.initState();
    _captionController = TextEditingController(text: widget.initialCaption);
    unawaited(_loadQuota());
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  Future<void> _loadQuota() async {
    setState(() {
      _loadingQuota = true;
      _error = null;
    });
    try {
      final quota = await widget.quotaRepository.getTodayQuota(
        widget.currentUid,
      );
      if (!mounted) return;
      setState(() {
        _quota = quota;
        _loadingQuota = false;
      });
    } on PhotoQuotaException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingQuota = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingQuota = false;
        _error = 'Günlük fotoğraf kotası okunamadı.';
      });
    }
  }

  Future<void> _pick(PhotoPickSource source) async {
    if (_picking || _sending) return;
    if (!widget.mediaService.isConfigured) {
      setState(() => _error = CloudinaryConfig.notConfiguredMessage);
      return;
    }
    if (_quota?.isExhausted == true) {
      setState(() => _error = 'Günlük 15 fotoğraf hakkınız doldu.');
      return;
    }

    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await widget.mediaService.pickPhoto(source);
      if (!mounted) return;
      setState(() {
        _picking = false;
        if (picked != null) {
          _selectedPhoto = picked;
        }
      });
    } on MediaUploadException catch (error) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Fotoğraf seçilemedi. Lütfen tekrar deneyin.';
      });
    }
  }

  Future<void> _uploadAndSend() async {
    final photo = _selectedPhoto;
    if (photo == null || _sending || _picking) return;
    if (!widget.mediaService.isConfigured) {
      setState(() => _error = CloudinaryConfig.notConfiguredMessage);
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });

    try {
      final latestQuota = await widget.quotaRepository.getTodayQuota(
        widget.currentUid,
      );
      if (latestQuota.isExhausted) {
        if (!mounted) return;
        setState(() {
          _quota = latestQuota;
          _sending = false;
          _error = 'Günlük 15 fotoğraf hakkınız doldu.';
        });
        return;
      }

      final url = await widget.mediaService.uploadPhoto(
        photo: photo,
        folder: CloudinaryConfig.chatFolder,
      );
      final updatedQuota = await widget.quotaRepository.consumeQuotaSlot(
        widget.currentUid,
      );
      final now = (widget.nowProvider?.call() ?? DateTime.now()).toUtc();
      final expiresAt = now.add(PhotoQuotaLimits.chatPhotoLifetime);
      await widget.onSendPhoto(
        caption: _captionController.text.trim(),
        imageUrl: url,
        imageExpiresAt: expiresAt,
      );
      if (!mounted) return;
      setState(() {
        _quota = updatedQuota;
        _sending = false;
      });
      Navigator.of(context).pop(true);
    } on MediaUploadException catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error.diagnosticMessage;
      });
    } on PhotoQuotaException catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = error.diagnosticMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Fotoğraf gönderilemedi. Lütfen tekrar deneyin.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final quota = _quota;
    final remaining = quota?.remaining ?? PhotoQuotaLimits.dailyLimit;
    final isConfigured = widget.mediaService.isConfigured;
    final quotaExhausted = quota?.isExhausted == true;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, 12, 18, 18 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              key: const Key('photo-composer-sheet'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x40FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.photo_library_outlined,
                      size: 20,
                      color: PremiumTheme.cyan,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Fotoğraf Gönder',
                        style: TextStyle(
                          color: Color(0xFFF4F5FF),
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    DecoratedBox(
                      key: const Key('photo-quota-badge'),
                      decoration: BoxDecoration(
                        color: quotaExhausted
                            ? const Color(0x28FF4F7A)
                            : const Color(0x2255E6E0),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: quotaExhausted
                              ? const Color(0x66FF4F7A)
                              : const Color(0x5555E6E0),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Text(
                          _loadingQuota
                              ? 'Kota kontrolü...'
                              : 'Bugün kalan: $remaining/${PhotoQuotaLimits.dailyLimit}',
                          style: TextStyle(
                            color: quotaExhausted
                                ? const Color(0xFFFF8AA1)
                                : PremiumTheme.cyan,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Yalnızca JPG, JPEG, PNG veya WEBP (en fazla 5 MB). Sohbet fotoğrafları 24 saat sonra otomatik gizlenir.',
                  style: TextStyle(
                    color: PremiumTheme.mutedText,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                if (!isConfigured) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('photo-config-warning'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x28FF4F7A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x52FF4F7A)),
                    ),
                    child: const Text(
                      CloudinaryConfig.notConfiguredMessage,
                      style: TextStyle(
                        color: Color(0xFFFFB2C2),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ] else if (quotaExhausted) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('photo-quota-exhausted-warning'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x28FF4F7A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x52FF4F7A)),
                    ),
                    child: const Text(
                      'Günlük 15 fotoğraf hakkınız doldu.',
                      style: TextStyle(
                        color: Color(0xFFFFB2C2),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('photo-composer-error'),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: const Color(0x28FF4F7A),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0x52FF4F7A)),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xFFFFB2C2),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_selectedPhoto != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0D1C),
                          border: Border.all(color: const Color(0x2EFFFFFF)),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Image.memory(
                          _selectedPhoto!.bytes,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const SizedBox(
                            height: 120,
                            child: Center(
                              child: Icon(
                                Icons.image_outlined,
                                color: PremiumTheme.cyan,
                                size: 36,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_selectedPhoto!.filename} • ${MediaUploadService.formatSizeLabel(_selectedPhoto!.sizeBytes)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: PremiumTheme.mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _sending
                            ? null
                            : () => setState(() => _selectedPhoto = null),
                        child: const Text('Değiştir'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('photo-caption-input'),
                    controller: _captionController,
                    enabled: !_sending,
                    maxLines: 2,
                    maxLength: 500,
                    style: const TextStyle(
                      color: Color(0xFFF5F7FF),
                      fontSize: 14.5,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Açıklama (isteğe bağlı)',
                      hintText: 'Fotoğrafa bir not ekleyin...',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 14),
                  PremiumGradientButton(
                    key: const Key('photo-send-button'),
                    onPressed:
                        (_sending ||
                            _picking ||
                            !isConfigured ||
                            quotaExhausted)
                        ? null
                        : () => unawaited(_uploadAndSend()),
                    child: _sending
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: PremiumTheme.midnight,
                            ),
                          )
                        : const Text('Fotoğrafı Gönder'),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: _SourceButton(
                          key: const Key('photo-pick-gallery-button'),
                          icon: Icons.photo_library_outlined,
                          label: 'Galeriden Seç',
                          enabled:
                              !_picking &&
                              !_sending &&
                              isConfigured &&
                              !quotaExhausted,
                          onTap: () => unawaited(_pick(PhotoPickSource.gallery)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _SourceButton(
                          key: const Key('photo-pick-camera-button'),
                          icon: Icons.camera_alt_outlined,
                          label: 'Kamera',
                          enabled:
                              !_picking &&
                              !_sending &&
                              isConfigured &&
                              !quotaExhausted,
                          onTap: () => unawaited(_pick(PhotoPickSource.camera)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceButton extends StatelessWidget {
  const _SourceButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => EnanoPressable(
    enabled: enabled,
    child: Material(
      color: enabled ? const Color(0x1E55E6E0) : const Color(0x14FFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: enabled ? const Color(0x6655E6E0) : const Color(0x22FFFFFF),
        ),
      ),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 26,
                color: enabled ? PremiumTheme.cyan : PremiumTheme.mutedText,
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: enabled
                      ? const Color(0xFFF4F5FF)
                      : PremiumTheme.mutedText,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
