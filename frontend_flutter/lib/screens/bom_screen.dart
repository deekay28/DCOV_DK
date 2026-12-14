import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/bom_check.dart';
import '../services/matching.dart' show Verdict;
import '../services/pdf_reports.dart';
import '../theme/dcov_theme.dart';
import '../widgets/report_meta_dialog.dart';
import '../widgets/verdict_widgets.dart';
import 'bulk_check_screen.dart';

/// Whole-drone check: load a parts list (BOM), check every line offline,
/// show a PASS / REVIEW / FAIL scorecard, export it as a signed PDF.
class BomScreen extends StatefulWidget {
  final AppState app;
  /// Opens a single marking in the Verify tab (full evidence view).
  final void Function(String marking)? onOpen;
  const BomScreen({super.key, required this.app, this.onOpen});
  @override
  State<BomScreen> createState() => _BomScreenState();
}

class _BomScreenState extends State<BomScreen> {
  BomReport? _report;
  bool _busy = false;
  String? _error;
  String _filter = 'all'; // all | RED | YELLOW | GREY | GREEN
  int _onlineDone = 0, _onlineTotal = 0;

  void _run(String source, List<BomLine> lines) {
    final r = checkBom(source, lines, widget.app.quickCheck);
    setState(() { _report = r; _error = null; _filter = 'all'; });
  }

