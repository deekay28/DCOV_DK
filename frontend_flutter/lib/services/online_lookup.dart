import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

/// Free origin lookup for markings that are NOT in the catalogue.
///
/// No paid service, no API key, no account, and photos never leave the phone:
///
///  1. **Maker table (offline, on the phone).** `assets/data/maker_origin.json`
///     (built by scripts/build_maker_kb.py) maps part-number prefixes and
///     company names to the maker's country - e.g. GD32... -> GigaDevice
///     (China). Works in airplane mode.
///  2. **Keyless web search (needs internet).** Only the marking text is sent:
///     to DuckDuckGo's public HTML search, and - when a result names a
///     manufacturer the table does not know - to Wikidata (Wikipedia's open
///     database) for that company's country. Result snippets are scanned for
///     Chinese makers (including when the part is listed by a non-Chinese
///     seller or under another brand) and for "Made in China" / "Country of
///     origin: CN" statements.
///
/// The verdict colour is decided by [classifyOnline]: any China link -> RED
/// "CHINESE ORIGIN COMPONENT FOUND" (flashing); a non-Chinese maker -> YELLOW,
/// never GREEN (many non-Chinese brands are manufactured in China); nothing ->
/// GREY. Results never change the catalogue.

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
}

class OnlineComponent {
  final String name, partNumber, manufacturer, manufacturerCountry, countryOfOrigin;
  final String brandOrSeller, chineseLink, evidence;
  /// YES | NO | UNKNOWN
  final String isChinese;
  final int confidence;
  final List<OnlineSource> sources;
  OnlineComponent({
    this.name = '', this.partNumber = '', this.manufacturer = '',
    this.manufacturerCountry = '', this.countryOfOrigin = '', this.brandOrSeller = '',
    this.chineseLink = '', this.evidence = '', this.isChinese = 'UNKNOWN',
    this.confidence = 0, this.sources = const [],
  });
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
  /// offline (maker table only) | web (maker table + web search)
  final String via;
  final String summary;
  final List<OnlineComponent> components;
  final List<OnlineSource> consultedSources;
  /// Why the web part was skipped or failed, etc.
  final List<String> notes;
  final OnlineVerdict verdict;
  final DateTime at;
  OnlineLookupResult({
    required this.query, required this.via, required this.summary,
    required this.components, this.consultedSources = const [], this.notes = const [],
    DateTime? at,
  })  : verdict = classifyOnline(components),
        at = at ?? DateTime.now();

  bool get chineseFound => verdict.result == 'chinese';
}

// --------------------------------------------------------------------------- //
// Verdict rules
final _chinaRe = RegExp(r'\b(CHINA|PRC|P\.R\.C\.?|HONG\s*KONG|MACAU|MACAO|SHENZHEN|CHN)\b');
final _notPrcRe = RegExp(r'\bREPUBLIC OF CHINA\b|\bROC\b');
const _unknownCountries = {
  'UNKNOWN', 'UNK', 'N/A', 'NA', '-', '--', '?', 'TBD', 'TBC', 'NOT KNOWN',
  'NOT ESTABLISHED', 'NONE', 'NIL', 'UNDETERMINED',
};

/// True when a country / place string names the PRC (incl. Hong Kong, Macau).
/// Taiwan (Republic of China) does not count.
bool textIsChinese(Iterable<String> values) {
  for (final v in values) {
    var u = v.toUpperCase().trim();
    if (u.isEmpty || _unknownCountries.contains(u)) continue;
    u = u.replaceAll(RegExp(r"PEOPLE'?S REPUBLIC OF CHINA"), 'PRC');
    u = u.replaceAll(_notPrcRe, ' ');
    if (_chinaRe.hasMatch(u)) return true;
  }
  return false;
}

