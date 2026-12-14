import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import 'matching.dart' show ComponentRow;
import 'pdf_reports.dart';

/// Analytics and reports computed on the phone from its own check history
/// and catalogue: no server and no sign-in needed. They cover what this
/// device has seen; a server adds the unit-wide picture.

String bannerOf(HistoryEntry h) => h.banner.isNotEmpty
    ? h.banner
    : switch (h.result) {
        'chinese' => 'RED',
        'non_chinese' => 'GREEN',
        'unknown_origin' => 'YELLOW',
        _ => 'GREY',
      };

String resultLabel(String banner) => switch (banner) {
      'RED' => 'CHINESE',
      'GREEN' => 'NON-CHINESE',
      'YELLOW' => 'UNKNOWN',
      _ => 'NOT FOUND',
    };

class CountRow {
  final String label;
  int total = 0;
  int red = 0;
  CountRow(this.label);
}

class LocalAnalytics {
  final int days;
  final List<HistoryEntry> checks; // inside the window, newest first
  final Map<String, int> byBanner;
  final List<(DateTime, int, int)> timeline; // bucket start, checks, red
  final String bucketName; // day | week | month
  final List<CountRow> topChinese;
  final List<CountRow> bySubsystem;
  final List<CountRow> byOperator;
  final Map<String, int> byMode;
  final Map<String, int> catalogue;

  LocalAnalytics._(this.days, this.checks, this.byBanner, this.timeline, this.bucketName,
      this.topChinese, this.bySubsystem, this.byOperator, this.byMode, this.catalogue);

  int get total => checks.length;
  int get red => byBanner['RED'] ?? 0;
  double get redPercent => total == 0 ? 0 : red * 100 / total;
  int get distinctParts => checks.map((h) => h.normalized).toSet().length;

  static LocalAnalytics compute(List<HistoryEntry> history, List<ComponentRow> rows, int days,
      {DateTime? now}) {
    final end = now ?? DateTime.now();
    final from = DateTime(end.year, end.month, end.day).subtract(Duration(days: days - 1));
    final checks = history.where((h) => !h.at.isBefore(from)).toList();
    final byId = {for (final r in rows) r['component_id']?.toString() ?? '': r};

    final byBanner = <String, int>{'RED': 0, 'GREEN': 0, 'YELLOW': 0, 'GREY': 0};
    final chinese = <String, CountRow>{};
    final sub = <String, CountRow>{};
    final ops = <String, CountRow>{};
    final modes = <String, int>{};
    for (final h in checks) {
      final b = bannerOf(h);
      byBanner[b] = (byBanner[b] ?? 0) + 1;
      final isRed = b == 'RED';
      if (isRed) {
        final k = h.componentName.isNotEmpty ? h.componentName : h.raw;
        (chinese[k] ??= CountRow(k)).total++;
      }
      final s = byId[h.componentId]?['drone_subsystem']?.toString() ?? '';
      final sk = s.isEmpty ? 'Not in catalogue' : s;
      final sr = sub[sk] ??= CountRow(sk);
      sr.total++;
      if (isRed) sr.red++;
      final ok = h.operator.isEmpty ? 'Not signed in' : h.operator;
      final orow = ops[ok] ??= CountRow(ok);
      orow.total++;
      if (isRed) orow.red++;
      modes[h.mode] = (modes[h.mode] ?? 0) + 1;
    }

    // Timeline: daily up to 31 days, weekly up to 120, monthly beyond.
    final bucket = days <= 31 ? 'day' : days <= 120 ? 'week' : 'month';
    DateTime keyOf(DateTime t) {
      final d = DateTime(t.year, t.month, t.day);
      return switch (bucket) {
        'day' => d,
        'week' => d.subtract(Duration(days: d.weekday - 1)),
        _ => DateTime(t.year, t.month),
      };
    }

    final buckets = <DateTime, (int, int)>{};
    for (var d = keyOf(from); !d.isAfter(end);) {
      buckets[d] = (0, 0);
      d = switch (bucket) {
        'day' => DateTime(d.year, d.month, d.day + 1),
        'week' => DateTime(d.year, d.month, d.day + 7),
        _ => DateTime(d.year, d.month + 1),
      };
    }
    for (final h in checks) {
      final k = keyOf(h.at);
      final v = buckets[k] ?? (0, 0);
      buckets[k] = (v.$1 + 1, v.$2 + (bannerOf(h) == 'RED' ? 1 : 0));
    }
    final timeline = buckets.entries.map((e) => (e.key, e.value.$1, e.value.$2)).toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));

    List<CountRow> sorted(Map<String, CountRow> m) =>
        m.values.toList()..sort((a, b) => b.total.compareTo(a.total));

    final cat = <String, int>{
      'total': rows.length,
      'chinese': rows.where((r) => r['is_chinese'] == 'YES').length,
      'non_chinese': rows.where((r) => r['is_chinese'] == 'NO').length,
      'unknown': rows.where((r) => r['is_chinese'] == 'UNKNOWN').length,
      'chinese_critical': rows.where((r) => r['is_chinese'] == 'YES' && r['criticality'] == 'CRITICAL').length,
    };
    return LocalAnalytics._(days, checks, byBanner, timeline, bucket, sorted(chinese).take(10).toList(),
        sorted(sub), sorted(ops), modes, cat);
  }
}

