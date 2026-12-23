import 'dart:ui';

import 'package:flutter/material.dart';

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
      dividerColor: Colors.white.withOpacity(.12),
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
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withOpacity(.055),
        labelStyle: const TextStyle(color: mutedText),
        hintStyle: const TextStyle(color: mutedText),
        prefixIconColor: mutedText,
        suffixIconColor: mutedText,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withOpacity(.15)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withOpacity(.15)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: cyan, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFFF718A)),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFFF718A), width: 1.5),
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
          side: BorderSide(color: Colors.white.withOpacity(.24)),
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
    );
  }
}

/// Full-bleed atmospheric gradient with softly blurred neon light blooms.
class PremiumBackground extends StatelessWidget {
  const PremiumBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF11152F), PremiumTheme.midnight, Color(0xFF111027)],
            stops: [0, .52, 1],
          ),
        ),
      ),
      Positioned(
        top: -145,
        right: -100,
        child: _GlowOrb(color: PremiumTheme.pink.withOpacity(.30), size: 320),
      ),
      Positioned(
        bottom: -165,
        left: -130,
        child: _GlowOrb(color: PremiumTheme.cyan.withOpacity(.25), size: 350),
      ),
      Positioned(
        top: 270,
        left: 150,
        child: _GlowOrb(color: const Color(0xFF875CFF).withOpacity(.15), size: 220),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black.withOpacity(.04), Colors.black.withOpacity(.20)],
          ),
        ),
      ),
      child,
    ],
  );
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ImageFiltered(
    imageFilter: ImageFilter.blur(sigmaX: 65, sigmaY: 65),
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    ),
  );
}

/// Translucent, blurred card surface for grouping related content.
class PremiumGlassPanel extends StatelessWidget {
  const PremiumGlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(24),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: PremiumTheme.panel.withOpacity(.76),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white.withOpacity(.13)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(.22),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: child,
      ),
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
          boxShadow: [
            BoxShadow(
              color: PremiumTheme.cyan.withOpacity(.22),
              blurRadius: 28,
              offset: const Offset(0, 9),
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

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onPressed == null ? .52 : 1,
    child: Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: PremiumTheme.accentGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: onPressed == null
              ? const []
              : [
                  BoxShadow(
                    color: PremiumTheme.pink.withOpacity(.20),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
        ),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: DefaultTextStyle.merge(
                  style: const TextStyle(
                    color: PremiumTheme.midnight,
                    fontWeight: FontWeight.w800,
                  ),
                  child: IconTheme.merge(
                    data: const IconThemeData(color: PremiumTheme.midnight),
                    child: child,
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

/// Subtle one-shot reveal without allocating or disposing an animation controller.
class PremiumEntrance extends StatelessWidget {
  const PremiumEntrance({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 520),
    curve: Curves.easeOutCubic,
    child: child,
    builder: (context, value, animatedChild) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, 16 * (1 - value)),
        child: animatedChild,
      ),
    ),
  );
}