  Future<void> _pickFile() async {
    setState(() => _error = null);
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'xlsm', 'csv', 'tsv', 'txt', 'json'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    if (f.bytes == null) {
      setState(() => _error = 'Could not read the file. Copy it to Downloads and try again.');
      return;
    }
    setState(() => _busy = true);
    try {
      _run(f.name, parseBom(f.name, f.bytes!));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paste() async {
    final c = TextEditingController();
    final text = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: Text(ctx.tr('Paste the parts list')),
      content: SizedBox(width: 480, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(ctx.tr('One part number per line, or a table copied from Excel.'),
            style: TextStyle(fontSize: 12.5, color: ctx.tokens.ink2)),
        const SizedBox(height: 10),
        TextField(controller: c, minLines: 6, maxLines: 12,
            style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 13),
            decoration: const InputDecoration(hintText: 'STM32F405RGT6\nBMI088\nCH340G')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('CANCEL'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(ctx.tr('CHECK'))),
      ],
    ));
    if (text == null || text.trim().isEmpty) return;
    try {
      _run('pasted list', parseBomText(text));
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  /// A demonstration drone assembled from the loaded catalogue: one or two
  /// parts per subsystem plus two parts that are not in the catalogue.
  void _sample() {
    final rows = widget.app.catalog.index.rows;
    final perSub = <String, int>{};
    final lines = <BomLine>[];
    for (final r in rows) {
      final sub = r['drone_subsystem']?.toString() ?? '';
      final mk = (r['chip_number']?.toString().isNotEmpty ?? false)
          ? r['chip_number'].toString() : r['part_number']?.toString() ?? '';
      if (sub.isEmpty || mk.length < 4) continue;
      if ((perSub[sub] ?? 0) >= 2) continue;
      perSub[sub] = (perSub[sub] ?? 0) + 1;
      lines.add(BomLine(row: lines.length + 1, marking: mk, subsystem: sub,
          description: r['component_name']?.toString() ?? '', qty: 1));
      if (lines.length >= 22) break;
    }
    lines.add(BomLine(row: lines.length + 1, marking: 'SN74LVC1G08', description: 'Logic gate'));
    lines.add(BomLine(row: lines.length + 1, marking: 'XYZ-UNKNOWN-42', description: 'Unmarked module'));
    _run('sample drone (built from the catalogue)', lines);
  }

  Future<void> _checkOnline() async {
    final r = _report;
    if (r == null) return;
    final todo = r.results.where((x) => !x.chinese && (x.banner == 'GREY' || x.banner == 'YELLOW')).take(30).toList();
    setState(() { _onlineDone = 0; _onlineTotal = todo.length; });
    for (final x in todo) {
      try {
        final o = await widget.app.onlineLookupMarking(x.line.marking,
            web: widget.app.onlineAutoSearch, notify: false);
        x.onlineNote = 'online: ${o.verdict.headline}';
        if (o.chineseFound) {
          x.verdict = Verdict(result: 'chinese', banner: 'RED', headline: o.verdict.headline,
              action: 'Found by the online origin lookup - confirm before acting.',
              criticality: x.verdict.criticality);
        }
      } catch (_) {
        x.onlineNote = 'online lookup failed';
      }
      if (!mounted) return;
      setState(() => _onlineDone++);
    }
    if (mounted) setState(() { _onlineTotal = 0; _report = BomReport(source: r.source, results: r.results, at: r.at); });
  }

  Future<void> _pdf() async {
    final r = _report;
    if (r == null) return;
    final meta = await askReportMeta(context, widget.app, subjectLabel: 'Drone / item ID');
    if (meta == null) return;
    final bytes = await buildBomPdf(r, meta, logoVariant: widget.app.appIcon);
    await sharePdf(bytes, 'TrishaktiKavach_BOM_${meta.subject.isEmpty ? 'drone' : meta.subject}');
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Drone BOM check')), actions: [
        if (r != null) IconButton(tooltip: context.tr('EXPORT PDF'), onPressed: _pdf,
            icon: const Icon(Icons.picture_as_pdf_rounded)),
        if (r != null) IconButton(tooltip: context.tr('NEW LIST'),
            onPressed: () => setState(() => _report = null), icon: const Icon(Icons.restart_alt_rounded)),
      ]),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : r == null ? _start(context) : _results(context, r),
    );
  }

  Widget _start(BuildContext context) {
    final t = context.tokens;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(gradient: t.heroGradient, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.flight_rounded, color: Colors.white, size: 36),
          const SizedBox(height: 10),
          Text(context.tr('Check every part of a drone at once'),
              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text(context.tr('Choose the drone\'s parts list (Excel, CSV or text). Each line is checked against '
              'the offline catalogue; nothing leaves the phone.'),
              style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13, height: 1.4)),
        ]),
      ),
      const SizedBox(height: 16),
      ElevatedButton.icon(onPressed: _pickFile, icon: const Icon(Icons.upload_file_rounded),
          label: Text(context.tr('CHOOSE FILE'))),
      const SizedBox(height: 10),
      OutlinedButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste_rounded),
          label: Text(context.tr('PASTE LIST'))),
      const SizedBox(height: 10),
      OutlinedButton.icon(onPressed: _sample, icon: const Icon(Icons.auto_awesome_rounded),
          label: Text(context.tr('TRY SAMPLE DRONE'))),
      const SizedBox(height: 18),
      Text(context.tr('No parts list? Check the drone\'s parts from photos instead'),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      ElevatedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => BulkCheckScreen(app: widget.app))),
          icon: const Icon(Icons.photo_library_rounded),
          label: Text(context.tr('BULK PHOTOS / WORD FILE'))),
      if (_error != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: DcovColors.bgForBanner('RED', Theme.of(context).brightness),
              borderRadius: BorderRadius.circular(14)),
          child: Text(_error!, style: TextStyle(color: DcovColors.forBanner('RED', Theme.of(context).brightness))),
        ),
      ],
      const SizedBox(height: 18),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('FILE FORMAT', style: dcovLabel(t.silk)),
        const SizedBox(height: 8),
        Text('A header row with a part-number column is enough. Recognised column names:\n'
            '- Part number / MPN / Marking / Chip number (required)\n'
            '- Description, Qty, Designator / Item, Subsystem (optional)\n'
            'Or a plain list: one part number per line.',
            style: TextStyle(fontSize: 12.5, color: t.ink2, height: 1.5)),
      ]))),
    ]);
  }

  Widget _results(BuildContext context, BomReport r) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final color = DcovColors.forBanner(r.ratingBanner, b);
    final shown = r.results.where((x) => switch (_filter) {
          'all' => true,
          'RED' => x.chinese,
          _ => !x.chinese && x.banner == _filter,
        }).toList();
    final wide = MediaQuery.of(context).size.width >= 840;

    final scorecard = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Color.alphaBlend(color.withValues(alpha: 0.18), DcovColors.bgForBanner(r.ratingBanner, b)),
              DcovColors.bgForBanner(r.ratingBanner, b)]),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color, width: 1.4),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 74, height: 74,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 16)]),
            alignment: Alignment.center,
            child: FittedBox(child: Padding(padding: const EdgeInsets.all(10),
                child: Text(r.ratingLabel, style: const TextStyle(color: Colors.white,
                    fontWeight: FontWeight.w900, fontSize: 18)))),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('Compliance scorecard'), style: dcovLabel(color)),
            const SizedBox(height: 4),
            Text('${r.verifiedPercent.toStringAsFixed(0)}% ${context.tr('verified non-Chinese')}',
                style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900)),
            Text(r.source, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: t.ink2, fontSize: 12)),
          ])),
        ]),
        const SizedBox(height: 12),
        Text(r.ratingReason, style: TextStyle(color: color, fontSize: 13.5, height: 1.4)),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(height: 12, child: Row(children: [
            for (final (n, band) in [(r.chinese, 'RED'), (r.unknown, 'YELLOW'), (r.notFound, 'GREY'), (r.nonChinese, 'GREEN')])
              if (n > 0) Expanded(flex: n, child: Container(color: DcovColors.forBanner(band, b))),
          ])),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _stat(context, '${r.total}', 'Parts', null),
          _stat(context, '${r.chinese}', 'Chinese', 'RED'),
          _stat(context, '${r.chineseCritical}', 'In CRITICAL', 'RED'),
          _stat(context, '${r.unknown}', 'Unknown', 'YELLOW'),
          _stat(context, '${r.notFound}', 'Not found', 'GREY'),
          _stat(context, '${r.nonChinese}', 'Non-Chinese', 'GREEN'),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(onPressed: _pdf, icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
              label: Text(context.tr('EXPORT PDF'))),
          if (r.unknown + r.notFound > 0) OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _onlineTotal > 0 ? null : _checkOnline,
              icon: _onlineTotal > 0
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.travel_explore_rounded, size: 18),
              label: Text(_onlineTotal > 0 ? '$_onlineDone / $_onlineTotal'
                  : context.tr('CHECK UNKNOWN PARTS ONLINE'))),
        ]),
      ]),
    );

    final filters = Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (key, label) in [('all', 'All'), ('RED', 'Chinese'), ('YELLOW', 'Unknown'),
          ('GREY', 'Not found'), ('GREEN', 'Non-Chinese')])
        ChoiceChip(
          selected: _filter == key,
          label: Text(context.tr(label)),
          onSelected: (_) => setState(() => _filter = key),
        ),
    ]);

    final list = Card(child: Column(children: [
      for (var i = 0; i < shown.length; i++) ...[
        if (i > 0) Divider(height: 1, color: t.rule),
        _line(context, shown[i]),
      ],
      if (shown.isEmpty) Padding(padding: const EdgeInsets.all(20),
          child: Text('-', style: TextStyle(color: t.ink2))),
    ]));

    if (wide) {
      return SingleChildScrollView(padding: const EdgeInsets.all(20), child: Row(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 2, child: scorecard),
        const SizedBox(width: 20),
        Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          filters, const SizedBox(height: 12), list])),
      ]));
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      scorecard,
      const SizedBox(height: 16),
      Text(context.tr('Parts, worst first'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      filters,
      const SizedBox(height: 12),
      list,
    ]);
  }

  Widget _stat(BuildContext context, String value, String label, String? band) {
    final t = context.tokens;
    final c = band == null ? t.accent : DcovColors.forBanner(band, Theme.of(context).brightness);
    return Container(
      constraints: const BoxConstraints(minWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.rule)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: c)),
        Text(context.tr(label), style: TextStyle(fontSize: 11, color: t.ink2)),
      ]),
    );
  }

  Widget _line(BuildContext context, BomResult x) {
    final t = context.tokens;
    final banner = x.chinese ? 'RED' : x.banner;
    final c = DcovColors.forBanner(banner, Theme.of(context).brightness);
    return ListTile(
      onTap: widget.onOpen == null ? null : () {
        Navigator.pop(context);
        widget.onOpen!(x.line.marking);
      },
      leading: Container(width: 38, height: 38,
          decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
          child: Icon(verdictIcon(banner), color: c, size: 22)),
      title: Text(x.line.marking, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'RobotoMono', fontWeight: FontWeight.w600, fontSize: 13.5)),
      subtitle: Text([
        if (x.componentName.isNotEmpty) x.componentName else if (x.line.description.isNotEmpty) x.line.description,
        if (x.country.isNotEmpty) x.country,
        if (x.subsystem.isNotEmpty) x.subsystem,
        if (x.line.qty > 1) 'x${x.line.qty}',
        if (x.onlineNote.isNotEmpty) x.onlineNote,
      ].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: t.ink2)),
      trailing: x.critical && x.chinese
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(999)),
              child: const Text('CRITICAL', style: TextStyle(color: Colors.white, fontSize: 10,
                  fontWeight: FontWeight.w800)))
          : Text(context.tr(x.verdict.headline).split(' - ').first, style: TextStyle(fontSize: 10.5,
              color: c, fontWeight: FontWeight.w700)),
    );
  }
}
