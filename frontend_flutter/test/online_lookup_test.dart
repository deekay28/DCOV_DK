// Free origin lookup: verdict rules, the offline maker table, DuckDuckGo HTML
// parsing, the web flow (mock HTTP - no network), and the flashing banner.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dcov_field/services/matching.dart';
import 'package:dcov_field/services/online_lookup.dart';
import 'package:dcov_field/theme/dcov_theme.dart';
import 'package:dcov_field/widgets/online_lookup_card.dart';

/// One DuckDuckGo HTML result block, in the shape html.duckduckgo.com serves.
String ddgResult(String url, String title, String snippet) => '''
<div class="result results_links results_links_deep web-result ">
  <div class="links_main links_deep result__body">
    <h2 class="result__title">
      <a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=${Uri.encodeComponent(url)}&amp;rut=abc">$title</a>
    </h2>
    <a class="result__snippet" href="//duckduckgo.com/l/?uddg=${Uri.encodeComponent(url)}">$snippet</a>
  </div>
</div>''';

String ddgPage(List<String> results) =>
    '<html><body><div id="links" class="results">${results.join()}</div></body></html>';

MockClient web({String ddg = '', Map<String, String> wikidata = const {}, int status = 200}) =>
    MockClient((req) async {
      if (req.url.host == 'html.duckduckgo.com') return http.Response(ddg, status);
      if (req.url.host == 'www.wikidata.org') {
        final action = req.url.queryParameters['action']!;
        return http.Response(wikidata[action] ?? '{}', 200);
      }
      return http.Response('', 404);
    });

OnlineComponent c(String isChinese, {int conf = 80, String maker = ''}) =>
    OnlineComponent(isChinese: isChinese, confidence: conf, manufacturer: maker);