OnlineVerdict classifyOnline(List<OnlineComponent> comps) {
  final chinese = comps.where((c) => c.isChinese == 'YES').toList();
  if (chinese.isNotEmpty) {
    final sure = chinese.map((c) => c.confidence).reduce((a, b) => a > b ? a : b);
    final names = chinese
        .map((c) => c.manufacturer.isNotEmpty ? c.manufacturer : c.partNumber)
        .where((s) => s.isNotEmpty).toSet().join(', ');
    return OnlineVerdict('chinese', 'RED',
        sure >= 60 ? 'CHINESE ORIGIN COMPONENT FOUND'
            : 'POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM',
        'Linked to China${names.isEmpty ? '' : ' ($names)'}. Do not fit. Record the '
        'finding and refer it to the database manager.', true);
  }
  if (comps.isNotEmpty && comps.every((c) => c.isChinese == 'NO')) {
    return OnlineVerdict('non_chinese_online', 'YELLOW',
        'NO CHINESE LINK FOUND - NOT A CLEARANCE',
        'The maker appears to be non-Chinese, but many non-Chinese brands are manufactured '
        'in China. Check the package for a country code and add the part to the catalogue '
        'before relying on it.', false);
  }
  if (comps.isNotEmpty) {
    return OnlineVerdict('unknown_origin', 'YELLOW',
        'ORIGIN NOT FOUND - REQUIRES MANUAL REVIEW',
        'A maker was suggested but its country could not be established.', false);
  }
  return OnlineVerdict('not_found', 'GREY', 'NOT IDENTIFIED - REQUIRES MANUAL REVIEW',
      'Neither the maker table nor the web search identified this part. Photograph it and '
      'refer it for review.', false);
}

String normalizePart(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

// --------------------------------------------------------------------------- //
// Offline maker table
class MakerEntry {
  final String maker, country;
  final bool chinese;
  final List<String> prefixes, aliases;
  MakerEntry(this.maker, this.country, this.chinese, this.prefixes, this.aliases);

  /// Whole-word name patterns. Short all-caps names (DJI, WCH, NXP) must match
  /// in capitals, so ordinary words are not mistaken for a company.
  late final List<RegExp> _namePatterns = {maker, ...aliases}
      .map((n) => n.trim())
      .where((n) => n.length >= 3)
      .map((n) => RegExp('(?<![A-Za-z0-9])${RegExp.escape(n)}(?![A-Za-z0-9])',
          caseSensitive: n.length <= 4 && n == n.toUpperCase()))
      .toList();

  bool mentionedIn(String text) => _namePatterns.any((p) => p.hasMatch(text));
}

class MakerKb {
  final List<MakerEntry> makers;
  MakerKb(this.makers);

  factory MakerKb.fromJson(Map<String, dynamic> j) => MakerKb(
      ((j['makers'] as List?) ?? const []).whereType<Map>().map((m) => MakerEntry(
            m['maker']?.toString() ?? '', m['country']?.toString() ?? '', m['chinese'] == true,
            ((m['prefixes'] as List?) ?? const []).map((e) => normalizePart(e.toString()))
                .where((e) => e.isNotEmpty).toList(),
            ((m['aliases'] as List?) ?? const []).map((e) => e.toString()).toList(),
          )).toList());

  static Future<MakerKb> loadAsset() async {
    try {
      final raw = await rootBundle.loadString('assets/data/maker_origin.json');
      return MakerKb.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return MakerKb(const []);
    }
  }

  /// Longest matching part-number prefix wins ("MAXM10" u-blox beats "MAX").
  (MakerEntry, String)? byPartNumber(String marking) {
    final n = normalizePart(marking);
    (MakerEntry, String)? best;
    for (final m in makers) {
      for (final p in m.prefixes) {
        if (n.startsWith(p) && (best == null || p.length > best.$2.length)) best = (m, p);
      }
    }
    return best;
  }

  List<MakerEntry> mentionedIn(String text) =>
      makers.where((m) => m.mentionedIn(text)).toList();

  /// A maker NAME printed on the part (logo text such as "u-blox", read by
  /// the camera as "BLOX" or "UBLOX"). Whole name or alias only, ignoring
  /// case, spaces and dashes. Logo readings (u-blox's "u" is a circle, so the
  /// camera reads "BLOX") are listed as aliases in the data, not guessed.
  MakerEntry? byMarkingName(String text) {
    final n = normalizePart(text);
    if (n.length < 3) return null;
    for (final m in makers) {
      final names = [m.maker, ...m.aliases].map(normalizePart).where((e) => e.length >= 3);
      for (final name in names) {
        if (name == n) return m;
      }
    }
    return null;
  }

  MakerEntry? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final m in makers) {
      if (m.maker.toLowerCase() == n || m.aliases.any((a) => a.toLowerCase() == n)) return m;
    }
    return null;
  }
}

