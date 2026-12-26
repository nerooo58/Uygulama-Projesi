import 'package:flutter/material.dart';

import 'profile_model.dart';

const _profileBackgroundGradients = <String, LinearGradient>{
  'violet': LinearGradient(
    colors: [Color(0xFF512C9B), Color(0xFFB13A88)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
  'cyan': LinearGradient(
    colors: [Color(0xFF075A80), Color(0xFF1DB7B8)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
  'pink': LinearGradient(
    colors: [Color(0xFF762750), Color(0xFFE44A9D)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
  'sunset': LinearGradient(
    colors: [Color(0xFFB36A35), Color(0xFFD83D70)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
  'ocean': LinearGradient(
    colors: [Color(0xFF073C67), Color(0xFF317CC4)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
  'graphite': LinearGradient(
    colors: [Color(0xFF292D42), Color(0xFF596179)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  ),
};

const _bannerScrimDecoration = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x0A000000), Color(0x52000000)],
  ),
);

class ProfileBanner extends StatelessWidget {
  const ProfileBanner({
    required this.background,
    required this.pattern,
    this.bannerUrl,
    this.height = 112,
    this.borderRadius,
    super.key,
  });

  final String background;
  final String pattern;
  final String? bannerUrl;
  final double height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final gradient =
        _profileBackgroundGradients[background] ??
        _profileBackgroundGradients[ProfileAvatarCatalog.defaultBackground]!;
    final resolvedBannerUrl = bannerUrl?.trim();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    final bannerCacheWidth = (480 * dpr).round();
    final bannerCacheHeight = (height * dpr).clamp(80, 512).round();
    final content = SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: gradient),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (pattern != 'solid')
              RepaintBoundary(
                child: CustomPaint(
                  painter: _AvatarPatternPainter(pattern: pattern),
                ),
              ),
            if (resolvedBannerUrl != null && resolvedBannerUrl.isNotEmpty)
              Image.network(
                resolvedBannerUrl,
                fit: BoxFit.cover,
                cacheWidth: bannerCacheWidth,
                cacheHeight: bannerCacheHeight,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            const DecoratedBox(decoration: _bannerScrimDecoration),
          ],
        ),
      ),
    );
    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: content);
    }
    return content;
  }
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    required this.character,
    required this.background,
    required this.pattern,
    required this.badge,
    required this.size,
    this.photoUrl,
    this.circular = false,
    super.key,
  });

  final String character;
  final String background;
  final String pattern;
  final String badge;
  final double size;
  final String? photoUrl;
  final bool circular;

  static const _characters = <String, IconData>{
    'astronaut': Icons.rocket_launch_rounded,
    'fox': Icons.pets_rounded,
    'cat': Icons.face_3_rounded,
    'robot': Icons.smart_toy_rounded,
    'owl': Icons.nightlight_round,
    'alien': Icons.auto_awesome_rounded,
  };

  static const _badges = <String, IconData>{
    'spark': Icons.auto_awesome_rounded,
    'star': Icons.star_rounded,
    'bolt': Icons.bolt_rounded,
    'crown': Icons.workspace_premium_rounded,
    'moon': Icons.nightlight_round,
  };

  @override
  Widget build(BuildContext context) {
    final gradient =
        _profileBackgroundGradients[background] ??
        _profileBackgroundGradients[ProfileAvatarCatalog.defaultBackground]!;
    final characterIcon =
        _characters[character] ??
        _characters[ProfileAvatarCatalog.defaultCharacter]!;
    final badgeIcon = _badges[badge];
    final theme = Theme.of(context);
    final resolvedPhotoUrl = photoUrl?.trim();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    final decodeDim = (size * dpr).clamp(32.0, 320.0).round();

    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? size / 2 : size * .32),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: gradient),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pattern != 'solid')
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _AvatarPatternPainter(pattern: pattern),
                  ),
                ),
              Center(
                child: Icon(
                  characterIcon,
                  size: size * .48,
                  color: const Color(0xF0FFFFFF),
                ),
              ),
              if (resolvedPhotoUrl != null && resolvedPhotoUrl.isNotEmpty)
                Image.network(
                  resolvedPhotoUrl,
                  fit: BoxFit.cover,
                  cacheWidth: decodeDim,
                  cacheHeight: decodeDim,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              if (badgeIcon != null)
                Positioned(
                  right: size * .06,
                  bottom: size * .06,
                  child: Container(
                    width: size * .30,
                    height: size * .30,
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor.withValues(
                        alpha: .85,
                      ),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xCCFFFFFF)),
                    ),
                    child: Icon(
                      badgeIcon,
                      size: size * .17,
                      color: Colors.white,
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

class _AvatarPatternPainter extends CustomPainter {
  const _AvatarPatternPainter({required this.pattern});

  final String pattern;

  static final Paint _strokePaint = Paint()
    ..color = const Color(0x2BFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.3;

  static final Paint _dotPaint = Paint()
    ..color = const Color(0x3BFFFFFF)
    ..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    switch (pattern) {
      case 'diagonal':
        const step = 14.0;
        for (var x = -size.height; x < size.width + size.height; x += step) {
          canvas.drawLine(
            Offset(x, size.height),
            Offset(x + size.height, 0),
            _strokePaint,
          );
        }
      case 'dots':
        const step = 12.0;
        for (var x = step / 2; x < size.width; x += step) {
          for (var y = step / 2; y < size.height; y += step) {
            canvas.drawCircle(Offset(x, y), 1.4, _dotPaint);
          }
        }
      case 'rings':
        final center = Offset(size.width / 2, size.height / 2);
        for (var radius = size.width * .18; radius < size.width; radius += 12) {
          canvas.drawCircle(center, radius, _strokePaint);
        }
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarPatternPainter oldDelegate) =>
      oldDelegate.pattern != pattern;
}
