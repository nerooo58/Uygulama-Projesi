import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/media/media_upload_service.dart';
import '../../core/theme/premium_theme.dart';

class ProfileImageCropPage extends StatefulWidget {
  const ProfileImageCropPage({
    required this.photo,
    required this.isBanner,
    super.key,
  });

  final PickedPhotoData photo;
  final bool isBanner;

  @override
  State<ProfileImageCropPage> createState() => _ProfileImageCropPageState();
}

class _ProfileImageCropPageState extends State<ProfileImageCropPage> {
  final GlobalKey _cropBoundaryKey = GlobalKey();
  final TransformationController _transformController =
      TransformationController();

  double _imageAspectRatio = 1.0;
  double _lastCropWidth = 0;
  double _lastCropHeight = 0;
  double _baseDisplayWidth = 0;
  double _baseDisplayHeight = 0;
  double _zoomFactor = 1.0;
  bool _applying = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_syncZoomFromController);
    _decodeDimensions();
  }

  @override
  void dispose() {
    _transformController.removeListener(_syncZoomFromController);
    _transformController.dispose();
    super.dispose();
  }

  void _decodeDimensions() {
    try {
      // decodeImageFromList has no onError parameter in this SDK; decode
      // failures (e.g. corrupt bytes) surface as an async zone error from
      // the internal codec future, so guard the call with a zone and keep
      // the default 1:1 ratio instead of crashing the page.
      runZonedGuarded(
        () {
          ui.decodeImageFromList(widget.photo.bytes, (ui.Image image) {
            final w = image.width;
            final h = image.height;
            image.dispose();
            if (!mounted || w <= 0 || h <= 0) return;
            setState(() {
              _imageAspectRatio = w / h;
              _lastCropWidth = 0;
              _lastCropHeight = 0;
            });
          });
        },
        (_, _) {
          // Keep default 1:1 ratio if dimensions cannot be pre-decoded.
        },
      );
    } catch (_) {
      // Keep default 1:1 ratio if dimensions cannot be pre-decoded.
    }
  }
        });
      }, onError: (_, _) {
        // Keep the default 1:1 ratio when the image cannot be decoded
        // (e.g. corrupt bytes). decodeImageFromList reports failures via
        // this callback, not synchronously, so without it the error would
        // surface as an unhandled zone error.
      });
    } catch (_) {
      // Keep default 1:1 ratio if dimensions cannot be pre-decoded.
    }
  }

  void _syncZoomFromController() {
    final nextScale = _transformController.value
        .getMaxScaleOnAxis()
        .clamp(0.75, 4.0);
    if ((nextScale - _zoomFactor).abs() >= 0.02 && mounted) {
      setState(() => _zoomFactor = nextScale);
    }
  }

  void _ensureInitialTransform({
    required double cropWidth,
    required double cropHeight,
    required double displayWidth,
    required double displayHeight,
  }) {
    if ((_lastCropWidth - cropWidth).abs() < 0.5 &&
        (_lastCropHeight - cropHeight).abs() < 0.5 &&
        (_baseDisplayWidth - displayWidth).abs() < 0.5 &&
        (_baseDisplayHeight - displayHeight).abs() < 0.5) {
      return;
    }
    final hadCropSize = _lastCropWidth > 0;
    _lastCropWidth = cropWidth;
    _lastCropHeight = cropHeight;
    _baseDisplayWidth = displayWidth;
    _baseDisplayHeight = displayHeight;
    _resetTransform(
      cropWidth: cropWidth,
      cropHeight: cropHeight,
      displayWidth: displayWidth,
      displayHeight: displayHeight,
    );
    // The confirm button is disabled while _lastCropWidth <= 0, which is
    // only assigned here during build. On the first layout (0 -> cropWidth)
    // schedule a rebuild so the button becomes enabled; without this it
    // stays disabled forever because build never re-runs on its own.
    if (!hadCropSize && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _resetTransform({
    double? cropWidth,
    double? cropHeight,
    double? displayWidth,
    double? displayHeight,
  }) {
    final cw = cropWidth ?? _lastCropWidth;
    final ch = cropHeight ?? _lastCropHeight;
    final dw = displayWidth ?? _baseDisplayWidth;
    final dh = displayHeight ?? _baseDisplayHeight;
    if (cw <= 0 || ch <= 0 || dw <= 0 || dh <= 0) return;
    final dx = (cw - dw) / 2;
    final dy = (ch - dh) / 2;
    _transformController.value = Matrix4.translationValues(dx, dy, 0);
    _zoomFactor = 1.0;
  }

  void _applySliderZoom(double nextZoom) {
    if (_lastCropWidth <= 0 || _lastCropHeight <= 0) return;
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    if (currentScale <= 0) return;
    final ratio = nextZoom / currentScale;
    final cx = _lastCropWidth / 2;
    final cy = _lastCropHeight / 2;
    final delta = Matrix4.translationValues(cx, cy, 0)
      ..multiply(Matrix4.diagonal3Values(ratio, ratio, 1))
      ..multiply(Matrix4.translationValues(-cx, -cy, 0));
    _transformController.value = delta.multiplied(_transformController.value);
  }

  Future<PickedPhotoData> _captureCroppedPng(double cropWidth) async {
    final boundary =
        _cropBoundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) {
      throw const MediaUploadException(
        'Kırpma alanı hazırlanamadı. Lütfen tekrar deneyin.',
        code: 'crop-boundary-missing',
      );
    }

    final targetWidth = widget.isBanner ? 1120.0 : 640.0;
    final preferredRatio = (targetWidth / math.max(cropWidth, 1.0)).clamp(
      1.25,
      2.75,
    );

    Future<PickedPhotoData> encodeAtRatio(double ratio) async {
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          throw const MediaUploadException(
            'Kırpılan fotoğraf oluşturulamadı.',
            code: 'crop-encode-failed',
          );
        }
        final bytes = byteData.buffer.asUint8List();
        return PickedPhotoData(
          bytes: bytes,
          filename: _croppedFilename(),
          extension: 'png',
        );
      } finally {
        image.dispose();
      }
    }

    var cropped = await encodeAtRatio(preferredRatio);
    if (cropped.bytes.length > MediaUploadService.maxFileSizeBytes &&
        preferredRatio > 1.25) {
      cropped = await encodeAtRatio(1.25);
    }
    MediaUploadService.validatePhoto(cropped);
    return cropped;
  }

  String _croppedFilename() {
    final raw = widget.photo.filename.trim();
    final dot = raw.lastIndexOf('.');
    final base = dot > 0 ? raw.substring(0, dot) : (raw.isEmpty ? 'profile' : raw);
    final suffix = widget.isBanner ? 'banner_cropped.png' : 'avatar_cropped.png';
    return '${base}_$suffix';
  }

  Future<void> _confirmCrop(double cropWidth) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _errorMessage = null;
    });
    try {
      final cropped = await _captureCroppedPng(cropWidth);
      if (!mounted) return;
      Navigator.of(context).pop(cropped);
    } on MediaUploadException catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.diagnosticMessage);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _errorMessage = 'Fotoğraf kırpılamadı. Lütfen tekrar deneyin.',
      );
    } finally {
      if (mounted) {
        setState(() => _applying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetAspect = widget.isBanner ? 2.8 : 1.0;

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: const Key('profile-image-crop-page'),
        backgroundColor: PremiumTheme.midnight,
        appBar: AppBar(
          backgroundColor: const Color(0xFF0B0E1D),
          foregroundColor: const Color(0xFFF4F5FF),
          title: Text(
            widget.isBanner ? 'Banner Konumlandır' : 'Fotoğrafı Kırp',
          ),
          actions: [
            TextButton(
              key: const Key('profile-crop-reset-button'),
              onPressed: _applying
                  ? null
                  : () {
                      setState(() {
                        _errorMessage = null;
                        _resetTransform();
                      });
                    },
              child: const Text('Sıfırla'),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: FilledButton(
                key: const Key('profile-crop-confirm-button'),
                onPressed: _applying || _lastCropWidth <= 0
                    ? null
                    : () => unawaited(_confirmCrop(_lastCropWidth)),
                child: _applying
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Uygula'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxW = math.max(160.0, constraints.maxWidth - 32);
              final maxH = math.max(140.0, constraints.maxHeight - 164);
              var cropWidth = math.min(maxW, 460.0);
              var cropHeight = cropWidth / targetAspect;
              if (cropHeight > maxH) {
                cropHeight = maxH;
                cropWidth = cropHeight * targetAspect;
              }

              final boxAspect = cropWidth / math.max(cropHeight, 1.0);
              late final double displayWidth;
              late final double displayHeight;
              if (_imageAspectRatio >= boxAspect) {
                displayHeight = cropHeight;
                displayWidth = displayHeight * _imageAspectRatio;
              } else {
                displayWidth = cropWidth;
                displayHeight = displayWidth / math.max(_imageAspectRatio, 0.1);
              }

              _ensureInitialTransform(
                cropWidth: cropWidth,
                cropHeight: cropHeight,
                displayWidth: displayWidth,
                displayHeight: displayHeight,
              );

              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.isBanner
                              ? 'Banner görünümü için görseli sürükleyip yakınlaştırın.'
                              : 'Daire içine sığdırmak için görseli sürükleyip yakınlaştırın.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: PremiumTheme.mutedText,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: cropWidth,
                          height: cropHeight,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                key: _cropBoundaryKey,
                                child: ClipRect(
                                  child: ColoredBox(
                                    color: const Color(0xFF0A0D1A),
                                    child: InteractiveViewer(
                                      key: const Key('profile-crop-viewer'),
                                      transformationController:
                                          _transformController,
                                      constrained: false,
                                      boundaryMargin: EdgeInsets.all(
                                        math.max(cropWidth, cropHeight) * 0.45,
                                      ),
                                      minScale: 0.75,
                                      maxScale: 4.0,
                                      child: SizedBox(
                                        width: displayWidth,
                                        height: displayHeight,
                                        child: Image.memory(
                                          widget.photo.bytes,
                                          fit: BoxFit.cover,
                                          gaplessPlayback: true,
                                          errorBuilder: (_, _, _) => Container(
                                            color: const Color(0xFF161C34),
                                            alignment: Alignment.center,
                                            child: const Icon(
                                              Icons.image_outlined,
                                              color: PremiumTheme.cyan,
                                              size: 48,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _CropGuidePainter(
                                    isBanner: widget.isBanner,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            const Icon(
                              Icons.zoom_out_rounded,
                              size: 18,
                              color: PremiumTheme.mutedText,
                            ),
                            Expanded(
                              child: Slider(
                                key: const Key('profile-crop-zoom-slider'),
                                value: _zoomFactor.clamp(0.75, 4.0),
                                min: 0.75,
                                max: 4.0,
                                activeColor: PremiumTheme.cyan,
                                onChanged: _applying ? null : _applySliderZoom,
                              ),
                            ),
                            const Icon(
                              Icons.zoom_in_rounded,
                              size: 18,
                              color: PremiumTheme.cyan,
                            ),
                          ],
                        ),
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFFF718A),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CropGuidePainter extends CustomPainter {
  const _CropGuidePainter({required this.isBanner});

  final bool isBanner;

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = PremiumTheme.cyan.withValues(alpha: 0.85);

    if (isBanner) {
      canvas.drawRect(Offset.zero & size, borderPaint);
      return;
    }

    final scrimPath = Path()
      ..addRect(Offset.zero & size)
      ..addOval(Offset.zero & size)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrimPath,
      Paint()..color = const Color(0x88040610),
    );
    canvas.drawOval((Offset.zero & size).deflate(0.8), borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CropGuidePainter oldDelegate) =>
      oldDelegate.isBanner != isBanner;
}
