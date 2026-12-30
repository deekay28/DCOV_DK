import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/bulk_photos.dart';
import '../services/component_photo_check.dart';
import '../services/ocr_service.dart';
import '../services/pdf_reports.dart';
import '../services/visual_match.dart';
import '../theme/dcov_theme.dart';
import '../widgets/report_meta_dialog.dart';
import 'component_check_screen.dart';
import 'receive_photos_screen.dart';
import '../widgets/photo_source.dart' show isWindowsDesktop;

class BulkItem {
  final BulkPhoto photo;
  final String text;
  final Float32List? embedding;
  final List<LookAlike> lookAlikes;
  final ComponentAnalysis analysis;
  const BulkItem(this.photo, this.text, this.embedding, this.lookAlikes, this.analysis);
}

/// Checks many component photos at once: chosen from the gallery or taken out
/// of a Word file (with the text written next to each picture).
class BulkCheckScreen extends StatefulWidget {
  final AppState app;
  /// Photos to check straight away (e.g. handed over by another screen).
  final List<BulkPhoto>? initial;
  final String initialSource;
  const BulkCheckScreen({super.key, required this.app, this.initial, this.initialSource = ''});
  @override
  State<BulkCheckScreen> createState() => _BulkCheckScreenState();
}

class _BulkCheckScreenState extends State<BulkCheckScreen> {
  final List<BulkItem> _items = [];
  String _source = '';
  int _done = 0, _total = 0;
  bool _running = false, _cancel = false, _saved = false;
  List<String> _skipped = const [];
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    final first = widget.initial;
    if (first != null && first.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _run(first, widget.initialSource, const []));
    }
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _fromGallery() async {
    final files = await ImagePicker().pickMultiImage();
    if (files.isEmpty) return;
    final photos = <BulkPhoto>[
      for (final f in files) BulkPhoto(f.name, await f.readAsBytes(), path: f.path),
    ];
    if (!mounted) return;
    await _run(photos, '${photos.length} ${context.tr('photos from the gallery')}', const []);
  }

  Future<void> _fromPhone() async {
    final files = await Navigator.push<List<File>>(context,
        MaterialPageRoute(builder: (_) => const ReceivePhotosScreen(returnMany: true)));
    if (files == null || files.isEmpty) return;
    final photos = <BulkPhoto>[
      for (final f in files) BulkPhoto(f.uri.pathSegments.last, await f.readAsBytes(), path: f.path),
    ];
    if (!mounted) return;
    await _run(photos, '${photos.length} ${context.tr('photos received from phone')}', const []);
  }

  Future<void> _fromWord() async {
    final r = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: const ['docx'], withData: true);
    final f = r?.files.single;
    if (f?.bytes == null) return;
    try {
      final d = extractDocxPhotos(f!.bytes!);
      if (d.photos.isEmpty) {
        if (mounted) _snack(context.tr('No pictures found in this Word file.'));
        return;
      }
      await _run(d.photos, f.name, d.skipped);
    } on FormatException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _run(List<BulkPhoto> photos, String source, List<String> skipped) async {
    setState(() {
      _items.clear();
      _source = source;
      _skipped = skipped;
      _done = 0;
      _total = photos.length;
      _running = true;
      _cancel = false;
      _saved = false;
    });
    final app = widget.app;
    Directory? tmp;
    try {
      tmp = OnDeviceOcr.supported ? await getTemporaryDirectory() : null;
    } catch (_) {/* no OCR: captions only */}
    for (var i = 0; i < photos.length && !_cancel; i++) {
      final p = photos[i];
      var text = '';
      if (tmp != null) {
        var path = p.path;
        if (path.isEmpty) {
          final f = File('${tmp.path}/bulk_$i.${p.name.split('.').last}');
          await f.writeAsBytes(p.bytes, flush: true);
          path = f.path;
        }
        try {
          text = (await OnDeviceOcr.read(path)).lines.join('\n');
        } catch (_) {/* unreadable photo: captions only */}
      }
      if (p.caption.isNotEmpty) text = text.isEmpty ? p.caption : '$text\n${p.caption}';
      final e = await app.embedder.embed(p.bytes);
      final looks = e == null ? <LookAlike>[] : await app.lookAlikesFor(e);
      final a = app.analyseComponentText(text, lookAlikes: looks);
      if (!mounted) return;
      setState(() {
        _items.add(BulkItem(p, text, e, looks, a));
        _done = i + 1;
      });
    }
    if (mounted) setState(() => _running = false);
  }

  Future<void> _saveAll() async {
    for (final it in _items) {
      await widget.app.recordComponentCheck(it.analysis, photo: it.photo.bytes);
    }
    if (!mounted) return;
    setState(() => _saved = true);
    _snack('${_items.length} ${context.tr('checks saved to History.')}');
  }

  Future<void> _pdf() async {
    final meta = await askReportMeta(context, widget.app, subjectLabel: 'Drone / batch', subject: _source);
    if (meta == null) return;
    final rows = <BulkReportRow>[];
    for (final it in _items) {
      final a = it.analysis;
      final key = a.findings.where((f) => f.level == 'red').followedBy(
          a.findings.where((f) => f.level == 'amber')).firstOrNull;
      rows.add(BulkReportRow(
        thumb: await thumbnailJpeg(it.photo.bytes, maxSide: 200),
        source: '${it.photo.name}${it.photo.caption.isEmpty ? '' : ' - "${it.photo.caption}"'}',
        item: a.label, type: a.type?.name ?? '-', banner: a.verdict.banner,
        headline: a.verdict.headline,
        finding: key == null ? a.verdict.detail : '${key.title}. ${key.detail}'));
    }
    await sharePdf(await buildBulkPdf(rows, meta, logoVariant: widget.app.appIcon), 'Bulk_component_check');
  }

  bool _keep(BulkItem it) => switch (_filter) {
        'chinese' => it.analysis.verdict.result == 'chinese',
        'doubtful' => it.analysis.verdict.result == 'doubtful',
        'nolink' => it.analysis.verdict.result == 'no_link',
        _ => true,
      };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final red = _items.where((i) => i.analysis.verdict.result == 'chinese').length;
    final doubt = _items.where((i) => i.analysis.verdict.result == 'doubtful').length;
    final none = _items.length - red - doubt;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Bulk photo check'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(context.tr('Check many parts at once: choose photos from the gallery, or open a Word '
            'file (.docx) with pictures of the parts. Text written next to each picture in the '
            'document is used too (for example "Remote controller, make XYZ").'),
            style: TextStyle(fontSize: 12.5, color: t.ink2)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: _running ? null : _fromGallery,
              icon: const Icon(Icons.photo_library_rounded), label: Text(context.tr('CHOOSE PHOTOS')))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: _running ? null : _fromWord,
              icon: const Icon(Icons.description_rounded), label: Text(context.tr('WORD FILE')))),
        ]),
        if (isWindowsDesktop) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _running ? null : _fromPhone,
              icon: const Icon(Icons.phone_android_rounded),
              label: Text(context.tr('FROM A PHONE OVER WI-FI'))),
        ],
        if (_total > 0) ...[
          const SizedBox(height: 16),
          Text(_source, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: _total == 0 ? 0 : _done / _total),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('${context.tr('Checked')} $_done / $_total',
                style: TextStyle(fontSize: 12.5, color: t.ink2))),
            if (_running)
              TextButton(onPressed: () => setState(() => _cancel = true), child: Text(context.tr('STOP'))),
          ]),
          if (_skipped.isNotEmpty)
            Text('${_skipped.length} ${context.tr('drawing(s) in the file could not be read (EMF/WMF).')}',
                style: TextStyle(fontSize: 12, color: t.ink2)),
          const SizedBox(height: 10),
          Row(children: [
            for (final (label, n, banner) in [
              ('Chinese', red, 'RED'), ('Doubtful', doubt, 'YELLOW'), ('No link found', none, 'GREY'),
            ]) Expanded(child: Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: DcovColors.bgForBanner(banner, b),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: DcovColors.forBanner(banner, b).withValues(alpha: 0.6))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$n', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800,
                    color: DcovColors.forBanner(banner, b))),
                Text(context.tr(label), style: const TextStyle(fontSize: 12)),
              ]))),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final (id, label) in const [
              ('all', 'All'), ('chinese', 'Chinese'), ('doubtful', 'Doubtful'), ('nolink', 'No link found'),
            ])
              ChoiceChip(label: Text(context.tr(label)), selected: _filter == id,
                  onSelected: (_) => setState(() => _filter = id)),
          ]),
          const SizedBox(height: 6),
          for (final it in _items.where(_keep)) _BulkTile(app: widget.app, item: it),
          if (!_running && _items.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: FilledButton.icon(onPressed: _saved ? null : _saveAll,
                  icon: Icon(_saved ? Icons.check_rounded : Icons.save_rounded),
                  label: Text(context.tr(_saved ? 'SAVED' : 'SAVE ALL')))),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(onPressed: _pdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded), label: Text(context.tr('PDF REPORT')))),
            ]),
          ],
        ],
      ]),
    );
  }
}

