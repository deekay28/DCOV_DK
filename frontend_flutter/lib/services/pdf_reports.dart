import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import 'bom_check.dart';

/// Offline PDF reports made on the phone (no server): a single verification,
/// a whole-drone BOM scorecard, and the device's check history. Each has the
/// app logo, unit / inspector details, the verdicts and a signature block.

const kAppName = 'Trishakti Kavach';
const kAppTagline = 'Drone Component Origin Verification';

class ReportMeta {
  final String unit;
  final String inspector;
  final String subject; // drone / platform / lot identifier
  final String remarks;
  const ReportMeta({this.unit = '', this.inspector = '', this.subject = '', this.remarks = ''});
}

/// One verification, flattened for printing.
class CheckRecord {
  final String marking;
  final String banner;
  final String headline;
  final String explanation;
  final String action;
  final String component;
  final String manufacturer;
  final String country;
  final String subsystem;
  final String criticality;
  final String method;
  final double score;
  final String evidence;
  final String online;
  final String scanId;
  final DateTime at;
  const CheckRecord({required this.marking, required this.banner, required this.headline,
      this.explanation = '', this.action = '', this.component = '', this.manufacturer = '',
      this.country = '', this.subsystem = '', this.criticality = '', this.method = '',
      this.score = 0, this.evidence = '', this.online = '', this.scanId = '', required this.at});
}

final _fmt = DateFormat('dd MMM yyyy, HH:mm');

/// Report number and content fingerprint, printed on every page.
class ReportIdent {
  final String number, fingerprint;
  const ReportIdent(this.number, this.fingerprint);

  /// [content]: the report's data as text. The same data always gives the
  /// same fingerprint, so a copy whose figures were edited can be spotted by
  /// making the report again from the phone.
  factory ReportIdent.make(String content, {DateTime? at}) {
    final t = at ?? DateTime.now();
    final h = sha256.convert(utf8.encode(content)).toString();
    final r = math.Random().nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');
    return ReportIdent('TK-${DateFormat('yyMMdd-HHmm').format(t)}-$r',
        '${h.substring(0, 4)}-${h.substring(4, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}'.toUpperCase());
  }
}

/// The built-in PDF fonts only cover Latin-1: map common symbols, drop the rest.
String _s(String v) {
  final t = v
      .replaceAll('→', '->').replaceAll('←', '<-')
      .replaceAll('—', '-').replaceAll('–', '-')
      .replaceAll('‘', "'").replaceAll('’', "'")
      .replaceAll('“', '"').replaceAll('”', '"')
      .replaceAll('…', '...').replaceAll('·', '-')
      .replaceAll('•', '-');
  final b = StringBuffer();
  for (final r in t.runes) {
    b.writeCharCode(r < 256 ? r : 0x3F);
  }
  return b.toString().replaceAll(RegExp(r'\?{2,}'), '?');
}

PdfColor _bannerColor(String banner) => switch (banner) {
      'RED' => PdfColor.fromInt(0xFFB32316),
      'GREEN' => PdfColor.fromInt(0xFF136B3C),
      'YELLOW' => PdfColor.fromInt(0xFF8A6400),
      _ => PdfColor.fromInt(0xFF5E686E),
    };

PdfColor _bannerBg(String banner) => switch (banner) {
      'RED' => PdfColor.fromInt(0xFFFBE4E1),
      'GREEN' => PdfColor.fromInt(0xFFDFF0E6),
      'YELLOW' => PdfColor.fromInt(0xFFFAEFD2),
      _ => PdfColor.fromInt(0xFFE8ECF4),
    };

const _navy = PdfColor.fromInt(0xFF0B1A3A);
const _accent = PdfColor.fromInt(0xFF2563EB);
const _ink2 = PdfColor.fromInt(0xFF475569);
const _rule = PdfColor.fromInt(0xFFDDE2EE);