// --------------------------------------------------------------------------- //
// DuckDuckGo HTML results (keyless)
/// Splits the visible text of a results page into result-sized pieces: a
/// line that names the marking together with the two lines after it (title,
/// address, snippet). The search box line is left out.
List<WebHit> pageTextHits(String pageText, String marking) {
  final lines = pageText.split(RegExp(r'[\r\n]+')).map((l) => l.trim())
      .where((l) => l.isNotEmpty).toList();
  final query = FreeOriginLookup.browserQuery(marking).toUpperCase();
  final out = <WebHit>[];
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.toUpperCase() == query || l.toUpperCase().contains('MANUFACTURER COUNTRY OF ORIGIN')) continue;
    final end = (i + 3).clamp(0, lines.length);
    out.add(WebHit(l, '', lines.sublist(i + 1, end).join(' ')));
  }
  return out;
}

class WebHit {
  final String title, url, snippet;
  WebHit(this.title, this.url, this.snippet);
  String get text => '$title  $snippet';
}

String _stripTags(String s) => _unescape(s.replaceAll(RegExp(r'<[^>]*>'), ''))
    .replaceAll(RegExp(r'\s+'), ' ').trim();

String _unescape(String s) => s
    .replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#x27;', "'")
    .replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ');

String _realUrl(String href) {
  var h = _unescape(href);
  if (h.startsWith('//')) h = 'https:$h';
  final u = Uri.tryParse(h);
  final target = u?.queryParameters['uddg'];
  return (target != null && target.isNotEmpty) ? target : h;
}

List<WebHit> parseDuckDuckGoHtml(String html) {
  final hits = <WebHit>[];
  final titleRe = RegExp(r'<a[^>]*class="[^"]*result__a[^"]*"[^>]*href="([^"]*)"[^>]*>(.*?)</a>',
      dotAll: true);
  final titleRe2 = RegExp(r'<a[^>]*href="([^"]*)"[^>]*class="[^"]*result__a[^"]*"[^>]*>(.*?)</a>',
      dotAll: true);
  final snippetRe = RegExp(r'class="[^"]*result__snippet[^"]*"[^>]*>(.*?)</(?:a|div|td)>',
      dotAll: true);
  // Split into result blocks so each snippet stays with its own title.
  final blocks = html.split(RegExp(r'<div[^>]*class="[^"]*\bresult\b[^"]*"'));
  for (final b in blocks.skip(1)) {
    final t = titleRe.firstMatch(b) ?? titleRe2.firstMatch(b);
    if (t == null) continue;
    final s = snippetRe.firstMatch(b);
    final url = _realUrl(t.group(1)!);
    if (url.contains('duckduckgo.com/y.js')) continue; // ads
    hits.add(WebHit(_stripTags(t.group(2)!), url, s == null ? '' : _stripTags(s.group(1)!)));
  }
  return hits;
}

// --------------------------------------------------------------------------- //
// Wikidata (keyless, open data): company -> country
const _wikidataCountries = {
  'Q148': 'China', 'Q8646': 'Hong Kong (China)', 'Q14773': 'Macau (China)',
  'Q865': 'Taiwan', 'Q30': 'USA', 'Q17': 'Japan', 'Q183': 'Germany', 'Q142': 'France',
  'Q38': 'Italy', 'Q39': 'Switzerland', 'Q145': 'United Kingdom', 'Q884': 'South Korea',
  'Q55': 'Netherlands', 'Q20': 'Norway', 'Q34': 'Sweden', 'Q16': 'Canada',
  'Q668': 'India', 'Q801': 'Israel', 'Q334': 'Singapore', 'Q408': 'Australia',
  'Q31': 'Belgium', 'Q40': 'Austria', 'Q27': 'Ireland', 'Q33': 'Finland', 'Q35': 'Denmark',
};
const _chineseQids = {'Q148', 'Q8646', 'Q14773'};

class WikidataCompany {
  final String label, description, country, url;
  final bool chinese;
  WikidataCompany(this.label, this.description, this.country, this.chinese, this.url);
}

// --------------------------------------------------------------------------- //
final _cooChinaRe = RegExp(
    r'made\s+in\s+(?:the\s+)?(?:p\.?r\.?\s*)?china|country\s+of\s+origin\s*[:\-]?\s*(?:china|cn|prc)\b'
    r'|\bcoo\s*[:\-]?\s*(?:china|cn|prc)\b|\borigin\s*[:\-]\s*(?:china|cn)\b',
    caseSensitive: false);
final _mfrNameRe = RegExp(
    r'(?:manufacturer|mfr\.?|mfg\.?|brand)\s*[:\-]\s*([A-Z][A-Za-z0-9&.,\- ]{1,40}?)(?=\s*(?:[|;\n]|$|\s{2}|\.\s|,\s|description|category|package|part))',
    caseSensitive: false);

