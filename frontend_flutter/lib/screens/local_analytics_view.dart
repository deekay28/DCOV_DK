import 'package:flutter/material.dart';
import '../services/app_state.dart';
import '../services/local_reports.dart';
import '../theme/dcov_theme.dart';

/// Banner shown on the offline versions of Analytics, Inspections and
/// Reports: says the data is this phone's own.
class OnThisPhoneBanner extends StatelessWidget {
  final String text;
  const OnThisPhoneBanner(this.text, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: t.panel2, borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.rule)),
      child: Row(children: [
        Icon(Icons.phone_android_rounded, size: 18, color: t.accent),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: t.ink2, height: 1.35))),
      ]),
    );
  }
}

/// Analytics computed on the phone from its own checks and catalogue.
class LocalAnalyticsView extends StatefulWidget {
  final AppState app;
  const LocalAnalyticsView({super.key, required this.app});
  @override
  State<LocalAnalyticsView> createState() => _LocalAnalyticsViewState();
}

class _LocalAnalyticsViewState extends State<LocalAnalyticsView> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final app = widget.app;
    final a = LocalAnalytics.compute(app.history, app.catalog.index.rows, _days);
    final b = Theme.of(context).brightness;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      const OnThisPhoneBanner('Worked out on this phone from its own checks and catalogue. '
          'No sign-in or server needed. Sign in to a server to see the whole unit.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Wrap(spacing: 6, children: [
          for (final d in const [7, 30, 90, 365])
            ChoiceChip(label: Text('${d}d'), selected: _days == d,
                onSelected: (_) => setState(() => _days = d)),
        ]),
      ),
      _card(t, 'CHECKS IN THE LAST $_days DAYS', [
        Row(children: [
          _stat(t, '${a.total}', 'Checks', t.ink),
          _stat(t, '${a.red}', 'Chinese', DcovColors.forBanner('RED', b)),
          _stat(t, '${a.byBanner['GREEN']}', 'Non-Chinese', DcovColors.forBanner('GREEN', b)),
          _stat(t, '${a.byBanner['YELLOW']! + a.byBanner['GREY']!}', 'Unknown / not found',
              DcovColors.forBanner('YELLOW', b)),
        ]),
        const SizedBox(height: 12),
        _stack(context, a),
        const SizedBox(height: 8),
        Text('${a.redPercent.toStringAsFixed(1)}% of checks found a Chinese-origin part. '
            '${a.distinctParts} different markings checked.',
            style: TextStyle(fontSize: 12, color: t.ink2)),
      ]),
      _card(t, 'ACTIVITY BY ${a.bucketName.toUpperCase()}', [
        if (a.total == 0)
          Text('No checks in this period yet. Checks you make on the Verify tab '
              'show up here.', style: TextStyle(fontSize: 12.5, color: t.ink2))
        else
          _timeline(context, a),
      ]),
      _card(t, 'CHINESE PARTS FOUND MOST OFTEN', [
        if (a.topChinese.isEmpty)
          Text('None found in this period.', style: TextStyle(fontSize: 12.5, color: t.ink2))
        else
          for (final r in a.topChinese)
            _bar(context, r.label, r.total, a.topChinese.first.total, DcovColors.forBanner('RED', b)),
      ]),
      _card(t, 'CHECKS BY SUBSYSTEM (RED = CHINESE)', [
        if (a.bySubsystem.isEmpty)
          Text('No checks in this period.', style: TextStyle(fontSize: 12.5, color: t.ink2))
        else
          for (final r in a.bySubsystem.take(12))
            _bar(context, r.label, r.total, a.bySubsystem.first.total, t.accent, red: r.red),
      ]),
      _card(t, 'CHECKS BY INSPECTOR', [
        if (a.byOperator.isEmpty)
          Text('No checks in this period.', style: TextStyle(fontSize: 12.5, color: t.ink2))
        else
          for (final r in a.byOperator)
            _bar(context, r.label, r.total, a.byOperator.first.total, t.accent, red: r.red),
      ]),
      _card(t, 'CATALOGUE ON THIS PHONE', [
        Row(children: [
          _stat(t, '${a.catalogue['total']}', 'Records', t.ink),
          _stat(t, '${a.catalogue['chinese']}', 'Chinese', DcovColors.forBanner('RED', b)),
          _stat(t, '${a.catalogue['chinese_critical']}', 'Chinese in CRITICAL', DcovColors.forBanner('RED', b)),
          _stat(t, '${a.catalogue['unknown']}', 'Unknown origin', DcovColors.forBanner('YELLOW', b)),
        ]),
      ]),
    ]);
  }

  Widget _card(DcovTokens t, String title, List<Widget> children) => Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: dcovLabel(t.silk)),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      );

  Widget _stat(DcovTokens t, String v, String label, Color c) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c)),
          Text(label, style: TextStyle(fontSize: 11, color: t.ink2)),
        ]),
      );

  Widget _stack(BuildContext context, LocalAnalytics a) {
    final b = Theme.of(context).brightness;
    if (a.total == 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(height: 12, child: Row(children: [
        for (final k in const ['RED', 'YELLOW', 'GREY', 'GREEN'])
          if (a.byBanner[k]! > 0)
            Expanded(flex: a.byBanner[k]!, child: Container(color: DcovColors.forBanner(k, b))),
      ])),
    );
  }

  Widget _timeline(BuildContext context, LocalAnalytics a) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final maxV = a.timeline.fold<int>(1, (m, e) => e.$2 > m ? e.$2 : m);
    String lbl(DateTime d) => a.bucketName == 'month' ? monthName(d).substring(0, 3)
        : '${d.day}/${d.month}';
    final items = a.timeline.length > 31 ? a.timeline.sublist(a.timeline.length - 31) : a.timeline;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 110,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final e in items)
            Expanded(child: Tooltip(
              message: '${lbl(e.$1)}: ${e.$2} checks, ${e.$3} Chinese',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (e.$2 - e.$3 > 0)
                    Container(height: 100 * (e.$2 - e.$3) / maxV,
                        decoration: BoxDecoration(color: t.accent,
                            borderRadius: e.$3 == 0
                                ? const BorderRadius.vertical(top: Radius.circular(3)) : null)),
                  if (e.$3 > 0)
                    Container(height: 100 * e.$3 / maxV, color: DcovColors.forBanner('RED', b)),
                  if (e.$2 == 0) Container(height: 2, color: t.rule),
                ]),
              ),
            )),
        ]),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Text(lbl(items.first.$1), style: TextStyle(fontSize: 10.5, color: t.ink2)),
        const Spacer(),
        Text(lbl(items.last.$1), style: TextStyle(fontSize: 10.5, color: t.ink2)),
      ]),
    ]);
  }

  Widget _bar(BuildContext context, String label, int v, int maxV, Color c, {int red = 0}) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final frac = maxV == 0 ? 0.0 : v / maxV;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: 130, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5))),
        Expanded(child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth * frac;
          final rw = v == 0 ? 0.0 : w * red / v;
          return Row(children: [
            if (rw > 0) Container(width: rw, height: 14,
                decoration: BoxDecoration(color: DcovColors.forBanner('RED', b),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(4)))),
            Container(width: (w - rw).clamp(0.0, box.maxWidth - rw), height: 14,
                decoration: BoxDecoration(color: c.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.horizontal(
                        left: rw > 0 ? Radius.zero : const Radius.circular(4),
                        right: const Radius.circular(4)))),
          ]);
        })),
        SizedBox(width: 56, child: Text(red > 0 ? '$v ($red)' : '$v', textAlign: TextAlign.right,
            style: TextStyle(fontSize: 12, color: t.ink2))),
      ]),
    );
  }
}
