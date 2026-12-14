import 'dart:io';

import 'package:dcov_field/models/models.dart';
import 'package:dcov_field/services/local_reports.dart';
import 'package:dcov_field/services/pdf_reports.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

HistoryEntry _h(String raw, String banner, {String remarks = '', String method = 'component_photo'}) =>
    HistoryEntry(at: DateTime(2026, 12, 14, 10, 30), raw: raw, normalized: raw, result: '',
        method: method, score: method == 'component_photo' ? 0 : 98, banner: banner,
        componentName: 'Photo check', remarks: remarks, operator: 'Insp. Rao', clientUuid: raw);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('inspection report: FAIL with a Chinese item, chart, item cards and a report number', () async {
    final checks = [
      _h('Propeller 43.1E-203', 'RED', remarks: 'Strong indication: Looks like Chinese model Hobbywing X6 Plus'),
      _h('Remote B12', 'YELLOW', remarks: 'Doubt: Label says "Make in India"'),
      _h('STM32F405RGT6', 'GREEN', method: 'exact'),
    ];
    final photo = img.encodeJpg(img.Image(width: 60, height: 60));
    final r = buildInspectionReport(number: 'L-0007', label: 'UAV-07, hangar 2', details: const [],
        checks: checks, photoOf: (h) => h.banner == 'GREEN' ? null : photo, status: 'escalated');
    expect(r.verdict!.$2, 'FAIL - 1 CHINESE PART FOUND');
    expect(r.items.first.banner, 'RED');
    expect(r.items.first.action, isEmpty);
    expect(actionFor('RED'), contains('Do not fit'));
    expect(r.chart.first, ('Chinese', 1, 'RED'));
    expect(r.stats.map((s) => s.$1), ['Chinese', 'Doubtful', 'No Chinese link found', 'Not identified']);
    expect(r.tables, isEmpty);
    final pdf = await buildTablePdf(r, const ReportMeta(unit: '12 Corps', inspector: 'Rao', subject: 'UAV-07'));
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final out = Platform.environment['REPORT_PREVIEW'];
    if (out != null) File(out).writeAsBytesSync(pdf);

    final pass = buildInspectionReport(number: 'L-1', label: '', details: const [],
        checks: [_h('STM32', 'GREEN', method: 'exact')]);
    expect(pass.verdict!.$2, 'PASS - NO CHINESE LINK FOUND');
  });

  test('report fingerprint depends only on the content', () {
    final a = ReportIdent.make('same data'), b = ReportIdent.make('same data');
    expect(a.fingerprint, b.fingerprint);
    expect(ReportIdent.make('other data').fingerprint, isNot(a.fingerprint));
    expect(a.number, startsWith('TK-'));
  });
}
