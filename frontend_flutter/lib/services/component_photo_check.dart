import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'online_lookup.dart';

/// Whole-component photo check: flight controllers, GPS, motors, ESCs,
/// propellers, batteries, remotes, gimbals... - not only chips on a PCB.
///
/// Works from the text read off the photo (labels, logos, port names,
/// stickers) plus the part type the inspector picks. Everything here runs on
/// the phone. The optional web search sends only text; the optional image
/// search (Google Lens / Bing / Yandex) is opened by the inspector, who is
/// told first that the photo then leaves the phone.
///
/// The result is never GREEN: a whole module is assembled from many parts, so
/// the best this check can say is "no Chinese link found".

// ------------------------------------------------------------------ data -- //
class ComponentType {
  final String id, name, where, risk, riskNote, search;
  final List<String> lookFor;
  const ComponentType(this.id, this.name, this.where, this.risk, this.riskNote,
      this.lookFor, this.search);

  String get riskLabel => switch (risk) {
        'very_high' => 'Very high',
        'high' => 'High',
        'medium' => 'Medium',
        _ => 'Low',
      };
}

class DroneClass {
  final String id, name, description;
  final List<String> parts;
  const DroneClass(this.id, this.name, this.description, this.parts);
}

class ComponentBrand {
  final String name, country, origin, note;
  final List<String> aliases, weak, types;
  ComponentBrand(this.name, this.country, this.origin, this.aliases, this.weak, this.types,
      this.note);

  bool get chinese => origin == 'chinese';
  bool get chinaMade => origin == 'china_made';
  bool get nonChinese => origin == 'non_chinese';

  static RegExp _pattern(String n) => RegExp(
      '(?<![A-Za-z0-9])${RegExp.escape(n).replaceAll(r'\ ', r'[\s\-]*')}(?![A-Za-z0-9])',
      // Short all-capital names (DJI, XAG, EFT) only match in capitals.
      caseSensitive: n.length <= 4 && n == n.toUpperCase());

  late final List<RegExp> _strong = aliases.where((a) => a.length >= 3).map(_pattern).toList();
  late final List<RegExp> _weak = weak.where((a) => a.length >= 2).map(_pattern).toList();

  /// [typeHint] is the part type picked or recognised; weak names ("cube",
  /// "here", "MAD") only count for a part of a type this brand makes.
  String? matchIn(String text, String? typeHint) {
    for (final p in _strong) {
      final m = p.firstMatch(text);
      if (m != null) return m.group(0);
    }
    if (typeHint != null && types.contains(typeHint)) {
      for (final p in _weak) {
        final m = p.firstMatch(text);
        if (m != null) return m.group(0);
      }
    }
    return null;
  }
}

class ComponentKb {
  final List<ComponentType> types;
  final List<DroneClass> classes;
  final List<ComponentBrand> brands;
  ComponentKb(this.types, this.classes, this.brands);

  static ComponentKb empty() => ComponentKb([], [], []);

  factory ComponentKb.fromJson(Map<String, dynamic> parts, Map<String, dynamic> brandsJson) {
    List<String> strs(dynamic v) => ((v as List?) ?? const []).map((e) => e.toString()).toList();
    return ComponentKb(
      [
        for (final t in ((parts['types'] as List?) ?? const []).whereType<Map>())
          ComponentType(t['id'].toString(), t['name'].toString(), t['where']?.toString() ?? '',
              t['risk']?.toString() ?? 'high', t['risk_note']?.toString() ?? '',
              strs(t['look_for']), t['search']?.toString() ?? 'drone component'),
      ],
      [
        for (final c in ((parts['classes'] as List?) ?? const []).whereType<Map>())
          DroneClass(c['id'].toString(), c['name'].toString(),
              c['description']?.toString() ?? '', strs(c['parts'])),
      ],
      [
        for (final b in ((brandsJson['brands'] as List?) ?? const []).whereType<Map>())
          ComponentBrand(b['name'].toString(), b['country']?.toString() ?? '',
              b['origin']?.toString() ?? '', strs(b['aliases']), strs(b['weak']),
              strs(b['types']), b['note']?.toString() ?? ''),
      ],
    );
  }

