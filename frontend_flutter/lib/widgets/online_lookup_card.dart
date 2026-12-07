import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import '../services/online_lookup.dart';
import '../theme/dcov_theme.dart';
import 'verdict_widgets.dart';

/// Online lookup panel on the Verify screen: a SEARCH ONLINE action, progress,
/// errors, and the result - a banner that flashes red when a Chinese-origin
/// component is found, then every identified item with its sources.
class OnlineLookupCard extends StatelessWidget {
  final OnlineLookupResult? result;
  final bool busy;
  final String? error;
  /// Null hides the button (e.g. nothing configured - see [unavailableNote]).
  final VoidCallback? onSearch;
  final String searchLabel;
  final String? unavailableNote;
  const OnlineLookupCard({super.key, this.result, this.busy = false, this.error,
      this.onSearch, this.searchLabel = 'SEARCH ONLINE', this.unavailableNote});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final r = result;
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.travel_explore, size: 16, color: t.silk),
          const SizedBox(width: 6),
          Expanded(child: Text('ONLINE LOOKUP', style: TextStyle(fontFamily: 'RobotoMono',
              fontSize: 10, letterSpacing: 2, color: t.silk, fontWeight: FontWeight.w600))),
          if (r != null) Text(r.via == 'server' ? 'via server' : 'via device',
              style: TextStyle(fontSize: 11, color: t.ink2)),
        ]),
        const SizedBox(height: 8),
        if (busy) ...[
          const Row(children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Expanded(child: Text('Searching manufacturer, distributor and datasheet sources '
                'online… this can take a minute.')),
          ]),
        ] else if (r == null) ...[
          Text(unavailableNote ?? 'Not in the catalogue. Search the web for this item\'s maker '
              'and country of origin, including rebranded and resold parts.',
              style: TextStyle(fontSize: 12.5, color: t.ink2)),
        ],
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(error!, style: TextStyle(fontSize: 12.5,
                color: DcovColors.forBanner('YELLOW', b)))),
        if (!busy && onSearch != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: onSearch,
              icon: const Icon(Icons.travel_explore, size: 18),
              label: Text(r == null ? searchLabel : 'SEARCH AGAIN')),
        ],
        if (r != null && !busy) ...[
          const SizedBox(height: 4),
          OnlineVerdictBanner(verdict: r.verdict),
          if (r.summary.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(r.summary, style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ],
          for (final c in r.components) _ComponentFinding(c),
          if (r.components.every((c) => c.sources.isEmpty) && r.consultedSources.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('PAGES CONSULTED', style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
                letterSpacing: 1.4, color: t.silk)),
            for (final s in r.consultedSources.take(8)) _SourceLine(s),
          ],
          const SizedBox(height: 10),
          Text('Online research - screening evidence only, not a catalogue record. A Chinese-'
              'origin finding must be acted on; a non-Chinese finding is not a clearance. '
              '${r.model.isNotEmpty ? 'Model ${r.model}. ' : ''}',
              style: TextStyle(fontSize: 11, color: t.ink2, fontStyle: FontStyle.italic)),
        ],
      ]),
    ));
  }
}

/// Verdict banner for an online result. RED results flash (border and
/// background pulse) so a Chinese-origin finding cannot be missed.
class OnlineVerdictBanner extends StatefulWidget {
  final OnlineVerdict verdict;
  const OnlineVerdictBanner({super.key, required this.verdict});
  @override
  State<OnlineVerdictBanner> createState() => _OnlineVerdictBannerState();
}

class _OnlineVerdictBannerState extends State<OnlineVerdictBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 550));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(OnlineVerdictBanner old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.verdict.flash) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final v = widget.verdict;
    final fg = DcovColors.forBanner(v.banner, b);
    final bg = DcovColors.bgForBanner(v.banner, b);
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final p = _pulse.value;
        final fill = v.flash ? Color.lerp(bg, fg, p * 0.85)! : bg;
        final text = v.flash && p > 0.5 ? Colors.white : fg;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: fill,
              border: Border.all(color: fg, width: v.flash ? 3 : 1),
              borderRadius: BorderRadius.circular(3)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (v.flash) Padding(padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.warning_rounded, color: text, size: 22)),
              Text('ONLINE VERDICT', style: TextStyle(color: text, fontFamily: 'RobotoMono',
                  fontSize: 10, letterSpacing: 2, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 6),
            Text(v.headline, style: TextStyle(color: text, fontSize: 22,
                fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 8),
            Text(v.detail, style: TextStyle(color: text, fontSize: 13, height: 1.4)),
          ]),
        );
      },
    );
  }
}

class _ComponentFinding extends StatelessWidget {
  final OnlineComponent c;
  const _ComponentFinding(this.c);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final band = c.isChinese == 'YES' ? 'RED' : c.isChinese == 'NO' ? 'YELLOW' : 'GREY';
    final color = DcovColors.forBanner(band, b);
    final label = c.isChinese == 'YES' ? 'CHINESE ORIGIN'
        : c.isChinese == 'NO' ? 'NON-CHINESE (ONLINE)' : 'ORIGIN UNKNOWN';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4)),
          color: DcovColors.bgForBanner(band, b)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(
              [c.partNumber, c.name].where((s) => s.isNotEmpty).join('  ·  '),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: color, fontFamily: 'RobotoMono', fontSize: 10.5,
              fontWeight: FontWeight.w700, letterSpacing: 1)),
        ]),
        SpecList(specs: [
          MapEntry('Manufacturer', c.manufacturer),
          MapEntry('Maker country', c.manufacturerCountry),
          MapEntry('Made in', c.countryOfOrigin),
          MapEntry('Brand / seller', c.brandOrSeller.isEmpty ? '' :
              '${c.brandOrSeller}${c.rebrandedOrResold ? ' (rebranded / resold)' : ''}'),
          MapEntry('China link', c.chineseLink),
          MapEntry('Evidence', c.evidence),
          MapEntry('Confidence', '${c.confidence}%'),
        ]),
        if (c.sources.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('SOURCES', style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
              letterSpacing: 1.4, color: t.silk)),
          for (final s in c.sources.take(6)) _SourceLine(s),
        ],
      ]),
    );
  }
}

class _SourceLine extends StatelessWidget {
  final OnlineSource s;
  const _SourceLine(this.s);
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onLongPress: () {
        Clipboard.setData(ClipboardData(text: s.url));
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Link copied.')));
      },
      child: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text.rich(TextSpan(children: [
          if (s.title.isNotEmpty) TextSpan(text: '${s.title}\n',
              style: const TextStyle(fontSize: 12)),
          TextSpan(text: s.url, style: TextStyle(fontSize: 11, color: t.ink2,
              decoration: TextDecoration.underline)),
        ])),
      ),
    );
  }
}
