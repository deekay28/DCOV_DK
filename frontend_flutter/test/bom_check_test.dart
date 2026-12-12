import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:dcov_field/services/bom_check.dart';
import 'package:dcov_field/services/matching.dart';
import 'package:dcov_field/services/pdf_reports.dart';

(MatchResult, Verdict) fake(String m) {
  final mr = MatchResult(matched: false, method: 'none', score: 0, component: null,
      suggestions: const [], normalizedInput: m, notes: const [], trace: const []);
  return switch (m) {
    'CN-CRIT' => (mr, Verdict(result: 'chinese', banner: 'RED', headline: 'CHINESE COMPONENT DETECTED',
        criticality: 'CRITICAL')),
    'CN' => (mr, Verdict(result: 'chinese', banner: 'RED', headline: 'CHINESE COMPONENT DETECTED',
        criticality: 'NON-CRITICAL')),
    'OK' => (mr, Verdict(result: 'non_chinese', banner: 'GREEN', headline: 'NON-CHINESE COMPONENT')),
    'UNK' => (mr, Verdict(result: 'unknown_origin', banner: 'YELLOW', headline: 'ORIGIN UNKNOWN')),
    _ => (mr, Verdict(result: 'not_found', banner: 'GREY', headline: 'COMPONENT NOT FOUND')),
  };
}

void main() {
  test('CSV with header: columns mapped, qty read, blank lines skipped', () {
    const csv = 'Item,Description,Mfr Part No.,Qty,Subsystem\n'
        '1,MCU,STM32F405RGT6,2,Flight Controller\n'
        '2,IMU,BMI088,1,Flight Controller\n'
        '3,,,1,\n';
    final lines = parseBom('drone.csv', utf8.encode(csv));
    expect(lines.length, 2);
    expect(lines.first.marking, 'STM32F405RGT6');
    expect(lines.first.qty, 2);
    expect(lines.first.description, 'MCU');
    expect(lines.first.subsystem, 'Flight Controller');
    expect(lines.first.ref, '1');
  });

  test('plain list: one marking per line', () {
    final lines = parseBomText('STM32F405RGT6\n\nBMI088\nCH340G\n');
    expect(lines.map((l) => l.marking), ['STM32F405RGT6', 'BMI088', 'CH340G']);
  });

  test('table without a part-number column is rejected with a readable message', () {
    expect(() => parseBom('x.csv', utf8.encode('Name,Colour\nA,red\nB,blue\n')),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('part-number'))));
  });

  test('rating: FAIL on Chinese in CRITICAL, REVIEW otherwise, PASS when all clear', () {
    BomReport run(List<String> m) => checkBom('t',
        [for (var i = 0; i < m.length; i++) BomLine(row: i + 1, marking: m[i])], fake);
    final fail = run(['OK', 'CN-CRIT', 'UNK']);
    expect(fail.rating, BomRating.fail);
    expect(fail.results.first.line.marking, 'CN-CRIT'); // worst first
    expect(run(['OK', 'CN']).rating, BomRating.review);
    expect(run(['OK', 'UNK']).rating, BomRating.review);
    expect(run(['OK', 'NOPE']).rating, BomRating.review);
    final pass = run(['OK', 'OK']);
    expect(pass.rating, BomRating.pass);
    expect(pass.verifiedPercent, 100);
  });

  testWidgets('PDF reports build for a single check and a whole-drone scorecard', (tester) async {
    await tester.runAsync(() async {
      const meta = ReportMeta(unit: 'Test Unit', inspector: 'Maj X', subject: 'UAV-01', remarks: 'n/a');
      final check = await buildCheckPdf(CheckRecord(marking: 'STM32F405', banner: 'RED',
          headline: 'CHINESE COMPONENT DETECTED', country: 'China', at: DateTime(2026, 1, 1)), meta);
      expect(String.fromCharCodes(check.take(4)), '%PDF');
      final lines = parseBom('d.txt', utf8.encode('CN-CRIT\nOK\nUNK\n'));
      final bom = await buildBomPdf(checkBom('d.txt', lines, fake), meta, logoVariant: 'alt');
      expect(String.fromCharCodes(bom.take(4)), '%PDF');
    });
  });
}