Future<pw.MemoryImage?> _logo(String variant) async {
  try {
    final data = await rootBundle.load(variant == 'alt'
        ? 'assets/branding/app_logo_alt.png' : 'assets/branding/app_logo.png');
    return pw.MemoryImage(data.buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

pw.Widget _header(String title, pw.MemoryImage? logo, ReportMeta meta, DateTime at, [ReportIdent? id]) {
  return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
    pw.Container(
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(color: _navy, borderRadius: pw.BorderRadius.circular(10)),
      child: pw.Row(children: [
        if (logo != null) pw.Container(width: 46, height: 46, child: pw.Image(logo)),
        if (logo != null) pw.SizedBox(width: 12),
        pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(kAppName.toUpperCase(), style: pw.TextStyle(color: PdfColors.white,
              fontSize: 16, fontWeight: pw.FontWeight.bold, letterSpacing: 1)),
          pw.Text(kAppTagline, style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 9)),
        ])),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text(_s(title), style: pw.TextStyle(color: PdfColors.white, fontSize: 13,
              fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 2),
          pw.Text(id == null ? _fmt.format(at) : 'No. ${id.number}  -  ${_fmt.format(at)}',
              style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 9)),
        ]),
      ]),
    ),
    pw.SizedBox(height: 10),
    pw.Table(
      border: pw.TableBorder.all(color: _rule, width: 0.6),
      columnWidths: const {0: pw.FlexColumnWidth(1), 1: pw.FlexColumnWidth(2),
        2: pw.FlexColumnWidth(1), 3: pw.FlexColumnWidth(2)},
      children: [
        pw.TableRow(children: [
          _cellLabel('Unit'), _cell(meta.unit.isEmpty ? '-' : meta.unit),
          _cellLabel('Inspected by'), _cell(meta.inspector.isEmpty ? '-' : meta.inspector),
        ]),
        pw.TableRow(children: [
          _cellLabel('Drone'), _cell(meta.subject.isEmpty ? '-' : meta.subject),
          _cellLabel('Generated'), _cell('On device, offline'),
        ]),
      ],
    ),
  ]);
}

pw.Widget _cellLabel(String t) => pw.Container(
    color: const PdfColor.fromInt(0xFFF3F5FA),
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
    child: pw.Text(_s(t), style: pw.TextStyle(fontSize: 9, color: _ink2, fontWeight: pw.FontWeight.bold)));

pw.Widget _cell(String t, {PdfColor? color, bool bold = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
    child: pw.Text(_s(t), style: pw.TextStyle(fontSize: 9, color: color,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)));

pw.Widget _section(String t) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Text(_s(t.toUpperCase()), style: pw.TextStyle(fontSize: 10, color: _accent,
        fontWeight: pw.FontWeight.bold, letterSpacing: 1)));

pw.Widget _signatures(ReportMeta meta) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      if (meta.remarks.trim().isNotEmpty) ...[
        _section('Remarks'),
        pw.Text(_s(meta.remarks), style: const pw.TextStyle(fontSize: 9.5)),
      ],
      pw.SizedBox(height: 26),
      pw.Row(children: [
        for (final who in ['Checked by', 'Verified by', 'Approved by']) pw.Expanded(child: pw.Padding(
          padding: const pw.EdgeInsets.only(right: 16),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(height: 28),
            pw.Container(height: 0.8, color: PdfColors.grey600),
            pw.SizedBox(height: 4),
            pw.Text(who, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
            pw.Text('Name / Rank / Date', style: const pw.TextStyle(fontSize: 8, color: _ink2)),
          ]),
        )),
      ]),
    ]);

pw.Widget Function(pw.Context) _footerFor(ReportIdent id) => (ctx) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 8),
    padding: const pw.EdgeInsets.only(top: 4),
    decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _rule, width: 0.5))),
    child: pw.Row(children: [
      pw.Expanded(child: pw.Text('Report ${id.number}  -  content fingerprint ${id.fingerprint}  -  '
          '$kAppName: screening support only; a green result is not a clearance.',
          style: const pw.TextStyle(fontSize: 7, color: _ink2))),
      pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: pw.TextStyle(fontSize: 7.5, color: _ink2, fontWeight: pw.FontWeight.bold)),
    ]));