class FreeOriginLookup {
  final MakerKb kb;
  final http.Client _http;
  final Duration timeout;
  FreeOriginLookup(this.kb, {http.Client? client, this.timeout = const Duration(seconds: 20)})
      : _http = client ?? http.Client();

  static const _ua = 'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';

  /// Browser link for the same search (shown so the inspector can look further).
  static String browserQuery(String marking) => '"${marking.trim()}" manufacturer country of origin';

  /// DuckDuckGo results page in the phone's browser (private, no tracking).
  static Uri browserSearchUri(String marking) =>
      Uri.parse('https://duckduckgo.com/').replace(queryParameters: {'q': browserQuery(marking)});

  /// Google results page in the phone's browser. The app itself never talks to
  /// Google: it only hands the browser this link, the same as typing it yourself.
  static Uri googleSearchUri(String marking) =>
      Uri.parse('https://www.google.com/search').replace(queryParameters: {'q': browserQuery(marking)});

  Future<OnlineLookupResult> lookupMarking(String marking, {bool online = true}) async {
    final m = marking.trim();
    final norm = normalizePart(m);
    final comps = <OnlineComponent>[];
    final notes = <String>[];
    var via = 'offline';
    var consulted = <OnlineSource>[];

    // 1. Offline maker table.
    final pre = kb.byPartNumber(m);
    if (pre != null) {
      final (maker, prefix) = pre;
      comps.add(OnlineComponent(
        partNumber: m, manufacturer: maker.maker, manufacturerCountry: maker.country,
        isChinese: maker.chinese ? 'YES' : 'NO', confidence: maker.chinese ? 85 : 70,
        chineseLink: maker.chinese ? 'Made by ${maker.maker}, a company based in ${maker.country}' : '',
        evidence: 'Part-number prefix "$prefix" identifies ${maker.maker} '
            '(${maker.country}) - offline maker table.',
      ));
    } else {
      final named = kb.byMarkingName(m);
      if (named != null) {
        comps.add(OnlineComponent(
          partNumber: m, manufacturer: named.maker, manufacturerCountry: named.country,
          isChinese: named.chinese ? 'YES' : 'NO', confidence: named.chinese ? 80 : 65,
          chineseLink: named.chinese ? 'Maker name of ${named.maker}, a company based in ${named.country}' : '',
          evidence: '"$m" is the maker name ${named.maker} (${named.country}) - offline maker table.',
        ));
      }
    }

    // 2. Keyless web search.
    if (online && norm.length >= 3) {
      try {
        final hits = await _search('"$m" manufacturer');
        via = 'web';
        consulted = hits.map((h) => OnlineSource(h.title, h.url)).toList();
        // Results that actually mention this part (dash/space-insensitive).
        final key = norm.length > 8 ? norm.substring(0, norm.length - 2) : norm;
        final relevant = hits.where((h) => normalizePart(h.text).contains(key)).toList();
        if (hits.isEmpty) notes.add('The web search returned no results.');
        if (hits.isNotEmpty && relevant.isEmpty) {
          notes.add('Web results did not mention this exact marking - check the spelling.');
        }
        comps.addAll(await _fromWeb(m, relevant, pre?.$1));
      } on OnlineLookupException catch (e) {
        notes.add(e.message);
      }
    } else if (!online) {
      notes.add('No internet connection: checked the offline maker table only.');
    }

    final v = classifyOnline(comps);
    final summary = comps.isEmpty
        ? 'No maker identified for "$m".'
        : v.result == 'chinese'
            ? 'China link found for "$m".'
            : 'Maker identified for "$m"; no China link found.';
    return OnlineLookupResult(query: m, via: via, summary: summary, components: comps,
        consultedSources: consulted, notes: notes);
  }

