import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'component_photo_check.dart';

/// Look-alike check: compares a photo with reference photos of known (mostly
/// Chinese) models, all on the phone.
///
/// Each photo is turned into a 1024-number "fingerprint" by a small image
/// model (MediaPipe MobileNetV3-small image embedder, bundled in the app,
/// Apache-2.0). Two photos of the same product taken from a similar side
/// score high (0.6 - 1.0 in tests, even cropped, rotated, darker or blurred);
/// different products score low (at most 0.58 in tests). A different side of
/// the same product also scores low - so keep reference photos of the
/// front, back and label side.
///
/// No photo leaves the phone. On platforms without the TensorFlow Lite
/// runtime (Windows build) [ImageEmbedder.embed] returns null and the check
/// says so.

const kEmbedderVersion = 'mnv3s-1';
const _side = 224;

/// Photo -> normalised RGB input (224 x 224, white padding, values -1..1).
Future<Float32List?> photoToInput(Uint8List bytes) async {
  final rgba = await _decodeFit(bytes, _side);
  if (rgba == null) return null;
  final (data, w, h) = rgba;
  final out = Float32List(_side * _side * 3)..fillRange(0, _side * _side * 3, 1.0);
  final ox = (_side - w) ~/ 2, oy = (_side - h) ~/ 2;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final s = (y * w + x) * 4;
      final a = data[s + 3] / 255.0;
      final d = ((y + oy) * _side + (x + ox)) * 3;
      for (var c = 0; c < 3; c++) {
        // Transparent pixels count as white, like the padding.
        final v = data[s + c] * a + 255 * (1 - a);
        out[d + c] = v / 127.5 - 1;
      }
    }
  }
  return out;
}

/// Decodes [bytes] with the platform decoder (fast, honours EXIF rotation),
/// scaled so the longer side is [maxSide]. Returns RGBA bytes, width, height.
Future<(Uint8List, int, int)?> _decodeFit(Uint8List bytes, int maxSide) async {
  ui.ImmutableBuffer? buf;
  ui.ImageDescriptor? desc;
  ui.Codec? codec;
  try {
    buf = await ui.ImmutableBuffer.fromUint8List(bytes);
    desc = await ui.ImageDescriptor.encoded(buf);
    final k = maxSide / math.max(desc.width, desc.height);
    final w = math.max(1, (desc.width * k).round()), h = math.max(1, (desc.height * k).round());
    codec = await desc.instantiateCodec(targetWidth: w, targetHeight: h);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final iw = frame.image.width, ih = frame.image.height;
    frame.image.dispose();
    if (data == null) return null;
    return (data.buffer.asUint8List(), iw, ih);
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
    desc?.dispose();
    buf?.dispose();
  }
}

/// Small JPEG of a photo, for reference thumbnails and reports.
Future<Uint8List?> thumbnailJpeg(Uint8List bytes, {int maxSide = 320}) async {
  final r = await _decodeFit(bytes, maxSide);
  if (r == null) return null;
  final (data, w, h) = r;
  final im = img.Image.fromBytes(width: w, height: h, bytes: data.buffer, numChannels: 4);
  return Uint8List.fromList(img.encodeJpg(im, quality: 80));
}

