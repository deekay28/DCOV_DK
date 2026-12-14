import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../theme/dcov_theme.dart';

/// Settings > Appearance: theme colour, card colour and Home tile colours.
/// Red, green and amber are never offered: they only ever mean a verdict.
class ThemeColourPicker extends StatelessWidget {
  final AppState app;
  const ThemeColourPicker({super.key, required this.app});

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: app, builder: (context, _) => _body(context));

  Widget _body(BuildContext context) {
    final t = context.tokens;
    final presetAccents = {for (final p in ThemeColours.presets) p.$2};
    final presetTints = {for (final p in ThemeColours.cardTints) p.$2};
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(context.tr('Theme colour'), style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final (name, v) in ThemeColours.presets)
          _Swatch(color: Color(v == 0 ? 0xFF2563EB : v), label: name,
              selected: app.themeAccent == v,
              onTap: () => app.setThemeColours(accent: v)),
        _Swatch(color: presetAccents.contains(app.themeAccent) ? null : Color(app.themeAccent),
            label: context.tr('Custom colour'), custom: true,
            selected: !presetAccents.contains(app.themeAccent),
            onTap: () async {
              final c = await pickCustomColour(context,
                  Color(app.themeAccent == 0 ? 0xFF2563EB : app.themeAccent));
              if (c != null) await app.setThemeColours(accent: c.toARGB32());
            }),
      ]),
      const SizedBox(height: 16),
      Text(context.tr('Card colour'), style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final (name, v) in ThemeColours.cardTints)
          _Swatch(
              color: v == 0 ? null : v == 1 ? t.accent : Color(v),
              plain: v == 0, label: context.tr(name),
              selected: app.themeCardTint == v,
              onTap: () => app.setThemeColours(cardTint: v)),
        _Swatch(color: presetTints.contains(app.themeCardTint) ? null : Color(app.themeCardTint),
            label: context.tr('Custom colour'), custom: true,
            selected: !presetTints.contains(app.themeCardTint),
            onTap: () async {
              final c = await pickCustomColour(context,
                  Color(presetTints.contains(app.themeCardTint) ? 0xFF6B7F3A : app.themeCardTint));
              if (c != null) await app.setThemeColours(cardTint: c.toARGB32());
            }),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: Text(context.tr('Home tiles'), style: const TextStyle(fontSize: 13))),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'colourful', label: Text(context.tr('COLOURFUL'))),
            ButtonSegment(value: 'theme', label: Text(context.tr('THEME COLOUR'))),
          ],
          selected: {app.tileStyle},
          onSelectionChanged: (s) => app.setThemeColours(tiles: s.first),
        ),
      ]),
      const SizedBox(height: 12),
      _Preview(),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(child: Text(
            context.tr('Red, green and amber are kept for verdicts only, so they always mean the same.'),
            style: TextStyle(fontSize: 11.5, color: t.ink2))),
        TextButton(
          onPressed: () => app.setThemeColours(accent: 0, cardTint: 0, tiles: 'colourful'),
          child: Text(context.tr('RESET'))),
      ]),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  final Color? color;
  final String label;
  final bool selected, custom, plain;
  final VoidCallback onTap;
  const _Swatch({required this.color, required this.label, required this.selected,
      required this.onTap, this.custom = false, this.plain = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true, selected: selected, label: label,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40, height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: plain ? t.panel : color,
              gradient: custom && color == null
                  ? const SweepGradient(colors: [Color(0xFF2563EB), Color(0xFF7C3AED),
                      Color(0xFFE11D74), Color(0xFFE07B00), Color(0xFF0F8B8D), Color(0xFF2563EB)])
                  : null,
              border: Border.all(color: selected ? t.ink : t.rule, width: selected ? 3 : 1.2),
            ),
            child: selected
                ? Icon(Icons.check_rounded, size: 20,
                    color: plain || color == null ? t.ink
                        : (color!.computeLuminance() > 0.5 ? Colors.black : Colors.white))
                : custom ? const Icon(Icons.colorize_rounded, size: 18, color: Colors.white)
                    : null,
          ),
        ),
      ),
    );
  }
}

/// A small card, tile and button in the chosen colours.
class _Preview extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: t.panel2, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.rule)),
      child: Row(children: [
        Container(width: 46, height: 46,
            decoration: BoxDecoration(gradient: t.heroGradient, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.add_a_photo_rounded, color: Colors.white)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('Preview'), style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(context.tr('Cards, tiles and buttons use these colours.'),
              style: TextStyle(fontSize: 12, color: t.ink2)),
        ])),
        FilledButton(onPressed: () {}, child: const Text('OK')),
      ]),
    );
  }
}

/// Hue / brightness picker for a custom colour.
Future<Color?> pickCustomColour(BuildContext context, Color start) {
  var h = HSVColor.fromColor(start);
  return showDialog<Color>(context: context, builder: (c) => StatefulBuilder(
    builder: (c, set) => AlertDialog(
      title: Text(c.tr('Custom colour')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(height: 56, decoration: BoxDecoration(color: h.toColor(),
            borderRadius: BorderRadius.circular(14))),
        const SizedBox(height: 14),
        _Slider(label: c.tr('Colour'), value: h.hue, max: 360,
            track: const LinearGradient(colors: [Color(0xFFFF0000), Color(0xFFFFFF00),
              Color(0xFF00FF00), Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF),
              Color(0xFFFF0000)]),
            onChanged: (v) => set(() => h = h.withHue(v))),
        _Slider(label: c.tr('Strength'), value: h.saturation, max: 1,
            track: LinearGradient(colors: [h.withSaturation(0).toColor(), h.withSaturation(1).toColor()]),
            onChanged: (v) => set(() => h = h.withSaturation(v))),
        _Slider(label: c.tr('Brightness'), value: h.value, max: 1,
            track: LinearGradient(colors: [Colors.black, h.withValue(1).toColor()]),
            onChanged: (v) => set(() => h = h.withValue(v.clamp(0.15, 1.0)))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(c.tr('CANCEL'))),
        FilledButton(onPressed: () => Navigator.pop(c, h.toColor()), child: Text(c.tr('USE'))),
      ],
    ),
  ));
}

class _Slider extends StatelessWidget {
  final String label;
  final double value, max;
  final Gradient track;
  final ValueChanged<double> onChanged;
  const _Slider({required this.label, required this.value, required this.max,
      required this.track, required this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 12)),
      Stack(alignment: Alignment.center, children: [
        Container(height: 10, margin: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(gradient: track, borderRadius: BorderRadius.circular(5))),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(activeTrackColor: Colors.transparent,
              inactiveTrackColor: Colors.transparent),
          child: Slider(value: value.clamp(0, max), max: max, onChanged: onChanged)),
      ]),
    ]),
  );
}