  /// The same reading as [lookupMarking], but on the text of a results page
  /// the inspector opened in the app (Google or DuckDuckGo). Nothing extra is
  /// sent: the page was already on the screen.
  Future<OnlineLookupResult> lookupFromPageText(String marking, String pageText,
      {String engine = 'Google'}) async {
    final m = marking.trim();
    final norm = normalizePart(m);
    final comps = <OnlineComponent>[];
    final notes = <String>[];
    final pre = kb.byPartNumber(m);
    if (pre != null) {
      final (maker, prefix) = pre;
      comps.add(OnlineComponent(
        partNumber: m, manufacturer: maker.maker, manufacturerCountry: maker.country,
        isChinese: maker.chinese ? 'YES' : 'NO', confidence: maker.chinese ? 85 : 70,
        chineseLink: maker.chinese ? 'Made by ${maker.maker}, a company based in ${maker.country}' : '',
        evidence: 'Part-number prefix "$prefix" identifies ${maker.maker} '
            '(${maker.country}) - offline maker table.',
      ));
    }
    final hits = pageTextHits(pageText, m);
    final key = norm.length > 8 ? norm.substring(0, norm.length - 2) : norm;
    final relevant = hits.where((h) => normalizePart(h.text).contains(key)).toList();
    if (relevant.isEmpty) {
      notes.add('The $engine results on screen did not mention this exact marking - '
          'check the spelling, or scroll and read again.');
    } else {
      notes.add('Read ${relevant.length} $engine result(s) that mention "$m".');
    }
    comps.addAll(await _fromWeb(m, relevant, pre?.$1));
    final v = classifyOnline(comps);
    final summary = comps.isEmpty
        ? 'No maker identified for "$m".'
        : v.result == 'chinese'
            ? 'China link found for "$m".'
            : 'Maker identified for "$m"; no China link found.';
    return OnlineLookupResult(query: m, via: 'web', summary: summary, components: comps,
        consultedSources: [OnlineSource('$engine results page (searched in the app)', '')],
        notes: notes);
  }

  Future<List<OnlineComponent>> _fromWeb(String marking, List<WebHit> relevant,
      MakerEntry? known) async {
    final out = <OnlineComponent>[];
    if (relevant.isEmpty) return out;

    // a) Makers from the table named in the results. Skipped when the prefix
    //    already identified the maker: listings such as "GD32F103 vs
    //    STM32F103" would otherwise pin a Chinese maker on an ST part.
    final counts = <MakerEntry, List<WebHit>>{};
    for (final h in known == null ? relevant : const <WebHit>[]) {
      for (final mk in kb.mentionedIn(h.text)) {
        (counts[mk] ??= []).add(h);
      }
    }
    final ranked = counts.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    for (final e in ranked.take(3)) {
      final mk = e.key;
      // A non-Chinese maker mentioned once among many results is noise.
      if (!mk.chinese && e.value.length < 2) continue;
      out.add(OnlineComponent(
        partNumber: marking, manufacturer: mk.maker, manufacturerCountry: mk.country,
        isChinese: mk.chinese ? 'YES' : 'NO',
        confidence: (43 + 12 * e.value.length).clamp(55, 85),
        chineseLink: mk.chinese
            ? 'Web listings for this part name ${mk.maker} (${mk.country})' : '',
        evidence: '${e.value.length} web result(s) for this marking name ${mk.maker}.',
        sources: e.value.take(4).map((h) => OnlineSource(h.title, h.url)).toList(),
      ));
    }

    // b) Explicit "Made in China" / "Country of origin: CN" in the listings.
    final coo = relevant.where((h) => _cooChinaRe.hasMatch(h.text)).toList();
    if (coo.isNotEmpty) {
      out.add(OnlineComponent(
        partNumber: marking, countryOfOrigin: 'China (stated in web listing)',
        isChinese: 'YES', confidence: coo.length >= 2 ? 70 : 55,
        chineseLink: 'A listing for this part states China as country of origin, '
            'whoever the seller is',
        evidence: '"${_cooChinaRe.firstMatch(coo.first.text)!.group(0)}" in ${coo.length} '
            'web result(s).',
        sources: coo.take(4).map((h) => OnlineSource(h.title, h.url)).toList(),
      ));
    }

    // c) A manufacturer named in a listing but unknown to the table -> Wikidata.
    if (counts.isEmpty && known == null) {
      final names = <String>{};
      for (final h in relevant) {
        for (final mm in _mfrNameRe.allMatches(h.text)) {
          final n = mm.group(1)!.trim().replaceAll(RegExp(r'[.,\-]+$'), '');
          if (n.length >= 3 && kb.byName(n) == null) names.add(n);
        }
      }
      for (final n in names.take(2)) {
        final w = await _wikidata(n);
        if (w == null) continue;
        out.add(OnlineComponent(
          partNumber: marking, manufacturer: w.label, manufacturerCountry: w.country,
          isChinese: w.chinese ? 'YES' : (w.country.isEmpty ? 'UNKNOWN' : 'NO'),
          confidence: w.chinese ? 65 : 55,
          chineseLink: w.chinese ? '${w.label} is a company from ${w.country} (Wikidata)' : '',
          evidence: 'A listing names "$n" as manufacturer; Wikidata: ${w.description}.',
          sources: [OnlineSource('Wikidata: ${w.label}', w.url)],
        ));
      }
    }
    return out;
  }

