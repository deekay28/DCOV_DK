import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dcov_field/models/models.dart';
import 'package:dcov_field/screens/analytics_screen.dart';
import 'package:dcov_field/screens/inspections_screen.dart';
import 'package:dcov_field/screens/local_inspections_view.dart';
import 'package:dcov_field/screens/reports_screen.dart';
import 'package:dcov_field/services/app_state.dart';
import 'package:dcov_field/services/local_reports.dart';
import 'package:dcov_field/services/local_store.dart';
import 'package:dcov_field/services/online_lookup.dart';
import 'package:dcov_field/services/pdf_reports.dart';
import 'package:dcov_field/theme/dcov_theme.dart';

Future<AppState> _app(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  late AppState app;
  await tester.runAsync(() async {
    app = AppState(await LocalStore.open());
    await app.catalog.loadBundled();
  });
  return app;
}

void main() {
  testWidgets('a local inspection tags checks, signs off, and survives a restart', (tester) async {
    final app = await _app(tester);
    expect(app.isLoggedIn, isFalse);
    await tester.runAsync(() async {
      final insp = await app.startLocalInspection(platform: 'Quad-X', serialNumber: 'UAV-07');
      expect(insp.id, startsWith('L-'));
      expect(app.activeInspectionId, insp.id);
      expect(app.serverInspectionId, isNull, reason: 'local ids never go to a server');
      await app.verify('H3 LB042BA 9BA2'); // Chinese, CRITICAL
      await app.verify('SN74LVC1G08');
      app.clearActiveInspection();
      await app.verify('STM32F446RCT7'); // not in the inspection
      expect(app.checksFor(insp.id).length, 2);
      await app.signLocalInspection(insp, signedBy: 'Maj X', escalate: true);
      expect(insp.status, 'escalated');

      final again = AppState(await LocalStore.open());
      expect(again.localInspections.single.number, insp.number);
      expect(again.localInspections.single.status, 'escalated');
      expect(again.store.loadHistory().where((h) => h.inspectionId == insp.id).length, 2);

      final r = buildInspectionReport(number: insp.number, label: insp.label,
          details: const [('Platform', 'Quad-X')], checks: app.checksFor(insp.id));
      final pdf = await buildTablePdf(r, const ReportMeta(unit: 'U', inspector: 'I', subject: 'S', remarks: ''));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });

  test('history entries keep their inspection id through JSON', () {
    final h = HistoryEntry(at: DateTime(2026), raw: 'X', normalized: 'X', result: 'chinese',
        method: 'exact', score: 100, inspectionId: 'L-1');
    expect(HistoryEntry.fromJson(jsonDecode(jsonEncode(h.toJson()))).inspectionId, 'L-1');
    final old = HistoryEntry.fromJson({'at': '2026-01-01T00:00:00', 'raw': 'X', 'normalized': 'X',
      'result': 'chinese', 'method': 'exact', 'score': 100});
    expect(old.inspectionId, '');
  });

  testWidgets('analytics and every report work from the phone\'s own data', (tester) async {
    final app = await _app(tester);
    await tester.runAsync(() async {
      for (final m in ['H3 LB042BA 9BA2', 'H3 LB042BA 9BA2', 'SN74LVC1G08', 'STM32F446RCT7']) {
        await app.verify(m);
      }
      final rows = app.catalog.index.rows;
      final a = LocalAnalytics.compute(app.history, rows, 30);
      expect(a.total, 4);
      expect(a.red, greaterThanOrEqualTo(2));
      expect(a.topChinese.first.total, 2);
      expect(a.timeline.length, 30);
      expect(a.catalogue['total'], rows.length);

      for (final d in localReportDefs) {
        final r = buildLocalReport(d.key, app.history, rows, 90);
        expect(r.tables, isNotEmpty, reason: d.key);
        final pdf = await buildTablePdf(r, const ReportMeta(unit: 'U', inspector: 'I', subject: '', remarks: ''));
        expect(String.fromCharCodes(pdf.take(4)), '%PDF', reason: d.key);
        expect(utf8.decode(reportCsv(r)), contains(r.title));
      }
      final chinese = buildLocalReport('chinese_components', app.history, rows, 30);
      expect(chinese.tables.first.rows.length, rows.where((r) => r['is_chinese'] == 'YES').length);
    });
  });

  testWidgets('signed out, the three screens show on-phone versions, not a sign-in notice', (tester) async {
    final app = await _app(tester);
    tester.view.physicalSize = const Size(412 * 3, 915 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await app.startLocalInspection(platform: 'Quad-X', serialNumber: 'UAV-07');
      for (final m in ['H3 LB042BA 9BA2', 'H3 LB042BA 9BA2', 'STM32G491KCU6', 'SN74LVC1G08']) {
        await app.verify(m);
      }
    });
    for (final screen in <Widget>[AnalyticsScreen(app: app), InspectionsScreen(app: app), ReportsScreen(app: app)]) {
      await tester.pumpWidget(MaterialApp(theme: DcovTheme.light(), home: screen));
      await tester.pump();
      expect(find.textContaining(RegExp(r'^Sign in to (view|generate)')), findsNothing);
      expect(find.textContaining('this phone'), findsWidgets);
    }
    expect(find.text('Inspection Report'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.light(),
        home: LocalInspectionDetail(app: app, insp: app.localInspections.first)));
    await tester.pump();
    expect(find.text('SIGN OFF'), findsOneWidget);
  });

  testWidgets('a marking not in the catalogue gets the lookup result as a History remark', (tester) async {
    final app = await _app(tester);
    await tester.runAsync(() async {
      app.makerKb.makers.addAll(MakerKb.fromJson(
          jsonDecode(File('assets/data/maker_origin.json').readAsStringSync())).makers);
      await app.verify('GD32F405RGT6');
      expect(app.history.first.result, 'not_found');
      final r = await app.onlineLookupMarking('GD32F405RGT6', web: false, notify: false);
      expect(r.chineseFound, isTrue);
      final h = app.history.first;
      expect(h.result, 'chinese');
      expect(h.banner, 'RED');
      expect(h.remarks, contains('CHINESE'));
      expect(h.remarks, contains('GigaDevice'));
      final pdf = await buildHistoryPdf(app.history, const ReportMeta(unit: 'U', inspector: 'I', subject: 'S', remarks: ''));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });
}