// ---------------------------------------------------------------- reports

class LocalReportDef {
  final String key;
  final String title;
  final String description;
  final bool usesDateRange;
  const LocalReportDef(this.key, this.title, this.description, {this.usesDateRange = false});
}

const localReportDefs = [
  LocalReportDef('inspection', 'Inspection Report',
      'Every check made on this phone in the chosen period.', usesDateRange: true),
  LocalReportDef('chinese_components', 'Chinese-Origin Component Report',
      'Every Chinese-origin record in the catalogue, CRITICAL subsystems first.'),
  LocalReportDef('unknown_origin', 'Unestablished-Origin Component Report',
      'Every record with no established origin: the needs-verification list.'),
  LocalReportDef('statistics', 'Component Statistics',
      'Catalogue make-up and check activity by subsystem.', usesDateRange: true),
  LocalReportDef('monthly', 'Monthly Inspection Summary',
      'Checks, Chinese findings and inspectors per calendar month.', usesDateRange: true),
];

String _crit(ComponentRow r) => r['criticality']?.toString() ?? '';
String _f(ComponentRow r, String k) => r[k]?.toString() ?? '';

/// The data of one report as tables, used for both the PDF and the CSV.
TableReport buildLocalReport(String key, List<HistoryEntry> history, List<ComponentRow> rows,
    int days, {DateTime? now}) {
  final end = now ?? DateTime.now();
  final from = DateTime(end.year, end.month, end.day).subtract(Duration(days: days - 1));
  final checks = history.where((h) => !h.at.isBefore(from)).toList();
  final period = 'Last $days days (${dateOnly(from)} to ${dateOnly(end)})';
  int critRank(ComponentRow r) => switch (_crit(r)) { 'CRITICAL' => 0, 'REVIEW' => 1, _ => 2 };

  switch (key) {
    case 'inspection':
      final red = checks.where((h) => bannerOf(h) == 'RED').length;
      return TableReport(
        title: 'Inspection Report',
        summary: [period, '${checks.length} checks, $red Chinese-origin findings.'],
        stats: _bannerStats(checks),
        tables: [ReportTable('Checks, newest first',
            ['When', 'Marking', 'Component', 'Result', 'Match', 'Mode', 'Operator', 'Inspection'], [
          for (final h in checks) [
            dateTime(h.at), h.raw, h.componentName.isEmpty ? 'no catalogue match' : h.componentName,
            resultLabel(bannerOf(h)), '${h.method} ${h.score.toStringAsFixed(0)}%', h.mode,
            h.operator, h.inspectionId.isEmpty ? '' : 'yes',
          ],
        ], resultColumn: 3)],
      );
    case 'chinese_components':
    case 'unknown_origin':
      final want = key == 'chinese_components' ? 'YES' : 'UNKNOWN';
      final list = rows.where((r) => r['is_chinese'] == want).toList()
        ..sort((a, b) {
          final c = critRank(a).compareTo(critRank(b));
          return c != 0 ? c : _f(a, 'drone_subsystem').compareTo(_f(b, 'drone_subsystem'));
        });
      final crit = list.where((r) => _crit(r) == 'CRITICAL').length;
      return TableReport(
        title: key == 'chinese_components'
            ? 'Chinese-Origin Component Report' : 'Unestablished-Origin Component Report',
        summary: [
          '${list.length} of ${rows.length} catalogue records; $crit in CRITICAL subsystems.',
          if (key == 'unknown_origin') 'Each needs its maker and country confirmed before use.',
        ],
        tables: [ReportTable('Records, CRITICAL first',
            ['Part number', 'Component', 'Manufacturer', 'Country', 'Subsystem', 'Criticality', 'Alternative'], [
          for (final r in list) [
            _f(r, 'part_number').isEmpty ? _f(r, 'chip_number') : _f(r, 'part_number'),
            _f(r, 'component_name'), _f(r, 'manufacturer'),
            _f(r, 'country_of_origin').isEmpty ? _f(r, 'manufacturer_country') : _f(r, 'country_of_origin'),
            _f(r, 'drone_subsystem'), _crit(r), _f(r, 'alternative_manufacturer'),
          ],
        ])],
      );
    case 'statistics':
      final a = LocalAnalytics.compute(history, rows, days, now: end);
      final subs = <String, List<int>>{}; // total, chinese, unknown, critical-chinese
      for (final r in rows) {
        final s = _f(r, 'drone_subsystem').isEmpty ? '(none)' : _f(r, 'drone_subsystem');
        final v = subs[s] ??= [0, 0, 0, 0];
        v[0]++;
        if (r['is_chinese'] == 'YES') v[1]++;
        if (r['is_chinese'] == 'UNKNOWN') v[2]++;
        if (r['is_chinese'] == 'YES' && _crit(r) == 'CRITICAL') v[3]++;
      }
      final subKeys = subs.keys.toList()..sort((x, y) => subs[y]![1].compareTo(subs[x]![1]));
      return TableReport(
        title: 'Component Statistics',
        summary: [
          'Catalogue: ${a.catalogue['total']} records - ${a.catalogue['chinese']} Chinese, '
              '${a.catalogue['non_chinese']} non-Chinese, ${a.catalogue['unknown']} unknown; '
              '${a.catalogue['chinese_critical']} Chinese in CRITICAL subsystems.',
          'Checks on this phone, $period: ${a.total} checks of ${a.distinctParts} distinct markings; '
              '${a.redPercent.toStringAsFixed(1)}% Chinese-origin.',
        ],
        stats: _bannerStats(a.checks),
        tables: [
          ReportTable('Catalogue by subsystem', ['Subsystem', 'Records', 'Chinese', 'Unknown', 'Chinese in CRITICAL'], [
            for (final k in subKeys) [k, '${subs[k]![0]}', '${subs[k]![1]}', '${subs[k]![2]}', '${subs[k]![3]}'],
          ]),
          ReportTable('Checks by subsystem', ['Subsystem', 'Checks', 'Chinese findings'], [
            for (final r in a.bySubsystem) [r.label, '${r.total}', '${r.red}'],
          ]),
          ReportTable('Checks by inspector', ['Inspector', 'Checks', 'Chinese findings'], [
            for (final r in a.byOperator) [r.label, '${r.total}', '${r.red}'],
          ]),
        ],
      );
    case 'monthly':
      final months = <DateTime, List<HistoryEntry>>{};
      for (final h in checks) {
        (months[DateTime(h.at.year, h.at.month)] ??= []).add(h);
      }
      final keys = months.keys.toList()..sort((a, b) => b.compareTo(a));
      return TableReport(
        title: 'Monthly Inspection Summary',
        summary: [period, '${checks.length} checks in ${keys.length} month(s).'],
        tables: [ReportTable('By month', ['Month', 'Checks', 'Chinese', 'Unknown', 'Not found', 'Non-Chinese', 'Inspectors'], [
          for (final k in keys) () {
            final l = months[k]!;
            int n(String b) => l.where((h) => bannerOf(h) == b).length;
            return [monthName(k), '${l.length}', '${n('RED')}', '${n('YELLOW')}', '${n('GREY')}', '${n('GREEN')}',
              '${l.map((h) => h.operator).where((o) => o.isNotEmpty).toSet().length}'];
          }(),
        ])],
      );
  }
  throw ArgumentError('unknown report $key');
}