/// Column widths from the content: a column is never narrower than its
/// longest word (so "DOUBTFUL" or "CHINESE" never breaks mid-word), and long
/// text columns get more room.
Map<int, pw.TableColumnWidth> _autoWidths(List<String> headers, List<List<String>> rows) {
  final out = <int, pw.TableColumnWidth>{};
  for (var c = 0; c < headers.length; c++) {
    var longest = 0, total = 0, n = 0;
    for (final cell in [headers[c], for (final r in rows) if (c < r.length) r[c]]) {
      for (final w in cell.split(RegExp(r'\s+'))) {
        if (w.length > longest) longest = w.length;
      }
      total += cell.length;
      n++;
    }
    final avg = n == 0 ? 0 : total / n;
    final weight = [longest.clamp(3, 22).toDouble(), (avg.clamp(0, 90)) / 2.6].reduce((a, b) => a > b ? a : b);
    out[c] = pw.FlexColumnWidth(weight);
  }
  return out;
}

pw.Widget _verdictBox(String banner, String headline, String sub,
        [List<(String, int, String)> donut = const []]) => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: pw.BoxDecoration(color: _bannerBg(banner),
        border: pw.Border.all(color: _bannerColor(banner), width: 1.2),
        borderRadius: pw.BorderRadius.circular(10)),
    child: pw.Row(children: [pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('VERDICT', style: pw.TextStyle(fontSize: 8, color: _bannerColor(banner),
          fontWeight: pw.FontWeight.bold, letterSpacing: 1.5)),
      pw.SizedBox(height: 3),
      pw.Text(_s(headline), style: pw.TextStyle(fontSize: 16, color: _bannerColor(banner),
          fontWeight: pw.FontWeight.bold)),
      if (sub.isNotEmpty) ...[
        pw.SizedBox(height: 4),
        pw.Text(_s(sub), style: pw.TextStyle(fontSize: 9.5, color: _bannerColor(banner))),
      ],
    ])),
    if (donut.any((d) => d.$2 > 0)) ...[pw.SizedBox(width: 12), _donut(donut)],
    ]));

/// Ring chart of the results with the total in the middle.
pw.Widget _donut(List<(String, int, String)> parts) {
  final total = parts.fold<int>(0, (a, b) => a + b.$2);
  return pw.SizedBox(width: 72, height: 72, child: pw.Stack(alignment: pw.Alignment.center, children: [
    pw.Chart(
      grid: pw.PieGrid(),
      datasets: [
        for (final p in parts) if (p.$2 > 0)
          pw.PieDataSet(value: p.$2, color: p.$3 == 'GREEN' || p.$3 == 'GREY'
              ? const PdfColor.fromInt(0xFF9AA8C2) : _bannerColor(p.$3),
              innerRadius: 22, drawSurface: true, drawBorder: false, legend: null),
      ],
    ),
    pw.Text('$total', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _navy)),
  ]));
}

pw.ThemeData _theme() => pw.ThemeData.withFont(
    base: pw.Font.helvetica(), bold: pw.Font.helveticaBold());

