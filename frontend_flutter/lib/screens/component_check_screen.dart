import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../services/pdf_reports.dart';
import '../services/visual_match.dart';
import '../theme/dcov_theme.dart';
import '../widgets/component_result.dart';
import '../widgets/step_ui.dart';
import '../widgets/report_meta_dialog.dart';
import 'brands_watchlist_screen.dart';
import 'capture_screen.dart';
import 'lens_search_screen.dart';
import 'reference_photos_screen.dart';

/// Opens the photo check: up to three photos of the part (front, back,
/// label), read and checked on the phone.
Future<void> startComponentPhotoCheck(BuildContext context, AppState app) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CaptureScreen(app: app)));

class ComponentCheckScreen extends StatefulWidget {
  final AppState app;
  final Uint8List? photo;
  /// More views of the same part (back, label): also compared with the
  /// reference photos.
  final List<Uint8List> extraPhotos;
  final String photoPath;
  final String readText;
  /// Photo fingerprint when already worked out (bulk check).
  final Float32List? embedding;
  /// An image-search result to start with (tests and previews).
  @visibleForTesting
  final LensOutcome? initialLens;
  /// Photo matches to start with instead of comparing (tests and previews).
  @visibleForTesting
  final List<LookAlike>? initialMatches;
  const ComponentCheckScreen({super.key, required this.app, this.photo, this.photoPath = '',
      this.extraPhotos = const [], this.initialMatches,
      this.readText = '', this.embedding, this.initialLens});

  @override
  State<ComponentCheckScreen> createState() => _ComponentCheckScreenState();
}

class _ComponentCheckScreenState extends State<ComponentCheckScreen> {
  late final _text = TextEditingController(text: widget.readText);
  final _imageNote = TextEditingController();
  String? _typeId;
  ImageSearchFinding _imageFinding = ImageSearchFinding.none;
  late ComponentAnalysis _a;
  ComponentWebResult? _web;
  bool _webBusy = false;
  String? _webError;
  bool _saved = false;

  // In-app image search (Google Lens) and the words for the web search.
  LensOutcome? _lens;
  bool _photoLeaveOk = false;
  final _query = TextEditingController();
  bool _queryEdited = false;

  // Look-alike check.
  Float32List? _embedding;
  List<LookAlike> _auto = const [];
  LookAlike? _confirmed;
  bool _matchBusy = false;
  String _matchNote = '';
  ReferenceLibrary? _lib;
  BuiltinReferences? _pack;
  bool _allEvidence = false;
  final _similar = TextEditingController();
  bool _saveAsReference = true;

  @override
  void initState() {
    super.initState();
    _lens = widget.initialLens;
    _analyse();
    _typeId = _a.typeGuessed ? _a.type?.id : null;
    if (widget.initialMatches != null) {
      _auto = widget.initialMatches!;
      BuiltinReferences.load().then((p) {
        if (mounted) setState(() => _pack = p);
      });
      _analyse();
    } else if (widget.photo != null) {
      _runMatch();
    }
  }

  Future<void> _runMatch() async {
    setState(() => _matchBusy = true);
    final app = widget.app;
    Float32List? e;
    ReferenceLibrary? lib;
    var found = <LookAlike>[];
    try {
      e = widget.embedding ?? await app.embedder.embed(widget.photo!);
      lib = await app.references();
      _pack = await BuiltinReferences.load();
      if (e != null) found = await app.lookAlikesFor(e);
      // Other views: keep the best score per model over all photos.
      for (final p in widget.extraPhotos) {
        final ex = await app.embedder.embed(p);
        if (ex == null) continue;
        for (final l in await app.lookAlikesFor(ex)) {
          final i = found.indexWhere((x) => x.name.toLowerCase() == l.name.toLowerCase());
          if (i < 0) {
            found.add(l);
          } else if (found[i].score < l.score) {
            found[i] = l;
          }
        }
      }
      found.sort((a, b) => b.score.compareTo(a.score));
    } catch (err) {
      app.embedder.error = 'Photo comparison failed: $err';
    }
    if (!mounted) return;
    setState(() {
      _embedding = e;
      _lib = lib;
      _auto = found;
      _matchBusy = false;
      _matchNote = e == null
          ? (app.embedder.error.isEmpty ? 'This photo could not be compared.' : app.embedder.error)
          : found.isEmpty
              ? 'No close match among ${(lib?.items.length ?? 0) + (_pack?.items.length ?? 0)} reference '
                  'photos (${_pack?.products ?? 0} Chinese products built in, ${lib?.items.length ?? 0} '
                  'added by your unit). A different side of the same product does not match - add '
                  'reference photos of each side.'
              : '';
      _analyse();
    });
  }

