import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../theme/dcov_theme.dart';

/// "Step n of 3" shown at the right of the app bar in the photo check.
Widget stepLabel(BuildContext context, int step) => Padding(
      padding: const EdgeInsets.only(right: 16),
      child: Center(child: Text('${context.tr('Step')} $step ${context.tr('of')} 3',
          style: TextStyle(fontSize: 13, color: context.tokens.silk, fontWeight: FontWeight.w600))),
    );

/// Three-segment progress line under the app bar (Photos - Check - Result).
class StepBar extends StatelessWidget {
  final int step;
  const StepBar({super.key, required this.step});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(children: [
      for (var i = 1; i <= 3; i++) ...[
        if (i > 1) const SizedBox(width: 8),
        Expanded(child: Container(height: 5, decoration: BoxDecoration(
            color: i <= step ? t.accent : t.rule, borderRadius: BorderRadius.circular(3)))),
      ],
    ]);
  }
}

/// Main action: theme-colour gradient, rounded, white text with an icon after it.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;
  const GradientButton({super.key, required this.label, this.icon, this.onPressed, this.busy = false});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = onPressed != null && !busy;
    return Opacity(
      opacity: on || busy ? 1 : 0.45,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: t.heroGradient, borderRadius: BorderRadius.circular(18),
            boxShadow: on ? [BoxShadow(color: t.accent.withValues(alpha: 0.30), blurRadius: 14,
                offset: const Offset(0, 5))] : null),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: on ? onPressed : null,
            child: SizedBox(height: 54, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Roboto', color: Colors.white, fontSize: 16,
                      fontWeight: FontWeight.w800))),
              if (busy) ...[
                const SizedBox(width: 10),
                const SizedBox(width: 18, height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
              ] else if (icon != null) ...[
                const SizedBox(width: 10),
                Icon(icon, color: Colors.white, size: 22),
              ],
            ])),
          ),
        ),
      ),
    );
  }
}

/// Secondary action next to a [GradientButton].
class OutlineAction extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  const OutlineAction({super.key, required this.label, this.icon, this.onPressed});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(height: 54, child: OutlinedButton(
      style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          side: BorderSide(color: t.rule, width: 1.4), foregroundColor: t.ink,
          padding: const EdgeInsets.symmetric(horizontal: 12)),
      onPressed: onPressed,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
        Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Roboto', fontSize: 15.5, fontWeight: FontWeight.w700))),
      ]),
    ));
  }
}

/// Dashed rounded border (for an empty photo tile).
class DashedBorder extends CustomPainter {
  final Color color;
  final double radius;
  const DashedBorder(this.color, {this.radius = 18});
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2;
    final path = Path()..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size, Radius.circular(radius)).deflate(1));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 13) {
        canvas.drawPath(m.extractPath(d, (d + 7).clamp(0, m.length)), p);
      }
    }
  }
  @override
  bool shouldRepaint(DashedBorder old) => old.color != color;
}