/// Single component check.
Future<Uint8List> buildCheckPdf(CheckRecord c, ReportMeta meta, {String logoVariant = 'default'}) async {
  final logo = await _logo(logoVariant);
  final doc = pw.Document(title: 'Component check ${c.marking}', author: kAppName);
  final rows = <(String, String)>[
    ('Marking (as read)', c.marking),
    ('Component', c.component),
    ('Manufacturer', c.manufacturer),
    ('Country of origin', c.country),
    ('Subsystem', c.subsystem),
    ('Criticality', c.criticality),
    ('Match', c.method.isEmpty ? '' : '${c.method} @ ${c.score.toStringAsFixed(0)}%'),
    ('Evidence', c.evidence),
    ('Online lookup', c.online),
    ('Scan id', c.scanId),
    ('Checked at', _fmt.format(c.at)),
  ].where((e) => e.$2.trim().isNotEmpty).toList();
  final id = ReportIdent.make(jsonEncode([c.marking, c.banner, c.headline, c.explanation, for (final r in rows) [r.$1, r.$2]]));
  doc.addPage(pw.MultiPage(
    theme: _theme(),
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: _footerFor(id),
    build: (ctx) => [
      _header('Component Check Report', logo, meta, c.at, id),
      pw.SizedBox(height: 14),
      _verdictBox(c.banner, c.headline, c.explanation),
      if (c.action.isNotEmpty) ...[
        pw.SizedBox(height: 8),
        pw.Text('Action: ${_s(c.action)}', style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
      ],
      _section('Details'),
      pw.Table(
        border: pw.TableBorder.all(color: _rule, width: 0.6),
        columnWidths: const {0: pw.FlexColumnWidth(1), 1: pw.FlexColumnWidth(3)},
        children: [for (final r in rows) pw.TableRow(children: [_cellLabel(r.$1), _cell(r.$2)])],
      ),
      _signatures(meta),
    ],
  ));
  return doc.save();
}

/// Whole-drone BOM scorecard.
Future<Uint8List> buildBomPdf(BomReport r, ReportMeta meta, {String logoVariant = 'default'}) async {
  final logo = await _logo(logoVariant);
  final doc = pw.Document(title: 'Drone BOM scorecard', author: kAppName);
  final stats = [
    ('Parts (lines)', '${r.total}', null),
    ('Chinese origin', '${r.chinese}', 'RED'),
    ('Chinese in CRITICAL', '${r.chineseCritical}', 'RED'),
    ('Non-Chinese', '${r.nonChinese}', 'GREEN'),
    ('Origin unknown', '${r.unknown}', 'YELLOW'),
    ('Not in catalogue', '${r.notFound}', null),
  ];
  final id = ReportIdent.make(jsonEncode([r.ratingLabel, r.total, r.chinese, for (final x in r.results) [x.line.marking, x.componentName, x.verdict.headline]]));
  doc.addPage(pw.MultiPage(
    theme: _theme(),
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: _footerFor(id),
    build: (ctx) => [
      _header('Drone BOM Compliance Scorecard', logo, meta, r.at, id),
      pw.SizedBox(height: 14),
      _verdictBox(r.ratingBanner, 'RATING: ${r.ratingLabel}', r.ratingReason),
      pw.SizedBox(height: 10),
      pw.Row(children: [
        for (final s in stats) pw.Expanded(child: pw.Container(
          margin: const pw.EdgeInsets.only(right: 6),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
              color: s.$3 == null ? const PdfColor.fromInt(0xFFF3F5FA) : _bannerBg(s.$3!),
              borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(s.$2, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold,
                color: s.$3 == null ? _navy : _bannerColor(s.$3!))),
            pw.Text(s.$1, style: const pw.TextStyle(fontSize: 7.5, color: _ink2)),
          ]),
        )),
      ]),
      pw.SizedBox(height: 6),
      pw.Text('Verified non-Chinese: ${r.verifiedPercent.toStringAsFixed(1)}% of lines.  '
          'Chinese-origin: ${r.chinesePercent.toStringAsFixed(1)}% of lines '
          '(${r.chineseQty} of ${r.totalQty} units).  Source: ${_s(r.source)}',
          style: const pw.TextStyle(fontSize: 8.5, color: _ink2)),
      _section('Parts, worst first'),
      pw.TableHelper.fromTextArray(
        border: pw.TableBorder.all(color: _rule, width: 0.5),
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: _navy),
        cellStyle: const pw.TextStyle(fontSize: 7.5),
        cellAlignments: {0: pw.Alignment.centerRight, 5: pw.Alignment.center},
        columnWidths: const {0: pw.FixedColumnWidth(24), 1: pw.FlexColumnWidth(2.2),
          2: pw.FlexColumnWidth(2.4), 3: pw.FlexColumnWidth(1.4), 4: pw.FlexColumnWidth(1.3),
          5: pw.FixedColumnWidth(24), 6: pw.FlexColumnWidth(2.6)},
        headers: ['#', 'Part / marking', 'Matched component', 'Origin', 'Subsystem', 'Qty', 'Verdict'],
        data: [
          for (final x in r.results) [
            '${x.line.row}',
            _s(x.line.marking),
            _s(x.componentName.isEmpty ? (x.line.description.isEmpty ? '-' : x.line.description) : x.componentName),
            _s(x.country.isEmpty ? '-' : x.country),
            _s(x.subsystem.isEmpty ? '-' : x.subsystem) + (x.critical ? ' (CRIT)' : ''),
            '${x.line.qty}',
            _s(x.verdict.headline) + (x.onlineNote.isEmpty ? '' : ' / ${_s(x.onlineNote)}'),
          ],
        ],
        rowDecoration: const pw.BoxDecoration(),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF8FAFC)),
      ),
      _signatures(meta),
    ],
  ));
  return doc.save();
}