/// One inspection's report: overall PASS / REVIEW / FAIL, a chart, each
/// item with its photo, evidence and the action required, and the sign-off.
TableReport buildInspectionReport({required String number, required String label,
    required List<(String, String)> details, required List<HistoryEntry> checks,
    Uint8List? Function(HistoryEntry h)? photoOf, String status = 'open'}) {
  int n(String b) => checks.where((h) => bannerOf(h) == b).length;
  final red = n('RED'), amber = n('YELLOW'), grey = n('GREY'), green = n('GREEN');
  String parts(int k, String what) => '$k ${what.toUpperCase()} PART${k == 1 ? '' : 'S'}';
  final (banner, head, why) = red > 0
      ? ('RED', 'FAIL - ${parts(red, 'Chinese')} FOUND',
          'Do not fly until replaced or cleared by documents.')
      : amber + grey > 0
          ? ('YELLOW', 'REVIEW - ${parts(amber + grey, 'doubtful')}',
              'Confirm their origin before clearing this drone.')
          : checks.isEmpty
              ? ('GREY', 'NO CHECKS', 'No item has been checked under this inspection yet.')
              : ('GREEN', 'PASS - NO CHINESE LINK FOUND',
                  '${checks.length} items checked. Screening only - keep certificates of origin.');
  final st = status == 'escalated' ? ' Signed off as ESCALATED.'
      : status == 'completed' ? ' Signed off as COMPLETED.' : ' Not yet signed off.';
  String word(String b) => switch (b) {
    'RED' => 'CHINESE', 'YELLOW' => 'DOUBTFUL', 'GREEN' => 'NO LINK', _ => 'NOT FOUND' };
  return TableReport(
    title: 'Inspection report',
    verdict: (banner, head, '$why$st Inspection $number${label.isEmpty ? '' : ' - $label'}.'),
    stats: [
      ('Chinese', '$red', 'RED'), ('Doubtful', '$amber', 'YELLOW'),
      ('No Chinese link found', '$green', 'GREEN'), ('Not identified', '$grey', 'GREY'),
    ],
    chart: [
      ('Chinese', red, 'RED'), ('Doubtful', amber, 'YELLOW'),
      ('No Chinese link found', green, 'GREEN'), ('Not identified', grey, 'GREY'),
    ],
    items: [
      for (final h in [
        ...checks.where((h) => bannerOf(h) == 'RED'), ...checks.where((h) => bannerOf(h) == 'YELLOW'),
        ...checks.where((h) => bannerOf(h) == 'GREY'), ...checks.where((h) => bannerOf(h) == 'GREEN'),
      ])
        ReportItem(
          photo: photoOf?.call(h),
          title: h.method == 'component_photo' && h.componentName.isNotEmpty ? h.componentName : h.raw,
          subtitle: [
            if (h.method == 'component_photo' && h.componentName.isNotEmpty && h.raw != h.componentName) h.raw,
            if (h.method != 'component_photo' && h.componentName.isNotEmpty) h.componentName,
            '${dateTime(h.at)}${h.operator.isEmpty ? '' : ' - ${h.operator}'}',
          ].join('\n'),
          banner: bannerOf(h),
          result: word(bannerOf(h)),
          evidence: [
            if (h.remarks.isNotEmpty) h.remarks.replaceFirst(RegExp(r'^Strong indication:\s*'), 'STRONG - ')
                .replaceFirst(RegExp(r'^Proof:\s*'), 'PROOF - ').replaceFirst(RegExp(r'^Doubt:\s*'), 'DOUBT - '),
            if (h.method != 'component_photo' && h.method != 'none')
              'Catalogue ${h.method} match ${h.score.toStringAsFixed(0)}%',
            if (h.method == 'none') 'Not in the catalogue',
          ].join('\n'),
        ),
    ],
  );
}