  static Future<ComponentKb> loadAsset() async {
    try {
      final p = jsonDecode(await rootBundle.loadString('assets/data/drone_components.json'));
      final b = jsonDecode(await rootBundle.loadString('assets/data/component_brands.json'));
      return ComponentKb.fromJson(p as Map<String, dynamic>, b as Map<String, dynamic>);
    } catch (_) {
      return ComponentKb.empty();
    }
  }

  ComponentType? type(String? id) {
    for (final t in types) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Brands known to make this kind of part, Chinese first (for comparing a
  /// look-alike).
  List<ComponentBrand> makersOf(String typeId) =>
      brands.where((b) => b.types.contains(typeId)).toList()
        ..sort((a, b) => _rank(a).compareTo(_rank(b)));
  static int _rank(ComponentBrand b) => b.chinese ? 0 : (b.chinaMade ? 1 : 2);

  /// Every brand named in [text]; returns (brand, the words that matched).
  List<(ComponentBrand, String)> brandsIn(String text, String? typeHint) {
    final out = <(ComponentBrand, String)>[];
    for (final b in brands) {
      final m = b.matchIn(text, typeHint);
      if (m != null) out.add((b, m));
    }
    return out;
  }
}

// --------------------------------------------------- type from the label -- //
final _hints = <String, List<RegExp>>{
  'flight_controller': [
    RegExp(r'\bTELEM\s*\d?\b', caseSensitive: false), RegExp(r'\bMAIN\s*OUT\b', caseSensitive: false),
    RegExp(r'\bAUX\s*OUT\b', caseSensitive: false), RegExp(r'\bRC\s*IN\b', caseSensitive: false),
    RegExp(r'\bSBUS\b', caseSensitive: false), RegExp(r'\bI2C\b'),
    RegExp(r'\bflight\s*controller\b|\bautopilot\b', caseSensitive: false),
  ],
  'gnss': [RegExp(r'\bGNSS\b|\bRTK\b|\bcompass\b', caseSensitive: false)],
  'rc_transmitter': [
    RegExp(r'remote\s*control', caseSensitive: false), RegExp(r'\btransmitter\b', caseSensitive: false),
    RegExp(r'ground\s*(?:control|station)', caseSensitive: false),
  ],
  'esc': [RegExp(r'\bESC\b'), RegExp(r'speed\s*controller', caseSensitive: false)],
  'motor': [RegExp(r'\b\d{3,4}\s*KV\b', caseSensitive: false), RegExp(r'\bbrushless\b', caseSensitive: false)],
  'battery': [RegExp(r'\b(?:LiPo|Li-?ion|LiHV)\b', caseSensitive: false), RegExp(r'\b\d{1,2}S\d?P?\b.*\bmAh\b', caseSensitive: false)],
  'gimbal': [RegExp(r'\bgimbal\b|\bpod\b|\bzoom\b', caseSensitive: false)],
  'thermal': [RegExp(r'\bthermal\b|\bIR\s*camera\b|\bradiometric\b', caseSensitive: false)],
  'video_tx': [RegExp(r'\bVTX\b|video\s*transmitter|\bimage\s*transmission\b', caseSensitive: false)],
  'propeller': [RegExp(r'\bpropell?er\b|\bprops?\b|\bCW\b|\bCCW\b', caseSensitive: false)],
  'charger': [RegExp(r'\bcharger\b', caseSensitive: false)],
  'telemetry': [RegExp(r'\btelemetry\b|\bdata\s*link\b|\bradio\s*modem\b', caseSensitive: false)],
};

/// Guess the part type from label text; null when nothing points to one.
String? guessType(String text) {
  String? best;
  var bestScore = 0;
  for (final e in _hints.entries) {
    final n = e.value.where((r) => r.hasMatch(text)).length;
    if (n > bestScore) {
      best = e.key;
      bestScore = n;
    }
  }
  return best;
}

// ------------------------------------------------------- label evidence -- //
final _madeInChinaRe = RegExp(
    r'made\s*in\s*(?:the\s*)?(?:p\.?\s*r\.?\s*)?china|\bmade\s*in\s*prc\b|product\s*of\s*china'
    r'|country\s*of\s*origin\s*[:\-]?\s*(?:china|cn|prc)\b|\bdesigned\s*(?:and|&)\s*made\s*in\s*china',
    caseSensitive: false);
final _chinaPlaceRe = RegExp(
    r'\b(?:Shenzhen|Guangdong|Guangzhou|Dongguan|Shanghai|Beijing|Hangzhou|Zhejiang|Jiangsu|'
    r'Suzhou|Ningbo|Xiamen|Fujian|Wuhan|Chengdu|Nanchang|Zhuhai|Foshan|Huizhou|Hong\s*Kong|'
    r"P\.?\s*R\.?\s*China|People'?s\s*Republic\s*of\s*China)\b",
    caseSensitive: false);
final _cmiitRe = RegExp(r'\bCMIIT\s*ID\s*[:：]?\s*([0-9A-Z]{6,14})?', caseSensitive: false);
final _cccRe = RegExp(r'\bCCC\b|\b3C\s*certified\b');
final _chineseScriptRe = RegExp(r'[一-鿿]{2,}');
final _fccRe = RegExp(r'\bFCC\s*ID\s*[:：]?\s*([A-Z0-9][A-Z0-9\-]{3,18})', caseSensitive: false);
final _indiaRe = RegExp(r'\b(?:made|make|manufactured|assembled)\s*in\s*india\b|\bproduct\s*of\s*india\b',
    caseSensitive: false);
final _otherMadeRe = RegExp(
    r'\bmade\s*in\s*(usa|u\.s\.a\.?|the\s*usa|japan|germany|korea|taiwan|switzerland|czech\s*republic|'
    r'israel|uk|united\s*kingdom|canada|australia|france|italy|vietnam)\b',
    caseSensitive: false);
final _modelRe = RegExp(r'\b(?:model|type|P/?N|part\s*no\.?|item)\s*[:：#]?\s*([A-Z0-9][A-Z0-9\-_./]{1,24})',
    caseSensitive: false);
final _serialRe = RegExp(r'\b(?:S/?N|serial(?:\s*no\.?)?)\s*[:：#]?\s*([A-Z0-9\-]{4,24})',
    caseSensitive: false);
final _tokenRe = RegExp(r'\b[A-Z0-9][A-Z0-9\-_.]{2,20}\b');
const _portWords = {
  'CAN', 'CAN1', 'CAN2', 'TELEM', 'TELEM1', 'TELEM2', 'GPS', 'GPS1', 'GPS2', 'ADC', 'I2C', 'SBUS',
  'RCIN', 'POWER', 'POWER1', 'POWER2', 'PWR', 'MAIN', 'AUX', 'OUT', 'USB', 'ESC', 'UART', 'DSM',
  'PPM', 'SPKT', 'DEBUG', 'SAFETY', 'BUZZER', 'MHZ', 'GHZ', 'MAH', 'INPUT', 'OUTPUT', 'MODEL',
  'CAPACITY', 'FREQUENCY', 'BATTERY', 'VOLTAGE', 'MADE', 'MAKE', 'INDIA', 'CHINA', 'PD', 'TYPE-C',
};

class LabelFinding {
  /// red: proof of a Chinese link | amber: reason for doubt | info: context
  final String level;
  final String title, detail;
  const LabelFinding(this.level, this.title, this.detail);
}

/// What the inspector saw in an image search of the photo.
enum ImageSearchFinding { none, chinese, nonChinese, unclear }

class ComponentVerdict {
  final String result; // chinese | doubtful | no_link
  final String banner; // RED | YELLOW
  final String headline, detail;
  const ComponentVerdict(this.result, this.banner, this.headline, this.detail);
}

class ComponentAnalysis {
  final String text;
  final ComponentType? type;
  final bool typeGuessed;
  final List<(ComponentBrand, String)> brands;
  final List<String> models, serials, fccIds;
  final List<LabelFinding> findings;
  final List<(String, String)> catalogueHits; // (marking, Chinese / non-Chinese / ...)
  final ComponentVerdict verdict;
  const ComponentAnalysis({
    required this.text, required this.type, required this.typeGuessed, required this.brands,
    required this.models, required this.serials, required this.fccIds, required this.findings,
    required this.catalogueHits, required this.verdict,
  });

  bool get identified => brands.isNotEmpty || models.isNotEmpty;

  /// Short name for history / reports: brand + model, or the part type.
  String get label {
    final parts = <String>[
      if (brands.isNotEmpty) brands.first.$1.name,
      if (models.isNotEmpty) models.first,
    ];
    if (parts.isEmpty) return type?.name ?? 'Unidentified component';
    return parts.join(' ');
  }

  /// Text search for the same item (used for the web search and the browser).
  String get searchQuery {
    final words = <String>[
      if (brands.isNotEmpty) brands.first.$2,
      ...models.take(2),
      if (brands.isEmpty && models.isEmpty) ...fccIds.take(1).map((f) => 'FCC ID $f'),
      type?.search ?? 'drone component',
    ];
    return words.join(' ');
  }
}

/// [catalogueCheck] returns 'chinese' / 'non_chinese' / 'unknown_origin' /
/// 'not_found' for a marking (the app's catalogue) - kept as a function so the
/// analysis has no dependency on AppState and is easy to test.
ComponentAnalysis analyseComponent(
  String text, {
  required ComponentKb kb,
  MakerKb? makers,
  String? typeId,
  String Function(String marking)? catalogueCheck,
  ImageSearchFinding imageFinding = ImageSearchFinding.none,
  String imageFindingNote = '',
  List<LabelFinding> extraFindings = const [],
}) {
  final t = text.replaceAll('\r', '');
  final guessed = typeId == null || typeId.isEmpty || typeId == 'other' ? guessType(t) : null;
  final type = kb.type(guessed ?? typeId) ?? kb.type('other');
  final hintType = guessed ?? typeId;

  final findings = <LabelFinding>[];
  // Brands named by the inspector after an image search count as label text.
  final brandText = imageFindingNote.isEmpty ? t : '$t\n$imageFindingNote';
  final brands = kb.brandsIn(brandText, hintType);

  // Country / approval text on the label.
  final mic = _madeInChinaRe.firstMatch(t);
  if (mic != null) {
    findings.add(LabelFinding('red', 'Label says "${mic.group(0)!.trim()}"',
        'The label states the item was made in China.'));
  }
  final place = _chinaPlaceRe.firstMatch(t);
  if (place != null) {
    findings.add(LabelFinding('red', 'Chinese address on the label: ${place.group(0)}',
        'The maker or importer named on the label is in China.'));
  }
  final cmiit = _cmiitRe.firstMatch(t);
  if (cmiit != null) {
    findings.add(const LabelFinding('red', 'CMIIT ID on the label',
        'A CMIIT ID is China\'s radio type-approval number: the radio was certified for the '
        'Chinese market, which almost always means a Chinese-made product.'));
  }
  if (_cccRe.hasMatch(t)) {
    findings.add(const LabelFinding('red', 'CCC mark on the label',
        'China Compulsory Certification - the product was certified for sale in China.'));
  }
  if (_chineseScriptRe.hasMatch(t)) {
    findings.add(const LabelFinding('amber', 'Chinese writing on the item',
        'Chinese characters were read on the label. This strongly suggests a Chinese product; '
        'check it.'));
  }
  final fccIds = _fccRe.allMatches(t).map((m) => m.group(1)!.toUpperCase()).toSet().toList();
  for (final f in fccIds) {
    final grantee = f.startsWith('2') && f.length > 5 ? f.substring(0, 5) : f.substring(0, 3);
    findings.add(LabelFinding('info', 'FCC ID $f',
        'Grantee code $grantee. Search the FCC ID online: the grant names the company and '
        'its address, which shows where the radio comes from.'));
  }
  final india = _indiaRe.firstMatch(t);
  if (india != null) {
    findings.add(LabelFinding('amber', 'Label says "${india.group(0)!.trim()}"',
        '"Make in India" / "Made in India" on a label does not prove Indian origin: many drone '
        'items are imported from China and re-labelled. Compare it with Chinese look-alikes '
        '(image search) and open it to check the boards and modules inside.'));
  }
  final other = _otherMadeRe.firstMatch(t);
  if (other != null) {
    findings.add(LabelFinding('info', 'Label says "${other.group(0)!.trim()}"',
        'A country label is the seller\'s claim. Confirm it with the supplier\'s documents.'));
  }

  // Brands.
  for (final (b, words) in brands) {
    if (b.chinese) {
      findings.add(LabelFinding('red', '${b.name} - Chinese company',
          '"$words" on the item: ${b.name} is based in ${b.country}.'
          '${b.note.isEmpty ? '' : ' ${b.note}'}'));
    } else if (b.chinaMade) {
      findings.add(LabelFinding('amber', '${b.name} - made in China',
          '"$words" on the item. ${b.note.isEmpty ? 'This brand\'s products are made in China.' : b.note}'));
    } else {
      findings.add(LabelFinding('info', '${b.name} - ${b.country}',
          '"$words" on the item. A non-Chinese brand is not a clearance: check where this unit '
          'was made.${b.note.isEmpty ? '' : ' ${b.note}'}'));
    }
  }

  // Model / serial numbers.
  final models = <String>{};
  for (final m in _modelRe.allMatches(t)) {
    final v = m.group(1)!.trim();
    if (v.length >= 2 && !_portWords.contains(v.toUpperCase())) models.add(v);
  }
  final serials = <String>{for (final m in _serialRe.allMatches(t)) m.group(1)!.trim()};

  // Markings: each word with letters and digits is checked against the
  // catalogue and the chip-maker table (catches chips and modules named on
  // the label, e.g. "u-blox NEO-M9N", "STM32H7").
  final catalogueHits = <(String, String)>[];
  final seen = <String>{};
  final tokens = _tokenRe.allMatches(t.toUpperCase()).map((m) => m.group(0)!)
      .where((w) => RegExp(r'[A-Z]').hasMatch(w) && RegExp(r'\d').hasMatch(w))
      .where((w) => !_portWords.contains(w) && !RegExp(r'^[\d.\-/]+(?:MAH|MHZ|GHZ|W|WH|V|A|KV|MM|G|S)$').hasMatch(w))
      .where((w) => !serials.contains(w));
  for (final w in tokens) {
    final n = normalizePart(w);
    if (n.length < 4 || !seen.add(n)) continue;
    final r = catalogueCheck?.call(w) ?? 'not_found';
    if (r == 'chinese') {
      catalogueHits.add((w, 'Chinese (catalogue)'));
      findings.add(LabelFinding('red', '$w - Chinese in the catalogue',
          'The marking $w matches a Chinese-origin part in the catalogue.'));
      continue;
    } else if (r != 'not_found') {
      catalogueHits.add((w, r == 'non_chinese' ? 'In catalogue, no Chinese record' : 'In catalogue, origin unknown'));
    }
    final mk = makers?.byPartNumber(w);
    if (mk != null && mk.$2.length >= 3) {
      if (mk.$1.chinese) {
        findings.add(LabelFinding('red', '$w - ${mk.$1.maker} (${mk.$1.country})',
            'The marking $w is made by a Chinese company.'));
      } else {
        findings.add(LabelFinding('info', '$w - ${mk.$1.maker} (${mk.$1.country})',
            'Part made by a non-Chinese company.'));
      }
    }
  }

  // What the inspector saw in an image search.
  switch (imageFinding) {
    case ImageSearchFinding.chinese:
      findings.add(LabelFinding('red', 'Image search: listed as Chinese',
          'The inspector found the same or a near-identical item listed as Chinese-made'
          '${imageFindingNote.isEmpty ? '' : ' ($imageFindingNote)'}.'));
    case ImageSearchFinding.unclear:
      findings.add(LabelFinding('amber', 'Image search: could not tell',
          'The image search did not show a clear match${imageFindingNote.isEmpty ? '' : ' ($imageFindingNote)'}.'));
    case ImageSearchFinding.nonChinese:
      findings.add(LabelFinding('info', 'Image search: listed as non-Chinese',
          'The inspector found the item listed by a non-Chinese maker'
          '${imageFindingNote.isEmpty ? '' : ' ($imageFindingNote)'}. Not a clearance.'));
    case ImageSearchFinding.none:
      break;
  }
  findings.addAll(extraFindings);

  // Verdict. Never GREEN.
  final reds = findings.where((f) => f.level == 'red').toList();
  final ambers = findings.where((f) => f.level == 'amber').toList();
  final identified = brands.isNotEmpty || models.isNotEmpty || catalogueHits.isNotEmpty;
  final ComponentVerdict v;
  if (reds.isNotEmpty) {
    v = ComponentVerdict('chinese', 'RED', 'CHINESE ORIGIN COMPONENT FOUND',
        '${reds.first.title}. Do not fit. Record the finding against the inspection.');
  } else if (ambers.isNotEmpty) {
    v = ComponentVerdict('doubtful', 'YELLOW', 'DOUBTFUL - CHINESE LINK, CHECK THOROUGHLY',
        '${ambers.first.title}. Treat as possibly Chinese until the supplier\'s documents and '
        'a check of the parts inside show otherwise.');
  } else if (!identified ||
      (brands.every((b) => !b.$1.nonChinese) && imageFinding != ImageSearchFinding.nonChinese)) {
    v = ComponentVerdict('doubtful', 'YELLOW', 'DOUBTFUL - NOT IDENTIFIED, CHECK THOROUGHLY',
        'No maker or country could be read on this ${type == null || type.id == 'other' ? 'item' : type.name.toLowerCase()}. '
        '${type == null ? '' : 'China risk for this kind of part: ${type.riskLabel.toLowerCase()}. '}'
        'Run an image search and open it to check the boards inside.');
  } else {
    v = const ComponentVerdict('no_link', 'YELLOW', 'NO CHINESE LINK FOUND - NOT A CLEARANCE',
        'Nothing on the label links this item to China, but modules are often made in China '
        'even for non-Chinese brands. Confirm with the supplier\'s certificate of origin.');
  }

  return ComponentAnalysis(
    text: t, type: type, typeGuessed: guessed != null, brands: brands,
    models: models.toList(), serials: serials.toList(), fccIds: fccIds, findings: findings,
    catalogueHits: catalogueHits, verdict: v,
  );
}

// ------------------------------------------------------------ web search -- //
class ComponentWebResult {
  final String query;
  final List<WebHit> hits;
  final List<String> chineseBrands, otherBrands;
  final List<WebHit> chinaStatements;
  const ComponentWebResult(this.query, this.hits, this.chineseBrands, this.otherBrands,
      this.chinaStatements);

  /// Findings to add to the analysis.
  List<LabelFinding> findings({required bool specific}) {
    final out = <LabelFinding>[];
    if (chinaStatements.isNotEmpty && specific) {
      out.add(LabelFinding('red', 'Web: listed as made in China',
          '"${chinaStatements.first.title}" - ${chinaStatements.first.url}'));
    } else if (chinaStatements.isNotEmpty) {
      out.add(LabelFinding('amber', 'Web: similar items are made in China',
          'Results for similar items say "made in China" (e.g. ${chinaStatements.first.title}).'));
    }
    if (chineseBrands.isNotEmpty) {
      out.add(LabelFinding(specific && otherBrands.isEmpty ? 'red' : 'amber',
          'Web: ${specific ? 'this item is' : 'similar items are'} sold by Chinese makers',
          'Results name ${chineseBrands.take(5).join(', ')}.'));
    }
    if (out.isEmpty && hits.isNotEmpty) {
      out.add(LabelFinding('info', 'Web: no Chinese link in ${hits.length} results',
          'The text search found no Chinese maker or "made in China" statement. Not a clearance.'));
    }
    return out;
  }
}

Future<ComponentWebResult> searchComponentOnline(
    FreeOriginLookup lookup, ComponentKb kb, ComponentAnalysis a) async {
  final q = a.searchQuery;
  final hits = await lookup.webSearch(q);
  final cn = <String>{}, other = <String>{};
  final statements = <WebHit>[];
  for (final h in hits) {
    for (final (b, _) in kb.brandsIn(h.text, a.type?.id)) {
      if (b.chinese || b.chinaMade) {
        cn.add(b.name);
      } else {
        other.add(b.name);
      }
    }
    if (_madeInChinaRe.hasMatch(h.text)) statements.add(h);
  }
  return ComponentWebResult(q, hits, cn.toList(), other.toList(), statements);
}

// ----------------------------------------------------- image search links -- //
class ImageSearchLinks {
  /// Upload pages (the inspector picks the photo there - it leaves the phone).
  static final googleLens = Uri.parse('https://lens.google.com/');
  static final bingVisual = Uri.parse('https://www.bing.com/visualsearch');
  static final yandexImages = Uri.parse('https://yandex.com/images/');

  /// Picture results for the words read off the item (text only is sent).
  static Uri googleImages(String q) => Uri.parse('https://www.google.com/search')
      .replace(queryParameters: {'q': q, 'tbm': 'isch'});
  static Uri duckImages(String q) => Uri.parse('https://duckduckgo.com/')
      .replace(queryParameters: {'q': q, 'iax': 'images', 'ia': 'images'});
  static Uri fccSearch(String fccId) =>
      Uri.parse('https://fccid.io/${Uri.encodeComponent(fccId)}');
}
