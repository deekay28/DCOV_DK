// Cases taken from the inspector's field test (u-blox NEO-M8P / ZED-F9P
// photos and their DataMatrix codes): serials and logo text must not be
// checked as part numbers, and a DuckDuckGo "are you human" page (HTTP 202)
// must pause automatic searches instead of being retried.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dcov_field/services/ocr_ranking.dart';
import 'package:dcov_field/services/online_lookup.dart';

void main() {
  group('marking classes from the field photos', () {
    test('DataMatrix serial numbers are serials, not part numbers', () {
      for (final s in ['A78000045850203', 'G63000114100100', 'A7800004585', '1091020020101']) {
        expect(isPartNumberLike(s), isFalse, reason: s);
      }
      expect(classifyMarking('G63000114100100'), 'serial');
      expect(classifyMarking('1091020020101'), 'serial');
    });

    test('logo and silkscreen noise is not a part number', () {
      expect(classifyMarking('MOOO00000O'), 'noise');
      for (final w in ['UBLOX', 'UBLOXAG', 'BLOX', 'RESERVED', 'RIGHTS']) {
        expect(classifyMarking(w), 'vendor', reason: w);
      }
      for (final w in ['SENSOR', 'CHIPS', 'EFICIENCY', 'ONE', 'CED', 'IN', 'MUN', 'AL', '10', '1S']) {
        expect(isPartNumberLike(w), isFalse, reason: w);
      }
    });

    test('real u-blox part numbers are kept', () {
      for (final p in ['NEOM8P011', 'NEO-M8P-0-11', 'ZEDF9P01B00', 'ZED-F9P-01B-00',
          'STM32F405RGT6', 'GD32F405RGT6']) {
        expect(isPartNumberLike(p), isTrue, reason: p);
      }
    });

    test('ZED-F9P board photo: one part number, serials and logos set aside', () {
      final r = rankOcrLines(['u-blox', 'ZED-F9P-01B-00', 'G6300011410', 'MOOO00000O',
          'UBLOX AG', 'All rights reserved', '1091020020101', 'RTK高精度板卡']);
      expect(r.partNumbers.first, 'ZEDF9P01B00');
      expect(r.multipleParts, isFalse);
      expect(r.partNumbers, isNot(contains('G6300011410')));
      expect(r.partNumbers, isNot(contains('1091020020101')));
      expect(r.partNumbers, isNot(contains('MOOO00000O')));
      expect(r.otherText, isNotEmpty);
    });

    test('"Drone Chips" picture: only the NEO-M8P marking is checked', () {
      final r = rankOcrLines(['NEO-M8P-0-11', 'A7800004585', 'EFICIENCY', 'SENSOR',
          'u-blox', 'ONE', 'CHIPS', 'CED', 'IN', 'MUN']);
      expect(r.partNumbers, ['NEOM8P011']);
      expect(r.multipleParts, isFalse);
    });
  });

  group('GNSS board photo (SkyTraq PX1125S on a breakout board)', () {
    test('pin names and designators are not markings; the module is', () {
      for (final w in ['GROUND', 'TXD2S', 'RXD2S', 'TXD2M', '6NC', 'GPIO', 'SCL', 'SDA', 'BOOT',
          'GND', '1PPS', 'ERST', '5VEXT', 'R19', 'C12', 'U6', 'J5']) {
        expect(classifyMarking(w), 'noise', reason: w);
      }
      for (final p in ['PX1125S01A', 'TL431', 'TXS0108', 'LM317', 'STM32F405RGT6']) {
        expect(classifyMarking(p), isNot('noise'), reason: p);
      }
      final r = rankOcrLines(['SkyTraQ', 'PX1125S-01A', 'lot:M2428U01', '8. TXD2M', '7. GROUND',
          '6. NC', '3. RXD2S', 'PARRY', 'TECHNOLOGY', 'R19 C12 U6']);
      expect(r.partNumbers.first, 'PX1125S01A');
      expect(r.candidates, contains('M2428U01'));
      expect(r.candidates, isNot(contains('LOTM2428U01')));
      expect(r.otherText, contains('SKYTRAQ'));
      for (final n in ['GROUND', 'TXD2M', 'RXD2S', 'R19']) {
        expect(r.partNumbers, isNot(contains(n)));
        expect(r.otherText, isNot(contains(n)));
      }
    });
  });

  group('web search', () {
    late MakerKb kb;
    setUpAll(() {
      kb = MakerKb.fromJson(jsonDecode(File('assets/data/maker_origin.json').readAsStringSync())
          as Map<String, dynamic>);
    });

    test('HTTP 202 human-check page pauses the automatic search', () async {
      var calls = 0;
      final lookup = FreeOriginLookup(kb, client: MockClient((req) async {
        calls++;
        return http.Response('<html>bots use DuckDuckGo too</html>', 202);
      }));
      final r1 = await lookup.lookupMarking('ZZQ12345');
      expect(r1.notes.join(' '), contains('SEARCH THE WEB HERE'));
      expect(r1.notes.join(' '), isNot(contains('202')));
      expect(lookup.webPaused, isTrue);
      final before = calls;
      final r2 = await lookup.lookupMarking('ZZQ67890');
      expect(calls, before, reason: 'no new request while paused');
      expect(r2.notes.join(' '), contains('paused'));
    });

    test('Google results read from the in-app page: u-blox part is not Chinese', () async {
      const page = '''
"NEO-M8P-0-11" manufacturer country of origin
All Images Shopping News
u-blox
https://www.u-blox.com › products › neo-m8p
NEO-M8P series - u-blox
NEO-M8P-0-11 GNSS module with RTK for rover. u-blox AG, Thalwil, Switzerland.
Mouser Electronics
NEO-M8P-0-11 u-blox | Mouser
Manufacturer: u-blox. NEO-M8P-0-11 RF Receiver GNSS module.''';
      final hits = pageTextHits(page, 'NEO-M8P-0-11');
      expect(hits, isNotEmpty);
      expect(hits.any((h) => h.title.contains('manufacturer country of origin')), isFalse);
      final r = await FreeOriginLookup(kb, client: MockClient((_) async => throw 'unused'))
          .lookupFromPageText('NEO-M8P-0-11', page);
      expect(r.chineseFound, isFalse);
      expect(r.via, 'web');
    });

    test('Google results naming a Chinese maker give a Chinese result', () async {
      const page = '''
QZ7788ABC datasheet
Shenzhen Example Microelectronics Co., Ltd
QZ7788ABC - 32-bit MCU made in China by Shenzhen Example Microelectronics, Shenzhen, China.''';
      final r = await FreeOriginLookup(kb, client: MockClient((_) async => throw 'unused'))
          .lookupFromPageText('QZ7788ABC', page);
      expect(r.chineseFound, isTrue);
    });

    test('maker names read off a chip are identified offline (BLOX -> u-blox)', () async {
      final lookup = FreeOriginLookup(kb, client: MockClient((_) async => throw 'offline'));
      for (final m in ['BLOX', 'UBLOX', 'U-BLOX', 'u-blox', 'UBLOX AG']) {
        final r = await lookup.lookupMarking(m, online: false);
        expect(r.components.single.manufacturer, 'u-blox', reason: m);
        expect(r.chineseFound, isFalse, reason: m);
      }
      for (final m in ['PX1125S-01A', 'SKYTRAQ', 'SkyTraq']) {
        final r = await lookup.lookupMarking(m, online: false);
        expect(r.components.single.manufacturer, 'SkyTraq Technology', reason: m);
        expect(r.components.single.manufacturerCountry, 'Taiwan');
        expect(r.chineseFound, isFalse);
      }
      final g = await lookup.lookupMarking('GIGADEVICE', online: false);
      expect(g.chineseFound, isTrue);
      for (final w in ['MINUTES', 'YOU', 'AGO', 'SENSOR', 'CHIPS', 'MOTOR', 'TEK']) {
        expect((await lookup.lookupMarking(w, online: false)).components, isEmpty, reason: w);
      }
    });

    test('blank page is not a verdict', () async {
      final r = await FreeOriginLookup(kb, client: MockClient((_) async => throw 'unused'))
          .lookupFromPageText('QZ7788ABC', '');
      expect(r.chineseFound, isFalse);
      expect(r.verdict.banner, 'GREY');
    });
  });
}