void main() {
  late MakerKb kb;
  setUpAll(() {
    kb = MakerKb.fromJson(jsonDecode(File('assets/data/maker_origin.json').readAsStringSync())
        as Map<String, dynamic>);
  });

  group('verdict', () {
    test('Chinese link flashes red', () {
      final v = classifyOnline([c('YES', conf: 90)]);
      expect(v.banner, 'RED');
      expect(v.flash, isTrue);
      expect(v.headline, 'CHINESE ORIGIN COMPONENT FOUND');
    });
    test('weak Chinese link is red but asks to confirm', () {
      expect(classifyOnline([c('YES', conf: 55)]).headline, contains('CONFIRM'));
    });
    test('non-Chinese maker is never green', () {
      final v = classifyOnline([c('NO')]);
      expect(v.banner, 'YELLOW');
      expect(v.headline, contains('NOT A CLEARANCE'));
    });
    test('one Chinese finding among several makes it red', () {
      expect(classifyOnline([c('NO'), c('YES', maker: 'GigaDevice')]).banner, 'RED');
    });
    test('nothing found is grey', () => expect(classifyOnline([]).banner, 'GREY'));
    for (final s in ['China', 'Hong Kong', "People's Republic of China", 'Shenzhen, PRC']) {
      test('"$s" is China', () => expect(textIsChinese([s]), isTrue));
    }
    for (final s in ['Taiwan', 'Taiwan (Republic of China)', 'Technology Park, USA', 'Unknown']) {
      test('"$s" is not China', () => expect(textIsChinese([s]), isFalse));
    }
  });

  group('offline maker table', () {
    test('bundled table loads', () => expect(kb.makers.length, greaterThan(100)));
    test('Chinese chip prefixes', () {
      for (final p in ['GD32F103C8T6', 'CH340G', 'ESP32-S3', 'AT32F403ACGT7', 'APM32F103',
          'RK3588', 'UM980', 'EC25-E']) {
        expect(kb.byPartNumber(p)?.$1.chinese, isTrue, reason: p);
      }
    });
    test('non-Chinese and Taiwanese prefixes', () {
      for (final p in ['STM32F405RGT6', 'W25Q128JVSIQ', 'ICM-42688-P', 'BMI088', 'NRF52840']) {
        expect(kb.byPartNumber(p)?.$1.chinese, isFalse, reason: p);
      }
    });
    test('longest prefix wins', () {
      expect(kb.byPartNumber('MAX-M10S')!.$1.maker, 'u-blox');
    });
    test('name matching is whole-word', () {
      expect(kb.mentionedIn('Made by SZ DJI Technology').map((m) => m.maker), contains('DJI'));
      expect(kb.mentionedIn('adjustable djinn').map((m) => m.maker), isNot(contains('DJI')));
    });
  });

  test('browser search links: DuckDuckGo and Google, marking quoted', () {
    final d = FreeOriginLookup.browserSearchUri(' GD32F103 ');
    final g = FreeOriginLookup.googleSearchUri(' GD32F103 ');
    expect(d.host, 'duckduckgo.com');
    expect(g.toString(), startsWith('https://www.google.com/search?q='));
    expect(g.queryParameters['q'], '"GD32F103" manufacturer country of origin');
  });

  test('DuckDuckGo HTML parser decodes real URLs and snippets', () {
    final hits = parseDuckDuckGoHtml(ddgPage([
      ddgResult('https://www.lcsc.com/product/C1', 'GD32F103C8T6 &amp; more',
          'Manufacturer: <b>GigaDevice</b> 32-bit MCU'),
      ddgResult('https://example.org/x', 'Second', 'text'),
    ]));
    expect(hits, hasLength(2));
    expect(hits.first.url, 'https://www.lcsc.com/product/C1');
    expect(hits.first.title, 'GD32F103C8T6 & more');
    expect(hits.first.snippet, 'Manufacturer: GigaDevice 32-bit MCU');
  });

  group('lookup', () {
    test('offline: Chinese prefix is red with no network at all', () async {
      final r = await FreeOriginLookup(kb, client: MockClient((_) async => throw 'no network'))
          .lookupMarking('GD32F103C8T6', online: false);
      expect(r.verdict.headline, 'CHINESE ORIGIN COMPONENT FOUND');
      expect(r.via, 'offline');
      expect(r.components.single.manufacturer, startsWith('GigaDevice'));
    });

    test('web: unknown part listed with a Chinese brand by a non-Chinese seller', () async {
      final page = ddgPage([
        ddgResult('https://shop.example.com/a', 'XR-500 VTX - US Drone Store',
            'XR-500 video transmitter by Foxeer, ships from USA'),
        ddgResult('https://example.com/b', 'XR500 review', 'The Foxeer XR500 is a VTX'),
      ]);
      final r = await FreeOriginLookup(kb, client: web(ddg: page)).lookupMarking('XR-500');
      expect(r.via, 'web');
      expect(r.verdict.banner, 'RED');
      expect(r.components.first.manufacturer, 'Foxeer');
      expect(r.components.first.sources, hasLength(2));
    });

    test('web: "Country of origin: CN" in a listing is red', () async {
      final page = ddgPage([ddgResult('https://dist.example.com/p', 'ABC123XYZ',
          'ABC123XYZ sensor. Country of Origin: CN. In stock.')]);
      final r = await FreeOriginLookup(kb, client: web(ddg: page)).lookupMarking('ABC123XYZ');
      expect(r.verdict.banner, 'RED');
      expect(r.verdict.headline, contains('CONFIRM')); // a single listing
    });

    test('web: a GD32-vs-STM32 page does not make an ST part Chinese', () async {
      final page = ddgPage([
        ddgResult('https://a.example/1', 'GD32F103 vs STM32F103C8T6',
            'GigaDevice GD32 clone of STM32F103C8T6'),
        ddgResult('https://a.example/2', 'STM32F103C8T6 datasheet', 'STMicroelectronics MCU'),
      ]);
      final r = await FreeOriginLookup(kb, client: web(ddg: page)).lookupMarking('STM32F103C8T6');
      expect(r.verdict.banner, 'YELLOW');
    });

    test('web: unknown manufacturer resolved through Wikidata', () async {
      final page = ddgPage([ddgResult('https://d.example/q', 'QZ7788 regulator',
          'QZ7788 LDO. Manufacturer: Zhongwei Semi | Package SOT-23')]);
      final r = await FreeOriginLookup(kb, client: web(ddg: page, wikidata: {
        'wbsearchentities': jsonEncode({'search': [
          {'id': 'Q999', 'label': 'Zhongwei Semi', 'description': 'semiconductor company'}]}),
        'wbgetentities': jsonEncode({'entities': {'Q999': {'claims': {'P17': [
          {'mainsnak': {'datavalue': {'value': {'id': 'Q148'}}}}]}}}}),
      })).lookupMarking('QZ7788');
      expect(r.verdict.banner, 'RED');
      expect(r.components.single.manufacturerCountry, 'China');
    });

    test('web failure falls back to the offline result with a note', () async {
      final r = await FreeOriginLookup(kb, client: web(status: 503)).lookupMarking('ESP32-C3');
      expect(r.verdict.banner, 'RED');
      expect(r.notes.single, contains('HTTP 503'));
    });

    test('nothing anywhere is grey', () async {
      final r = await FreeOriginLookup(kb, client: web(ddg: ddgPage([])))
          .lookupMarking('ZZTOP999');
      expect(r.verdict.banner, 'GREY');
    });
  });

  testWidgets('Chinese result shows the flashing banner', (tester) async {
    final r = OnlineLookupResult(query: 'GD32F103C8T6', via: 'offline', summary: 's',
        components: [OnlineComponent(partNumber: 'GD32F103C8T6', manufacturer: 'GigaDevice',
            manufacturerCountry: 'China', isChinese: 'YES', confidence: 85)]);
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.dark(), home: Scaffold(
        body: SingleChildScrollView(child: OnlineLookupCard(result: r, marking: 'GD32F103C8T6',
            onSearch: () {})))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('CHINESE ORIGIN COMPONENT FOUND'), findsOneWidget);
    expect(find.text('CHINESE ORIGIN'), findsOneWidget);
    expect(find.text('SEARCH IN BROWSER'), findsOneWidget);
    expect(find.text('SEARCH ON GOOGLE'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('photo check turns red if any marking is Chinese', (tester) async {
    final ok = PhotoLine('BMI088', Verdict(result: 'non_chinese', banner: 'GREEN',
        headline: 'NON-CHINESE COMPONENT'));
    final bad = PhotoLine('CH340G', Verdict(result: 'not_found', banner: 'GREY',
        headline: 'COMPONENT NOT FOUND'))
      ..online = OnlineLookupResult(query: 'CH340G', via: 'offline', summary: '',
          components: [OnlineComponent(manufacturer: 'WCH', isChinese: 'YES', confidence: 85)]);
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.dark(), home: Scaffold(
        body: SingleChildScrollView(child: PhotoCheckCard(lines: [ok, bad])))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('CHINESE ORIGIN COMPONENT FOUND'), findsWidgets); // banner + row
    expect(find.textContaining('CH340G'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