class _BulkTile extends StatelessWidget {
  final AppState app;
  final BulkItem item;
  const _BulkTile({required this.app, required this.item});

  @override
  Widget build(BuildContext context) {
    final a = item.analysis;
    final b = Theme.of(context).brightness;
    final c = DcovColors.forBanner(a.verdict.result == 'chinese' ? 'RED'
        : a.verdict.result == 'doubtful' ? 'YELLOW' : 'GREY', b);
    final look = a.lookAlikes.isEmpty ? null : a.lookAlikes.first;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ComponentCheckScreen(
            app: app, photo: item.photo.bytes, photoPath: item.photo.path, readText: item.text,
            embedding: item.embedding))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 64, height: 64,
                child: Image.memory(item.photo.bytes, fit: BoxFit.cover, cacheWidth: 160,
                    errorBuilder: (c, e, s) => const Icon(Icons.broken_image_rounded)))),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr(a.verdict.headline),
                  style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12.5)),
              const SizedBox(height: 2),
              Text(a.label == a.type?.name || a.type == null ? a.label : '${a.label} · ${a.type!.name}',
                  style: const TextStyle(fontWeight: FontWeight.w600), maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              if (look != null)
                Text('${context.tr('Looks like')} ${look.name} (${look.percent}%)',
                    style: TextStyle(fontSize: 12, color: c)),
              Text(item.photo.caption.isEmpty ? item.photo.name : '"${item.photo.caption}"',
                  style: TextStyle(fontSize: 11.5, color: context.tokens.ink2), maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ])),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }
}
