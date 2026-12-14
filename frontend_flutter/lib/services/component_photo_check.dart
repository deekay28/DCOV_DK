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
  /// Registered company (from the unit's list where given).
  final String company;
  /// Model names that identify this brand on their own (e.g. "MK15") and
  /// ones that only count for a part of this brand's kind (e.g. "H12").
  final List<String> models, weakModels;
  /// Where the entry comes from: unit list, curated, or added on this phone.
  final String source;
  /// Added on this phone (editable).
  final bool custom;
  final String id;
  ComponentBrand(this.name, this.country, this.origin, this.aliases, this.weak, this.types,
      this.note, {this.company = '', this.models = const [], this.weakModels = const [],
      this.source = '', this.custom = false, String? id})
      : id = id ?? name;

  bool get chinese => origin == 'chinese';
  bool get chinaMade => origin == 'china_made';
  bool get nonChinese => origin == 'non_chinese';

  /// "SIYI Technology (Shenzhen) Co., Ltd." or the country.
  String get who => company.isNotEmpty ? company : country;

  static RegExp _pattern(String n) => RegExp(
      '(?<![A-Za-z0-9])${RegExp.escape(n).replaceAll(r'\ ', r'[\s\-]*')}(?![A-Za-z0-9])',
      // Short all-capital names (DJI, XAG, H12) only match in capitals.
      caseSensitive: n.length <= 4 && n == n.toUpperCase());

  late final List<RegExp> _strong = aliases.where((a) => a.length >= 3).map(_pattern).toList();
  late final List<RegExp> _weak = weak.where((a) => a.length >= 2).map(_pattern).toList();
  late final List<(String, RegExp)> _models =
      [for (final m in models) if (m.length >= 2) (m, _pattern(m))];
  late final List<(String, RegExp)> _weakModels =
      [for (final m in weakModels) if (m.length >= 2) (m, _pattern(m))];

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

  /// A model of this brand named in [text]. Weak models ("H12", "X8") count
  /// only when the brand itself was seen or the part is of this brand's kind.
  String? modelIn(String text, String? typeHint, {bool brandSeen = false}) {
    for (final (name, p) in _models) {
      if (p.hasMatch(text)) return name;
    }
    if (brandSeen || (typeHint != null && types.contains(typeHint))) {
      for (final (name, p) in _weakModels) {
        if (p.hasMatch(text)) return name;
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'company': company, 'country': country, 'origin': origin,
        'aliases': aliases, 'weak': weak, 'models': models, 'weak_models': weakModels,
        'types': types, 'note': note, 'source': source, 'custom': custom,
      };

  static ComponentBrand fromJson(Map j, {bool? custom}) {
    List<String> strs(dynamic v) => ((v as List?) ?? const []).map((e) => e.toString()).toList();
    return ComponentBrand(j['name'].toString(), j['country']?.toString() ?? '',
        j['origin']?.toString() ?? '', strs(j['aliases']), strs(j['weak']), strs(j['types']),
        j['note']?.toString() ?? '',
        company: j['company']?.toString() ?? '', models: strs(j['models']),
        weakModels: strs(j['weak_models']), source: j['source']?.toString() ?? '',
        custom: custom ?? j['custom'] == true, id: j['id']?.toString());
  }
}

/// A brand found on an item: the words that matched and the model, if any.
typedef BrandHit = (ComponentBrand brand, String words, String model);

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
          ComponentBrand.fromJson(b, custom: false),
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

  /// Every brand named in [text], directly or through one of its models.
  List<BrandHit> brandsIn(String text, String? typeHint) {
    final out = <BrandHit>[];
    for (final b in brands) {
      final words = b.matchIn(text, typeHint);
      final model = b.modelIn(text, typeHint, brandSeen: words != null);
      if (words != null || model != null) out.add((b, words ?? model!, model ?? ''));
    }
    return out;
  }

  /// "Brand - Model" names for picking a look-alike (Chinese first).
  List<(ComponentBrand, String)> modelChoices() => [
        for (final b in brands.where((b) => !b.nonChinese)) ...[
          (b, ''),
          for (final m in {...b.models, ...b.weakModels}) (b, m),
        ],
      ];

  ComponentBrand? brandNamed(String name) {
    final n = name.trim().toLowerCase();
    for (final b in brands) {
      if (b.name.toLowerCase() == n || b.aliases.any((a) => a.toLowerCase() == n)) return b;
    }
    return null;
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
  'gnss': [RegExp(r'\bGNSS\b|\bRTK\b|\bcompass\b|\bGPS\b', caseSensitive: false)],
  'rc_transmitter': [
    RegExp(r'remote\s*control', caseSensitive: false), RegExp(r'\btransmitter\b', caseSensitive: false),
    RegExp(r'ground\s*(?:control|station)', caseSensitive: false),
  ],
  'esc': [RegExp(r'\bESC\b'), RegExp(r'speed\s*controller', caseSensitive: false)],
  'motor': [RegExp(r'\b\d{3,4}\s*KV\b', caseSensitive: false), RegExp(r'\bbrushless\b|\bmotors?\b', caseSensitive: false)],
  'camera': [RegExp(r'\bcamera\b|\bFPV\s*cam', caseSensitive: false)],
  'antenna': [RegExp(r'\bantenna', caseSensitive: false)],
  'frame': [RegExp(r'\bframe\b|\bcarbon\s*arm', caseSensitive: false)],
  'battery': [RegExp(r'\b(?:LiPo|Li-?ion|LiHV|battery)\b', caseSensitive: false), RegExp(r'\b\d{1,2}S\d?P?\b.*\bmAh\b', caseSensitive: false)],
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
  /// red: Chinese link | amber: reason for doubt | info: context
  final String level;
  final String title, detail;
  /// 'lookalike' when the finding is a design match with a Chinese model.
  final String kind;
  /// Where it comes from: '' / 'label' (read on the item, catalogue, chip
  /// table), 'inspector' (a person decided), 'photo' (automatic photo match),
  /// 'lens' (image-search results), 'web' (text search results).
  final String source;
  final String? _grade;
  const LabelFinding(this.level, this.title, this.detail,
      {this.kind = '', this.source = '', String? grade})
      : _grade = grade;

  static const _indirect = {'photo', 'lens', 'web'};

  /// How much it weighs: 'proof' (read on the item or decided by a person),
  /// 'strong' (an indication from a photo match, image search or web search),
  /// 'doubt' (a reason to check) or 'info'.
  String get grade {
    if (_grade != null) return _grade;
    if (level == 'red') return _indirect.contains(source) ? 'strong' : 'proof';
    if (level == 'amber') return 'doubt';
    return 'info';
  }

  /// Signal family for the two-signal rule (photo matches count as one).
  String get family => source.isEmpty ? 'label' : source;
}

/// The item looks like a known model: confirmed by the inspector (after an
/// image search) or found by comparing the photo with reference photos.
class LookAlike {
  final String brand, model, company, country, origin;
  /// 0..1 photo similarity; 1 when the inspector confirmed it.
  final double score;
  final bool confirmed;
  /// Reference photo id, '' when not from the reference library.
  final String refId;
  /// 'library' (the unit's own reference photos) or 'builtin' (makers'
  /// product photos shipped with the app).
  final String source;
  const LookAlike({required this.brand, this.model = '', this.company = '', this.country = '',
      this.origin = 'chinese', this.score = 1, this.confirmed = false, this.refId = '',
      this.source = 'library', this.typeId = '', this.standsOut = false});
  final String typeId;
  /// Built-in match below [strong] that clearly stands out from every other
  /// maker's products (see [standOut]).
  final bool standsOut;
  bool get builtIn => source == 'builtin';

  bool get chineseLink => origin != 'non_chinese';
  String get name => model.isEmpty ? brand : '$brand $model';
  String get who => company.isNotEmpty ? company : country;
  int get percent => (score * 100).round();

  /// Photo similarity at or above this counts as "looks the same".
  static const strong = 0.80;
  /// ... and at or above this as "looks similar".
  static const similar = 0.65;
  /// Built-in photos: a score from here counts when it beats every other
  /// maker by [standOutMargin] (other makers' products reached 0.70 in tests).
  static const standOut = 0.72;
  static const standOutMargin = 0.12;
}

/// What the inspector saw in an image search of the photo.
enum ImageSearchFinding { none, chinese, nonChinese, unclear }

class ComponentVerdict {
  final String result; // chinese | doubtful | no_link
  final String banner; // RED | YELLOW
  final String headline, detail;
  /// 'proof' | 'strong' | 'doubt' - how sure the verdict is.
  final String confidence;
  const ComponentVerdict(this.result, this.banner, this.headline, this.detail,
      [this.confidence = 'doubt']);

  /// 0..1 for the confidence bar (Doubt - Strong indication - Proof).
  double get level => switch (confidence) { 'proof' => 1.0, 'strong' => 0.66, _ => 0.33 };
  String get confidenceLabel =>
      switch (confidence) { 'proof' => 'Proof', 'strong' => 'Strong indication', _ => 'Doubt' };
}

class ComponentAnalysis {
  final String text;
  final ComponentType? type;
  final bool typeGuessed;
  final List<BrandHit> brands;
  final List<LookAlike> lookAlikes;
  final List<String> models, serials, fccIds;
  final List<LabelFinding> findings;
  final List<(String, String)> catalogueHits; // (marking, Chinese / non-Chinese / ...)
  final ComponentVerdict verdict;
  const ComponentAnalysis({
    required this.text, required this.type, required this.typeGuessed, required this.brands,
    this.lookAlikes = const [],
    required this.models, required this.serials, required this.fccIds, required this.findings,
    required this.catalogueHits, required this.verdict,
  });

  bool get identified => brands.isNotEmpty || models.isNotEmpty;

  /// Short name for history / reports: brand + model, or the part type.
  String get label {
    final parts = <String>[
      if (brands.isNotEmpty) brands.first.$1.name,
      if (brands.isNotEmpty && brands.first.$3.isNotEmpty) brands.first.$3,
      if (models.isNotEmpty) models.first,
    ];
    if (parts.isEmpty) return type?.name ?? 'Unidentified component';
    return parts.join(' ');
  }

  /// Text search for the same item (used for the web search and the browser).
  String get searchQuery {
    final words = <String>[
      if (brands.isNotEmpty) brands.first.$1.name,
      if (brands.isNotEmpty && brands.first.$3.isNotEmpty) brands.first.$3,
      ...models.take(2),
      if (brands.isEmpty && models.isEmpty) ...fccIds.take(1).map((f) => 'FCC ID $f'),
      if (brands.isEmpty && models.isEmpty && fccIds.isEmpty) ...distinctiveWords(text),
      if (type != null && type!.id != 'other') type!.search else 'drone part',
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
  List<LookAlike> lookAlikes = const [],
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
  for (final (b, words, model) in brands) {
    final what = model.isEmpty ? b.name : '${b.name} $model';
    if (b.chinese) {
      findings.add(LabelFinding('red',
          model.isEmpty ? '${b.name} - Chinese company' : '$what - Chinese model',
          '"$words" on the item${model.isEmpty ? '' : ' (model $model of ${b.name})'}: '
          '${b.who}${b.company.isEmpty ? '' : ' (${b.country})'}.'
          '${b.note.isEmpty ? '' : ' ${b.note}'}'));
    } else if (b.chinaMade) {
      findings.add(LabelFinding('amber', '$what - made in China',
          '"$words" on the item. ${b.note.isEmpty ? 'This brand\'s products are made in China.' : b.note}'));
    } else {
      findings.add(LabelFinding('info', '$what - ${b.country}',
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
          '${imageFindingNote.isEmpty ? '' : ' ($imageFindingNote)'}.', source: 'inspector'));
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
  // Look-alikes: the item's design matches a known model.
  for (final l in lookAlikes) {
    final src = l.confirmed ? 'inspector' : 'photo';
    if (!l.chineseLink) {
      findings.add(LabelFinding('info', 'Looks like ${l.name} (${l.country})',
          '${l.confirmed ? 'Confirmed by the inspector' : '${l.percent}% photo match'}. '
          'Not a clearance.', kind: 'lookalike', source: src));
    } else if (l.builtIn && !l.confirmed) {
      // Makers' product photos: studio shots, so a match is an indication only.
      if (l.score < LookAlike.strong && !l.standsOut) continue;
      findings.add(LabelFinding('amber', 'Looks like Chinese model ${l.name}',
          '${l.percent}% match with ${l.brand}\'s own product photo (built-in reference)'
          '${l.standsOut ? ', well ahead of every other maker\'s products' : ''}. '
          'Maker: ${l.who}${l.company.isNotEmpty && l.country.isNotEmpty ? ' (${l.country})' : ''}. '
          'An indication only: confirm with an image search or the label.',
          kind: 'lookalike', source: 'photo', grade: 'strong'));
    } else if (l.confirmed || l.score >= LookAlike.strong) {
      findings.add(LabelFinding('red',
          '${l.confirmed ? 'Same design as' : 'Looks the same as'} Chinese model ${l.name}',
          '${l.confirmed ? 'Confirmed by the inspector after comparing it' : '${l.percent}% match with a reference photo'}. '
          'Maker: ${l.who}${l.company.isNotEmpty && l.country.isNotEmpty ? ' (${l.country})' : ''}. '
          'Possibly a Chinese product bought in and re-labelled.', kind: 'lookalike', source: src));
    } else if (l.score >= LookAlike.similar) {
      findings.add(LabelFinding('amber', 'Looks similar to Chinese model ${l.name}',
          '${l.percent}% match with a reference photo of ${l.name} (${l.who}). Compare the two '
          'and confirm.', kind: 'lookalike', source: 'photo'));
    }
  }
  findings.addAll(extraFindings);

  final v = decideVerdict(findings,
      identified: brands.isNotEmpty || models.isNotEmpty || catalogueHits.isNotEmpty,
      nonChineseOnly: brands.isNotEmpty && brands.every((b) => b.$1.nonChinese) ||
          imageFinding == ImageSearchFinding.nonChinese,
      type: type);

  return ComponentAnalysis(
    text: t, type: type, typeGuessed: guessed != null, brands: brands,
    models: models.toList(), serials: serials.toList(), fccIds: fccIds, findings: findings,
    catalogueHits: catalogueHits, verdict: v, lookAlikes: lookAlikes,
  );
}

/// The verdict from graded findings. Never GREEN.
///
/// Rules (so that a photo alone cannot condemn or clear a part):
///  * anything read on the item, found in the catalogue or decided by the
///    inspector is proof -> RED;
///  * automatic indications (photo match, image search, web search) give RED
///    only when two different kinds agree and none points the other way;
///  * one indication alone, or indications that disagree -> DOUBTFUL.
ComponentVerdict decideVerdict(List<LabelFinding> findings,
    {required bool identified, required bool nonChineseOnly, ComponentType? type}) {
  final proof = findings.where((f) => f.level == 'red' && f.grade == 'proof').toList();
  final strong = findings.where((f) => f.grade == 'strong' && f.level != 'info').toList();
  final ambers = findings.where((f) => f.level == 'amber').toList();
  final against = findings.where((f) =>
      f.level == 'info' && f.kind == 'lookalike' && f.source != 'inspector').toList();
  if (proof.isNotEmpty) {
    final f = proof.first;
    if (proof.every((x) => x.kind == 'lookalike')) {
      return ComponentVerdict('chinese', 'RED', 'LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE',
          '${f.title}. ${f.detail} Do not fit until the supplier proves otherwise.', 'proof');
    }
    return ComponentVerdict('chinese', 'RED', 'CHINESE ORIGIN COMPONENT FOUND',
        '${f.title}. Do not fit. Record the finding against the inspection.', 'proof');
  }
  if (strong.isNotEmpty) {
    final families = {for (final f in strong) f.family};
    if (families.length >= 2 && against.isEmpty) {
      return ComponentVerdict('chinese', 'RED', 'LOOKS LIKE A CHINESE MODEL - TREAT AS CHINESE',
          'Two independent checks agree: ${strong.first.title}; '
          '${strong.firstWhere((f) => f.family != strong.first.family).title}. '
          'Do not fit until the supplier proves otherwise.', 'strong');
    }
    if (against.isNotEmpty) {
      return ComponentVerdict('doubtful', 'YELLOW', 'DOUBTFUL - CHECKS DISAGREE',
          '${strong.first.title}, but ${against.first.title.toLowerCase()}. Check the label, the '
          'supplier\'s documents and the boards inside.', 'doubt');
    }
    return ComponentVerdict('doubtful', 'YELLOW', 'LIKELY CHINESE - CONFIRM WITH A SECOND CHECK',
        '${strong.first.title}. One indication only: confirm it with an image search, the label '
        'or the supplier\'s documents before recording it as Chinese.', 'strong');
  }
  if (ambers.isNotEmpty) {
    return ComponentVerdict('doubtful', 'YELLOW', 'DOUBTFUL - CHINESE LINK, CHECK THOROUGHLY',
        '${ambers.first.title}. Treat as possibly Chinese until the supplier\'s documents and '
        'a check of the parts inside show otherwise.', 'doubt');
  }
  if (!identified || !nonChineseOnly) {
    return ComponentVerdict('doubtful', 'YELLOW', 'DOUBTFUL - NOT IDENTIFIED, CHECK THOROUGHLY',
        'No maker or country could be read on this ${type == null || type.id == 'other' ? 'item' : type.name.toLowerCase()}. '
        '${type == null ? '' : 'China risk for this kind of part: ${type.riskLabel.toLowerCase()}. '}'
        'Run an image search and open it to check the boards inside.', 'doubt');
  }
  return const ComponentVerdict('no_link', 'YELLOW', 'NO CHINESE LINK FOUND - NOT A CLEARANCE',
      'Nothing on the label links this item to China, but modules are often made in China '
      'even for non-Chinese brands. Confirm with the supplier\'s certificate of origin.', 'doubt');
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
          '"${chinaStatements.first.title}" - ${chinaStatements.first.url}', source: 'web'));
    } else if (chinaStatements.isNotEmpty) {
      out.add(LabelFinding('amber', 'Web: similar items are made in China',
          'Results for similar items say "made in China" (e.g. ${chinaStatements.first.title}).'));
    }
    if (chineseBrands.isNotEmpty) {
      out.add(LabelFinding(specific && otherBrands.isEmpty ? 'red' : 'amber',
          'Web: ${specific ? 'this item is' : 'similar items are'} sold by Chinese makers',
          'Results name ${chineseBrands.take(5).join(', ')}.', source: 'web'));
    }
    if (out.isEmpty && hits.isNotEmpty) {
      out.add(LabelFinding('info', 'Web: no Chinese link in ${hits.length} results',
          'The text search found no Chinese maker or "made in China" statement. Not a clearance.'));
    }
    return out;
  }
}

Future<ComponentWebResult> searchComponentOnline(
    FreeOriginLookup lookup, ComponentKb kb, ComponentAnalysis a, {String? query}) async {
  final q = (query ?? '').trim().isEmpty ? a.searchQuery : query!.trim();
  final hits = await lookup.webSearch(q);
  final cn = <String>{}, other = <String>{};
  final statements = <WebHit>[];
  for (final h in hits) {
    for (final (b, _, _) in kb.brandsIn(h.text, a.type?.id)) {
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

  /// Picture results for the words read off the item (text only is sent).
  static Uri googleImages(String q) => Uri.parse('https://www.google.com/search')
      .replace(queryParameters: {'q': q, 'tbm': 'isch'});
  static Uri duckImages(String q) => Uri.parse('https://duckduckgo.com/')
      .replace(queryParameters: {'q': q, 'iax': 'images', 'ia': 'images'});
  static Uri fccSearch(String fccId) =>
      Uri.parse('https://fccid.io/${Uri.encodeComponent(fccId)}');
}

// ------------------------------------------------ image-search reading -- //
final _chineseShopRe = RegExp(
    r'aliexpress|alibaba|made-in-china|dhgate|banggood|taobao|\b1688\b|tmall|\btemu\b|\bjd\.com',
    caseSensitive: false);

/// What an image-search results page (Google Lens) says about the photo: the
/// brands and models named in the results, Chinese marketplaces selling it,
/// and "made in China" statements. Read from the page text on the phone.
class ImageSearchReading {
  /// (brand, most-named model or '', number of result lines naming it),
  /// most-named first.
  final List<(ComponentBrand, String, int)> brands;
  final int chineseShops, madeInChina;
  /// Result lines that name the top brand (evidence to show the inspector).
  final List<String> evidence;
  const ImageSearchReading(this.brands, this.chineseShops, this.madeInChina, this.evidence);

  static const empty = ImageSearchReading([], 0, 0, []);
  bool get isEmpty => brands.isEmpty && chineseShops == 0 && madeInChina == 0;
  (ComponentBrand, String, int)? get top => brands.isEmpty ? null : brands.first;
  String get topName {
    final t = top;
    if (t == null) return '';
    return t.$2.isEmpty ? t.$1.name : '${t.$1.name} ${t.$2}';
  }

  /// The Chinese brand the item looks like, when the results point to one.
  (ComponentBrand, String, int)? get chineseMatch {
    final t = top;
    if (t == null || t.$1.nonChinese) return null;
    return t;
  }

  List<LabelFinding> findings() {
    final out = <LabelFinding>[];
    final t = top;
    if (t != null) {
      final (b, model, n) = t;
      final name = model.isEmpty ? b.name : '${b.name} $model';
      final rivals = brands.skip(1).where((x) => x.$3 >= n).toList();
      final seen = evidence.isEmpty ? '' : ' e.g. "${evidence.first}".';
      if (!b.nonChinese) {
        final strong = b.chinese && (n >= 2 || model.isNotEmpty) && rivals.every((r) => !r.$1.nonChinese);
        out.add(LabelFinding(strong ? 'red' : 'amber',
            strong ? 'Image search: looks like Chinese ${b.chinese ? 'model' : 'product'} $name'
                : b.chinese ? 'Image search: may be Chinese $name'
                    : 'Image search: looks like $name - made in China',
            'Named in $n image-search result${n == 1 ? '' : 's'}$seen Maker: ${b.who}'
            '${b.company.isNotEmpty ? ' (${b.country})' : ''}. The same-looking item is sold as this '
            '${b.chinese ? 'Chinese' : 'China-made'} product - possibly bought in and re-labelled.',
            kind: 'lookalike', source: 'lens'));
      } else {
        out.add(LabelFinding('info', 'Image search: looks like $name (${b.country})',
            'Named in $n result${n == 1 ? '' : 's'}.$seen A non-Chinese brand is not a clearance.',
            kind: 'lookalike', source: 'lens'));
      }
      for (final (ob, om, on) in brands.skip(1).take(3)) {
        if (ob.nonChinese) continue;
        out.add(LabelFinding('amber',
            'Image search also names Chinese ${om.isEmpty ? ob.name : '${ob.name} $om'}',
            'Named in $on result${on == 1 ? '' : 's'}. Maker: ${ob.who}.'));
      }
    }
    if (chineseShops >= 2) {
      out.add(LabelFinding('amber', 'Image search: sold on Chinese marketplaces',
          '$chineseShops results are from AliExpress, Alibaba, Made-in-China or similar sellers.'));
    }
    if (madeInChina > 0) {
      out.add(LabelFinding(t != null && !t.$1.nonChinese ? 'red' : 'amber',
          'Image search: results say "made in China"',
          '$madeInChina result${madeInChina == 1 ? '' : 's'} for the same-looking item say it is made in China.',
          kind: 'lookalike', source: 'lens'));
    }
    if (out.isEmpty) {
      out.add(const LabelFinding('info', 'Image search: no known brand in the results',
          'The results name no brand on the watchlist. Look at them yourself, then add the brand '
          'you see under "Same design as a Chinese model".'));
    }
    return out;
  }
}

/// Reads the text of an image-search results page.
ImageSearchReading readImageSearch(ComponentKb kb, String pageText, {String? typeId}) {
  final counts = <String, int>{};
  final byName = <String, ComponentBrand>{};
  final modelCounts = <String, Map<String, int>>{};
  final evidence = <String, List<String>>{};
  var shops = 0, mic = 0;
  final seenLines = <String>{};
  for (final raw in pageText.split('\n')) {
    final line = raw.trim();
    if (line.length < 3 || line.length > 400 || !seenLines.add(line.toLowerCase())) continue;
    if (_chineseShopRe.hasMatch(line)) shops++;
    if (_madeInChinaRe.hasMatch(line)) mic++;
    for (final (b, _, model) in kb.brandsIn(line, typeId)) {
      counts[b.name] = (counts[b.name] ?? 0) + 1;
      byName[b.name] = b;
      if (model.isNotEmpty) {
        final m = modelCounts.putIfAbsent(b.name, () => {});
        m[model] = (m[model] ?? 0) + 1;
      }
      final ev = evidence.putIfAbsent(b.name, () => []);
      if (ev.length < 4) ev.add(line.length > 120 ? '${line.substring(0, 117)}...' : line);
    }
  }
  final names = counts.keys.toList()
    ..sort((a, b) {
      final c = counts[b]!.compareTo(counts[a]!);
      if (c != 0) return c;
      // On a tie the Chinese brand goes first: the safer reading.
      return (byName[a]!.nonChinese ? 1 : 0).compareTo(byName[b]!.nonChinese ? 1 : 0);
    });
  String bestModel(String n) {
    final m = modelCounts[n];
    if (m == null || m.isEmpty) return '';
    return (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }
  return ImageSearchReading(
    [for (final n in names) (byName[n]!, bestModel(n), counts[n]!)],
    shops, mic, names.isEmpty ? const [] : evidence[names.first]!,
  );
}

/// Words worth searching for when no brand or model was recognised: the
/// longest letter+digit codes read on the item (e.g. "43.1E-203").
List<String> distinctiveWords(String text) {
  final out = <String>[];
  for (final m in RegExp(r'[A-Za-z0-9][A-Za-z0-9\-_./]{3,24}').allMatches(text)) {
    final w = m.group(0)!.replaceAll(RegExp(r'[./\-]+$'), '');
    if (!RegExp(r'\d').hasMatch(w) || _portWords.contains(w.toUpperCase())) continue;
    if (RegExp(r'^\d+$').hasMatch(w)) continue;
    if (!out.contains(w)) out.add(w);
  }
  out.sort((a, b) => b.length.compareTo(a.length));
  return out.take(2).toList();
}
