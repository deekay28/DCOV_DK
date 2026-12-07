import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// Online origin lookup for markings and photos that are NOT in the catalogue.
///
/// Two transports, same result shape:
///  * the DCOV server (`POST /api/v1/online/lookup[-image]`) when signed in -
///    the API key stays on the server and every lookup is audit-logged;
///  * directly from this device to the Claude API, with a key an
///    administrator entered in Settings (no server needed, internet needed).
///
/// Claude researches the item with server-side web search + web fetch and
/// answers through a strict "report" tool. The verdict colour is decided here
/// by [classifyOnline] - identical rules to backend/app/services/online_lookup.py:
///  * any item of Chinese origin  -> RED "CHINESE ORIGIN COMPONENT FOUND" (flashes)
///  * all items non-Chinese       -> YELLOW, never GREEN (not catalogue evidence)
///  * nothing identified / unknown -> GREY / YELLOW, manual review
/// Online findings never change the catalogue.

class OnlineLookupException implements Exception {
  final String message;
  OnlineLookupException(this.message);
  @override
  String toString() => message;
}

class OnlineSource {
  final String title;
  final String url;
  OnlineSource(this.title, this.url);
  factory OnlineSource.fromJson(Map<String, dynamic> j) =>
      OnlineSource(j['title']?.toString() ?? '', j['url']?.toString() ?? '');
}

class OnlineComponent {
  final String name, partNumber, manufacturer, manufacturerCountry, countryOfOrigin;
  final String brandOrSeller, chineseLink, evidence;
  /// YES | NO | UNKNOWN - after [effectiveIsChinese] tightening.
  final String isChinese;
  final bool rebrandedOrResold;
  final int confidence;
  final List<OnlineSource> sources;
  OnlineComponent({
    this.name = '', this.partNumber = '', this.manufacturer = '',
    this.manufacturerCountry = '', this.countryOfOrigin = '', this.brandOrSeller = '',
    this.chineseLink = '', this.evidence = '', this.isChinese = 'UNKNOWN',
    this.rebrandedOrResold = false, this.confidence = 0, this.sources = const [],
  });

