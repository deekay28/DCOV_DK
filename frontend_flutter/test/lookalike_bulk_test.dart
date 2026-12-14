import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dcov_field/services/app_state.dart';
import 'package:dcov_field/services/bulk_photos.dart';
import 'package:dcov_field/services/component_photo_check.dart';
import 'package:dcov_field/services/local_store.dart';
import 'package:dcov_field/services/pdf_reports.dart';
import 'package:dcov_field/services/visual_match.dart';

ComponentKb _kb() => ComponentKb.fromJson(
    jsonDecode(File('assets/data/drone_components.json').readAsStringSync()),
    jsonDecode(File('assets/data/component_brands.json').readAsStringSync()));

Float32List _vec(List<double> v) => Float32List.fromList(v);

Uint8List _docx(List<(String, List<String>)> paras, Map<String, Uint8List> media) {
  final body = StringBuffer();
  var rid = 0;
  final rels = StringBuffer();
  for (final (text, imgs) in paras) {
    body.write('<w:p>');
    if (text.isNotEmpty) body.write('<w:r><w:t xml:space="preserve">$text</w:t></w:r>');
    for (final m in imgs) {
      rid++;
      body.write('<w:r><w:drawing><a:blip r:embed="rId$rid"/></w:drawing></w:r>');
      rels.write('<Relationship Id="rId$rid" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$m"/>');
    }
    body.write('</w:p>');
  }
  final a = Archive();
  void add(String n, List<int> b) => a.addFile(ArchiveFile(n, b.length, b));
  add('word/document.xml', utf8.encode('<w:document><w:body>$body</w:body></w:document>'));
  add('word/_rels/document.xml.rels', utf8.encode('<Relationships>$rels</Relationships>'));
  media.forEach((k, v) => add('word/media/$k', v));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  final kb = _kb();

  group('unit brand list', () {
    test('all 47 brands from the unit list, with companies', () {
      final unit = kb.brands.where((b) => b.source.startsWith('Unit list')).toList();
      expect(unit.length, 47);
      expect(unit.every((b) => b.who.isNotEmpty && b.chinese), isTrue);
      expect(unit.where((b) => b.company.isNotEmpty).length, greaterThan(30));
      for (final n in ['GEPRC', 'Radiolink', 'Bonka', 'Eachine', 'Tarot', 'Readytosky', 'Amass',
          'Skyzone', 'Axisflying', 'JHEMCU']) {
        expect(kb.brandNamed(n), isNotNull, reason: n);
      }
    });

    test('a model on its own names the Chinese company', () {
      final a = analyseComponent('Gimbal camera A8 mini', kb: kb);
      expect(a.verdict.result, 'chinese');
      expect(a.findings.first.title, 'SIYI Technology A8 mini - Chinese model');
      expect(a.findings.first.detail, contains('SIYI Technology (Shenzhen) Co., Ltd.'));
      expect(a.label, 'SIYI Technology A8 mini');
    });

    test('short models only count for the right kind of part', () {
      expect(analyseComponent('H12', kb: kb, typeId: 'rc_transmitter').brands.single.$1.name, 'Skydroid');
      expect(analyseComponent('H12', kb: kb, typeId: 'motor').brands, isEmpty);
      expect(analyseComponent('Skydroid H12', kb: kb).brands.single.$3, 'H12');
    });

    test('processor names do not point to a brand', () {
      expect(analyseComponent('STM32F405 F405 H743', kb: kb, typeId: 'flight_controller')
          .brands, isEmpty);
    });
  });

  group('look-alikes', () {
    const mk15 = LookAlike(brand: 'SIYI Technology', model: 'MK15',
        company: 'SIYI Technology (Shenzhen) Co., Ltd.', country: 'China (Shenzhen)');

    test('confirmed by the inspector -> RED, names model and company', () {
      final a = analyseComponent('Model: B12\nMake in India', kb: kb, typeId: 'rc_transmitter',
          lookAlikes: [const LookAlike(brand: 'Skydroid', model: 'H12',
              company: 'Quanzhou Skydroid Technology Co., Ltd., Fujian', confirmed: true)]);
      expect(a.verdict.result, 'chinese');
      expect(a.verdict.headline, 'LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE');
      expect(a.verdict.detail, contains('Skydroid H12'));
      expect(a.verdict.detail, contains('Quanzhou Skydroid'));
      expect(a.verdict.detail, contains('re-labelled'));
    });

    test('photo match strength decides red / doubtful / nothing', () {
      LookAlike at(double s) => LookAlike(brand: mk15.brand, model: mk15.model, score: s);
      expect(analyseComponent('', kb: kb, lookAlikes: [at(0.86)]).verdict.result, 'chinese');
      final mid = analyseComponent('', kb: kb, lookAlikes: [at(0.70)]);
      expect(mid.verdict.headline, 'DOUBTFUL - CHINESE LINK, CHECK THOROUGHLY');
      expect(mid.findings.single.title, contains('Looks similar to Chinese model SIYI Technology MK15'));
      expect(analyseComponent('', kb: kb, lookAlikes: [at(0.5)]).findings, isEmpty);
    });

    test('a label proof keeps the plain Chinese headline', () {
      final a = analyseComponent('Made in China', kb: kb, lookAlikes: [mk15]);
      expect(a.verdict.headline, 'CHINESE ORIGIN COMPONENT FOUND');
    });
  });

  group('reference library', () {
    test('matches, keeps the best per model, and survives export / import', () async {
      final dir = Directory.systemTemp.createTempSync('ref');
      final lib = await ReferenceLibrary.open(dir);
      ReferencePhoto r(String id, String model, List<double> v) => ReferencePhoto(
          id: id, brand: 'Skydroid', model: model, addedAt: DateTime(2026), embedding: _vec(v));
      await lib.add(r('a', 'H12', [1, 0, 0]), Uint8List.fromList([1, 2, 3]));
      await lib.add(r('b', 'H12', [0.9, 0.1, 0]), null);
      await lib.add(r('c', 'T12', [0, 1, 0]), null);
      final m = lib.matches(_vec([0.95, 0.05, 0]));
      expect(m.length, 1);
      expect(m.single.$1.model, 'H12');
      expect(m.single.$2, greaterThan(0.99));

      final again = await ReferenceLibrary.open(dir);
      expect(again.items.length, 3);
      final pack = await again.exportPack();
      final other = await ReferenceLibrary.open(Directory.systemTemp.createTempSync('ref2'));
      expect(await other.importPack(pack), 3);
      expect(await other.importPack(pack), 0, reason: 'no duplicates');
      expect(other.thumb('a').readAsBytesSync(), [1, 2, 3]);
    });

    testWidgets('photos are prepared at 224 x 224 for the image model', (tester) async {
      await tester.runAsync(() async {
        final png = Uint8List.fromList(img.encodePng(img.Image(width: 80, height: 40)));
        final x = await photoToInput(png);
        expect(x!.length, 224 * 224 * 3);
        expect(x.first, 1.0, reason: 'white padding above the wide picture');
        expect(x[(112 * 224 + 112) * 3], closeTo(-1.0, 0.01), reason: 'black picture in the middle');
      });
    });

    testWidgets('app saves a confirmed look-alike photo as a reference', (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await tester.runAsync(() async {
        final app = AppState(await LocalStore.open());
        app.referenceDirOverride = Directory.systemTemp.createTempSync('refs');
        app.componentKb.brands.addAll(kb.brands);
        final png = Uint8List.fromList(img.encodePng(img.Image(width: 30, height: 30)));
        final r = await app.addReference(png, embedding: _vec([1, 0, 0]), brand: 'skydroid', model: 'H12');
        expect(r!.company, contains('Quanzhou Skydroid'));
        final looks = await app.lookAlikesFor(_vec([0.97, 0.1, 0]));
        expect(looks.single.name, 'Skydroid H12');
        expect(looks.single.score, greaterThan(0.9));
      });
    });
  });

  group('watchlist on the phone', () {
    testWidgets('added models and brands are used by later checks', (tester) async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({});
      await tester.runAsync(() async {
        final app = AppState(await LocalStore.open());
        app.useComponentKb(_kb());
        expect(app.componentKb.brands.length, kb.brands.length);
        // A model added to a built-in brand.
        await app.saveCustomBrand(ComponentBrand('Skydroid', 'China', 'chinese', const [], const [],
            const [], 'Google Lens match', models: const ['G12'], custom: true, id: 'custom:1'));
        final a = app.analyseComponentText('Model: G12 remote control');
        expect(a.verdict.result, 'chinese');
        expect(a.findings.first.title, 'Skydroid G12 - Chinese model');
        // A new brand.
        await app.saveCustomBrand(ComponentBrand('Acmeprop', 'China', 'chinese', const ['Acmeprop'],
            const [], const ['propeller'], '', custom: true, id: 'custom:2'));
        expect(app.analyseComponentText('ACMEPROP 1555').verdict.result, 'chinese');
        expect(app.customBrands.length, 2);
        await app.deleteCustomBrand('custom:1');
        expect(app.analyseComponentText('Model: G12 remote control').verdict.result, isNot('chinese'));
      });
    });
  });

  group('Word file', () {
    test('pictures come out in order with their captions', () {
      final png = Uint8List.fromList(img.encodePng(img.Image(width: 4, height: 4)));
      final d = extractDocxPhotos(_docx([
        ('Inspection of drone UAV-07', []),
        ('', ['image1.png']),
        ('Remote controller, Model B12', []),
        ('Flight controller', ['image2.png']),
        ('', ['image3.emf']),
        ('', ['image1.png']), // same picture again
      ], {'image1.png': png, 'image2.png': png, 'image3.emf': Uint8List(3)}));
      expect(d.photos.map((p) => p.name), ['image1.png', 'image2.png']);
      expect(d.photos[0].caption, 'Remote controller, Model B12');
      expect(d.photos[1].caption, 'Flight controller');
      expect(d.skipped, ['image3.emf']);
    });

    test('a file that is not .docx is refused clearly', () {
      expect(() => extractDocxPhotos(Uint8List.fromList(utf8.encode('hello'))),
          throwsA(isA<FormatException>()));
    });

    test('bulk report builds', () async {
      final pdf = await buildBulkPdf([
        const BulkReportRow(source: 'a.jpg', item: 'Skydroid H12', type: 'Remote', banner: 'RED',
            headline: 'LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE', finding: 'x'),
        const BulkReportRow(source: 'b.jpg', item: 'Motor', type: 'Motor', banner: 'YELLOW',
            headline: 'DOUBTFUL - NOT IDENTIFIED, CHECK THOROUGHLY', finding: 'y'),
      ], const ReportMeta(unit: 'U', inspector: 'I', subject: 'S', remarks: ''));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });
}