/// The device's check history (offline replacement for the server's
/// inspection report).
Future<Uint8List> buildHistoryPdf(List<HistoryEntry> items, ReportMeta meta,
    {String logoVariant = 'default'}) async {
  final logo = await _logo(logoVariant);
  final doc = pw.Document(title: 'Check history', author: kAppName);
  String banner(HistoryEntry h) => h.banner.isNotEmpty ? h.banner
      : h.result == 'chinese' ? 'RED' : h.result == 'non_chinese' ? 'GREEN'
      : h.result == 'unknown_origin' ? 'YELLOW' : 'GREY';
  final red = items.where((h) => banner(h) == 'RED').length;
  final id = ReportIdent.make(jsonEncode([for (final h in items) [h.at.toIso8601String(), h.raw, h.componentName, h.banner, h.result, h.remarks, h.operator]]));
  doc.addPage(pw.MultiPage(
    theme: _theme(),
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: _footerFor(id),
    build: (ctx) => [
      _header('Inspection Log (this device)', logo, meta, DateTime.now(), id),
      pw.SizedBox(height: 12),
      pw.Text('${items.length} checks, $red Chinese-origin findings.',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 8),
      pw.TableHelper.fromTextArray(
        border: pw.TableBorder.all(color: _rule, width: 0.5),
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: _navy),
        cellStyle: const pw.TextStyle(fontSize: 7.5),
        headers: ['When', 'Marking', 'Component', 'Result', 'Remarks', 'Mode', 'Operator'],
        columnWidths: const {0: pw.FlexColumnWidth(1.5), 1: pw.FlexColumnWidth(2), 2: pw.FlexColumnWidth(2),
          3: pw.FlexColumnWidth(1.4), 4: pw.FlexColumnWidth(3), 5: pw.FlexColumnWidth(1.1),
          6: pw.FlexColumnWidth(1.2)},
        data: [
          for (final h in items) [
            _fmt.format(h.at), _s(h.raw),
            _s(h.componentName.isEmpty ? 'Not in catalogue' : h.componentName),
            switch (banner(h)) { 'RED' => 'CHINESE', 'GREEN' => 'NON-CHINESE',
              'YELLOW' => 'DOUBTFUL', _ => 'NOT FOUND' },
            _s([
              if (h.remarks.isNotEmpty) h.remarks,
              if (h.method != 'none' && h.score > 0) 'Catalogue ${h.method} ${h.score.toStringAsFixed(0)}%',
            ].join('. ')),
            h.mode, _s(h.operator),
          ],
        ],
        cellDecoration: (index, data, rowNum) =>
            index == 3 && rowNum > 0 && '$data' != 'NOT FOUND'
                ? pw.BoxDecoration(color: _bannerBg('$data' == 'CHINESE' ? 'RED'
                    : '$data' == 'NON-CHINESE' ? 'GREEN' : 'YELLOW'))
                : const pw.BoxDecoration(),
        oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF8FAFC)),
      ),
      _signatures(meta),
    ],
  ));
  return doc.save();
}

class ReportTable {
  final String heading;
  final List<String> headers;
  final List<List<String>> rows;
  /// Column holding CHINESE / NON-CHINESE / ... to colour, or -1.
  final int resultColumn;
  const ReportTable(this.heading, this.headers, this.rows, {this.resultColumn = -1});
}

/// A report made of summary lines, optional detail pairs and stat tiles,
/// and tables. Built on the phone (see local_reports.dart).
class TableReport {
  final String title;
  final List<String> summary;
  final List<(String, String)> details;
  final List<(String, String, String?)> stats;
  final List<ReportTable> tables;
  final (String, String, String)? verdict; // banner, headline, sub
  /// Optional photo of the item (JPEG/PNG bytes), shown under the verdict.
  final Uint8List? photo;
  /// Per-item cards: photo, result, evidence and the action required.
  final List<ReportItem> items;
  /// Bar chart (label, value, banner) under the stats.
  final List<(String, int, String)> chart;
  const TableReport({required this.title, this.summary = const [], this.details = const [],
      this.stats = const [], this.tables = const [], this.verdict, this.photo,
      this.items = const [], this.chart = const []});
}