  /// Keyless DuckDuckGo text search (the query text only is sent).
  Future<List<WebHit>> webSearch(String query) => _search(query);

  /// Set when the search engine asked for a human check; automatic searches
  /// stop until then.
  DateTime? _pausedUntil;
  bool get webPaused => _pausedUntil != null && DateTime.now().isBefore(_pausedUntil!);

  static const humanCheckNote = 'The automatic web search is paused for 3 minutes: DuckDuckGo asked for a '
      '"are you human" check. Tap SEARCH THE WEB HERE - the results open in the app and are '
      'read for you.';

  Future<List<WebHit>> _search(String query) async {
    if (webPaused) throw OnlineLookupException(humanCheckNote);
    final http.Response r;
    try {
      r = await _http.post(Uri.parse('https://html.duckduckgo.com/html/'),
          headers: {'User-Agent': _ua, 'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'q': query, 'kl': 'wt-wt'}).timeout(timeout);
    } on TimeoutException {
      throw OnlineLookupException('Web search timed out - showing the offline result.');
    } catch (_) {
      throw OnlineLookupException('Web search unavailable (no internet?) - showing the '
          'offline result.');
    }
    if (r.statusCode == 202 || (r.statusCode == 200 && r.body.contains('anomaly-modal'))) {
      // DuckDuckGo shows a "prove you are human" page to automatic searches.
      // Never try to get round it: pause, and let the inspector search in
      // the app's own browser page (SEARCH THE WEB HERE), where they are the
      // one searching.
      _pausedUntil = DateTime.now().add(const Duration(minutes: 3));
      throw OnlineLookupException(humanCheckNote);
    }
    if (r.statusCode != 200) {
      throw OnlineLookupException('Web search did not answer (HTTP ${r.statusCode}). '
          'Tap SEARCH THE WEB HERE to search yourself; the results are read for you.');
    }
    return parseDuckDuckGoHtml(utf8.decode(r.bodyBytes, allowMalformed: true)).take(12).toList();
  }

  Future<WikidataCompany?> _wikidata(String name) async {
    try {
      final s = await _http.get(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbsearchentities', 'search': name, 'language': 'en', 'type': 'item',
        'limit': '5', 'format': 'json',
      }), headers: {'User-Agent': 'TrishaktiKavach/1.5 (component origin check)'}).timeout(timeout);
      if (s.statusCode != 200) return null;
      final results = ((jsonDecode(s.body) as Map)['search'] as List?) ?? const [];
      final pick = results.whereType<Map>().firstWhere(
          (e) => RegExp(r'compan|manufactur|semiconductor|corporation|brand|enterprise|electronics',
              caseSensitive: false).hasMatch(e['description']?.toString() ?? ''),
          orElse: () => const {});
      final id = pick['id']?.toString();
      if (id == null) return null;
      final g = await _http.get(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbgetentities', 'ids': id, 'props': 'claims', 'format': 'json',
      }), headers: {'User-Agent': 'TrishaktiKavach/1.5 (component origin check)'}).timeout(timeout);
      if (g.statusCode != 200) return null;
      final claims = ((((jsonDecode(g.body) as Map)['entities'] as Map?)?[id] as Map?)?['claims']
          as Map?) ?? const {};
      String? qid(String prop) {
        final l = claims[prop] as List?;
        if (l == null || l.isEmpty) return null;
        return ((((l.first as Map)['mainsnak'] as Map?)?['datavalue'] as Map?)?['value']
            as Map?)?['id']?.toString();
      }
      final c = qid('P17') ?? qid('P495');
      final desc = pick['description']?.toString() ?? '';
      final chinese = (c != null && _chineseQids.contains(c)) ||
          RegExp(r'\b(Chinese|Shenzhen|Hong Kong)\b').hasMatch(desc);
      final country = c == null ? (chinese ? 'China' : '') : (_wikidataCountries[c] ?? c);
      return WikidataCompany(pick['label']?.toString() ?? name, desc, country, chinese,
          'https://www.wikidata.org/wiki/$id');
    } catch (_) {
      return null;
    }
  }
}
