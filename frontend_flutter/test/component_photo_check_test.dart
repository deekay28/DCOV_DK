import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:dcov_field/services/component_photo_check.dart';
import 'package:dcov_field/services/online_lookup.dart';

ComponentKb _kb() => ComponentKb.fromJson(
    jsonDecode(File('assets/data/drone_components.json').readAsStringSync()),
    jsonDecode(File('assets/data/component_brands.json').readAsStringSync()));

MakerKb _makers() =>
    MakerKb.fromJson(jsonDecode(File('assets/data/maker_origin.json').readAsStringSync()));

void main() {
  final kb = _kb();
  final makers = _makers();
  ComponentAnalysis check(String text, {String? type, ImageSearchFinding img = ImageSearchFinding.none,
          String note = '', String Function(String)? cat}) =>
      analyseComponent(text, kb: kb, makers: makers, typeId: type, catalogueCheck: cat,
          imageFinding: img, imageFindingNote: note);

  test('knowledge base loads and is consistent', () {
    expect(kb.types.length, greaterThanOrEqualTo(20));
    expect(kb.classes.map((c) => c.id), containsAll(['fpv', 'surveillance', 'logistics', 'fixed_wing']));
    expect(kb.brands.length, greaterThan(80));
    for (final c in kb.classes) {
      for (final p in c.parts) {
        expect(kb.type(p), isNotNull, reason: '${c.id} -> $p');
      }
    }
    expect(kb.makersOf('gimbal').first.chinese, isTrue);
  });

  test('Cube Orange flight controller (sample photo): recognised, China-made, doubtful', () {
    final a = check('cube\nCAN2 CAN1 TELEM2 ADC TELEM1 GPS2 I2C\nPOWER1 POWER2 SBUS RCIN\nMAIN OUT AUX OUT');
    expect(a.type?.id, 'flight_controller');
    expect(a.typeGuessed, isTrue);
    expect(a.brands.single.$1.name, startsWith('CubePilot'));
    expect(a.verdict.result, 'doubtful');
    expect(a.verdict.headline, contains('CHINESE LINK'));
    expect(a.verdict.banner, isNot('GREEN'));
  });

  test('"cube" alone, on an unknown part, is not taken as a brand', () {
    final a = check('ice cube tray');
    expect(a.brands, isEmpty);
  });

  test('"Here" GPS puck counts only when the part is a GPS', () {
    expect(check('Here', type: 'gnss').brands.single.$1.name, startsWith('CubePilot'));
    expect(check('Here', type: 'motor').brands, isEmpty);
  });

  test('B12 remote with "Make in India" label: doubtful, check for rebadging', () {
    final a = check('Model: B12\nB12 remote control\nCapacity: 10000mAh\n'
        'Frequency: 2400-2476MHz/5725-5829MHz\nInput Power: PD 18W\nMake in India\n26B12G0077');
    expect(a.type?.id, 'rc_transmitter');
    expect(a.models, contains('B12'));
    expect(a.verdict.result, 'doubtful');
    expect(a.findings.any((f) => f.title.contains('Make in India')), isTrue);
    expect(a.searchQuery, contains('B12'));
  });

  test('unmarked motor: doubtful - not identified, high risk', () {
    final a = check('', type: 'motor');
    expect(a.verdict.headline, contains('NOT IDENTIFIED'));
    expect(a.verdict.detail, contains('very high'));
  });

  test('propeller size code only: doubtful', () {
    final a = check('43.1E-203', type: 'propeller');
    expect(a.verdict.result, 'doubtful');
  });

  test('Chinese brand on the item -> RED', () {
    final a = check('SIYI A8 mini', type: 'gimbal');
    expect(a.verdict.result, 'chinese');
    expect(a.verdict.banner, 'RED');
  });

  test('short capital brands need capitals (DJI)', () {
    expect(check('DJI O3 Air Unit').verdict.result, 'chinese');
    expect(check('the dji word in text').brands, isEmpty);
  });

  test('Made in China / CMIIT ID / Chinese address -> RED', () {
    expect(check('Made in China').verdict.result, 'chinese');
    expect(check('CMIIT ID: 2021DP1234').verdict.result, 'chinese');
    expect(check('Shenzhen XYZ Technology Co., Ltd').verdict.result, 'chinese');
  });

  test('non-Chinese brand -> no Chinese link, never a clearance', () {
    final a = check('u-blox ZED-F9P', type: 'gnss');
    expect(a.verdict.result, 'no_link');
    expect(a.verdict.headline, contains('NOT A CLEARANCE'));
  });

  test('inspector image-search finding changes the verdict', () {
    expect(check('', type: 'gimbal', img: ImageSearchFinding.chinese).verdict.result, 'chinese');
    // A brand typed after the image search is analysed too.
    expect(check('', type: 'motor', img: ImageSearchFinding.unclear, note: 'T-Motor MN501')
        .verdict.result, 'chinese');
  });

  test('catalogue and chip-maker table are consulted for markings on the label', () {
    final a = check('Model: XR-77 GD32F405', cat: (m) => m == 'XR-77' ? 'chinese' : 'not_found');
    expect(a.verdict.result, 'chinese');
    expect(a.findings.any((f) => f.title.contains('GD32F405')), isTrue);
  });

  test('FCC ID is extracted for an online check', () {
    final a = check('FCC ID: 2ANDR-XYZ100');
    expect(a.fccIds, ['2ANDR-XYZ100']);
    expect(ImageSearchLinks.fccSearch(a.fccIds.first).toString(), contains('fccid.io'));
  });

  test('web results: Chinese makers for an identified item', () {
    final a = check('Model: B12', type: 'rc_transmitter');
    final r = ComponentWebResult('q', [WebHit('SIYI MK15 handheld', 'https://x', 'remote')],
        ['SIYI Technology'], [], []);
    final f = r.findings(specific: a.identified);
    expect(f.single.level, 'red');
    final r2 = ComponentWebResult('q', [WebHit('a', 'https://x', 'b')], ['SIYI Technology'],
        ['Futaba'], []);
    expect(r2.findings(specific: true).single.level, 'amber');
  });
}
