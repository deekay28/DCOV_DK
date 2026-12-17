import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';
import '../services/matching.dart';
import '../services/online_lookup.dart';
import '../l10n/strings.dart';
import '../theme/dcov_theme.dart';
import 'verdict_widgets.dart';

Future<void> _open(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context);
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok) {
    await Clipboard.setData(ClipboardData(text: uri.toString()));
    messenger.showSnackBar(const SnackBar(content: Text('No browser found - link copied.')));
  }
}

/// Free origin lookup panel on the Verify screen: the offline maker table and
/// keyless web search result - a banner that flashes red when a Chinese link
/// is found, then each finding with its sources.
class OnlineLookupCard extends StatelessWidget {
  final OnlineLookupResult? result;
  final bool busy;
  final String? error;
  final String marking;
  final VoidCallback? onSearch;
  /// Opens the search inside the app and reads the results page.
  final VoidCallback? onSearchHere;
  const OnlineLookupCard({super.key, this.result, this.busy = false, this.error,
      this.marking = '', this.onSearch, this.onSearchHere});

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
          Expanded(child: Text(context.tr('ORIGIN LOOKUP (FREE)'), style: dcovLabel(t.silk))),
          if (r != null) Text(r.via == 'web' ? 'maker table + web' : 'maker table (offline)',
              style: TextStyle(fontSize: 11, color: t.ink2)),
        ]),
        const SizedBox(height: 8),
        if (busy) ...[
          const Row(children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Expanded(child: Text('Checking the maker table and searching the web…')),
          ]),
        ] else if (r == null) ...[
          Text('Not in the catalogue. Look up the maker and its country - offline maker table '
              'plus a free web search of the marking text (no account, no fees).',
              style: TextStyle(fontSize: 12.5, color: t.ink2)),
        ],
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
            child: Text(error!, style: TextStyle(fontSize: 12.5,
                color: DcovColors.forBanner('YELLOW', b)))),
        if (!busy && onSearch != null) ...[
          const SizedBox(height: 10),
          if (onSearchHere != null && marking.trim().isNotEmpty) ...[
            SizedBox(width: double.infinity, child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                onPressed: onSearchHere,
                icon: const Icon(Icons.travel_explore, size: 18),
                label: Text(context.tr('SEARCH THE WEB HERE')))),
            const SizedBox(height: 4),
            Text(context.tr('Opens the results in the app and reads them for the maker and any China link.'),
                style: TextStyle(fontSize: 11.5, color: t.ink2)),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: onSearch,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(context.tr(r == null ? 'QUICK SEARCH' : 'SEARCH AGAIN'))),
            if (marking.trim().isNotEmpty) OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => _open(context, FreeOriginLookup.googleSearchUri(marking)),
                icon: const Icon(Icons.open_in_browser, size: 18),
                label: Text(context.tr('OPEN IN BROWSER'))),
          ]),
        ],
        if (r != null && !busy) ...[
          const SizedBox(height: 4),
          OnlineVerdictBanner(verdict: r.verdict),
          if (r.summary.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(r.summary, style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ],
          for (final n in r.notes) Padding(padding: const EdgeInsets.only(top: 6),
              child: Text('• $n', style: TextStyle(fontSize: 12, color: t.ink2))),
          for (final c in r.components) _ComponentFinding(c),
          if (r.components.every((c) => c.sources.isEmpty) && r.consultedSources.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('PAGES CONSULTED', style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
                letterSpacing: 1.4, color: t.silk)),
            for (final s in r.consultedSources.take(8)) _SourceLine(s),
          ],
          const SizedBox(height: 10),
          Text('Screening evidence only, not a catalogue record. A Chinese-origin finding must '
              'be acted on; a non-Chinese finding is not a clearance.',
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
              borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (v.flash) Padding(padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.warning_rounded, color: text, size: 22)),
              Text('ONLINE VERDICT', style: dcovLabel(text)),
            ]),
            const SizedBox(height: 6),
            Text(context.tr(v.headline), style: TextStyle(color: text, fontSize: 22,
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
          MapEntry('Brand / seller', c.brandOrSeller),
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
    final uri = Uri.tryParse(s.url);
    return InkWell(
      onTap: uri == null || !uri.hasScheme ? null : () => _open(context, uri),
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

/// One marking read from a photo of a board, with its catalogue verdict and,
/// if it is not in the catalogue, the free origin lookup result.
class PhotoLine {
  final String marking;
  final Verdict catalogue;
  OnlineLookupResult? online;
  PhotoLine(this.marking, this.catalogue);

  bool get isRed => catalogue.banner == 'RED' || (online?.chineseFound ?? false);
  String get banner => catalogue.result != 'not_found' ? catalogue.banner
      : online?.verdict.banner ?? 'GREY';
  String get headline => catalogue.result != 'not_found' ? catalogue.headline
      : online?.verdict.headline ?? 'NOT IN CATALOGUE';
}

/// Result of "CHECK ALL MARKINGS IN PHOTO": an overall banner (flashing red
/// if any marking is Chinese) and one row per marking.
class PhotoCheckCard extends StatelessWidget {
  final List<PhotoLine> lines;
  final bool busy;
  final String title;
  /// Google inside the app for one marking not identified offline.
  final void Function(PhotoLine line)? onGoogle;
  /// Google for every marking not identified, one after another.
  final VoidCallback? onGoogleAll;
  const PhotoCheckCard({super.key, required this.lines, this.busy = false,
      this.title = 'PHOTO CHECK', this.onGoogle, this.onGoogleAll});

  static bool _unknown(PhotoLine l) =>
      l.catalogue.result == 'not_found' && (l.online?.components.isEmpty ?? true);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final red = lines.where((l) => l.isRed).toList();
    final overall = red.isNotEmpty
        ? OnlineVerdict('chinese', 'RED', 'CHINESE ORIGIN COMPONENT FOUND',
            '${red.length} of ${lines.length} markings checked are Chinese or linked to '
            'China: ${red.map((l) => l.marking).join(', ')}. Do not fit.', true)
        : lines.any((l) => l.banner == 'GREY' || l.banner == 'YELLOW')
            ? OnlineVerdict('unknown_origin', 'YELLOW', 'NO CHINESE PART FOUND - REVIEW REQUIRED',
                'Some markings could not be confirmed. This is not a clearance.', false)
            : OnlineVerdict('non_chinese_online', 'YELLOW', 'NO CHINESE PART FOUND',
                'Every marking read matched a non-Chinese catalogue record. Markings OCR could '
                'not read are not covered.', false);
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$title - ${lines.length} MARKING${lines.length == 1 ? '' : 'S'}',
            style: dcovLabel(t.silk)),
        const SizedBox(height: 8),
        if (busy) const Padding(padding: EdgeInsets.only(bottom: 8), child: Row(children: [
          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Expanded(child: Text('Checking each marking…')),
        ])),
        if (!busy || red.isNotEmpty) OnlineVerdictBanner(verdict: overall),
        if (!busy && onGoogleAll != null && lines.where(_unknown).length > 1) Padding(
          padding: const EdgeInsets.only(top: 10),
          child: SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
            onPressed: onGoogleAll,
            icon: const Icon(Icons.travel_explore_rounded, size: 18),
            label: Text('SEARCH ${lines.where(_unknown).take(10).length} NOT IDENTIFIED ON GOOGLE'),
          )),
        ),
        for (final l in lines) Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              border: Border(left: BorderSide(color: DcovColors.forBanner(l.banner, b), width: 4)),
              color: DcovColors.bgForBanner(l.banner, b)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.marking, style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 14,
                fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(context.tr(l.headline), style: TextStyle(fontSize: 12.5,
                color: DcovColors.forBanner(l.banner, b), fontWeight: FontWeight.w700)),
            if (l.catalogue.result == 'not_found' && l.online != null)
              for (final c in l.online!.components) Text(
                  '${c.manufacturer.isNotEmpty ? c.manufacturer : 'Listing'}'
                  '${c.manufacturerCountry.isNotEmpty ? ' (${c.manufacturerCountry})' : ''}'
                  '${c.countryOfOrigin.isNotEmpty ? ' · made in ${c.countryOfOrigin}' : ''}'
                  ' · ${c.confidence}%',
                  style: TextStyle(fontSize: 12, color: t.ink2)),
            if (l.catalogue.result != 'not_found')
              Text('Catalogue record', style: TextStyle(fontSize: 12, color: t.ink2)),
            if (onGoogle != null && !busy && l.catalogue.result == 'not_found' && !l.isRed)
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 34),
                    visualDensity: VisualDensity.compact),
                onPressed: () => onGoogle!(l),
                icon: const Icon(Icons.travel_explore_rounded, size: 16),
                label: Text(_unknown(l) ? 'SEARCH ON GOOGLE' : 'CHECK ON GOOGLE TOO',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              )),
          ]),
        ),
        const SizedBox(height: 10),
        Text('Verify a single marking (type it above) to see full evidence. OCR can misread '
            'markings - confirm red findings by eye.',
            style: TextStyle(fontSize: 11, color: t.ink2, fontStyle: FontStyle.italic)),
      ]),
    ));
  }
}
