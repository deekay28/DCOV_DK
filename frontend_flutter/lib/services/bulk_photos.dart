import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One photo to check in a batch: from the gallery or taken out of a Word
/// file, with the text written next to it in the document (its caption).
class BulkPhoto {
  final String name;
  final Uint8List bytes;
  final String caption;
  /// File on the phone (gallery photos); '' for photos from a document.
  final String path;
  const BulkPhoto(this.name, this.bytes, {this.caption = '', this.path = ''});
}

class DocxPhotos {
  final List<BulkPhoto> photos;
  /// Pictures the phone cannot read (EMF/WMF/TIFF drawings).
  final List<String> skipped;
  const DocxPhotos(this.photos, this.skipped);
}

const _readable = {'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp'};

String _xmlText(String s) => s
    .replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'").replaceAll('&amp;', '&');

/// Pictures in a .docx in document order, each with a caption: the text of
/// its own paragraph, else the next paragraph (captions usually sit below),
/// else the one before it.
DocxPhotos extractDocxPhotos(Uint8List docx) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(docx);
  } catch (_) {
    throw const FormatException('This is not a Word (.docx) file. Save it as .docx and try again.');
  }
  final doc = zip.findFile('word/document.xml');
  if (doc == null) throw const FormatException('No document found in this Word file.');
  final xml = utf8.decode(doc.content as List<int>, allowMalformed: true);
  final relsFile = zip.findFile('word/_rels/document.xml.rels');
  final rels = <String, String>{};
  if (relsFile != null) {
    final r = utf8.decode(relsFile.content as List<int>, allowMalformed: true);
    for (final m in RegExp(r'<Relationship\b[^>]*>').allMatches(r)) {
      final tag = m.group(0)!;
      final id = RegExp(r'Id="([^"]+)"').firstMatch(tag)?.group(1);
      final target = RegExp(r'Target="([^"]+)"').firstMatch(tag)?.group(1);
      if (id != null && target != null && tag.contains('/image')) rels[id] = target;
    }
  }

  final paras = <(String, List<String>)>[];
  for (final p in RegExp(r'<w:p[ >].*?</w:p>', dotAll: true).allMatches(xml)) {
    final body = p.group(0)!;
    final text = RegExp(r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>').allMatches(body)
        .map((t) => _xmlText(t.group(1)!)).join().replaceAll(RegExp(r'\s+'), ' ').trim();
    final ids = RegExp(r'(?:r:embed|r:id)="([^"]+)"').allMatches(body)
        .map((m) => m.group(1)!).where(rels.containsKey).toList();
    paras.add((text, ids));
  }

  final photos = <BulkPhoto>[];
  final skipped = <String>[];
  final seen = <String>{};
  for (var i = 0; i < paras.length; i++) {
    final (text, ids) = paras[i];
    if (ids.isEmpty) continue;
    var caption = text;
    if (caption.isEmpty && i + 1 < paras.length && paras[i + 1].$2.isEmpty) caption = paras[i + 1].$1;
    if (caption.isEmpty && i > 0 && paras[i - 1].$2.isEmpty) caption = paras[i - 1].$1;
    for (final id in ids) {
      final target = rels[id]!;
      if (!seen.add(target)) continue;
      final path = target.startsWith('/') ? target.substring(1) : 'word/$target';
      final f = zip.findFile(path);
      final name = target.split('/').last;
      final ext = name.split('.').last.toLowerCase();
      if (f == null) continue;
      if (!_readable.contains(ext)) {
        skipped.add(name);
        continue;
      }
      photos.add(BulkPhoto(name, Uint8List.fromList(f.content as List<int>), caption: caption));
    }
  }
  return DocxPhotos(photos, skipped);
}