  /// "Brand Model" typed or picked -> confirmed look-alike.
  Future<void> _markSameDesign() async {
    final raw = _similar.text.trim();
    if (raw.isEmpty) return;
    final kb = widget.app.componentKb;
    ComponentBrand? brand;
    var model = '';
    for (final (b, m) in kb.modelChoices()) {
      if (_choiceLabel(b, m).toLowerCase() == raw.toLowerCase()) {
        brand = b;
        model = m;
      }
    }
    if (brand == null) {
      final hits = kb.brandsIn(raw, null);
      if (hits.isNotEmpty) {
        brand = hits.first.$1;
        model = hits.first.$3.isNotEmpty ? hits.first.$3
            : raw.replaceFirst(RegExp(RegExp.escape(hits.first.$2), caseSensitive: false), '').trim();
      }
    }
    if (brand == null) {
      // Not on the watchlist: add it first, so later checks know it too.
      final parts = raw.split(RegExp(r'\s+'));
      await editBrand(context, widget.app, presetName: parts.first,
          presetModel: parts.length > 1 ? parts.sublist(1).join(' ') : '');
      if (!mounted) return;
      final hits = kb.brandsIn(raw, null);
      if (hits.isEmpty) return;
      brand = hits.first.$1;
      model = hits.first.$3;
    }
    final b = brand;
    setState(() {
      _confirmed = LookAlike(brand: b.name, model: model, company: b.company,
          country: b.country, origin: b.origin, confirmed: true);
      _analyse();
    });
    if (_saveAsReference && widget.photo != null) {
      final r = await widget.app.addReference(widget.photo!, embedding: _embedding,
          brand: b.name, model: model, typeId: _a.type?.id ?? '',
          note: 'Marked as the same design during a check');
      if (mounted && r != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
            '${context.tr('Saved as a reference photo of')} ${r.name}.')));
      }
    }
  }

  static String _choiceLabel(ComponentBrand b, String m) => m.isEmpty ? b.name : '${b.name} $m';

  @override
  void dispose() {
    _text.dispose();
    _imageNote.dispose();
    _similar.dispose();
    _query.dispose();
    super.dispose();
  }

  void _analyse() {
    final looks = [..._auto, if (_confirmed != null) _confirmed!];
    final lens = _lens?.reading;
    final lensFindings = lens == null || _confirmed != null && lens.chineseMatch != null &&
            _confirmed!.brand == lens.chineseMatch!.$1.name
        ? const <LabelFinding>[] : lens.findings();
    final a = widget.app.analyseComponentText(_text.text, typeId: _typeId,
        imageFinding: _imageFinding, imageNote: _imageNote.text.trim(), lookAlikes: looks,
        extra: lensFindings);
    _a = _web == null ? a : widget.app.analyseComponentText(_text.text, typeId: _typeId,
        imageFinding: _imageFinding, imageNote: _imageNote.text.trim(), lookAlikes: looks,
        extra: [...lensFindings, ..._web!.findings(specific: a.identified || lens?.top != null)]);
    if (!_queryEdited) _query.text = _suggestedQuery();
    _saved = false;
  }

  void _refresh() => setState(_analyse);

  /// Words for the web search: what the image search named, else what was
  /// read on the item.
  String _suggestedQuery() {
    final top = _lens?.reading.top;
    if (top != null) {
      final t = _a.type;
      return [_lens!.reading.topName, if (t != null && t.id != 'other') t.search].join(' ');
    }
    return _a.searchQuery;
  }

  Future<bool> _askPhotoLeaves() async {
    if (_photoLeaveOk) return true;
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      icon: const Icon(Icons.travel_explore_rounded),
      title: Text(c.tr('The photo will leave this phone')),
      content: Text(c.tr('Image search sends this photo to Google. Do not use it for photos that '
          'show classified equipment, markings, people or places. The word search sends no photo.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('CONTINUE'))),
      ],
    ));
    _photoLeaveOk = ok == true;
    return _photoLeaveOk;
  }

  /// One tap: the photo goes to Google Lens inside the app and the results
  /// are read for watchlist brands.
  Future<void> _lensSearch() async {
    final photo = widget.photo;
    if (photo == null || !await _askPhotoLeaves() || !mounted) return;
    if (!inAppImageSearchSupported) {
      await _open(ImageSearchLinks.googleLens);
      return;
    }
    final out = await Navigator.of(context).push<LensOutcome>(MaterialPageRoute(
        builder: (_) => LensSearchScreen(app: widget.app, photo: photo, typeId: _a.type?.id)));
    if (out == null || !mounted) return;
    setState(() {
      _lens = out;
      final m = out.reading.chineseMatch;
      if (m != null && _similar.text.trim().isEmpty) _similar.text = out.reading.topName;
      _queryEdited = false;
      _analyse();
    });
  }

  Future<void> _flagLensMatch() async {
    _similar.text = _lens!.reading.topName;
    await _markSameDesign();
  }

  Future<void> _pasteNote() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = d?.text?.trim() ?? '';
    if (txt.isEmpty) return;
    _imageNote.text = txt.length > 500 ? txt.substring(0, 500) : txt;
    _refresh();
  }

  Future<void> _open(Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open $uri')));
    }
  }

  Future<void> _searchWeb() async {
    setState(() {
      _webBusy = true;
      _webError = null;
    });
    try {
      final r = await searchComponentOnline(widget.app.freeLookup, widget.app.componentKb, _a,
          query: _query.text);
      if (!mounted) return;
      setState(() {
        _web = r;
        _webBusy = false;
        _analyse();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _webBusy = false;
        _webError = e.toString();
      });
    }
  }

  /// Fallback: hand the photo to the Google app (Lens) or another app.
  Future<void> _shareToGoogleApp() async {
    if (!await _askPhotoLeaves()) return;
    await _sharePhoto();
  }

  Future<void> _sharePhoto() async {
    final bytes = widget.photo;
    if (bytes == null) return;
    XFile f;
    if (kIsWeb) {
      f = XFile.fromData(bytes, name: 'component.jpg', mimeType: 'image/jpeg');
    } else if (widget.photoPath.isNotEmpty && File(widget.photoPath).existsSync()) {
      f = XFile(widget.photoPath, mimeType: 'image/jpeg');
    } else {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/component_photo.jpg');
      await file.writeAsBytes(bytes, flush: true);
      f = XFile(file.path, mimeType: 'image/jpeg');
    }
    await SharePlus.instance.share(ShareParams(files: [f],
        text: 'Choose "Search with Google Lens" (Google app).'));
  }

  Future<void> _save() async {
    await widget.app.recordComponentCheck(_a, photo: widget.photo);
    if (!mounted) return;
    setState(() => _saved = true);
    final insp = widget.app.activeInspectionId != null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(insp
        ? 'Saved to History and the active inspection.' : 'Saved to History.'))));
  }

  Future<void> _pdf() async {
    final meta = await askReportMeta(context, widget.app,
        subjectLabel: 'Drone / item ID', subject: _a.label);
    if (meta == null) return;
    final a = _a;
    final report = TableReport(
      title: 'Component photo check',
      verdict: (a.verdict.banner, a.verdict.headline, a.verdict.detail),
      photo: widget.photo,
      details: [
        ('Item', a.label),
        ('Part type', a.type?.name ?? '-'),
        ('China risk (type)', a.type == null ? '-' : '${a.type!.riskLabel} - ${a.type!.riskNote}'),
        ('Brands read', a.brands.map((b) => '${b.$1.name}${b.$3.isEmpty ? '' : ' ${b.$3}'} (${b.$1.who})').join('; ')),
        ('Model / serial', [...a.models, ...a.serials.map((s) => 'S/N $s')].join(', ')),
        ('Text read', a.text.replaceAll('\n', ' | ')),
        if (_imageFinding != ImageSearchFinding.none)
          ('Image search', '${_findingLabel(_imageFinding)}'
              '${_imageNote.text.trim().isEmpty ? '' : ' - ${_imageNote.text.trim()}'}'),
        if (_lens != null && _lens!.reading.top != null)
          ('Image search (Google Lens)', '${_lens!.reading.topName} - ${_lens!.reading.top!.$1.who}, '
              'named in ${_lens!.reading.top!.$3} results'),
        if (_web != null) ('Web search', '"${_web!.query}" - ${_web!.hits.length} results'),
      ],
      tables: [
        ReportTable('Findings', ['Level', 'Finding', 'Detail'], [
          for (final f in a.findings)
            [f.level == 'red' ? 'CHINESE' : f.level == 'amber' ? 'DOUBT' : 'INFO', f.title, f.detail],
        ], resultColumn: -1),
        if (a.type != null)
          ReportTable('Still to check on this part', ['Check'], [
            for (final l in a.type!.lookFor) [l],
          ], resultColumn: -1),
      ],
      summary: const ['A whole module is built from many parts: this check is never a clearance. '
          'Confirm origin with the supplier\'s certificate of origin and an inspection of the parts inside.'],
    );
    await sharePdf(await buildTablePdf(report, meta, logoVariant: widget.app.appIcon),
        'Component_check');
  }

  String _findingLabel(ImageSearchFinding f) => switch (f) {
        ImageSearchFinding.chinese => 'Listed as Chinese',
        ImageSearchFinding.nonChinese => 'Listed as non-Chinese',
        ImageSearchFinding.unclear => 'Could not tell',
        ImageSearchFinding.none => 'Not done',
      };

  /// Top card: image search inside the app, its reading, and the fallback
  /// (Google app + what it showed).
  Widget _identifyCard(BuildContext context) {
    final t = context.tokens;
    final br = Theme.of(context).brightness;
    final red = DcovColors.forBanner('RED', br);
    final r = _lens?.reading;
    final top = r?.top;
    final cnTop = top != null && !top.$1.nonChinese;
    final flagged = _confirmed != null && top != null && _confirmed!.brand == top.$1.name;
    return Card(child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.center_focus_strong_rounded, color: t.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(context.tr('Identify it by image search'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
        ]),
        const SizedBox(height: 4),
        Text(context.tr('Google Lens finds the same-looking product online; the app reads the '
            'results and names any Chinese brand or model on the watchlist.'),
            style: TextStyle(fontSize: 12, color: t.ink2)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _lensSearch,
          icon: const Icon(Icons.image_search_rounded),
          label: Text(context.tr(_lens == null ? 'IMAGE SEARCH (GOOGLE LENS)' : 'SEARCH AGAIN')))),
        if (r != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: top == null ? t.panel2 : DcovColors.bgForBanner(cnTop ? 'RED' : 'GREEN', br),
                borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(top == null ? context.tr('No watchlist brand in the image-search results')
                  : '${context.tr(cnTop ? 'Looks like Chinese' : 'Looks like')} ${r.topName}',
                  style: TextStyle(fontWeight: FontWeight.w800,
                      color: top == null ? t.ink : DcovColors.forBanner(cnTop ? 'RED' : 'GREEN', br))),
              if (top != null) ...[
                const SizedBox(height: 2),
                Text('${top.$1.who} \u00b7 ${context.tr('named in')} ${top.$3} '
                    '${context.tr(top.$3 == 1 ? 'result' : 'results')}',
                    style: TextStyle(fontSize: 12, color: t.ink2)),
                for (final e in r.evidence.take(3))
                  Padding(padding: const EdgeInsets.only(top: 4),
                      child: Text('\u201c$e\u201d', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic))),
              ],
              if (r.brands.length > 1) ...[
                const SizedBox(height: 6),
                Text('${context.tr('Also named')}: ${r.brands.skip(1).take(4).map((b) => '${b.$1.name} (${b.$3})').join(', ')}',
                    style: TextStyle(fontSize: 12, color: t.ink2)),
              ],
              if (r.chineseShops > 0)
                Text('${r.chineseShops} ${context.tr('Chinese marketplace results')}',
                    style: TextStyle(fontSize: 12, color: t.ink2)),
              if (top == null)
                Text(context.tr('Look at the results yourself and type the brand you saw under '
                    '"Same design as a Chinese model".'), style: TextStyle(fontSize: 12, color: t.ink2)),
              if (cnTop && !flagged) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: red),
                  onPressed: _flagLensMatch,
                  icon: const Icon(Icons.flag_rounded),
                  label: Text('${context.tr('FLAG AS')} ${r.topName}')),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 6),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: _imageFinding != ImageSearchFinding.none,
            title: Text(context.tr('Used the Google app instead?'),
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
            children: [
              Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
                onPressed: _shareToGoogleApp,
                icon: const Icon(Icons.share_rounded),
                label: Text(context.tr('OPEN IN THE GOOGLE APP')))),
              const SizedBox(height: 8),
              TextField(
                controller: _imageNote, minLines: 1, maxLines: 4,
                decoration: InputDecoration(isDense: true,
                    labelText: context.tr('Paste or type what Google Lens showed'),
                    hintText: 'e.g. Hobbywing X6 Plus 2480 folding propeller',
                    suffixIcon: IconButton(tooltip: context.tr('Paste'),
                        icon: const Icon(Icons.content_paste_rounded), onPressed: _pasteNote)),
                onChanged: (_) => _refresh(),
              ),
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final f in const [ImageSearchFinding.chinese, ImageSearchFinding.nonChinese,
                    ImageSearchFinding.unclear])
                  ChoiceChip(
                    label: Text(context.tr(_findingLabel(f))),
                    selected: _imageFinding == f,
                    onSelected: (s) {
                      _imageFinding = s ? f : ImageSearchFinding.none;
                      _refresh();
                    }),
              ])),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ]),
    ));
  }

  /// Closest Chinese model for the side-by-side: inspector's choice, else
  /// the best photo match.
  LookAlike? get _closest {
    if (_confirmed != null && _confirmed!.chineseLink) return _confirmed;
    for (final l in _auto) {
      if (l.chineseLink && l.score >= LookAlike.similar) return l;
    }
    return null;
  }

  Widget? _refImage(LookAlike l) {
    if (l.builtIn) {
      final b = _pack?.thumbs[l.refId];
      return b == null ? null : Image.memory(b, fit: BoxFit.contain);
    }
    final lib = _lib;
    if (lib != null && l.refId.isNotEmpty && lib.thumb(l.refId).existsSync()) {
      return Image.file(lib.thumb(l.refId), fit: BoxFit.cover);
    }
    return null;
  }

  Widget _sectionCard(BuildContext context, {required IconData icon, required String title,
      String? subtitle, required List<Widget> children, bool open = false}) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: open,
            leading: Icon(icon, color: t.accent),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            subtitle: subtitle == null ? null
                : Text(subtitle, style: TextStyle(fontSize: 12, color: t.ink2)),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final kb = widget.app.componentKb;
    final a = _a;
    final types = kb.types;
    final closest = _closest;
    final graded = [
      ...a.findings.where((f) => f.grade == 'proof'),
      ...a.findings.where((f) => f.grade == 'strong'),
      ...a.findings.where((f) => f.grade == 'doubt'),
      ...a.findings.where((f) => f.grade == 'info'),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.photo != null ? 'Result' : 'Component check')),
          actions: [if (widget.photo != null) stepLabel(context, 3)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
        if (widget.photo != null) ...[const StepBar(step: 3), const SizedBox(height: 14)],
        VerdictHero(verdict: a.verdict, signals: {
          for (final f in a.findings) if (f.grade == 'strong' || f.grade == 'proof') f.family}.length),
        if (widget.photo != null) ...[
          const SizedBox(height: 20),
          PhotoComparison(
            photo: widget.photo!, extra: widget.extraPhotos.length,
            match: closest, refImage: closest == null ? null : _refImage(closest),
            busy: _matchBusy),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: Text(context.tr('Evidence'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
          if (graded.length > 3)
            TextButton(onPressed: () => setState(() => _allEvidence = !_allEvidence),
                child: Text(_allEvidence ? context.tr('Show less')
                    : '${context.tr('Show all')} ${graded.length}')),
        ]),
        const SizedBox(height: 4),
        if (graded.isEmpty)
          Text(context.tr('Nothing on the label points to a maker or a country.'),
              style: TextStyle(color: t.ink2))
        else
          EvidenceCard((_allEvidence ? graded : graded.take(3)).toList()),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(flex: 5, child: OutlineAction(label: context.tr('Report'),
              icon: Icons.picture_as_pdf_rounded, onPressed: _pdf)),
          const SizedBox(width: 12),
          Expanded(flex: 7, child: GradientButton(
            onPressed: _saved ? null : _save,
            icon: _saved ? Icons.check_rounded : Icons.save_rounded,
            label: context.tr(_saved ? 'Saved'
                : widget.app.activeInspectionId != null ? 'Save to inspection' : 'Save to history'))),
        ]),
        const SizedBox(height: 16),
        Text(context.tr('Make the check stronger'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (widget.photo != null) _identifyCard(context),

        _sectionCard(context, icon: Icons.text_snippet_rounded,
          title: context.tr('Part type and text read'),
          subtitle: '${a.type?.name ?? context.tr('Not known')} · '
              '${a.text.trim().isEmpty ? context.tr('no text read') : '${a.text.trim().split('\n').length} ${context.tr('lines read')}'}',
          open: a.text.trim().isEmpty && widget.photo == null,
          children: [
          DropdownButtonFormField<String>(
            initialValue: _typeId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('Part type'),
              helperText: a.typeGuessed && _typeId == null
                  ? '${context.tr('Recognised from the label')}: ${a.type?.name ?? ''}' : null),
            items: [
              for (final ty in types) DropdownMenuItem(value: ty.id, child: Text(ty.name)),
            ],
            onChanged: (v) {
              _typeId = v;
              _refresh();
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _text, minLines: 3, maxLines: 8,
            style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 13),
            decoration: InputDecoration(
              labelText: context.tr('Text on the part (brand, model, labels)'),
              helperText: context.tr('Read from the photo. Add anything you can see that was missed: '
                  'logo, model, FCC ID, "Made in ..." line.'),
              helperMaxLines: 3,
              suffixIcon: IconButton(icon: const Icon(Icons.refresh_rounded),
                  tooltip: context.tr('Check again'), onPressed: _refresh)),
            onSubmitted: (_) => _refresh(),
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(onPressed: _refresh,
                  icon: const Icon(Icons.fact_check_rounded), label: Text(context.tr('CHECK AGAIN')))),
        ]),

        _sectionCard(context, icon: Icons.compare_rounded,
          title: context.tr('Same design as a Chinese model?'),
          subtitle: _confirmed != null ? '${context.tr('Flagged as')} ${_confirmed!.name}'
              : _auto.isEmpty ? context.tr('No photo match') : '${_auto.length} ${context.tr('photo matches')}',
          children: [
          _LookAlikePanel(busy: _matchBusy, note: _matchNote, matches: _auto, lib: _lib, pack: _pack,
              onOpenLibrary: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => ReferencePhotosScreen(app: widget.app)))),
          const SizedBox(height: 12),
          Text(context.tr('Same design as a Chinese model? (from an image search or your own knowledge)'),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          if (_confirmed != null)
            InputChip(
              avatar: Icon(Icons.flag_rounded, color: DcovColors.forBanner('RED', Theme.of(context).brightness)),
              label: Text('${_confirmed!.name} \u00b7 ${_confirmed!.who}'),
              onDeleted: () => setState(() {
                _confirmed = null;
                _analyse();
              }))
          else ...[
            Autocomplete<String>(
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return const Iterable<String>.empty();
                return widget.app.componentKb.modelChoices()
                    .map((c) => _choiceLabel(c.$1, c.$2))
                    .where((l) => l.toLowerCase().contains(q)).take(12);
              },
              fieldViewBuilder: (context, ctl, focus, onSubmit) {
                ctl.addListener(() => _similar.text = ctl.text);
                return TextField(controller: ctl, focusNode: focus,
                    decoration: InputDecoration(isDense: true,
                        labelText: context.tr('Chinese brand and model'),
                        hintText: 'e.g. Skydroid H12, SIYI MK15'),
                    onSubmitted: (_) => onSubmit());
              },
              onSelected: (v) => _similar.text = v,
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero, dense: true,
              value: _saveAsReference && widget.photo != null,
              onChanged: widget.photo == null ? null : (v) => setState(() => _saveAsReference = v ?? false),
              title: Text(context.tr('Also save this photo as a reference photo of that model')),
              subtitle: Text(context.tr('Later photos that look like it are flagged automatically.'))),
            Align(alignment: Alignment.centerRight, child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: DcovColors.forBanner('RED', Theme.of(context).brightness)),
              onPressed: _markSameDesign,
              icon: const Icon(Icons.flag_rounded),
              label: Text(context.tr('MARK AS SAME DESIGN')))),
          ],
        ]),

        _sectionCard(context, icon: Icons.travel_explore_rounded,
          title: context.tr('Search the web by words'),
          subtitle: _web == null ? context.tr('Only words are sent, never the photo')
              : '${_web!.hits.length} ${context.tr('results for')} "${_web!.query}"',
          open: _web != null,
          children: [
          TextField(
            controller: _query,
            decoration: InputDecoration(isDense: true, labelText: context.tr('Search words'),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _queryEdited ? IconButton(
                    tooltip: context.tr('Suggested words'),
                    icon: const Icon(Icons.auto_fix_high_rounded),
                    onPressed: () => setState(() {
                      _queryEdited = false;
                      _query.text = _suggestedQuery();
                    })) : null),
            onChanged: (_) => _queryEdited = true,
            onSubmitted: (_) => _webBusy ? null : _searchWeb(),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _webBusy ? null : _searchWeb,
              icon: _webBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.travel_explore_rounded),
              label: Text(context.tr('SEARCH THE WEB'))),
            OutlinedButton.icon(onPressed: () => _open(ImageSearchLinks.googleImages(_query.text)),
                icon: const Icon(Icons.image_search_rounded), label: Text(context.tr('GOOGLE IMAGES'))),
            for (final f in a.fccIds)
              OutlinedButton.icon(onPressed: () => _open(ImageSearchLinks.fccSearch(f)),
                  icon: const Icon(Icons.verified_rounded), label: Text('FCC ID $f')),
          ]),
          if (_webError != null) ...[
            const SizedBox(height: 8),
            Text(_webError!, style: TextStyle(color: DcovColors.forBanner('RED', Theme.of(context).brightness))),
          ],
          if (_web != null) _WebResults(_web!, onOpen: _open),
        ]),

        if (a.type != null)
          _sectionCard(context, icon: Icons.menu_book_rounded,
            title: '${context.tr('Know this part')}: ${a.type!.name}',
            subtitle: '${context.tr('China risk')}: ${a.type!.riskLabel}',
            children: [_TypeCard(type: a.type!, makers: kb.makersOf(a.type!.id))]),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _LookAlikePanel extends StatelessWidget {
  final bool busy;
  final String note;
  final List<LookAlike> matches;
  final ReferenceLibrary? lib;
  final BuiltinReferences? pack;
  final VoidCallback onOpenLibrary;
  const _LookAlikePanel({required this.busy, required this.note, required this.matches,
      required this.lib, required this.onOpenLibrary, this.pack});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    if (busy) {
      return Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        Expanded(child: Text(context.tr('Comparing with reference photos...'))),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final m in matches)
        Card(child: ListTile(
          leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 52, height: 52,
              child: m.builtIn && pack?.thumbs[m.refId] != null
                  ? Image.memory(pack!.thumbs[m.refId]!, fit: BoxFit.contain)
                  : lib != null && lib!.thumb(m.refId).existsSync()
                      ? Image.file(lib!.thumb(m.refId), fit: BoxFit.cover)
                      : const Icon(Icons.image_rounded))),
          title: Text('${m.score >= LookAlike.strong ? context.tr('Looks the same as') : context.tr('Looks similar to')} '
              '${m.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${m.who}\n${m.percent}% ${context.tr('photo match')}'
              '${m.builtIn ? ' \u00b7 ${context.tr('maker\'s photo')}' : ''}'),
          isThreeLine: true,
          trailing: Icon(Icons.flag_rounded, color: DcovColors.forBanner(
              !m.chineseLink ? 'GREY' : m.score >= LookAlike.strong ? 'RED' : 'YELLOW', b)),
        )),
      if (note.isNotEmpty)
        Text(context.tr(note), style: TextStyle(fontSize: 12.5, color: t.ink2)),
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: onOpenLibrary,
          icon: const Icon(Icons.photo_library_rounded),
          label: Text('${context.tr('Reference photos')} (${lib?.items.length ?? 0})'))),
    ]);
  }
}