/// One checked item in a report.
class ReportItem {
  final Uint8List? photo;
  final String title, subtitle, banner, result, evidence, action;
  const ReportItem({this.photo, required this.title, this.subtitle = '', required this.banner,
      required this.result, this.evidence = '', this.action = ''});
}

/// What to do about an item with this banner.
String actionFor(String banner) => switch (banner) {
      'RED' => 'Do not fit. Quarantine the part, record it and inform the supplier.',
      'YELLOW' => 'Confirm origin before fitting: supplier certificate, image search, open and check the boards.',
      'GREEN' => 'None. Keep the certificate of origin on file.',
      _ => 'Not in the catalogue: check it online or add it to the catalogue.',
    };

pw.Widget _chart(List<(String, int, String)> bars) {
  final max = bars.fold<int>(1, (a, b) => b.$2 > a ? b.$2 : a);
  return pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: _rule, width: 0.6),
        borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Column(children: [
      for (final b in bars) pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: pw.Row(children: [
          pw.SizedBox(width: 95, child: pw.Text(_s(b.$1), style: const pw.TextStyle(fontSize: 8.5))),
          pw.Expanded(child: pw.LayoutBuilder(builder: (ctx, c) => pw.Row(children: [
            pw.Container(width: ((c?.maxWidth ?? 300) - 30) * b.$2 / max + 2, height: 10,
                decoration: pw.BoxDecoration(color: _bannerColor(b.$3),
                    borderRadius: pw.BorderRadius.circular(2))),
            pw.SizedBox(width: 4),
            pw.Text('${b.$2}', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
          ]))),
        ]),
      ),
    ]),
  );
}

/// Photo | Item | Result | Evidence (grade) | Action required.
pw.Widget _itemsTable(List<ReportItem> items) {
  pw.Widget head(String t) => pw.Padding(padding: const pw.EdgeInsets.all(6),
      child: pw.Text(t, style: pw.TextStyle(fontSize: 8.5, color: PdfColors.white, fontWeight: pw.FontWeight.bold)));
  pw.Widget pad(pw.Widget c) => pw.Padding(padding: const pw.EdgeInsets.all(6), child: c);
  final rows = <pw.TableRow>[
    pw.TableRow(decoration: const pw.BoxDecoration(color: _navy),
        children: [head('Photo'), head('Item'), head('Result'), head('Evidence (grade)'), head('Action required')]),
  ];
  for (final it in items) {
    final c = _bannerColor(it.banner);
    rows.add(pw.TableRow(verticalAlignment: pw.TableCellVerticalAlignment.top, children: [
      pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.SizedBox(width: 50, height: 50,
          child: it.photo == null
              ? pw.Container(color: const PdfColor.fromInt(0xFFEEF1F7), alignment: pw.Alignment.center,
                  child: pw.Text('IC', style: pw.TextStyle(fontSize: 9, color: _ink2, fontWeight: pw.FontWeight.bold)))
              : pw.Image(pw.MemoryImage(it.photo!), fit: pw.BoxFit.cover))),
      pad(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(_s(it.title), style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
        if (it.subtitle.isNotEmpty) pw.Text(_s(it.subtitle), style: const pw.TextStyle(fontSize: 8)),
      ])),
      pad(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: pw.BoxDecoration(color: _bannerBg(it.banner), borderRadius: pw.BorderRadius.circular(4)),
        child: pw.Text(_s(it.result), style: pw.TextStyle(fontSize: 7.5, color: c, fontWeight: pw.FontWeight.bold)))),
      pad(pw.Text(_s(it.evidence.isEmpty ? '-' : it.evidence), style: const pw.TextStyle(fontSize: 8))),
      pad(pw.Text(_s(it.action.isEmpty ? actionFor(it.banner) : it.action), style: const pw.TextStyle(fontSize: 8))),
    ]));
  }
  return pw.Table(
    border: pw.TableBorder.all(color: _rule, width: 0.6),
    columnWidths: const {0: pw.FixedColumnWidth(62), 1: pw.FlexColumnWidth(2.3), 2: pw.FlexColumnWidth(1.75),
      3: pw.FlexColumnWidth(3.8), 4: pw.FlexColumnWidth(2.1)},
    children: rows,
  );
}

