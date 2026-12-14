import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/component_photo_check.dart';
import '../theme/dcov_theme.dart';

/// Big verdict at the top of a photo check, with how sure it is.
class VerdictHero extends StatelessWidget {
  final ComponentVerdict verdict;
  /// Number of different kinds of check that agree (shown with "Strong indication").
  final int signals;
  const VerdictHero({super.key, required this.verdict, this.signals = 0});

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final fg = DcovColors.forBanner(verdict.banner, b);
    final bg = DcovColors.bgForBanner(verdict.banner, b);
    final icon = verdict.result == 'chinese' ? Icons.gpp_bad_rounded
        : verdict.confidence == 'strong' ? Icons.policy_rounded
        : verdict.result == 'doubtful' ? Icons.gpp_maybe_rounded : Icons.report_problem_rounded;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color.alphaBlend(fg.withValues(alpha: 0.20), bg), bg]),
        border: Border.all(color: fg.withValues(alpha: 0.85), width: 1.4),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 92, height: 92, alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(
                  colors: [fg.withValues(alpha: 0.30), fg.withValues(alpha: 0.0)])),
              child: Icon(icon, color: fg, size: 44)),
          const SizedBox(width: 8),
          Expanded(child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('VERDICT'), style: dcovLabel(fg)),
              const SizedBox(height: 2),
              Text(context.tr(verdict.headline).replaceAll(' - ', '\n'),
                  style: TextStyle(color: fg, fontSize: 21, fontWeight: FontWeight.w900, height: 1.15)),
            ]),
          )),
        ]),
        const SizedBox(height: 10),
        Text(verdict.detail, style: TextStyle(color: context.tokens.ink, fontSize: 14.5, height: 1.4)),
        const SizedBox(height: 16),
        ConfidenceBar(confidence: verdict.confidence, color: fg, signals: signals),
      ]),
    );
  }
}

/// Doubt - Strong indication - Proof, with the current level lit.
class ConfidenceBar extends StatelessWidget {
  final String confidence;
  final Color color;
  final int signals;
  const ConfidenceBar({super.key, required this.confidence, required this.color, this.signals = 0});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final lvl = switch (confidence) { 'proof' => 3, 'strong' => 2, _ => 1 };
    final names = ['Doubt', 'Strong indication', 'Proof'];
    final amber = DcovColors.forBanner('YELLOW', Theme.of(context).brightness);
    final segColour = [lvl == 1 ? color : amber, color, color];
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
                color: Color.lerp(t.rule, segColour[i], k), borderRadius: BorderRadius.circular(4))),
          )),
        ],
      ]),
      const SizedBox(height: 4),
      Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(flex: i == 1 ? 5 : 2, child: Text(
              i == 1 && lvl == 2 && signals >= 2
                  ? '${context.tr(names[i])} \u2013 $signals ${context.tr('signals agree')}'
                  : context.tr(names[i]),
              textAlign: i == 0 ? TextAlign.left : i == 1 ? TextAlign.center : TextAlign.right,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: i + 1 == lvl ? color : t.silk,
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
      AspectRatio(aspectRatio: 1.2, child: ClipRRect(borderRadius: BorderRadius.circular(16),
          child: Container(color: Colors.white, child: child))),
      const SizedBox(height: 8),
      Text(caption, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: t.ink2)),
    ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(context.tr(m == null ? 'Your photo' : 'Your photo vs closest Chinese model'),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
        decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(22),
            border: Border.all(color: t.rule)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          box(Image.memory(photo, fit: BoxFit.cover, cacheWidth: 600),
              extra > 0 ? '${context.tr('Your photo')} (+$extra)' : context.tr('Your photo')),
          SizedBox(width: 78, child: AspectRatio(aspectRatio: 78 / 130, child: Column(
            mainAxisAlignment: MainAxisAlignment.center, children: [
              if (busy)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              else ...[
                Text(m == null ? context.tr('no match') : m.confirmed ? context.tr('flagged') : '${m.percent}%',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: m == null ? 12 : 26)),
                if (m != null && !m.confirmed)
                  Text(context.tr('match'), style: TextStyle(fontSize: 12, color: t.silk)),
              ],
            ]))),
          box(m == null
                  ? Center(child: Padding(padding: const EdgeInsets.all(10),
                      child: Text(context.tr(busy ? 'Comparing...' : 'No close match with known Chinese models'),
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: t.silk))))
                  : refImage ?? Icon(Icons.flag_rounded, color: c, size: 40),
              m == null ? '' : '${m.name} (${context.tr('ref.')})'),
        ]),
      ),
    ]);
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

/// All evidence in one card: a grade chip, the finding in bold and where it
/// came from. Tap a row for the details.
class EvidenceCard extends StatefulWidget {
  final List<LabelFinding> findings;
  const EvidenceCard(this.findings, {super.key});
  @override
  State<EvidenceCard> createState() => _EvidenceCardState();
}

class _EvidenceCardState extends State<EvidenceCard> {
  final _open = <int>{};
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(22),
          border: Border.all(color: t.rule)),
      child: Column(children: [
        for (var i = 0; i < widget.findings.length; i++) ...[
          if (i > 0) Divider(height: 1, color: t.rule),
          _row(context, i, widget.findings[i], t, b),
        ],
      ]),
    );
  }

  Widget _row(BuildContext context, int i, LabelFinding f, DcovTokens t, Brightness b) {
    final banner = f.grade == 'proof' || f.grade == 'strong'
        ? (f.level == 'amber' ? 'RED' : f.level == 'red' ? 'RED' : 'GREY')
        : f.grade == 'doubt' ? 'YELLOW' : 'GREY';
    final c = DcovColors.forBanner(banner, b);
    final grade = switch (f.grade) {
      'proof' => 'PROOF', 'strong' => 'STRONG', 'doubt' => 'DOUBT', _ => 'INFO' };
    final where = switch (f.source) {
      'photo' => 'offline', 'lens' => 'online, you approved', 'web' => 'online',
      'inspector' => 'your decision', _ => 'read on the item' };
    final open = _open.contains(i);
    return InkWell(
      onTap: () => setState(() => open ? _open.remove(i) : _open.add(i)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
            child: Text(context.tr(grade), style: TextStyle(color: c, fontSize: 13,
                fontWeight: FontWeight.w800, letterSpacing: 0.4))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: f.title, style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ' · ${context.tr(where)}', style: TextStyle(color: t.silk)),
            ]), style: TextStyle(fontSize: 14.5, height: 1.3, color: t.ink)),
            if (open) ...[
              const SizedBox(height: 4),
              Text(f.detail, style: TextStyle(fontSize: 13, color: t.ink2, height: 1.35)),
            ],
          ])),
        ]),
      ),
    );
  }
}
