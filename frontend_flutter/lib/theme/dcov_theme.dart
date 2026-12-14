import 'package:flutter/material.dart';

/// Design tokens ported 1:1 from web_demo/index.html's CSS custom properties,
/// so the Flutter app and the offline web demo read as the same product.
/// Rule: verdict colours (red / green / amber / grey) always mean the same
/// thing and are never used as decoration; chrome uses the azure accent.
class DcovColors {
  DcovColors._();

  static const redD = Color(0xFFFF4D4F);
  static const greenD = Color(0xFF22C55E);
  static const amberD = Color(0xFFF5B000);
  static const greyD = Color(0xFF8A97B4);

  static const redL = Color(0xFFB32316);
  static const greenL = Color(0xFF136B3C);
  static const amberL = Color(0xFF8A6400);
  static const greyL = Color(0xFF5E686E);

  static const redBgD = Color(0xFF2B1218);
  static const greenBgD = Color(0xFF0C2620);
  static const amberBgD = Color(0xFF2B220C);
  static const greyBgD = Color(0xFF172036);

  static const redBgL = Color(0xFFFBE4E1);
  static const greenBgL = Color(0xFFDFF0E6);
  static const amberBgL = Color(0xFFFAEFD2);
  static const greyBgL = Color(0xFFE8ECF4);

  static Color forBanner(String banner, Brightness b) {
    final dark = b == Brightness.dark;
    switch (banner) {
      case 'RED': return dark ? redD : redL;
      case 'GREEN': return dark ? greenD : greenL;
      case 'YELLOW': return dark ? amberD : amberL;
      default: return dark ? greyD : greyL;
    }
  }

  static Color bgForBanner(String banner, Brightness b) {
    final dark = b == Brightness.dark;
    switch (banner) {
      case 'RED': return dark ? redBgD : redBgL;
      case 'GREEN': return dark ? greenBgD : greenBgL;
      case 'YELLOW': return dark ? amberBgD : amberBgL;
      default: return dark ? greyBgD : greyBgL;
    }
  }
}

class DcovTheme {
  DcovTheme._();

  static const _mono = 'RobotoMono'; // markings only; falls back to system monospace

  /// "Command" palette: deep navy with an azure accent. Verdict colours stay
  /// the only red / green / amber on screen, so they keep their meaning.
  static ThemeData dark({Color? accent, Color? cardTint, bool colourfulTiles = true}) {
    final a = accent == null ? const Color(0xFF5B8CFF) : ThemeColours.forDark(accent);
    Color tint(Color base, double k) =>
        cardTint == null ? base : Color.alphaBlend(cardTint.withValues(alpha: k), base);
    return _build(
        background: tint(const Color(0xFF0A0F1C), 0.06),
        panel: tint(const Color(0xFF121A2C), 0.16),
        panel2: tint(const Color(0xFF19233A), 0.20),
        rule: tint(const Color(0xFF26324D), 0.25),
        ink: const Color(0xFFEEF2FF),
        ink2: const Color(0xFFAAB6D3),
        silk: const Color(0xFF7C89A8),
        accent: a,
        accent2: accent == null ? const Color(0xFF8B5CF6) : ThemeColours.partner(a),
        brightness: Brightness.dark,
        colourfulTiles: colourfulTiles,
      );
  }

  static ThemeData light({Color? accent, Color? cardTint, bool colourfulTiles = true}) {
    final a = accent == null ? const Color(0xFF2563EB) : ThemeColours.forLight(accent);
    Color tint(Color base, double k) =>
        cardTint == null ? base : Color.alphaBlend(cardTint.withValues(alpha: k), base);
    return _build(
        background: tint(const Color(0xFFF3F5FA), 0.06),
        panel: tint(const Color(0xFFFFFFFF), 0.10),
        panel2: tint(const Color(0xFFEEF1F8), 0.14),
        rule: tint(const Color(0xFFDDE2EE), 0.22),
        ink: const Color(0xFF0F172A),
        ink2: const Color(0xFF475569),
        silk: const Color(0xFF64748B),
        accent: a,
        accent2: accent == null ? const Color(0xFF7C3AED) : ThemeColours.partner(a),
        brightness: Brightness.light,
        colourfulTiles: colourfulTiles,
      );
  }

