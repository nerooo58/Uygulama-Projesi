import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/profile/app_settings_store.dart';

/// Reusable colors and Material theme for the premium dark visual system.
abstract final class PremiumTheme {
  static const Color midnight = Color(0xFF090B1B);
  static const Color deepIndigo = Color(0xFF11152D);
  static const Color panel = Color(0xFF171A35);
  static const Color cyan = Color(0xFF55E6E0);
  static const Color pink = Color(0xFFFF4FCB);
  static const Color mutedText = Color(0xFFB7BED7);

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [pink, Color(0xFFB45DFF), cyan],
  );

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      primary: cyan,
      onPrimary: midnight,
      secondary: pink,
      onSecondary: midnight,
      surface: panel,
      onSurface: Color(0xFFF4F5FF),
      error: Color(0xFFFF718A),
      onError: Color(0xFF230810),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: midnight,
      canvasColor: midnight,
      dividerColor: const Color(0x1FFFFFFF),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Color(0xFFF4F5FF),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: Color(0xFFF4F5FF),
          fontWeight: FontWeight.w700,
          letterSpacing: -.4,
        ),
        titleLarge: TextStyle(
          color: Color(0xFFF4F5FF),
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: Color(0xFFF4F5FF),
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(color: Color(0xFFE6E9F8), height: 1.5),
        bodyMedium: TextStyle(color: mutedText, height: 1.5),
        labelLarge: TextStyle(fontWeight: FontWeight.w700),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Color(0x0EFFFFFF),
        labelStyle: TextStyle(color: mutedText),
        hintStyle: TextStyle(color: mutedText),
        prefixIconColor: mutedText,
        suffixIconColor: mutedText,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 17),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: Color(0x26FFFFFF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: Color(0x26FFFFFF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: cyan, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: Color(0xFFFF718A)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          borderSide: BorderSide(color: Color(0xFFFF718A), width: 1.5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: cyan,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFF4F5FF),
          side: const BorderSide(color: Color(0x3DFFFFFF)),
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: cyan),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: panel,
        contentTextStyle: TextStyle(color: Color(0xFFF4F5FF)),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: _EnanoPageTransitionsBuilder(),
          TargetPlatform.iOS: _EnanoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: _EnanoPageTransitionsBuilder(),
          TargetPlatform.linux: _EnanoPageTransitionsBuilder(),
          TargetPlatform.macOS: _EnanoPageTransitionsBuilder(),
          TargetPlatform.windows: _EnanoPageTransitionsBuilder(),
        },
      ),
    );
  }
}

class _EnanoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _EnanoPageTransitionsBuilder();

  static final _slideTween = Tween<Offset>(
    begin: const Offset(0.06, 0),
    end: Offset.zero,
  );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (animation.status == AnimationStatus.completed) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: const Interval(0, 0.78, curve: Curves.easeOutCubic),
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: _slideTween.animate(curved),
      child: FadeTransition(opacity: curved, child: child),
    );
  }
}

/// Tactile press wrapper with a short GPU-friendly scale (0.96) and light haptic.
///
/// Uses [Listener] so taps continue to flow cleanly to nested InkWell/Buttons.
class EnanoPressable extends StatefulWidget {
  const EnanoPressable({
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.96,
    this.enableHaptic = true,
    super.key,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;
  final bool enableHaptic;

  @override
  State<EnanoPressable> createState() => _EnanoPressableState();
}

class _EnanoPressableState extends State<EnanoPressable> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (!mounted || _pressed == next) return;
    setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.enabled
        ? (_) {
            _setPressed(true);
            if (widget.enableHaptic && AppSettingsStore.shared.hapticEnabled) {
              HapticFeedback.lightImpact();
            }
          }
        : null,
    onPointerUp: (_) => _setPressed(false),
    onPointerCancel: (_) => _setPressed(false),
    child: AnimatedScale(
      scale: widget.enabled && _pressed ? widget.pressedScale : 1,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: widget.child,
    ),
  );
}

/// Crisp vector ENANO 'E' mark matching the Android adaptive launcher icon.
class EnanoLogoMark extends StatelessWidget {
  const EnanoLogoMark({this.size = 76, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _EnanoLogoPainter()),
    ),
  );
}

class _EnanoLogoPainter extends CustomPainter {
  static const _gradient = LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    colors: [Color(0xFFFF4FCB), Color(0xFF8F7DFF), Color(0xFF39D8F5)],
    stops: [0.0, 0.48, 1.0],
  );

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 108.0;
    final sy = size.height / 108.0;

    final path = Path()
      ..moveTo(39.5 * sx, 27 * sy)
      ..lineTo(75.5 * sx, 27 * sy)
      ..arcToPoint(
        Offset(75.5 * sx, 38 * sy),
        radius: Radius.elliptical(5.5 * sx, 5.5 * sy),
      )
      ..lineTo(48.2 * sx, 38 * sy)
      ..arcToPoint(
        Offset(48.2 * sx, 46.4 * sy),
        radius: Radius.elliptical(4.2 * sx, 4.2 * sy),
        clockwise: false,
      )
      ..lineTo(67.2 * sx, 46.4 * sy)
      ..arcToPoint(
        Offset(67.2 * sx, 57.4 * sy),
        radius: Radius.elliptical(5.5 * sx, 5.5 * sy),
      )
      ..lineTo(45.0 * sx, 57.4 * sy)
      ..arcToPoint(
        Offset(45.0 * sx, 65.8 * sy),
        radius: Radius.elliptical(4.2 * sx, 4.2 * sy),
        clockwise: false,
      )
      ..lineTo(69.5 * sx, 65.8 * sy)
      ..arcToPoint(
        Offset(69.5 * sx, 76.8 * sy),
        radius: Radius.elliptical(5.5 * sx, 5.5 * sy),
      )
      ..lineTo(31.2 * sx, 76.8 * sy)
      ..arcToPoint(
        Offset(25.5 * sx, 69.0 * sy),
        radius: Radius.elliptical(6.0 * sx, 6.0 * sy),
      )
      ..lineTo(33.8 * sx, 31.8 * sy)
      ..arcToPoint(
        Offset(39.5 * sx, 27 * sy),
        radius: Radius.elliptical(6.0 * sx, 6.0 * sy),
      )
      ..close();

    _fillPaint.shader = _gradient.createShader(Offset.zero & size);
    canvas.drawPath(path, _fillPaint);
  }

  @override
  bool shouldRepaint(covariant _EnanoLogoPainter oldDelegate) => false;
}