String _resultBanner(String v) => switch (v) {
      'CHINESE' => 'RED',
      'NON-CHINESE' => 'GREEN',
      'UNKNOWN' => 'YELLOW',
      _ => 'GREY',
    };

Future<Uint8List> buildTablePdf(TableReport r, ReportMeta meta, {String logoVariant = 'default'}) async {
  final logo = await _logo(logoVariant);
  final doc = pw.Document(title: r.title, author: kAppName);
  final id = ReportIdent.make(jsonEncode([r.title, r.summary, [for (final d in r.details) [d.$1, d.$2]], [for (final t in r.tables) [t.heading, t.headers, t.rows]], [for (final it in r.items) [it.title, it.result, it.evidence, it.action]], r.verdict?.$2 ?? '']));
  doc.addPage(pw.MultiPage(
    theme: _theme(),
    pageFormat: r.tables.any((t) => t.headers.length > 6)
        ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: _footerFor(id),
    build: (ctx) => [
      _header(r.title, logo, meta, DateTime.now(), id),
      pw.SizedBox(height: 12),
      if (r.verdict != null) ...[
        _verdictBox(r.verdict!.$1, r.verdict!.$2, r.verdict!.$3, r.items.isNotEmpty ? r.chart : const []),
        pw.SizedBox(height: 10),
      ],
      if (r.photo != null) ...[
        pw.Center(child: pw.Container(
          height: 190,
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _rule, width: 0.5)),
          child: pw.Image(pw.MemoryImage(r.photo!), fit: pw.BoxFit.contain))),
        pw.SizedBox(height: 10),
      ],
      for (final line in r.summary)
        pw.Padding(padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text(_s(line), style: const pw.TextStyle(fontSize: 9.5))),
      if (r.details.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder.all(color: _rule, width: 0.5),
          columnWidths: const {0: pw.FixedColumnWidth(120), 1: pw.FlexColumnWidth()},
          children: [
            for (final d in r.details)
              pw.TableRow(children: [_cellLabel(d.$1), _cell(_s(d.$2.isEmpty ? '-' : d.$2))]),
          ],
        ),
      ],
      if (r.stats.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Row(children: [
          for (var i = 0; i < r.stats.length; i++) pw.Expanded(child: pw.Container(
            margin: pw.EdgeInsets.only(right: i == r.stats.length - 1 ? 0 : 7),
            padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: pw.BoxDecoration(
                color: r.stats[i].$3 == null || r.stats[i].$3 == 'GREEN' || r.stats[i].$3 == 'GREY'
                    ? const PdfColor.fromInt(0xFFEEF1F7) : _bannerBg(r.stats[i].$3!),
                borderRadius: pw.BorderRadius.circular(7)),
            child: pw.Column(children: [
              pw.Text(r.stats[i].$2, style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold,
                  color: r.stats[i].$3 == null || r.stats[i].$3 == 'GREEN' || r.stats[i].$3 == 'GREY'
                      ? _ink2 : _bannerColor(r.stats[i].$3!))),
              pw.Text(_s(r.stats[i].$1), textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 9,
                  color: r.stats[i].$3 == null || r.stats[i].$3 == 'GREEN' || r.stats[i].$3 == 'GREY'
                      ? _ink2 : _bannerColor(r.stats[i].$3!))),
            ]),
          )),
        ]),
      ],
      if (r.chart.isNotEmpty && r.items.isEmpty) ...[
        _section('Results at a glance'),
        _chart(r.chart),
      ],
      if (r.items.isNotEmpty) ...[
        _section('Items - with evidence'),
        _itemsTable(r.items),
      ],
      for (final t in r.tables) ...[
        _section(t.heading),
        if (t.rows.isEmpty)
          pw.Text('Nothing to show.', style: const pw.TextStyle(fontSize: 9, color: _ink2))
        else
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: _rule, width: 0.5),
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: _navy),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            headers: t.headers.map(_s).toList(),
            data: [for (final row in t.rows) row.map(_s).toList()],
            columnWidths: _autoWidths(t.headers, t.rows),
            oddRowDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF8FAFC)),
            cellDecoration: t.resultColumn < 0 ? null : (index, data, rowNum) =>
                index == t.resultColumn && rowNum > 0 && _resultBanner('$data') != 'GREY'
                    ? pw.BoxDecoration(color: _bannerBg(_resultBanner('$data')))
                    : const pw.BoxDecoration(),
          ),
      ],
      _signatures(meta),
    ],
  ));
  return doc.save();
}