  static ThemeData _build({
    required Color background, required Color panel, required Color panel2,
    required Color rule, required Color ink, required Color ink2,
    required Color silk, required Color accent, required Color accent2,
    required Brightness brightness, bool colourfulTiles = true,
  }) {
    final dark = brightness == Brightness.dark;
    // Roboto is Android's own font; naming it keeps every text style (app
    // bar, buttons) in the same face on every platform that has it.
    final base = ThemeData(brightness: brightness, useMaterial3: true,
        colorSchemeSeed: accent, fontFamily: 'Roboto');
    final radius = BorderRadius.circular(14);
    const btnText = TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700, letterSpacing: 0.6, fontSize: 13.5);
    return base.copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: base.colorScheme.copyWith(
        surface: panel, onSurface: ink, primary: accent, onPrimary: Colors.white,
        secondary: accent2, onSecondary: Colors.white, outline: rule,
        outlineVariant: rule, surfaceContainerHighest: panel2,
        surfaceContainerHigh: panel2, surfaceContainer: panel, surfaceContainerLow: panel,
        surfaceTint: Colors.transparent,
      ),
      dividerColor: rule,
      dividerTheme: DividerThemeData(color: rule, space: 1, thickness: 1),
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      iconTheme: IconThemeData(color: ink2),
      appBarTheme: AppBarTheme(
        backgroundColor: background, foregroundColor: ink, elevation: 0,
        scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Roboto', color: ink, fontWeight: FontWeight.w800,
            fontSize: 20, letterSpacing: 0.2),
      ),
      cardTheme: CardThemeData(
        color: panel, elevation: dark ? 0 : 1.5, margin: EdgeInsets.zero,
        shadowColor: dark ? Colors.transparent : const Color(0x1A0F172A),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: dark ? rule : rule.withValues(alpha: 0.6))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: panel2,
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: rule)),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: rule)),
        focusedBorder: OutlineInputBorder(borderRadius: radius,
            borderSide: BorderSide(color: accent, width: 1.6)),
        hintStyle: TextStyle(color: silk, fontFamily: _mono),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent, foregroundColor: Colors.white,
          disabledBackgroundColor: accent.withValues(alpha: 0.35),
          minimumSize: const Size.fromHeight(52), elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: btnText,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent, foregroundColor: Colors.white,
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(borderRadius: radius), textStyle: btnText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink, minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: rule, width: 1.2),
          backgroundColor: panel,
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: btnText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent,
            textStyle: const TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700)),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: panel2, side: BorderSide(color: rule),
        shape: const StadiumBorder(),
        labelStyle: TextStyle(color: ink, fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: accent.withValues(alpha: 0.18),
          selectedForegroundColor: accent, side: BorderSide(color: rule),
        ),
      ),
      listTileTheme: ListTileThemeData(iconColor: ink2,
          shape: RoundedRectangleBorder(borderRadius: radius)),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: panel, surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel, surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: panel, surfaceTintColor: Colors.transparent,
        indicatorColor: accent.withValues(alpha: dark ? 0.22 : 0.14),
        indicatorShape: const StadiumBorder(), height: 70, elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 11.5, fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w800 : FontWeight.w600,
            color: states.contains(WidgetState.selected) ? accent : silk)),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? accent : silk, size: 24)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: panel,
        indicatorColor: accent.withValues(alpha: dark ? 0.22 : 0.14),
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: accent, size: 26),
        unselectedIconTheme: IconThemeData(color: silk, size: 24),
        selectedLabelTextStyle: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 13),
        unselectedLabelTextStyle: TextStyle(color: silk, fontWeight: FontWeight.w600, fontSize: 13),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
        TargetPlatform.windows: ZoomPageTransitionsBuilder(),
        TargetPlatform.linux: ZoomPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
      extensions: [DcovTokens(panel: panel, panel2: panel2, rule: rule, ink: ink,
          ink2: ink2, silk: silk, accent: accent, accent2: accent2,
          colourfulTiles: colourfulTiles)],
    );
  }
}

