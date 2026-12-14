import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dcov_field/screens/component_check_screen.dart';
import 'package:dcov_field/screens/components_guide_screen.dart';
import 'package:dcov_field/services/app_state.dart';
import 'package:dcov_field/services/component_photo_check.dart';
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
    app.referenceDirOverride = Directory.systemTemp.createTempSync('refs');
    await app.catalog.loadBundled();
    final kb = ComponentKb.fromJson(
        jsonDecode(File('assets/data/drone_components.json').readAsStringSync()),
        jsonDecode(File('assets/data/component_brands.json').readAsStringSync()));
    app.componentKb.types.addAll(kb.types);
    app.componentKb.classes.addAll(kb.classes);
    app.componentKb.brands.addAll(kb.brands);
    app.makerKb.makers.addAll(MakerKb.fromJson(
        jsonDecode(File('assets/data/maker_origin.json').readAsStringSync())).makers);
  });
  return app;
}

void main() {
  testWidgets('component check screen: B12 remote label, save to history and inspection', (tester) async {
    final app = await _app(tester);
    tester.view.physicalSize = const Size(412 * 3, 915 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final photo = img.encodePng(img.Image(width: 64, height: 48));
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.light(), home: ComponentCheckScreen(
        app: app, photo: photo,
        readText: 'Model: B12\nB12 remote control\nMake in India\nCapacity: 10000mAh')));
    await tester.pump();
    expect(find.textContaining('DOUBTFUL'), findsOneWidget);
    expect(find.textContaining('Make in India'), findsWidgets);

    // Verdict hero with the confidence bar, then the evidence.
    expect(find.text('CONFIDENCE'), findsOneWidget);
    expect(find.text('Evidence'), findsOneWidget);
    // The image-search card, with the one-tap Lens button.
    await tester.scrollUntilVisible(find.text('IMAGE SEARCH (GOOGLE LENS)'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('IMAGE SEARCH (GOOGLE LENS)'), findsOneWidget);
    expect(find.text('Yandex Images'), findsNothing);

    // The inspector used the Google app and reports what it showed.
    await tester.scrollUntilVisible(find.text('Used the Google app instead?'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -250));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Used the Google app instead?'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.scrollUntilVisible(find.text('Listed as Chinese'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Listed as Chinese'));
    await tester.pump();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 6000));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('CHINESE ORIGIN COMPONENT FOUND'), findsOneWidget);
    // An inspector's image-search finding is proof.
    expect(find.text('PROOF'), findsWidgets);

    await tester.runAsync(() async {
      final insp = await app.startLocalInspection(platform: 'Quad', serialNumber: 'X1');
      final a = app.analyseComponentText('SIYI A8 mini', typeId: 'gimbal');
      final h = await app.recordComponentCheck(a);
      expect(h.mode, 'component_photo');
      expect(h.banner, 'RED');
      expect(app.checksFor(insp.id).single.raw, contains('SIYI'));

      final pdf = await buildTablePdf(TableReport(title: 'Component photo check', photo: photo,
          verdict: (a.verdict.banner, a.verdict.headline, a.verdict.detail)),
          const ReportMeta(unit: 'U', inspector: 'I', subject: 'S', remarks: ''));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });

  testWidgets('parts guide lists drone classes and parts', (tester) async {
    final app = await _app(tester);
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.light(), home: ComponentsGuideScreen(app: app)));
    await tester.pump();
    expect(find.text('FPV / strike drone'), findsOneWidget);
    await tester.tap(find.text('FPV / strike drone'));
    await tester.pump();
    expect(find.text('Brushless motor'), findsOneWidget);
    expect(find.text('Gimbal camera (EO / IR)'), findsNothing);
  });
}
