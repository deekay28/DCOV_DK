import 'dart:convert';

import 'catalog_import.dart' show detectHeaderRow, parseCsv, readXlsx, cleanHeader;
import 'matching.dart';

/// Whole-drone check: a bill of materials (parts list) is read from a file
/// or pasted text, every line is checked against the offline catalogue, and
/// the drone gets a compliance scorecard.
///
/// Rating (screening, never a clearance):
///   FAIL   - a Chinese-origin part sits in a CRITICAL subsystem.
///   REVIEW - any other Chinese-origin part, or any part whose origin is not
///            established / not in the catalogue.
///   PASS   - every line matched a non-Chinese catalogue record.

class BomLine {
  final int row;            // 1-based line / row number in the source
  final String ref;         // designator or item number (optional)
  final String marking;     // part number / MPN / chip marking
  final String description;
  final int qty;
  final String subsystem;
  const BomLine({required this.row, required this.marking, this.ref = '',
      this.description = '', this.qty = 1, this.subsystem = ''});
}

class BomResult {
  final BomLine line;
  final MatchResult match;
  Verdict verdict;
  /// Filled in when the user runs the online lookup for this line.
  String onlineNote = '';
  BomResult(this.line, this.match, this.verdict);

  String get banner => verdict.banner;
  bool get chinese => verdict.result == 'chinese' || banner == 'RED';
  bool get critical => verdict.criticality.toUpperCase() == 'CRITICAL' ||
      (match.component?['criticality']?.toString().toUpperCase() == 'CRITICAL');
  String get componentName => match.component?['component_name']?.toString() ?? '';
  String get manufacturer => match.component?['manufacturer']?.toString() ?? '';
  String get country => match.component?['country_of_origin']?.toString() ?? '';
  String get subsystem => line.subsystem.isNotEmpty
      ? line.subsystem : match.component?['drone_subsystem']?.toString() ?? '';
}

enum BomRating { pass, review, fail }

class BomReport {
  final String source;
  final DateTime at;
  final List<BomResult> results;
  final List<String> notes;
  BomReport({required this.source, required this.results, this.notes = const [], DateTime? at})
      : at = at ?? DateTime.now();

  int get total => results.length;
  int get totalQty => results.fold(0, (a, r) => a + r.line.qty);
  int count(String banner) => results.where((r) => r.banner == banner).length;
  int get chinese => results.where((r) => r.chinese).length;
  int get chineseCritical => results.where((r) => r.chinese && r.critical).length;
  int get nonChinese => count('GREEN');
  int get unknown => results.where((r) => !r.chinese && r.banner == 'YELLOW').length;
  int get notFound => results.where((r) => !r.chinese && r.banner == 'GREY').length;
  int get chineseQty => results.where((r) => r.chinese).fold(0, (a, r) => a + r.line.qty);

  /// Share of lines confirmed non-Chinese, 0-100.
  double get verifiedPercent => total == 0 ? 0 : nonChinese * 100 / total;
  /// Share of lines that are Chinese-origin, 0-100.
  double get chinesePercent => total == 0 ? 0 : chinese * 100 / total;

  BomRating get rating {
    if (chineseCritical > 0) return BomRating.fail;
    if (chinese > 0 || unknown > 0 || notFound > 0) return BomRating.review;
    return BomRating.pass;
  }

  String get ratingLabel => switch (rating) {
        BomRating.pass => 'PASS',
        BomRating.review => 'REVIEW',
        BomRating.fail => 'FAIL',
      };

  String get ratingBanner => switch (rating) {
        BomRating.pass => 'GREEN',
        BomRating.review => 'YELLOW',
        BomRating.fail => 'RED',
      };

  String get ratingReason {
    switch (rating) {
      case BomRating.fail:
        return '$chineseCritical Chinese-origin part${chineseCritical == 1 ? '' : 's'} in a CRITICAL '
            'subsystem. Do not clear this drone; escalate.';
      case BomRating.review:
        final parts = [
          if (chinese > 0) '$chinese Chinese-origin',
          if (unknown > 0) '$unknown origin not established',
          if (notFound > 0) '$notFound not in the catalogue',
        ];
        return '${parts.join(', ')}. Each needs a decision before the drone is cleared.';
      case BomRating.pass:
        return 'Every line matched a non-Chinese record. Screening result only - '
            'not a clearance (markings can be counterfeited).';
    }
  }
}

String _h(String s) => cleanHeader(s)
    .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

const _markingCols = ['mpn', 'manufacturer part number', 'mfr part number', 'mfr part no',
  'part number', 'part no', 'part num', 'pn', 'chip number', 'chip no', 'marking',
  'part marking', 'model', 'model number', 'component part number', 'part'];
const _descCols = ['description', 'component name', 'component', 'name', 'item description',
  'value', 'details'];
const _qtyCols = ['qty', 'quantity', 'count', 'nos', 'no of units'];
const _refCols = ['designator', 'reference', 'ref', 'ref des', 'item', 'item no', 's no', 'sl no',
  'sr no', 'serial'];
const _subCols = ['subsystem', 'drone subsystem', 'system', 'module', 'assembly', 'category', 'group'];