/// Section heading style ("EVIDENCE", "CATALOGUE SEARCH" ...).
TextStyle dcovLabel(Color color) => TextStyle(
    fontSize: 11.5, letterSpacing: 1.2, color: color, fontWeight: FontWeight.w800);

/// Non-standard tokens (silkscreen labels, panel-2, etc.) not covered by
/// ColorScheme, exposed the same way Material recommends for custom design
/// systems layered on top of Theme.
class DcovTokens extends ThemeExtension<DcovTokens> {
  final Color panel, panel2, rule, ink, ink2, silk, accent, accent2;
  /// Home tiles in their own colours (true) or all in the theme colour.
  final bool colourfulTiles;
  const DcovTokens({required this.panel, required this.panel2, required this.rule,
      required this.ink, required this.ink2, required this.silk,
      required this.accent, required this.accent2, this.colourfulTiles = true});

  /// Colour for a Home tile: its own colour, or the theme colour.
  Color tile(Color own) => colourfulTiles ? own : accent;

  /// Brand gradient for hero headers and primary tiles.
  LinearGradient get heroGradient => LinearGradient(
      begin: Alignment.topLeft, end: Alignment.bottomRight,
      colors: [accent, accent2]);

  @override
  DcovTokens copyWith({Color? panel, Color? panel2, Color? rule, Color? ink,
      Color? ink2, Color? silk, Color? accent, Color? accent2}) => DcovTokens(
        panel: panel ?? this.panel, panel2: panel2 ?? this.panel2,
        rule: rule ?? this.rule, ink: ink ?? this.ink, ink2: ink2 ?? this.ink2,
        silk: silk ?? this.silk, accent: accent ?? this.accent,
        accent2: accent2 ?? this.accent2, colourfulTiles: colourfulTiles);

  @override
  DcovTokens lerp(ThemeExtension<DcovTokens>? other, double t) {
    if (other is! DcovTokens) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return DcovTokens(panel: l(panel, other.panel), panel2: l(panel2, other.panel2),
        rule: l(rule, other.rule), ink: l(ink, other.ink), ink2: l(ink2, other.ink2),
        silk: l(silk, other.silk), accent: l(accent, other.accent),
        accent2: l(accent2, other.accent2), colourfulTiles: t < 0.5 ? colourfulTiles : other.colourfulTiles);
  }
}

extension DcovContext on BuildContext {
  DcovTokens get tokens => Theme.of(this).extension<DcovTokens>()!;
}

/// Theme colours the user can pick (Settings > Appearance). Verdict colours
/// (red / green / amber) are never offered, so they keep their meaning.
class ThemeColours {
  ThemeColours._();

  static const presets = <(String, int)>[
    ('Azure (default)', 0),
    ('Army green', 0xFF4B6B3A),
    ('Navy', 0xFF1E3A8A),
    ('Saffron', 0xFFE07B00),
    ('Teal', 0xFF0F8B8D),
    ('Indigo', 0xFF4F46E5),
    ('Purple', 0xFF7C3AED),
    ('Maroon', 0xFF8C1C3C),
    ('Graphite', 0xFF475569),
  ];

  static const cardTints = <(String, int)>[
    ('Plain', 0),
    ('Theme colour', 1),
    ('Olive', 0xFF6B7F3A),
    ('Sand', 0xFFC2A36B),
    ('Sky', 0xFF3B82F6),
    ('Teal', 0xFF14B8A6),
    ('Rose', 0xFFE11D74),
    ('Slate', 0xFF64748B),
  ];

  static HSLColor _h(Color c) => HSLColor.fromColor(c);

  /// Same hue, light enough to read on the dark background.
  static Color forDark(Color c) {
    final h = _h(c);
    return h.withLightness(h.lightness.clamp(0.52, 0.70)).withSaturation(
        h.saturation.clamp(0.0, 0.95)).toColor();
  }

  /// Same hue, dark enough for white text and to read on white.
  static Color forLight(Color c) {
    final h = _h(c);
    return h.withLightness(h.lightness.clamp(0.22, 0.46)).toColor();
  }

  /// Second gradient colour: the hue moved a little.
  static Color partner(Color c) {
    final h = _h(c);
    return h.withHue((h.hue + 28) % 360).toColor();
  }
}