List<(String, String, String?)> _bannerStats(List<HistoryEntry> checks) {
  int n(String b) => checks.where((h) => bannerOf(h) == b).length;
  return [
    ('Checks', '${checks.length}', null),
    ('Chinese', '${n('RED')}', 'RED'),
    ('Non-Chinese', '${n('GREEN')}', 'GREEN'),
    ('Origin unknown', '${n('YELLOW')}', 'YELLOW'),
    ('Not in catalogue', '${n('GREY')}', null),
  ];
}

String _two(int v) => v.toString().padLeft(2, '0');
String dateOnly(DateTime t) => '${_two(t.day)}-${_two(t.month)}-${t.year}';
String dateTime(DateTime t) => '${dateOnly(t)} ${_two(t.hour)}:${_two(t.minute)}';
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthName(DateTime t) => '${_months[t.month - 1]} ${t.year}';

/// CSV of every table in the report (Excel opens it directly).
Uint8List reportCsv(TableReport r) {
  String q(String v) => '"${v.replaceAll('"', '""')}"';
  final b = StringBuffer('﻿'); // BOM so Excel reads UTF-8
  b.writeln(q(r.title));
  for (final s in r.summary) {
    b.writeln(q(s));
  }
  for (final t in r.tables) {
    b.writeln();
    b.writeln(q(t.heading));
    b.writeln(t.headers.map(q).join(','));
    for (final row in t.rows) {
      b.writeln(row.map(q).join(','));
    }
  }
  return Uint8List.fromList(utf8.encode(b.toString()));
}
