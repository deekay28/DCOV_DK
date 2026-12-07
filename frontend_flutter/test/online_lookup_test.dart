// Online lookup: verdict rules (same cases as backend/tests/test_online_lookup.py),
// the direct Claude API loop against a mock HTTP client, and the flashing
// banner widget.
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dcov_field/services/online_lookup.dart';
import 'package:dcov_field/theme/dcov_theme.dart';
import 'package:dcov_field/widgets/online_lookup_card.dart';

Map<String, dynamic> comp([Map<String, dynamic> kw = const {}]) => {
      'name': 'MCU', 'part_number': 'X1', 'manufacturer': '', 'manufacturer_country': '',
      'country_of_origin': '', 'brand_or_seller': '', 'is_chinese': 'UNKNOWN',
      'chinese_link': '', 'rebranded_or_resold': false, 'confidence': 80,
      'evidence': '', 'sources': [], ...kw,
    };

OnlineLookupResult result(List<Map<String, dynamic>> comps) => OnlineLookupResult.fromReport(
    {'identified': comps.isNotEmpty, 'summary': '', 'components': comps},
    query: 'q', kind: 'marking', via: 'device');

void main() {
  group('verdict', () {
    test('Chinese component flashes red', () {
      final v = result([comp({'is_chinese': 'YES', 'confidence': 90})]).verdict;
      expect(v.banner, 'RED');
      expect(v.flash, isTrue);
      expect(v.headline, 'CHINESE ORIGIN COMPONENT FOUND');
    });

    test('low confidence Chinese is still red, asks to confirm', () {
      final v = result([comp({'is_chinese': 'YES', 'confidence': 40})]).verdict;
      expect(v.banner, 'RED');
      expect(v.headline, contains('CONFIRM'));
    });

    test('rebranded part made in China is red even if the flag says NO', () {
      final r = result([comp({'is_chinese': 'NO', 'brand_or_seller': 'US Drone Parts LLC',
          'country_of_origin': 'Made in Shenzhen, China', 'rebranded_or_resold': true})]);
      expect(r.verdict.banner, 'RED');
      expect(r.components.single.isChinese, 'YES');
    });

    for (final c in ['Hong Kong', 'PRC', "People's Republic of China", 'CHN']) {
      test('China spelling "$c"', () {
        expect(result([comp({'country_of_origin': c})]).verdict.banner, 'RED');
      });
    }

    for (final c in ['Taiwan', 'Taiwan (Republic of China)', 'ROC', 'Technology park, USA']) {
      test('not China: "$c"', () {
        expect(result([comp({'is_chinese': 'NO', 'country_of_origin': c})]).verdict.banner,
            'YELLOW');
      });
    }

    test('one Chinese part on a PCB makes the whole result red', () {
      final v = result([comp({'is_chinese': 'NO', 'country_of_origin': 'Japan'}),
          comp({'is_chinese': 'YES', 'part_number': 'GD32F103'})]).verdict;
      expect(v.banner, 'RED');
      expect(v.detail, contains('GD32F103'));
    });

    test('non-Chinese online is never green', () {
      final v = result([comp({'is_chinese': 'NO', 'country_of_origin': 'Germany'})]).verdict;
      expect(v.banner, 'YELLOW');
      expect(v.result, 'non_chinese_online');
    });

    test('nothing identified is grey', () {
      expect(result([]).verdict.banner, 'GREY');
    });
  });

  group('direct Claude API loop', () {
    final report = {
      'type': 'tool_use', 'id': 't1', 'name': kOnlineReportTool,
      'input': {'identified': true, 'summary': 'GigaDevice MCU', 'components': [
        comp({'part_number': 'GD32F103C8T6', 'manufacturer': 'GigaDevice',
            'manufacturer_country': 'China', 'is_chinese': 'YES'})]},
    };
    final search = {'type': 'web_search_tool_result', 'tool_use_id': 's1', 'content': [
      {'type': 'web_search_result', 'url': 'https://lcsc.com/x', 'title': 'LCSC'}]};

    test('resumes pause_turn, collects sources, returns the report', () async {
      final bodies = <Map<String, dynamic>>[];
      final headers = <Map<String, String>>[];
      final replies = [
        {'content': [search], 'stop_reason': 'pause_turn', 'model': 'claude-opus-5-5'},
        {'content': [report], 'stop_reason': 'tool_use', 'model': 'claude-opus-5-5'},
      ];
      final client = MockClient((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        headers.add(req.headers);
        return http.Response(jsonEncode(replies.removeAt(0)), 200);
      });
      final r = await DirectClaudeLookup('k', client: client).lookupMarking('GD32F103C8T6');
      expect(bodies, hasLength(2));
      expect((bodies[1]['messages'] as List).last['role'], 'assistant');
      expect(headers.first['x-api-key'], 'k');
      expect(headers.first['anthropic-version'], isNotEmpty);
      final toolNames = (bodies.first['tools'] as List).map((t) => t['name']).toSet();
      expect(toolNames, containsAll(['web_search', 'web_fetch', kOnlineReportTool]));
      expect(r.verdict.headline, 'CHINESE ORIGIN COMPONENT FOUND');
      expect(r.consultedSources.single.url, 'https://lcsc.com/x');
      expect(r.via, 'device');
    });

    test('rejected key gives an actionable message', () async {
      final client = MockClient((req) async => http.Response(
          jsonEncode({'type': 'error', 'error': {'type': 'authentication_error',
              'message': 'invalid x-api-key'}}), 401));
      expect(() => DirectClaudeLookup('bad', client: client).lookupMarking('X'),
          throwsA(isA<OnlineLookupException>().having(
              (e) => e.message, 'message', contains('Settings'))));
    });

    test('photo is sent as an image block', () async {
      Map<String, dynamic>? body;
      final client = MockClient((req) async {
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'content': [report], 'stop_reason': 'tool_use'}), 200);
      });
      final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, ...List.filled(64, 0)]);
      await DirectClaudeLookup('k', client: client).lookupImage(jpeg, hint: 'FC board');
      final first = ((body!['messages'] as List).first['content'] as List).first as Map;
      expect(first['type'], 'image');
      expect(first['source']['media_type'], 'image/jpeg');
    });
  });

  testWidgets('Chinese result shows the flashing banner and the finding', (tester) async {
    final r = result([comp({'is_chinese': 'YES', 'part_number': 'GD32F103C8T6',
        'manufacturer': 'GigaDevice', 'brand_or_seller': 'Generic seller',
        'rebranded_or_resold': true})]);
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.dark(),
        home: Scaffold(body: SingleChildScrollView(child: OnlineLookupCard(result: r)))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('CHINESE ORIGIN COMPONENT FOUND'), findsOneWidget);
    expect(find.textContaining('GD32F103C8T6'), findsWidgets);
    expect(find.text('CHINESE ORIGIN'), findsOneWidget);
    // The pulse keeps running; unmount so the test ends cleanly.
    await tester.pumpWidget(const SizedBox());
  });
}