  factory OnlineComponent.fromJson(Map<String, dynamic> j) {
    String s(String k) => j[k]?.toString() ?? '';
    return OnlineComponent(
      name: s('name'), partNumber: s('part_number'), manufacturer: s('manufacturer'),
      manufacturerCountry: s('manufacturer_country'), countryOfOrigin: s('country_of_origin'),
      brandOrSeller: s('brand_or_seller'), chineseLink: s('chinese_link'),
      evidence: s('evidence'), isChinese: effectiveIsChinese(j),
      rebrandedOrResold: j['rebranded_or_resold'] == true,
      confidence: int.tryParse(s('confidence')) ?? (j['confidence'] is num
          ? (j['confidence'] as num).round() : 0),
      sources: ((j['sources'] as List?) ?? const [])
          .whereType<Map>().map((m) => OnlineSource.fromJson(m.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class OnlineVerdict {
  final String result;   // chinese | non_chinese_online | unknown_origin | not_found
  final String banner;   // RED | YELLOW | GREY (never GREEN)
  final String headline;
  final String detail;
  final bool flash;
  OnlineVerdict(this.result, this.banner, this.headline, this.detail, this.flash);
}

class OnlineLookupResult {
  final String query;
  final String kind; // marking | image
  final String via;  // server | device
  final String model;
  final bool identified;
  final String summary;
  final List<OnlineComponent> components;
  final List<OnlineSource> consultedSources;
  final OnlineVerdict verdict;
  final DateTime at;
  OnlineLookupResult({
    required this.query, required this.kind, required this.via, this.model = '',
    required this.identified, required this.summary, required this.components,
    required this.consultedSources, required this.verdict, DateTime? at,
  }) : at = at ?? DateTime.now();

  /// From a report (the tool input) or the server's API response - both carry
  /// `identified`, `summary` and `components`. The verdict is always recomputed
  /// locally so the device and server can never disagree on the colour.
  factory OnlineLookupResult.fromReport(Map<String, dynamic> j, {required String query,
      required String kind, required String via, String model = '',
      List<OnlineSource> consulted = const []}) {
    final comps = ((j['components'] as List?) ?? const [])
        .whereType<Map>().map((m) => OnlineComponent.fromJson(m.cast<String, dynamic>()))
        .toList();
    final serverConsulted = ((j['consulted_sources'] as List?) ?? const [])
        .whereType<Map>().map((m) => OnlineSource.fromJson(m.cast<String, dynamic>()))
        .toList();
    return OnlineLookupResult(
      query: query, kind: kind, via: via,
      model: j['model']?.toString().isNotEmpty == true ? j['model'].toString() : model,
      identified: j['identified'] == true || comps.isNotEmpty,
      summary: j['summary']?.toString() ?? '',
      components: comps,
      consultedSources: serverConsulted.isNotEmpty ? serverConsulted : consulted,
      verdict: classifyOnline(comps),
    );
  }

  bool get chineseFound => verdict.result == 'chinese';
}

// --------------------------------------------------------------------------- //
// Verdict rules (kept identical to backend/app/services/online_lookup.py).
final _chinaRe = RegExp(r'\b(CHINA|PRC|P\.R\.C\.?|HONG\s*KONG|MACAU|MACAO|SHENZHEN|CHN)\b');
final _notPrcRe = RegExp(r'\bREPUBLIC OF CHINA\b|\bROC\b');
const _unknownCountries = {
  'UNKNOWN', 'UNK', 'N/A', 'NA', '-', '--', '?', 'TBD', 'TBC', 'NOT KNOWN',
  'NOT ESTABLISHED', 'NONE', 'NIL', 'UNDETERMINED',
};

bool textIsChinese(Iterable<String> values) {
  for (final v in values) {
    var u = v.toUpperCase().trim();
    if (u.isEmpty || _unknownCountries.contains(u)) continue;
    u = u.replaceAll(RegExp(r"PEOPLE'?S REPUBLIC OF CHINA"), 'PRC');
    u = u.replaceAll(_notPrcRe, ' '); // Taiwan (ROC) is not the PRC
    if (_chinaRe.hasMatch(u)) return true;
  }
  return false;
}

/// The model's YES/NO/UNKNOWN, tightened: if the countries it reported name
/// China, the item is Chinese even when the flag says otherwise.
String effectiveIsChinese(Map<String, dynamic> c) {
  final flag = (c['is_chinese']?.toString() ?? 'UNKNOWN').toUpperCase();
  if (flag == 'YES') return 'YES';
  if (textIsChinese([c['country_of_origin']?.toString() ?? '',
      c['manufacturer_country']?.toString() ?? ''])) {
    return 'YES';
  }
  return (flag == 'NO' || flag == 'UNKNOWN') ? flag : 'UNKNOWN';
}

OnlineVerdict classifyOnline(List<OnlineComponent> comps) {
  final chinese = comps.where((c) => c.isChinese == 'YES').toList();
  if (chinese.isNotEmpty) {
    final sure = chinese.map((c) => c.confidence).reduce((a, b) => a > b ? a : b);
    final names = chinese
        .map((c) => c.partNumber.isNotEmpty ? c.partNumber : c.name)
        .where((s) => s.isNotEmpty).join(', ');
    return OnlineVerdict('chinese', 'RED',
        sure >= 60 ? 'CHINESE ORIGIN COMPONENT FOUND'
            : 'POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM',
        'Online sources link ${names.isEmpty ? 'this item' : names} to China. '
        'Do not fit. Record the finding and refer it to the database manager.', true);
  }
  if (comps.isNotEmpty && comps.every((c) => c.isChinese == 'NO')) {
    return OnlineVerdict('non_chinese_online', 'YELLOW',
        'NO CHINESE ORIGIN FOUND ONLINE - NOT A CLEARANCE',
        'Online sources point to a non-Chinese maker. This is not catalogue evidence: '
        'confirm and add the part to the catalogue before relying on it.', false);
  }
  if (comps.isNotEmpty) {
    return OnlineVerdict('unknown_origin', 'YELLOW',
        'ORIGIN NOT FOUND ONLINE - REQUIRES MANUAL REVIEW',
        'The item was identified online but its origin could not be established.', false);
  }
  return OnlineVerdict('not_found', 'GREY', 'NOT IDENTIFIED ONLINE - REQUIRES MANUAL REVIEW',
      'No online source identified this item. Photograph it and refer it for review.', false);
}

String? sniffImageType(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
  if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    return 'image/png';
  }
  if (b.length >= 12 && ascii.decode(b.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
      ascii.decode(b.sublist(8, 12), allowInvalid: true) == 'WEBP') {
    return 'image/webp';
  }
  if (b.length >= 6 && ascii.decode(b.sublist(0, 3), allowInvalid: true) == 'GIF') {
    return 'image/gif';
  }
  return null;
}

// --------------------------------------------------------------------------- //
// Direct device -> Claude API transport (raw HTTP: there is no official Dart SDK).
// Prompt and report schema are kept identical to the server's.
const kOnlineReportTool = 'report_origin_findings';
const kOnlineModel = 'claude-opus-5-5';
const _maxImageBytes = 5 * 1024 * 1024;

const kOnlineSystemPrompt = '''
You are the online research step of DCOV, a drone component origin-verification tool used by inspectors. The item you are given was NOT found in the inspector's offline catalogue. Your job is to find out, from sources on the web, whether the item is of Chinese origin, and to report it with the report_origin_findings tool.

How to research:
- Identify the item first. For a marking, work out the exact manufacturer part number (markings often carry lot/date codes, package suffixes or top-mark codes that differ from the orderable part number; look up top-mark/marking-code tables when needed). For a photo, read every legible marking, logo and silkscreen and recognise the product (motor, ESC, flight controller, camera, gimbal, GNSS module, radio/VTX, battery, frame, PCB) before searching.
- Search manufacturer datasheets and product pages, authorised distributors (e.g. Mouser, Digi-Key, Arrow, Farnell, LCSC), and distributor or customs "country of origin" fields. Prefer primary sources over forums and marketplaces.
- Trace the real maker. A product sold under a non-Chinese brand, or by a seller or distributor outside China, can still be Chinese-origin: rebranded, OEM / ODM, white-label, private-label or relabelled goods, and chips made by a Chinese company or its subsidiary. Report the actual manufacturer and its country, and the brand/seller separately.

What counts as Chinese origin (is_chinese = "YES"):
- the item is manufactured or assembled in the People's Republic of China, including Hong Kong and Macau; or
- the manufacturer / design owner is a company headquartered in the PRC, Hong Kong or Macau (or a subsidiary of one), even if it is sold by someone else; or
- the item is a rebrand / OEM / white-label of a product made by such a company.
Taiwan (Republic of China) is NOT the PRC: a Taiwanese maker is not Chinese origin unless the item itself is made in the PRC.

Use "NO" only when sources document a non-Chinese maker AND nothing indicates manufacture in, or sourcing from, the PRC. Use "UNKNOWN" when you cannot tell. Never guess origin from the language on the packaging, the shape of the item or a barcode prefix. When a photo shows several components (for example a PCB), report each one you can identify, most important first, up to 12.

When you are done, call report_origin_findings exactly once. Keep `evidence` to one or two sentences and cite the pages you relied on in `sources`.''';

Map<String, dynamic> _str(String d) => {'type': 'string', 'description': d};

final Map<String, dynamic> kOnlineReportToolDef = {
  'name': kOnlineReportTool,
  'description': 'Report the outcome of the online origin research. Call exactly once, '
      'at the end, with every item identified (or identified=false if nothing could be '
      'identified).',
  'strict': true,
  'input_schema': {
    'type': 'object',
    'additionalProperties': false,
    'required': ['identified', 'summary', 'components'],
    'properties': {
      'identified': {'type': 'boolean',
          'description': 'True if at least one item was identified.'},
      'summary': _str('One or two sentences for the inspector.'),
      'components': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': ['name', 'part_number', 'manufacturer', 'manufacturer_country',
              'country_of_origin', 'brand_or_seller', 'is_chinese', 'chinese_link',
              'rebranded_or_resold', 'confidence', 'evidence', 'sources'],
          'properties': {
            'name': _str("What the item is, e.g. '32-bit MCU' or 'FPV VTX'."),
            'part_number': _str("Manufacturer part number / model, or ''."),
            'manufacturer': _str("Company that actually makes it, or ''."),
            'manufacturer_country': _str("Headquarters country of the manufacturer, or ''."),
            'country_of_origin': _str("Where the item is made/assembled, or ''."),
            'brand_or_seller': _str("Brand or seller if different from the manufacturer, or ''."),
            'is_chinese': {'type': 'string', 'enum': ['YES', 'NO', 'UNKNOWN']},
            'chinese_link': _str("How China is involved (e.g. 'made in Shenzhen, sold under "
                "brand X'), or ''."),
            'rebranded_or_resold': {'type': 'boolean',
                'description': 'True if sold under another brand/seller than the real maker.'},
            'confidence': {'type': 'integer',
                'description': '0-100: how sure you are of is_chinese.'},
            'evidence': {'type': 'string'},
            'sources': {
              'type': 'array',
              'items': {'type': 'object', 'additionalProperties': false,
                  'required': ['title', 'url'],
                  'properties': {'title': {'type': 'string'}, 'url': {'type': 'string'}}},
            },
          },
        },
      },
    },
  },
};

class DirectClaudeLookup {
  final String apiKey;
  final http.Client _http;
  final String effort;
  DirectClaudeLookup(this.apiKey, {http.Client? client, this.effort = 'high'})
      : _http = client ?? http.Client();

  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  Future<OnlineLookupResult> lookupMarking(String marking, {String otherLines = ''}) {
    var text = 'Component marking / part number as read by the inspector: ${marking.trim()}\n';
    if (otherLines.trim().isNotEmpty) {
      text += 'Other lines printed on the package:\n${otherLines.trim()}\n';
    }
    text += 'Find out what this component is, who actually makes it, where it is made, '
        'and whether it is of Chinese origin.';
    return _run([{'type': 'text', 'text': text}], query: marking, kind: 'marking');
  }

  Future<OnlineLookupResult> lookupImage(Uint8List bytes, {String hint = ''}) {
    final type = sniffImageType(bytes);
    if (type == null) {
      throw OnlineLookupException('Unsupported image format - use a JPEG or PNG photo.');
    }
    if (bytes.length > _maxImageBytes) {
      throw OnlineLookupException('Photo is larger than 5 MB - retake it at a lower resolution.');
    }
    var text = 'This photo was taken by an inspector of a drone component, module or PCB '
        'that is not in the offline catalogue. Identify what it shows (read every marking, '
        'logo and silkscreen), research it online, and determine whether it - or any '
        'component on it - is of Chinese origin.';
    if (hint.trim().isNotEmpty) text += '\nMarkings / notes from the inspector: ${hint.trim()}';
    return _run([
      {'type': 'image', 'source': {'type': 'base64', 'media_type': type,
          'data': base64Encode(bytes)}},
      {'type': 'text', 'text': text},
    ], query: hint.isNotEmpty ? hint : 'photo', kind: 'image');
  }

  Future<OnlineLookupResult> _run(List<Map<String, dynamic>> userContent,
      {required String query, required String kind}) async {
    final messages = <Map<String, dynamic>>[{'role': 'user', 'content': userContent}];
    final consulted = <OnlineSource>[];
    final seen = <String>{};
    String? containerId;
    var resumes = 0, nudges = 0;
    var model = kOnlineModel;

    while (true) {
      final body = {
        'model': kOnlineModel,
        'max_tokens': 16000,
        'system': [{'type': 'text', 'text': kOnlineSystemPrompt,
            'cache_control': {'type': 'ephemeral'}}],
        'tools': [
          {'type': 'web_search_20260318', 'name': 'web_search', 'max_uses': 8},
          {'type': 'web_fetch_20260318', 'name': 'web_fetch', 'max_uses': 6},
          kOnlineReportToolDef,
        ],
        'tool_choice': {'type': 'auto'},
        'thinking': {'type': 'adaptive'},
        'output_config': {'effort': effort},
        'fallbacks': 'default',
        'messages': messages,
        if (containerId != null) 'container': containerId,
      };
      final http.Response r;
      try {
        r = await _http.post(_endpoint, headers: {
          'content-type': 'application/json',
          'x-api-key': apiKey,
          'anthropic-version': '2026-10-21',
          'anthropic-beta': 'server-side-fallback-2026-07-01',
          // Flutter web only: the API refuses browser (CORS) calls without it.
          if (kIsWeb) 'anthropic-dangerous-direct-browser-access': 'true',
        }, body: jsonEncode(body)).timeout(const Duration(minutes: 4));
      } on TimeoutException {
        throw OnlineLookupException('Online lookup timed out. Check the connection and retry.');
      } catch (e) {
        throw OnlineLookupException('No internet connection to the online lookup service ($e).');
      }
      final decoded = _decode(r);
      model = decoded['model']?.toString() ?? model;
      final content = ((decoded['content'] as List?) ?? const [])
          .whereType<Map>().map((m) => m.cast<String, dynamic>()).toList();
      final cid = (decoded['container'] as Map?)?['id']?.toString();
      if (cid != null && cid.isNotEmpty) containerId = cid;

      for (final b in content) {
        if (b['type'] == 'web_search_tool_result' && b['content'] is List) {
          for (final res in (b['content'] as List).whereType<Map>()) {
            final url = res['url']?.toString() ?? '';
            if (url.isNotEmpty && seen.add(url)) {
              consulted.add(OnlineSource(res['title']?.toString() ?? '', url));
            }
          }
        }
      }
      for (final b in content) {
        if (b['type'] == 'tool_use' && b['name'] == kOnlineReportTool) {
          final input = (b['input'] as Map?)?.cast<String, dynamic>() ?? const {};
          return OnlineLookupResult.fromReport(input, query: query, kind: kind,
              via: 'device', model: model, consulted: consulted);
        }
      }
      final stop = decoded['stop_reason']?.toString() ?? '';
      if (stop == 'refusal') throw OnlineLookupException('The online research request was declined.');
      if (stop == 'max_tokens') {
        throw OnlineLookupException('The online research ran out of output budget.');
      }
      messages.add({'role': 'assistant', 'content': content});
      if (stop == 'pause_turn') {
        if (++resumes > 5) throw OnlineLookupException('Online research did not finish in time.');
        continue;
      }
      if (++nudges > 2) {
        throw OnlineLookupException('Online research returned no structured report.');
      }
      messages.add({'role': 'user', 'content': [
        for (final b in content)
          if (b['type'] == 'tool_use')
            {'type': 'tool_result', 'tool_use_id': b['id'], 'is_error': true,
                'content': 'Unknown tool.'},
        {'type': 'text', 'text': 'Now call $kOnlineReportTool with your findings.'},
      ]});
    }
  }

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> j;
    try {
      j = (jsonDecode(utf8.decode(r.bodyBytes)) as Map).cast<String, dynamic>();
    } catch (_) {
      throw OnlineLookupException('Online lookup service error (HTTP ${r.statusCode}).');
    }
    if (r.statusCode == 200) return j;
    final msg = (j['error'] as Map?)?['message']?.toString() ?? 'HTTP ${r.statusCode}';
    if (r.statusCode == 401 || r.statusCode == 403) {
      throw OnlineLookupException('The online lookup API key was rejected ($msg). '
          'Check it in Settings > Online lookup.');
    }
    if (r.statusCode == 429) {
      throw OnlineLookupException('Online lookup is rate-limited - wait a minute and retry.');
    }
    throw OnlineLookupException('Online lookup failed: $msg');
  }
}
