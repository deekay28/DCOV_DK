import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/component_photo_check.dart';
import '../theme/dcov_theme.dart';

/// Big verdict at the top of a photo check, with how sure it is.
class VerdictHero extends StatelessWidget {
  final ComponentVerdict verdict;
  const VerdictHero({super.key, required this.verdict});

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final fg = DcovColors.forBanner(verdict.banner, b);
    final bg = DcovColors.bgForBanner(verdict.banner, b);
    final icon = verdict.result == 'chinese' ? Icons.gpp_bad_rounded
        : verdict.confidence == 'strong' ? Icons.policy_rounded
        : verdict.result == 'doubtful' ? Icons.gpp_maybe_rounded : Icons.report_problem_rounded;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color.alphaBlend(fg.withValues(alpha: 0.22), bg), bg]),
        border: Border.all(color: fg, width: 1.4),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: fg.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 54, height: 54,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: fg.withValues(alpha: 0.4), blurRadius: 12)]),
              child: Icon(icon, color: Colors.white, size: 32)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('VERDICT'), style: dcovLabel(fg)),
            const SizedBox(height: 2),
            Text(context.tr(verdict.headline),
                style: TextStyle(color: fg, fontSize: 18, fontWeight: FontWeight.w900, height: 1.2)),
          ])),
        ]),
        const SizedBox(height: 10),
        Text(verdict.detail, style: TextStyle(color: context.tokens.ink, fontSize: 13, height: 1.35)),
        const SizedBox(height: 12),
        ConfidenceBar(confidence: verdict.confidence, color: fg),
      ]),
    );
  }
}

/// Doubt - Strong indication - Proof, with the current level lit.
class ConfidenceBar extends StatelessWidget {
  final String confidence;
  final Color color;
  const ConfidenceBar({super.key, required this.confidence, required this.color});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lvl = switch (confidence) { 'proof' => 3, 'strong' => 2, _ => 1 };
    const names = ['Doubt', 'Strong indication', 'Proof'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(context.tr('CONFIDENCE'), style: dcovLabel(t.silk)),
      const SizedBox(height: 6),
      Row(children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: i < lvl ? 1 : 0),
            duration: Duration(milliseconds: 350 + i * 150),
            builder: (_, k, __) => Container(height: 7, decoration: BoxDecoration(
                color: Color.lerp(t.rule, color, k), borderRadius: BorderRadius.circular(4))),
          )),
        ],
      ]),
      const SizedBox(height: 4),
      Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(child: Text(context.tr(names[i]),
              textAlign: i == 0 ? TextAlign.left : i == 1 ? TextAlign.center : TextAlign.right,
              style: TextStyle(fontSize: 11, color: i + 1 == lvl ? color : t.silk,
                  fontWeight: i + 1 == lvl ? FontWeight.w800 : FontWeight.w500))),
      ]),
    ]);
  }
}

/// The inspector's photo next to the closest Chinese model.
class PhotoComparison extends StatelessWidget {
  final Uint8List photo;
  final int extra;
  final LookAlike? match;
  final Widget? refImage;
  final bool busy;
  const PhotoComparison({super.key, required this.photo, this.extra = 0, this.match,
      this.refImage, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final m = match;
    final c = m == null ? t.silk
        : DcovColors.forBanner(m.confirmed || m.score >= LookAlike.strong ? 'RED' : 'YELLOW', b);
    Widget box(Widget child, String caption) => Expanded(child: Column(children: [
      AspectRatio(aspectRatio: 1, child: ClipRRect(borderRadius: BorderRadius.circular(14),
          child: Container(color: t.panel2, child: child))),
      const SizedBox(height: 6),
      Text(caption, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: t.ink2, fontWeight: FontWeight.w600)),
    ]));
    return Card(child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr(m == null ? 'Your photo' : 'Your photo vs closest Chinese model'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          box(Image.memory(photo, fit: BoxFit.cover, cacheWidth: 600),
              extra > 0 ? '${context.tr('Your photo')} (+$extra)' : context.tr('Your photo')),
          SizedBox(width: 74, child: Padding(
            padding: const EdgeInsets.only(top: 34),
            child: Column(children: [
              if (busy)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              else ...[
                Icon(m == null ? Icons.search_off_rounded : Icons.compare_arrows_rounded, color: c, size: 28),
                const SizedBox(height: 4),
                Text(m == null ? context.tr('no match') : m.confirmed ? context.tr('flagged') : '${m.percent}%',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: m == null ? 11 : 16)),
                if (m != null && !m.confirmed)
                  Text(context.tr('match'), style: TextStyle(fontSize: 10.5, color: t.silk)),
              ],
            ]),
          )),
          box(m == null
                  ? Center(child: Padding(padding: const EdgeInsets.all(10),
                      child: Text(context.tr(busy ? 'Comparing...' : 'No close match with known Chinese models'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: t.silk))))
                  : refImage ?? Icon(Icons.flag_rounded, color: c, size: 40),
              m == null ? '' : '${m.name}${m.builtIn ? ' (${context.tr('maker photo')})' : ''}'),
        ]),
      ]),
    ));
  }
}

/// One piece of evidence with its grade.
class EvidenceTile extends StatelessWidget {
  final LabelFinding f;
  const EvidenceTile(this.f, {super.key});

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final t = context.tokens;
    final banner = f.level == 'red' ? 'RED' : f.level == 'amber' ? 'YELLOW' : 'GREY';
    final c = DcovColors.forBanner(banner, b);
    final grade = switch (f.grade) {
      'proof' => 'PROOF', 'strong' => 'STRONG', 'doubt' => 'DOUBT', _ => 'INFO' };
    final where = switch (f.source) {
      'photo' => 'photo match · offline', 'lens' => 'image search · online',
      'web' => 'web search · online', 'inspector' => 'decided by the inspector',
      _ => 'read on the item · offline' };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.08),
            border: Border.all(color: c.withValues(alpha: 0.30)),
            borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 64, padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
            child: Text(context.tr(grade), textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900,
                    letterSpacing: 0.6))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            const SizedBox(height: 2),
            Text(f.detail, style: TextStyle(fontSize: 12, color: t.ink2)),
            const SizedBox(height: 3),
            Text(context.tr(where), style: TextStyle(fontSize: 10.5, color: t.silk)),
          ])),
        ]),
      ),
    );
  }
}
