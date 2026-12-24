import 'package:flutter/material.dart';

import 'profile_model.dart';

const _profileBackgroundGradients = <String, List<Color>>{
  'violet': [Color(0xFF512C9B), Color(0xFFB13A88)],
  'cyan': [Color(0xFF075A80), Color(0xFF1DB7B8)],
  'pink': [Color(0xFF762750), Color(0xFFE44A9D)],
  'sunset': [Color(0xFFB36A35), Color(0xFFD83D70)],
  'ocean': [Color(0xFF073C67), Color(0xFF317CC4)],
  'graphite': [Color(0xFF292D42), Color(0xFF596179)],
};

class ProfileBanner extends StatelessWidget {
  const ProfileBanner({
    required this.background,
    required this.pattern,
    this.height = 112,
    this.borderRadius,
    super.key,
  });

  final String background;
  final String pattern;
  final double height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final safeBackground = _profileBackgroundGradients.containsKey(background)
        ? background
        : ProfileAvatarCatalog.defaultBackground;
    final colors = _profileBackgroundGradients[safeBackground]!;
    final content = SizedBox(
      height: height,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (pattern != 'solid')
              RepaintBoundary(
                child: CustomPaint(
                  painter: _AvatarPatternPainter(pattern: pattern),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: .04),
                    Colors.black.withValues(alpha: .32),
                  ],
                ),
              ),
            ),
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
    this.circular = false,
    super.key,
  });

  final String character;
  final String background;
  final String pattern;
  final String badge;
  final double size;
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
    final safeBackground = _profileBackgroundGradients.containsKey(background)
        ? background
        : ProfileAvatarCatalog.defaultBackground;
    final safeCharacter = _characters.containsKey(character)
        ? character
        : ProfileAvatarCatalog.defaultCharacter;
    final colors = _profileBackgroundGradients[safeBackground]!;
    final badgeIcon = _badges[badge];
    final theme = Theme.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? size / 2 : size * .32),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: colors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (pattern != 'solid')
                CustomPaint(painter: _AvatarPatternPainter(pattern: pattern)),
              Center(
                child: Icon(
                  _characters[safeCharacter],
                  size: size * .48,
                  color: Colors.white.withValues(alpha: .94),
                ),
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
                      border: Border.all(
                        color: Colors.white.withValues(alpha: .8),
                      ),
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

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .17)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    switch (pattern) {
      case 'diagonal':
        const step = 14.0;
        for (var x = -size.height; x < size.width + size.height; x += step) {
          canvas.drawLine(
            Offset(x, size.height),
            Offset(x + size.height, 0),
            paint,
          );
        }
      case 'dots':
        const step = 12.0;
        final dotPaint = Paint()
          ..color = Colors.white.withValues(alpha: .23)
          ..style = PaintingStyle.fill;
        for (var x = step / 2; x < size.width; x += step) {
          for (var y = step / 2; y < size.height; y += step) {
            canvas.drawCircle(Offset(x, y), 1.4, dotPaint);
          }
        }
      case 'rings':
        final center = Offset(size.width / 2, size.height / 2);
        for (var radius = size.width * .18; radius < size.width; radius += 12) {
          canvas.drawCircle(center, radius, paint);
        }
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarPatternPainter oldDelegate) =>
      oldDelegate.pattern != pattern;
}