/// Saves [bytes] as a CSV file and opens the share sheet.
Future<void> shareCsv(Uint8List bytes, String name) =>
    _shareFile(bytes, name, 'csv', 'text/csv');

/// Saves [bytes] to a temporary file and opens the share sheet (WhatsApp,
/// email, Drive, print, Files ...).
Future<void> sharePdf(Uint8List bytes, String name) =>
    _shareFile(bytes, name, 'pdf', 'application/pdf');

/// Shares any file (e.g. a reference photo pack).
Future<void> shareBytes(Uint8List bytes, String name, String ext, String mime) =>
    _shareFile(bytes, name, ext, mime);

Future<void> _shareFile(Uint8List bytes, String name, String ext, String mime) async {
  final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
  final filename = '${name}_$stamp.$ext'.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
  if (kIsWeb) {
    await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, name: filename, mimeType: mime)], subject: filename));
    return;
  }
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: mime)], subject: filename));
}

/// One photo in a bulk component check report.
class BulkReportRow {
  final Uint8List? thumb;
  final String source, item, type, banner, headline, finding;
  const BulkReportRow({this.thumb, required this.source, required this.item, required this.type,
      required this.banner, required this.headline, required this.finding});
}

Future<Uint8List> buildBulkPdf(List<BulkReportRow> rows, ReportMeta meta,
    {String logoVariant = 'default', String title = 'Bulk component photo check'}) async {
  final logo = await _logo(logoVariant);
  final red = rows.where((r) => r.banner == 'RED').length;
  final doubt = rows.where((r) => r.headline.startsWith('DOUBTFUL')).length;
  final doc = pw.Document(title: title, author: kAppName);
  final id = ReportIdent.make(jsonEncode([title, for (final r in rows) [r.source, r.item, r.type, r.headline, r.finding]]));
  doc.addPage(pw.MultiPage(
    theme: _theme(),
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    footer: _footerFor(id),
    build: (ctx) => [
      _header(title, logo, meta, DateTime.now(), id),
      pw.SizedBox(height: 12),
      _verdictBox(red > 0 ? 'RED' : 'YELLOW',
          red > 0 ? '$red OF ${rows.length} ITEMS FLAGGED CHINESE' : 'NO ITEM PROVEN CHINESE - NOT A CLEARANCE',
          '$doubt doubtful, ${rows.length - red - doubt} with no Chinese link found. '
          'Photo checks are screening only: confirm with supplier documents.'),
      pw.SizedBox(height: 10),
      for (final r in rows)
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 6),
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(
              border: pw.Border(left: pw.BorderSide(color: _bannerColor(r.banner), width: 3),
                  top: const pw.BorderSide(color: _rule, width: 0.5),
                  bottom: const pw.BorderSide(color: _rule, width: 0.5),
                  right: const pw.BorderSide(color: _rule, width: 0.5))),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.SizedBox(width: 70, height: 70, child: r.thumb == null
                ? pw.Container(color: const PdfColor.fromInt(0xFFF3F5FA))
                : pw.Image(pw.MemoryImage(r.thumb!), fit: pw.BoxFit.contain)),
            pw.SizedBox(width: 8),
            pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(_s(r.headline), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold,
                  color: _bannerColor(r.banner))),
              pw.Text(_s('${r.item}  -  ${r.type}'), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
              pw.Text(_s(r.finding), style: const pw.TextStyle(fontSize: 8)),
              pw.Text(_s(r.source), style: const pw.TextStyle(fontSize: 7, color: _ink2)),
            ])),
          ]),
        ),
    ],
  ));
  return doc.save();
}