class _WebResults extends StatelessWidget {
  final ComponentWebResult r;
  final Future<void> Function(Uri) onOpen;
  const _WebResults(this.r, {required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Card(child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('"${r.query}" - ${r.hits.length} ${context.tr('results')}',
              style: TextStyle(fontSize: 12, color: t.ink2)),
          if (r.chineseBrands.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(
                '${context.tr('Chinese makers in the results')}: ${r.chineseBrands.join(', ')}',
                style: TextStyle(fontWeight: FontWeight.w700,
                    color: DcovColors.forBanner('RED', Theme.of(context).brightness)))),
          if (r.otherBrands.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(
                '${context.tr('Other makers in the results')}: ${r.otherBrands.join(', ')}')),
          if (r.chinaStatements.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 4), child: Text(
                '${r.chinaStatements.length} ${context.tr('results say "made in China"')}',
                style: TextStyle(fontWeight: FontWeight.w700,
                    color: DcovColors.forBanner('RED', Theme.of(context).brightness)))),
          if (r.chineseBrands.isEmpty && r.otherBrands.isEmpty && r.chinaStatements.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(
                context.tr('These results name no brand on the watchlist and do not say "made in China". '
                    'Try other words, e.g. the name the image search showed.'),
                style: const TextStyle(fontSize: 12.5))),
          const SizedBox(height: 6),
          for (final h in r.hits.take(8))
            InkWell(
              onTap: () => onOpen(Uri.parse(h.url)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.title, style: TextStyle(color: t.accent, fontWeight: FontWeight.w600),
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(h.snippet, style: TextStyle(fontSize: 12, color: t.ink2),
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
        ]),
      )),
    );
  }
}

