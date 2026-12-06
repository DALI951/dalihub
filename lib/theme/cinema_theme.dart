import 'dart:math' as math;
import 'package:flutter/material.dart';

class CinemaColors {
  static const bg = Color(0xFF050508);
  static const bgElevated = Color(0xFF0B0B12);
  static const surface = Color(0xCC12121C);
  static const surfaceSolid = Color(0xFF12121C);
  static const surfaceBright = Color(0xFF1A1A28);
  static const border = Color(0x16FFFFFF);
  static const borderBright = Color(0x2DFFFFFF);
  static const text = Color(0xFFF5F5FA);
  static const textMuted = Color(0xA6E6E6F2);
  static const textDim = Color(0x6CE0E0EE);
  static const crimson = Color(0xFFF43F5E);
  static const crimsonDeep = Color(0xFFBE123C);
  static const gold = Color(0xFFFBBF24);
  static const mint = Color(0xFF34D399);
  static const sky = Color(0xFF38BDF8);
  static const violet = Color(0xFFA78BFA);
}

Color parseHexColor(String hex, {Color fallback = CinemaColors.crimson}) {
  final cleaned = hex.trim().replaceFirst('#', '');
  if (cleaned.length == 6) {
    final v = int.tryParse('FF$cleaned', radix: 16);
    if (v != null) return Color(v);
  } else if (cleaned.length == 8) {
    final v = int.tryParse(cleaned, radix: 16);
    if (v != null) return Color(v);
  }
  return fallback;
}

ThemeData buildCinemaTheme() {
  final scheme = const ColorScheme.dark(
    brightness: Brightness.dark,
    primary: CinemaColors.crimson,
    onPrimary: Colors.white,
    secondary: CinemaColors.gold,
    onSecondary: Color(0xFF140D02),
    tertiary: CinemaColors.sky,
    surface: CinemaColors.surfaceSolid,
    onSurface: CinemaColors.text,
    error: Color(0xFFFB7185),
    onError: Colors.black,
    outline: CinemaColors.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: CinemaColors.bg,
    canvasColor: CinemaColors.bgElevated,
    dividerColor: CinemaColors.border,
    splashColor: CinemaColors.crimson.withValues(alpha: 0.14),
    highlightColor: Colors.white.withValues(alpha: 0.05),
    cardTheme: CardThemeData(
      color: CinemaColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: CinemaColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.045),
      hintStyle: const TextStyle(color: CinemaColors.textDim, fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: CinemaColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: CinemaColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: CinemaColors.crimson, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: CinemaColors.surfaceBright,
      contentTextStyle: const TextStyle(color: CinemaColors.text, fontSize: 13.5),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: CinemaColors.borderBright),
      ),
    ),
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.1,
        color: CinemaColors.text,
        height: 1.05,
      ),
      headlineMedium: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.7,
        color: CinemaColors.text,
        height: 1.1,
      ),
      titleLarge: TextStyle(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: CinemaColors.text,
      ),
      titleMedium: TextStyle(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: CinemaColors.text,
      ),
      bodyMedium: TextStyle(
        color: CinemaColors.textMuted,
        height: 1.48,
      ),
      labelSmall: TextStyle(
        fontFamily: 'monospace',
        letterSpacing: 0.6,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Slow breathing nocturnal cinema backdrop with subtle volumetric aurora spotlights.
class CinemaBackdrop extends StatefulWidget {
  const CinemaBackdrop({super.key, required this.child});

  final Widget child;

  @override
  State<CinemaBackdrop> createState() => _CinemaBackdropState();
}

class _CinemaBackdropState extends State<CinemaBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 26),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: CinemaColors.bg)),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: reduce
                  ? CustomPaint(painter: _AuroraPainter(0.15))
                  : AnimatedBuilder(
                      animation: _ctrl,
                      builder: (_, _) => CustomPaint(
                        painter: _AuroraPainter(_ctrl.value),
                      ),
                    ),
            ),
          ),
        ),
        Positioned.fill(child: widget.child),
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = t * math.pi * 2;

    void orb(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    final minDim = math.max(size.width, size.height);
    orb(
      Offset(
        size.width * (0.18 + 0.08 * math.sin(angle)),
        size.height * (0.14 + 0.06 * math.cos(angle * 0.8)),
      ),
      minDim * 0.44,
      CinemaColors.crimson.withValues(alpha: 0.14),
    );
    orb(
      Offset(
        size.width * (0.86 + 0.06 * math.cos(angle * 1.1)),
        size.height * (0.22 + 0.08 * math.sin(angle * 0.7)),
      ),
      minDim * 0.46,
      CinemaColors.sky.withValues(alpha: 0.095),
    );
    orb(
      Offset(
        size.width * (0.52 + 0.1 * math.sin(angle * 0.6 + 1.8)),
        size.height * (0.86 + 0.05 * math.cos(angle)),
      ),
      minDim * 0.48,
      CinemaColors.violet.withValues(alpha: 0.085),
    );
    orb(
      Offset(
        size.width * 0.70,
        size.height * (0.48 + 0.05 * math.sin(angle + 0.9)),
      ),
      minDim * 0.30,
      CinemaColors.gold.withValues(alpha: 0.045),
    );

    // Subtle cinema vignette
    final vig = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.35),
        radius: 1.25,
        colors: [Colors.transparent, Colors.black.withValues(alpha: 0.65)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vig);
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) => oldDelegate.t != t;
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    this.color = CinemaColors.textMuted,
    this.background,
    this.borderColor,
    this.icon,
    this.filled = false,
  });

  final String label;
  final Color color;
  final Color? background;
  final Color? borderColor;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled
            ? color
            : (background ?? color.withValues(alpha: 0.11)),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: filled
              ? color
              : (borderColor ?? color.withValues(alpha: 0.34)),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10.5, color: filled ? Colors.white : color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: filled ? Colors.white : color,
            ),
          ),
        ],
      ),
    );
  }
}

Widget buildPlatformPill(String p) {
  switch (p) {
    case 'android':
      return const StatusPill(label: 'APK', color: CinemaColors.mint);
    case 'windows':
      return const StatusPill(label: 'WIN', color: CinemaColors.sky);
    case 'extension':
    case 'archive':
      return const StatusPill(label: 'ZIP', color: CinemaColors.violet);
    case 'ios':
      return const StatusPill(label: 'iOS', color: CinemaColors.textMuted);
    case 'macos':
      return const StatusPill(label: 'MAC', color: CinemaColors.textMuted);
    case 'linux':
      return const StatusPill(label: 'LNX', color: CinemaColors.gold);
    default:
      return const SizedBox.shrink();
  }
}