double cosine(Float32List a, Float32List b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length && i < b.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

class ImageEmbedder {
  Interpreter? _interpreter;
  bool _failed = false;
  String error = '';

  /// False once loading the model failed (no runtime on this platform).
  bool get available => !_failed;

  Future<bool> _ensure() async {
    if (_interpreter != null) return true;
    if (_failed) return false;
    try {
      final data = await rootBundle.load('assets/models/image_embedder.tflite');
      _interpreter = Interpreter.fromBuffer(data.buffer.asUint8List());
      return true;
    } catch (e) {
      _failed = true;
      error = 'Photo matching is not available on this device.';
      debugPrint('Image embedder unavailable: $e');
      return false;
    }
  }

  /// Fingerprint of a photo, or null when the model or the photo cannot be read.
  Future<Float32List?> embed(Uint8List bytes) async {
    if (!await _ensure()) return null;
    final input = await photoToInput(bytes);
    if (input == null) return null;
    try {
      final n = _interpreter!.getOutputTensor(0).shape.last;
      final out = Float32List(n);
      _interpreter!.run(input.buffer.asUint8List(), out.buffer);
      return out;
    } catch (e) {
      error = 'Photo matching failed: $e';
      return null;
    }
  }
}

// ------------------------------------------------------------ reference -- //
class ReferencePhoto {
  final String id, brand, model, company, country, origin, typeId, note, addedBy, version;
  final DateTime addedAt;
  final Float32List embedding;
  /// Shipped with the app (makers' product photos), not added on the phone.
  final bool builtIn;
  ReferencePhoto({this.builtIn = false, required this.id, required this.brand, this.model = '', this.company = '',
      this.country = '', this.origin = 'chinese', this.typeId = '', this.note = '',
      this.addedBy = '', this.version = kEmbedderVersion, required this.addedAt,
      required this.embedding});

  String get name => model.isEmpty ? brand : '$brand $model';

  Map<String, dynamic> toJson() => {
        'id': id, 'brand': brand, 'model': model, 'company': company, 'country': country,
        'origin': origin, 'type': typeId, 'note': note, 'added_by': addedBy,
        'added_at': addedAt.toIso8601String(), 'version': version,
        'embedding': base64Encode(embedding.buffer.asUint8List(
            embedding.offsetInBytes, embedding.lengthInBytes)),
      };

  static ReferencePhoto? fromJson(Map j) {
    try {
      final raw = base64Decode(j['embedding'].toString());
      return ReferencePhoto(
        id: j['id'].toString(), brand: j['brand'].toString(), model: j['model']?.toString() ?? '',
        company: j['company']?.toString() ?? '', country: j['country']?.toString() ?? '',
        origin: j['origin']?.toString() ?? 'chinese', typeId: j['type']?.toString() ?? '',
        note: j['note']?.toString() ?? '', addedBy: j['added_by']?.toString() ?? '',
        version: j['version']?.toString() ?? '',
        addedAt: DateTime.tryParse(j['added_at']?.toString() ?? '') ?? DateTime.now(),
        embedding: Float32List.fromList(Uint8List.fromList(raw).buffer.asFloat32List()));
    } catch (_) {
      return null;
    }
  }

  LookAlike toLookAlike(double score, [bool standsOut = false]) => LookAlike(brand: brand,
      model: model, company: company, country: country, origin: origin, score: score, refId: id,
      typeId: typeId, source: builtIn ? 'builtin' : 'library', standsOut: standsOut);
}

/// Reference photos kept in the app's own folder: index.json + thumbs/.
class ReferenceLibrary {
  final Directory dir;
  final List<ReferencePhoto> items = [];
  ReferenceLibrary(this.dir);

  File get _index => File('${dir.path}/index.json');
  File thumb(String id) => File('${dir.path}/thumbs/$id.jpg');

  static Future<ReferenceLibrary> open(Directory dir) async {
    final lib = ReferenceLibrary(dir);
    await Directory('${dir.path}/thumbs').create(recursive: true);
    if (await lib._index.exists()) {
      try {
        final j = jsonDecode(await lib._index.readAsString());
        for (final e in ((j['items'] as List?) ?? const []).whereType<Map>()) {
          final r = ReferencePhoto.fromJson(e);
          if (r != null && r.version == kEmbedderVersion) lib.items.add(r);
        }
      } catch (_) {/* unreadable index: start empty */}
    }
    return lib;
  }

  Future<void> _save() => _index.writeAsString(jsonEncode({
        'version': kEmbedderVersion, 'items': [for (final r in items) r.toJson()]}));

  Future<void> add(ReferencePhoto r, Uint8List? thumbJpeg) async {
    items.removeWhere((x) => x.id == r.id);
    items.insert(0, r);
    if (thumbJpeg != null) await thumb(r.id).writeAsBytes(thumbJpeg, flush: true);
    await _save();
  }

  Future<void> remove(String id) async {
    items.removeWhere((x) => x.id == id);
    final t = thumb(id);
    if (await t.exists()) await t.delete();
    await _save();
  }

  /// Best match per model, best first, down to [min].
  List<(ReferencePhoto, double)> matches(Float32List e, {double min = LookAlike.similar,
      int max = 3}) {
    final best = <String, (ReferencePhoto, double)>{};
    for (final r in items) {
      final s = cosine(e, r.embedding);
      if (s < min) continue;
      final k = r.name.toLowerCase();
      if (best[k] == null || best[k]!.$2 < s) best[k] = (r, s);
    }
    final out = best.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    return out.take(max).toList();
  }

  /// Checksum over a pack's index and thumbnails (sorted by name).
  static String packChecksum(List<int> index, Map<String, List<int>> thumbs) {
    final b = BytesBuilder(copy: false)..add(index);
    for (final k in thumbs.keys.toList()..sort()) {
      b
        ..add(utf8.encode(k))
        ..add(thumbs[k]!);
    }
    return sha256.convert(b.takeBytes()).toString();
  }

  /// A .zip with the index, thumbnails and a checksum, to copy the library to
  /// other phones.
  Future<Uint8List> exportPack() async {
    final a = Archive();
    final idx = utf8.encode(jsonEncode({
        'version': kEmbedderVersion, 'items': [for (final r in items) r.toJson()]}));
    a.addFile(ArchiveFile('index.json', idx.length, idx));
    final thumbs = <String, List<int>>{};
    for (final r in items) {
      final t = thumb(r.id);
      if (await t.exists()) {
        final b = await t.readAsBytes();
        thumbs['thumbs/${r.id}.jpg'] = b;
        a.addFile(ArchiveFile('thumbs/${r.id}.jpg', b.length, b));
      }
    }
    final sum = utf8.encode(packChecksum(idx, thumbs));
    a.addFile(ArchiveFile('checksum.sha256', sum.length, sum));
    return Uint8List.fromList(ZipEncoder().encode(a));
  }

  /// Adds the photos of a pack made by [exportPack]. Returns how many were new.
  Future<int> importPack(Uint8List zip) async {
    final a = ZipDecoder().decodeBytes(zip);
    final idx = a.findFile('index.json');
    if (idx == null) throw const FormatException('Not a reference photo pack (no index.json).');
    final sumFile = a.findFile('checksum.sha256');
    if (sumFile == null) {
      throw const FormatException('This pack has no checksum, so it cannot be trusted. '
          'Ask for a pack shared from version 1.9 or later.');
    }
    final thumbs = <String, List<int>>{
      for (final f in a.files)
        if (f.isFile && f.name.startsWith('thumbs/')) f.name: f.content as List<int>,
    };
    if (utf8.decode(sumFile.content as List<int>).trim() !=
        packChecksum(idx.content as List<int>, thumbs)) {
      throw const FormatException('This pack is damaged or was changed after it was shared. '
          'It was not imported.');
    }
    final j = jsonDecode(utf8.decode(idx.content as List<int>));
    if (j['version'] != kEmbedderVersion) {
      throw const FormatException('This pack was made by a different app version.');
    }
    var n = 0;
    for (final e in ((j['items'] as List?) ?? const []).whereType<Map>()) {
      final r = ReferencePhoto.fromJson(e);
      if (r == null || items.any((x) => x.id == r.id)) continue;
      items.add(r);
      final t = a.findFile('thumbs/${r.id}.jpg');
      if (t != null) await thumb(r.id).writeAsBytes(t.content as List<int>, flush: true);
      n++;
    }
    await _save();
    return n;
  }
}

// ---------------------------------------------------- built-in pack -- //
/// Product photos of Chinese makers' components, shipped with the app as
/// fingerprints (int8, one per photo) plus one small thumbnail per product.
/// Collected from the makers' own product pages (Dec 2026). Read-only.
class BuiltinReferences {
  final List<ReferencePhoto> items;
  final Map<String, Uint8List> thumbs;
  final Map<String, String> sourceUrl;
  final String collected;
  BuiltinReferences(this.items, this.thumbs, this.sourceUrl, this.collected);

  static BuiltinReferences? _cache;
  static Future<BuiltinReferences>? _loading;

  /// Number of products (not photos).
  int get products => sourceUrl.length;
  Set<String> get brands => {for (final r in items) r.brand};

  static Future<BuiltinReferences> load() {
    if (_cache != null) return Future.value(_cache);
    return _loading ??= _load().then((v) => _cache = v);
  }

  static Future<BuiltinReferences> _load() async {
    try {
      final meta = jsonDecode(await rootBundle.loadString('assets/data/reference_pack.json'));
      final bin = (await rootBundle.load('assets/data/reference_pack.bin')).buffer.asInt8List();
      final zip = (await rootBundle.load('assets/data/reference_thumbs.zip')).buffer.asUint8List();
      return parse(meta as Map, bin, zip);
    } catch (e) {
      debugPrint('built-in references unavailable: $e');
      return BuiltinReferences(const [], const {}, const {}, '');
    }
  }

  static BuiltinReferences parse(Map meta, Int8List bin, Uint8List zip) {
    final dims = (meta['dims'] as num?)?.toInt() ?? 1024;
    if (meta['version'] != kEmbedderVersion) {
      return BuiltinReferences(const [], const {}, const {}, '');
    }
    final scales = [for (final x in (meta['scales'] as List)) (x as num).toDouble()];
    final out = <ReferencePhoto>[];
    final urls = <String, String>{};
    var row = 0;
    final when = DateTime(2026, 12, 1);
    for (final it in (meta['items'] as List).whereType<Map>()) {
      final id = it['id'].toString();
      urls[id] = it['src']?.toString() ?? '';
      final views = (it['views'] as num?)?.toInt() ?? 1;
      for (var v = 0; v < views && row < scales.length; v++, row++) {
        final e = Float32List(dims);
        final sc = scales[row];
        var n = 0.0;
        for (var k = 0; k < dims; k++) {
          final x = bin[row * dims + k] * sc;
          e[k] = x;
          n += x * x;
        }
        n = math.sqrt(n);
        if (n > 0) for (var k = 0; k < dims; k++) { e[k] /= n; }
        out.add(ReferencePhoto(builtIn: true, id: id, brand: it['brand'].toString(),
            model: it['model']?.toString() ?? '', company: it['company']?.toString() ?? '',
            country: it['country']?.toString() ?? 'China', typeId: it['type']?.toString() ?? '',
            note: urls[id]!, addedBy: 'maker photo', addedAt: when, embedding: e));
      }
    }
    final thumbs = <String, Uint8List>{};
    try {
      for (final f in ZipDecoder().decodeBytes(zip).files) {
        if (f.isFile) thumbs[f.name.replaceAll('.jpg', '')] = Uint8List.fromList(f.content as List<int>);
      }
    } catch (_) {/* thumbnails are optional */}
    return BuiltinReferences(out, thumbs, urls, meta['collected']?.toString() ?? '');
  }

  /// Best match per product at or above [min], best first. A closer score
  /// that clearly stands out from every other maker (at least
  /// [LookAlike.standOut] and [LookAlike.standOutMargin] above the best
  /// product of any other brand) also counts: then the third field is true.
  List<(ReferencePhoto, double, bool)> matches(Float32List e, {double min = LookAlike.strong,
      int max = 3, String? typeId}) {
    final best = <String, (ReferencePhoto, double)>{};
    for (final r in items) {
      final s = cosine(e, r.embedding);
      if (s < LookAlike.standOut && s < min) continue;
      if (best[r.id] == null || best[r.id]!.$2 < s) best[r.id] = (r, s);
    }
    final all = best.values.toList()..sort((a, b) => b.$2.compareTo(a.$2));
    final out = [for (final (r, s) in all) if (s >= min) (r, s, false)];
    if (out.isEmpty && all.isNotEmpty) {
      final top = all.first;
      double other = 0;
      for (final r in items) {
        if (r.brand == top.$1.brand) continue;
        final s = cosine(e, r.embedding);
        if (s > other) other = s;
      }
      if (top.$2 - other >= LookAlike.standOutMargin) {
        out.addAll([for (final (r, s) in all) if (r.brand == top.$1.brand) (r, s, true)]);
      }
    }
    return out.take(max).toList();
  }

}
