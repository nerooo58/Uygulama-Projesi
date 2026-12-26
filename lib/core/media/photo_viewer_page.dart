import 'package:flutter/material.dart';

import '../theme/premium_theme.dart';

/// Full-screen pinch/pan photo viewer for chat and channel photos.
class PhotoViewerPage extends StatelessWidget {
  const PhotoViewerPage({
    required this.imageUrl,
    this.caption,
    super.key,
  });

  final String imageUrl;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final cleanCaption = caption?.trim() ?? '';

    return Theme(
      data: PremiumTheme.darkTheme,
      child: Scaffold(
        key: const Key('photo-viewer-page'),
        backgroundColor: const Color(0xFF04060E),
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: InteractiveViewer(
                  key: const Key('photo-viewer-interactive'),
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    cacheWidth: (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0))
                        .clamp(720.0, 1440.0)
                        .round(),
                    loadingBuilder: (context, child, loadingProgress) {
                      if (loadingProgress == null) return child;
                      return const Center(
                        child: CircularProgressIndicator(
                          color: PremiumTheme.cyan,
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.broken_image_outlined,
                            size: 46,
                            color: PremiumTheme.mutedText,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Fotoğraf yüklenemedi.',
                            style: TextStyle(
                              color: Color(0xFFE6E9F8),
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                right: 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xCC11152D),
                    border: Border.all(color: const Color(0x3DFFFFFF)),
                  ),
                  child: IconButton(
                    key: const Key('photo-viewer-close-button'),
                    tooltip: 'Kapat',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFFF6F7FF),
                    ),
                  ),
                ),
              ),
              if (cleanCaption.isNotEmpty)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xD90E1226),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0x2EFFFFFF)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Text(
                        cleanCaption,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFF4F5FF),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
