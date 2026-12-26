import 'package:flutter/material.dart';

import '../theme/premium_theme.dart';
import 'photo_viewer_page.dart';

/// Renders an active 24h chat/channel photo thumbnail (tap to open [PhotoViewerPage])
/// or a sleek local placeholder when [isExpired] is true (without fetching from network).
class ChatPhotoAttachment extends StatelessWidget {
  const ChatPhotoAttachment({
    required this.messageId,
    required this.imageUrl,
    required this.isExpired,
    this.caption,
    this.maxWidth = 240,
    super.key,
  });

  final String messageId;
  final String imageUrl;
  final bool isExpired;
  final String? caption;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (isExpired) {
      return Container(
        key: Key('expired-photo-$messageId'),
        constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 170),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0x88101529),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x389AA5C7)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.hide_image_outlined,
              size: 18,
              color: PremiumTheme.mutedText,
            ),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Fotoğrafın süresi doldu (24 saat)',
                style: TextStyle(
                  color: PremiumTheme.mutedText,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      key: Key('chat-photo-thumb-$messageId'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PhotoViewerPage(imageUrl: imageUrl, caption: caption),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: 230,
            minWidth: 150,
            minHeight: 110,
          ),
          child: DecoratedBox(
            decoration: const BoxDecoration(color: Color(0xFF0B0F20)),
            child: Image.network(
              imageUrl,
              fit: BoxFit.cover,
              cacheWidth: (maxWidth * MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0))
                  .clamp(220.0, 640.0)
                  .round(),
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return const SizedBox(
                  width: 190,
                  height: 140,
                  child: Center(
                    child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: PremiumTheme.cyan,
                      ),
                    ),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) => const SizedBox(
                width: 190,
                height: 120,
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.broken_image_outlined,
                        size: 26,
                        color: PremiumTheme.mutedText,
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Fotoğraf yüklenemedi',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: PremiumTheme.mutedText,
                          fontSize: 11.5,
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
    );
  }
}