/// Full-bleed atmospheric gradient with softly diffused neon light blooms.
class PremiumBackground extends StatelessWidget {
  const PremiumBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(child: _PremiumBackdrop()),
      child,
    ],
  );
}

class _PremiumBackdrop extends StatelessWidget {
  const _PremiumBackdrop();

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: const [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF11152F),
              PremiumTheme.midnight,
              Color(0xFF111027),
            ],
            stops: [0, .52, 1],
          ),
        ),
      ),
      Positioned(
        top: -305,
        right: -260,
        child: _GlowOrb(color: PremiumTheme.pink, opacity: .28, size: 640),
      ),
      Positioned(
        bottom: -325,
        left: -290,
        child: _GlowOrb(color: PremiumTheme.cyan, opacity: .24, size: 670),
      ),
      Positioned(
        top: 110,
        left: -10,
        child: _GlowOrb(color: Color(0xFF875CFF), opacity: .14, size: 540),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x0A000000), Color(0x33000000)],
          ),
        ),
      ),
    ],
  );
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({
    required this.color,
    required this.opacity,
    required this.size,
  });

  final Color color;
  final double opacity;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            color.withValues(alpha: opacity),
            color.withValues(alpha: opacity * .42),
            color.withValues(alpha: 0),
          ],
          stops: const [0, .44, 1],
        ),
      ),
    ),
  );
}

/// Translucent dark-glass card surface without expensive BackdropFilter passes.
class PremiumGlassPanel extends StatelessWidget {
  const PremiumGlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(24),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  static const _decoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xDC1C2040), Color(0xD4141730)],
    ),
    borderRadius: BorderRadius.all(Radius.circular(26)),
    border: Border.fromBorderSide(BorderSide(color: Color(0x24FFFFFF))),
    boxShadow: [
      BoxShadow(
        color: Color(0x2A000000),
        blurRadius: 18,
        offset: Offset(0, 8),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: DecoratedBox(
      decoration: _decoration,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Shared icon-led brand heading for the authentication and home screens.
class PremiumBrandHeader extends StatelessWidget {
  const PremiumBrandHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    this.eyebrow,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? eyebrow;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          gradient: PremiumTheme.accentGradient,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x3855E6E0),
              blurRadius: 22,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Icon(icon, size: 36, color: PremiumTheme.midnight),
      ),
      if (eyebrow != null) ...[
        const SizedBox(height: 20),
        Text(
          eyebrow!.toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: PremiumTheme.cyan,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 2,
          ),
        ),
      ] else
        const SizedBox(height: 20),
      Text(
        title,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 25),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 9),
        Text(
          subtitle!,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ],
  );
}

/// High-contrast gradient call-to-action button with disabled-state handling.
class PremiumGradientButton extends StatelessWidget {
  const PremiumGradientButton({
    required this.onPressed,
    required this.child,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;

  static const _enabledDecoration = BoxDecoration(
    gradient: PremiumTheme.accentGradient,
    borderRadius: BorderRadius.all(Radius.circular(16)),
    boxShadow: [
      BoxShadow(
        color: Color(0x33FF4FCB),
        blurRadius: 22,
        offset: Offset(0, 8),
      ),
    ],
  );

  static const _disabledDecoration = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [Color(0x85FF4FCB), Color(0x85B45DFF), Color(0x8555E6E0)],
    ),
    borderRadius: BorderRadius.all(Radius.circular(16)),
  );

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground = enabled
        ? PremiumTheme.midnight
        : const Color(0x99090B1B);
    final button = Material(
      color: Colors.transparent,
      child: Ink(
        decoration: enabled ? _enabledDecoration : _disabledDecoration,
        child: InkWell(
          onTap: onPressed,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                  ),
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!enabled) {
      return button;
    }
    return EnanoPressable(child: button);
  }
}

/// Subtle one-shot reveal without Opacity saveLayer or looping controllers.
class PremiumEntrance extends StatelessWidget {
  const PremiumEntrance({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0.0, end: 1.0),
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
    child: RepaintBoundary(child: child),
    builder: (context, value, animatedChild) {
      if (value >= 1) return animatedChild!;
      final scale = 0.96 + (0.04 * value);
      return Transform.translate(
        offset: Offset(0, 12 * (1 - value)),
        child: Transform.scale(scale: scale, child: animatedChild),
      );
    },
  );
}
