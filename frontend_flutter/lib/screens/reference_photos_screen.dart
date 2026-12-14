import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/pdf_reports.dart';
import '../services/visual_match.dart';
import '../theme/dcov_theme.dart';
import 'brands_watchlist_screen.dart';

/// Photos of known (mostly Chinese) models. Every component photo is compared
/// with them on the phone; a close match flags the item as a look-alike.
class ReferencePhotosScreen extends StatefulWidget {
  final AppState app;
  const ReferencePhotosScreen({super.key, required this.app});
  @override
  State<ReferencePhotosScreen> createState() => _ReferencePhotosScreenState();
}

class _ReferencePhotosScreenState extends State<ReferencePhotosScreen> {
  ReferenceLibrary? _lib;
  bool _busy = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    widget.app.references().then((l) {
      if (mounted) setState(() => _lib = l);
    });
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _addPhotos() async {
    final files = await ImagePicker().pickMultiImage();
    if (files.isEmpty || !mounted) return;
    final who = await askModel(context, widget.app,
        title: '${files.length} ${context.tr('photo(s) of which model?')}');
    if (who == null || !mounted) return;
    setState(() => _busy = true);
    var ok = 0;
    for (var i = 0; i < files.length; i++) {
      setState(() => _progress = '${i + 1} / ${files.length}');
      final r = await widget.app.addReference(await files[i].readAsBytes(),
          brand: who.$1, model: who.$2, note: who.$3);
      if (r != null) ok++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = '';
    });
    _snack(ok == files.length
        ? '$ok ${context.tr('reference photo(s) added.')}'
        : '$ok / ${files.length} ${context.tr('added.')} ${widget.app.embedder.error}');
  }

  Future<void> _export() async {
    final lib = _lib;
    if (lib == null || lib.items.isEmpty) return;
    await shareBytes(await lib.exportPack(), 'TK_reference_photos', 'zip', 'application/zip');
  }

  Future<void> _import() async {
    if (!await ensureWatchlistRights(context, widget.app, why: 'Imported reference photos decide '
        'which parts are flagged as look-alikes. Sign in as an administrator or database manager '
        '(an offline account on this phone works).') || !mounted) {
      return;
    }
    final r = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: const ['zip'], withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null || _lib == null) return;
    try {
      final n = await _lib!.importPack(bytes);
      if (!mounted) return;
      setState(() {});
      _snack('$n ${context.tr('new reference photo(s) added.')}');
    } catch (e) {
      _snack('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lib = _lib;
    final t = context.tokens;
    final groups = <String, List<ReferencePhoto>>{};
    for (final r in lib?.items ?? const <ReferencePhoto>[]) {
      (groups[r.name] ??= []).add(r);
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Reference photos')), actions: [
        PopupMenuButton<String>(
          onSelected: (v) => v == 'export' ? _export() : _import(),
          itemBuilder: (c) => [
            PopupMenuItem(value: 'export', child: Text(c.tr('Share pack to other phones'))),
            PopupMenuItem(value: 'import', child: Text(c.tr('Import a pack (.zip)'))),
          ]),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _addPhotos,
        icon: _busy ? const SizedBox(width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.add_photo_alternate_rounded),
        label: Text(_busy ? _progress : context.tr('ADD PHOTOS OF A MODEL'))),
      body: lib == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
              Text(context.tr('Add photos of Chinese models (from the maker\'s website, an image '
                  'search or a part you have identified). Every component photo is compared with '
                  'these on the phone. Use the same side as you will photograph - front, back, '
                  'label - as a different side does not match.'),
                  style: TextStyle(fontSize: 12.5, color: t.ink2)),
              if (!widget.app.embedder.available) ...[
                const SizedBox(height: 8),
                Text(widget.app.embedder.error,
                    style: TextStyle(color: DcovColors.forBanner('RED', Theme.of(context).brightness))),
              ],
              const SizedBox(height: 10),
              if (groups.isEmpty)
                Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(
                    context.tr('No reference photos yet.'), style: TextStyle(color: t.ink2)))),
              for (final e in groups.entries)
                Card(child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.key, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    Text(e.value.first.company.isNotEmpty ? e.value.first.company : e.value.first.country,
                        style: TextStyle(fontSize: 12, color: t.ink2)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final r in e.value)
                        GestureDetector(
                          onLongPress: () async {
                            final del = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                              title: Text(c.tr('Delete this reference photo?')),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
                                FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('DELETE'))),
                              ]));
                            if (del == true) {
                              await widget.app.removeReference(r.id);
                              if (mounted) setState(() {});
                            }
                          },
                          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(
                            width: 76, height: 76,
                            child: lib.thumb(r.id).existsSync()
                                ? Image.file(lib.thumb(r.id), fit: BoxFit.cover)
                                : Container(color: t.panel2, child: const Icon(Icons.image_rounded))))),
                    ]),
                  ]),
                )),
              if (groups.isNotEmpty)
                Text(context.tr('Long-press a photo to delete it.'),
                    style: TextStyle(fontSize: 11.5, color: t.ink2)),
            ]),
    );
  }
}

/// Asks which brand and model some photos show. Returns (brand, model, note).
Future<(String, String, String)?> askModel(BuildContext context, AppState app,
    {required String title}) async {
  var brand = '';
  final model = TextEditingController();
  final note = TextEditingController();
  final names = [for (final b in app.componentKb.brands.where((b) => !b.nonChinese)) b.name];
  return showDialog<(String, String, String)>(context: context, builder: (c) => AlertDialog(
    title: Text(title),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Autocomplete<String>(
        optionsBuilder: (v) => names.where((n) => n.toLowerCase().contains(v.text.toLowerCase())).take(10),
        onSelected: (v) => brand = v,
        fieldViewBuilder: (context, ctl, focus, submit) {
          ctl.addListener(() => brand = ctl.text);
          return TextField(controller: ctl, focusNode: focus,
              decoration: InputDecoration(labelText: c.tr('Brand *'), hintText: 'e.g. Skydroid'));
        }),
      const SizedBox(height: 8),
      TextField(controller: model, decoration: InputDecoration(labelText: c.tr('Model'), hintText: 'e.g. H12')),
      const SizedBox(height: 8),
      TextField(controller: note, decoration: InputDecoration(labelText: c.tr('Source (optional)'),
          hintText: 'e.g. maker website, front side')),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(c.tr('CANCEL'))),
      FilledButton(onPressed: () {
        if (brand.trim().length < 2) return;
        Navigator.pop(c, (brand.trim(), model.text.trim(), note.text.trim()));
      }, child: Text(c.tr('ADD'))),
    ],
  ));
}