class _TypeCard extends StatelessWidget {
  final ComponentType type;
  final List<ComponentBrand> makers;
  const _TypeCard({required this.type, required this.makers});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    return Card(child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${context.tr('Where')}: ${type.where}', style: TextStyle(fontSize: 12.5, color: t.ink2)),
        const SizedBox(height: 8),
        Text('${context.tr('China risk')}: ${type.riskLabel}',
            style: TextStyle(fontWeight: FontWeight.w700, color: DcovColors.forBanner(
                type.risk == 'medium' ? 'YELLOW' : 'RED', b))),
        Text(type.riskNote, style: const TextStyle(fontSize: 12.5)),
        const SizedBox(height: 10),
        Text(context.tr('What to look for'), style: const TextStyle(fontWeight: FontWeight.w700)),
        for (final l in type.lookFor)
          Padding(padding: const EdgeInsets.only(top: 3),
              child: Text('• $l', style: const TextStyle(fontSize: 12.5))),
        if (makers.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(context.tr('Known makers (compare look-alikes)'),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in makers) BrandChip(m),
          ]),
        ],
      ]),
    ));
  }
}

class BrandChip extends StatelessWidget {
  final ComponentBrand brand;
  const BrandChip(this.brand, {super.key});
  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final c = DcovColors.forBanner(
        brand.chinese ? 'RED' : brand.chinaMade ? 'YELLOW' : 'GREY', b);
    return Tooltip(
      message: '${brand.country}${brand.note.isEmpty ? '' : '\n${brand.note}'}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.1),
            border: Border.all(color: c.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(999)),
        child: Text(brand.name, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600)),
      ),
    );
  }
}