int _find(List<String> headers, List<String> names, {Set<int> skip = const {}}) {
  for (final n in names) {
    for (var i = 0; i < headers.length; i++) {
      if (!skip.contains(i) && headers[i] == n) return i;
    }
  }
  for (final n in names) {
    if (n.length < 3) continue;
    for (var i = 0; i < headers.length; i++) {
      if (!skip.contains(i) && headers[i].contains(n)) return i;
    }
  }
  return -1;
}

/// Reads a parts list from .xlsx / .csv / .tsv / .txt (one marking per line)
/// or .json (list of objects). Throws FormatException with a readable message.
List<BomLine> parseBom(String filename, List<int> bytes) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.json')) {
    final d = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    final list = d is List ? d : (d is Map && d['rows'] is List ? d['rows'] as List : null);
    if (list == null) throw const FormatException('JSON must be a list of parts.');
    final rows = <List<String>>[];
    final keys = <String>[];
    for (final e in list) {
      if (e is! Map) continue;
      for (final k in e.keys) {
        if (!keys.contains(k.toString())) keys.add(k.toString());
      }
    }
    rows.add(keys);
    for (final e in list) {
      if (e is Map) rows.add([for (final k in keys) e[k]?.toString() ?? '']);
    }
    return _fromTable(rows);
  }
  if (lower.endsWith('.xlsx') || lower.endsWith('.xlsm')) {
    return _fromTable(readXlsx(bytes));
  }
  final text = utf8.decode(bytes, allowMalformed: true);
  if (lower.endsWith('.csv') || lower.endsWith('.tsv')) return _fromTable(parseCsv(text));
  return parseBomText(text);
}

/// Pasted text: a table (CSV/TSV with a header) or simply one marking per line.
List<BomLine> parseBomText(String text) {
  final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).toList();
  if (lines.isEmpty) throw const FormatException('The list is empty.');
  final looksTabular = lines.take(5).where((l) => l.contains(',') || l.contains('\t') || l.contains(';')).length >= 2;
  if (looksTabular) {
    final rows = parseCsv(lines.join('\n'));
    final h = detectHeaderRow(rows);
    if (h >= 0) {
      final headers = rows[h].map(_h).toList();
      if (_find(headers, _markingCols) >= 0) return _fromTable(rows);
    }
  }
  final out = <BomLine>[];
  for (var i = 0; i < lines.length; i++) {
    final m = lines[i].trim();
    out.add(BomLine(row: i + 1, marking: m));
  }
  return _limit(out);
}

List<BomLine> _fromTable(List<List<String>> rows) {
  final h = detectHeaderRow(rows);
  if (h < 0) throw const FormatException('Could not find a header row (e.g. "Part Number", "Description", "Qty").');
  final headers = rows[h].map(_h).toList();
  final mi = _find(headers, _markingCols);
  if (mi < 0) {
    throw FormatException('No part-number column found. Columns seen: ${rows[h].where((c) => c.trim().isNotEmpty).join(', ')}. '
        'Name one of them "Part Number", "MPN" or "Marking".');
  }
  final di = _find(headers, _descCols, skip: {mi});
  final qi = _find(headers, _qtyCols, skip: {mi, di});
  final ri = _find(headers, _refCols, skip: {mi, di, qi});
  final si = _find(headers, _subCols, skip: {mi, di, qi, ri});
  String cell(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';
  final out = <BomLine>[];
  for (var i = h + 1; i < rows.length; i++) {
    final r = rows[i];
    final marking = cell(r, mi);
    if (marking.isEmpty) continue;
    final q = int.tryParse(cell(r, qi).replaceAll(RegExp(r'\.0+$'), '')) ?? 1;
    out.add(BomLine(row: i + 1, marking: marking, description: cell(r, di),
        qty: q < 1 ? 1 : q, ref: cell(r, ri), subsystem: cell(r, si)));
  }
  if (out.isEmpty) throw const FormatException('The part-number column is empty.');
  return _limit(out);
}

const kMaxBomLines = 2000;

List<BomLine> _limit(List<BomLine> l) {
  if (l.length > kMaxBomLines) {
    throw const FormatException('More than $kMaxBomLines parts - split the list into smaller files.');
  }
  return l;
}

/// Checks every line with [check] (AppState.quickCheck: offline, no side effects).
BomReport checkBom(String source, List<BomLine> lines,
    (MatchResult, Verdict) Function(String marking) check) {
  final results = <BomResult>[];
  for (final l in lines) {
    final (m, v) = check(l.marking);
    results.add(BomResult(l, m, v));
  }
  // Worst first: Chinese+critical, Chinese, unknown, not found, cleared.
  int rank(BomResult r) => r.chinese ? (r.critical ? 0 : 1)
      : r.banner == 'YELLOW' ? 2 : r.banner == 'GREY' ? 3 : 4;
  results.sort((a, b) {
    final c = rank(a).compareTo(rank(b));
    return c != 0 ? c : a.line.row.compareTo(b.line.row);
  });
  return BomReport(source: source, results: results);
}
