import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../services/ocr_service.dart';
import '../services/pdf_reports.dart';
import '../theme/dcov_theme.dart';
import '../widgets/photo_source.dart';
import '../widgets/report_meta_dialog.dart';

/// Takes or picks a photo of any drone part, reads its text on the phone and
/// opens [ComponentCheckScreen].
Future<void> startComponentPhotoCheck(BuildContext context, AppState app) async {
  final file = await pickPhoto(context, title: 'Photograph a drone part');
  if (file == null || !context.mounted) return;
  final bytes = await file.readAsBytes();
  var text = '';
  if (OnDeviceOcr.supported) {
    final ocr = await OnDeviceOcr.read(file.path);
    text = ocr.lines.join('\n');
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ComponentCheckScreen(app: app, photo: bytes, photoPath: file.path,
          readText: text)));
}

class ComponentCheckScreen extends StatefulWidget {
  final AppState app;
  final Uint8List? photo;
  final String photoPath;
  final String readText;
  const ComponentCheckScreen({super.key, required this.app, this.photo, this.photoPath = '',
      this.readText = ''});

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

  @override
  void initState() {
    super.initState();
    _analyse();
    _typeId = _a.typeGuessed ? _a.type?.id : null;
  }

  @override
  void dispose() {
    _text.dispose();
    _imageNote.dispose();
    super.dispose();
  }

  void _analyse() {
    final a = widget.app.analyseComponentText(_text.text, typeId: _typeId,
        imageFinding: _imageFinding, imageNote: _imageNote.text.trim());
    _a = _web == null ? a : widget.app.analyseComponentText(_text.text, typeId: _typeId,
        imageFinding: _imageFinding, imageNote: _imageNote.text.trim(),
        extra: _web!.findings(specific: a.identified));
    _saved = false;
  }

  void _refresh() => setState(_analyse);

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
      final r = await searchComponentOnline(widget.app.freeLookup, widget.app.componentKb, _a);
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

  /// Image search: only after the inspector agrees that the photo leaves the
  /// phone.
  Future<void> _imageSearch(String where) async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      icon: const Icon(Icons.travel_explore_rounded),
      title: Text(c.tr('The photo will leave this phone')),
      content: Text(c.tr('An image search sends this photo to the search company you choose '
          '(Google, Microsoft Bing or Yandex). Do not use it for photos that show classified '
          'equipment, markings, people or places. Text-only search sends no photo.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('CONTINUE'))),
      ],
    ));
    if (ok != true || !mounted) return;
    switch (where) {
      case 'share':
        await _sharePhoto();
      case 'lens':
        await _open(ImageSearchLinks.googleLens);
      case 'bing':
        await _open(ImageSearchLinks.bingVisual);
      case 'yandex':
        await _open(ImageSearchLinks.yandexImages);
    }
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
        text: 'Choose "Search with Google Lens" (Google app) or another image search.'));
  }

  Future<void> _save() async {
    await widget.app.recordComponentCheck(_a);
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
        ('Brands read', a.brands.map((b) => '${b.$1.name} (${b.$1.country})').join('; ')),
        ('Model / serial', [...a.models, ...a.serials.map((s) => 'S/N $s')].join(', ')),
        ('Text read', a.text.replaceAll('\n', ' | ')),
        if (_imageFinding != ImageSearchFinding.none)
          ('Image search', '${_findingLabel(_imageFinding)}'
              '${_imageNote.text.trim().isEmpty ? '' : ' - ${_imageNote.text.trim()}'}'),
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

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final kb = widget.app.componentKb;
    final a = _a;
    final types = kb.types;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Component photo check'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(color: t.panel2, height: 210,
                child: Image.memory(widget.photo!, fit: BoxFit.contain)),
          ),
        const SizedBox(height: 14),
        _ComponentVerdictCard(verdict: a.verdict),
        const SizedBox(height: 14),

        _Section(context.tr('1. What is this part?')),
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

        _Section(context.tr('2. What the label shows')),
        if (a.findings.isEmpty)
          Text(context.tr('Nothing on the label points to a maker or a country.'),
              style: TextStyle(color: t.ink2))
        else
          for (final f in a.findings) _FindingTile(f),

        _Section(context.tr('3. Search online')),
        Text(context.tr('Text search sends only the words above (no photo) to DuckDuckGo.'),
            style: TextStyle(fontSize: 12, color: t.ink2)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _webBusy ? null : _searchWeb,
            icon: _webBusy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.travel_explore_rounded),
            label: Text(context.tr('SEARCH THE WEB'))),
          OutlinedButton.icon(onPressed: () => _open(ImageSearchLinks.googleImages(a.searchQuery)),
              icon: const Icon(Icons.image_search_rounded), label: Text(context.tr('GOOGLE IMAGES'))),
          OutlinedButton.icon(onPressed: () => _open(ImageSearchLinks.duckImages(a.searchQuery)),
              icon: const Icon(Icons.image_search_rounded), label: Text(context.tr('DUCKDUCKGO IMAGES'))),
          for (final f in a.fccIds)
            OutlinedButton.icon(onPressed: () => _open(ImageSearchLinks.fccSearch(f)),
                icon: const Icon(Icons.verified_rounded), label: Text('FCC ID $f')),
        ]),
        if (_webError != null) ...[
          const SizedBox(height: 8),
          Text(_webError!, style: TextStyle(color: DcovColors.forBanner('RED', Theme.of(context).brightness))),
        ],
        if (_web != null) _WebResults(_web!, onOpen: _open),

        _Section(context.tr('4. Image search with the photo')),
        Text(context.tr('For parts with no readable name: find the same-looking item online and see '
            'who sells it. The photo leaves the phone - you are asked first.'),
            style: TextStyle(fontSize: 12, color: t.ink2)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (widget.photo != null)
            FilledButton.icon(onPressed: () => _imageSearch('share'),
                icon: const Icon(Icons.share_rounded), label: Text(context.tr('SEND PHOTO TO GOOGLE LENS'))),
          OutlinedButton.icon(onPressed: () => _imageSearch('lens'),
              icon: const Icon(Icons.center_focus_strong_rounded), label: const Text('Google Lens')),
          OutlinedButton.icon(onPressed: () => _imageSearch('bing'),
              icon: const Icon(Icons.image_search_rounded), label: const Text('Bing Visual Search')),
          OutlinedButton.icon(onPressed: () => _imageSearch('yandex'),
              icon: const Icon(Icons.image_search_rounded), label: const Text('Yandex Images')),
        ]),
        const SizedBox(height: 12),
        Text(context.tr('What did the image search show?'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in const [ImageSearchFinding.chinese, ImageSearchFinding.nonChinese,
              ImageSearchFinding.unclear])
            ChoiceChip(
              label: Text(context.tr(_findingLabel(f))),
              selected: _imageFinding == f,
              onSelected: (s) {
                _imageFinding = s ? f : ImageSearchFinding.none;
                _refresh();
              }),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: _imageNote,
          decoration: InputDecoration(isDense: true,
              labelText: context.tr('Brand or listing seen (optional)'),
              hintText: 'e.g. SIYI A8 mini, T-Motor MN501'),
          onSubmitted: (_) => _refresh(),
        ),

        if (a.type != null) ...[
          _Section('${context.tr('5. Know this part')}: ${a.type!.name}'),
          _TypeCard(type: a.type!, makers: kb.makersOf(a.type!.id)),
        ],

        const SizedBox(height: 20),
        Row(children: [
          Expanded(child: FilledButton.icon(
            onPressed: _saved ? null : _save,
            icon: Icon(_saved ? Icons.check_rounded : Icons.save_rounded),
            label: Text(context.tr(_saved ? 'SAVED' : 'SAVE TO HISTORY')))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: _pdf,
              icon: const Icon(Icons.picture_as_pdf_rounded), label: Text(context.tr('PDF REPORT')))),
        ]),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
            color: context.tokens.ink)),
      );
}

class _ComponentVerdictCard extends StatelessWidget {
  final ComponentVerdict verdict;
  const _ComponentVerdictCard({required this.verdict});
  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final fg = DcovColors.forBanner(verdict.banner, b);
    final bg = DcovColors.bgForBanner(verdict.banner, b);
    final icon = verdict.result == 'chinese' ? Icons.gpp_bad_rounded
        : verdict.result == 'doubtful' ? Icons.gpp_maybe_rounded : Icons.report_problem_rounded;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Color.alphaBlend(fg.withValues(alpha: 0.16), bg), bg]),
        border: Border.all(color: fg, width: 1.4),
        borderRadius: BorderRadius.circular(20)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 50, height: 50,
            decoration: BoxDecoration(color: fg.withValues(alpha: 0.18), shape: BoxShape.circle),
            child: Icon(icon, color: fg, size: 30)),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr(verdict.headline),
              style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(verdict.detail, style: TextStyle(color: context.tokens.ink, fontSize: 13)),
        ])),
      ]),
    );
  }
}

class _FindingTile extends StatelessWidget {
  final LabelFinding f;
  const _FindingTile(this.f);
  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final banner = f.level == 'red' ? 'RED' : f.level == 'amber' ? 'YELLOW' : 'GREY';
    final c = DcovColors.forBanner(banner, b);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.08),
            border: Border(left: BorderSide(color: c, width: 4)),
            borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(f.level == 'red' ? Icons.flag_rounded
              : f.level == 'amber' ? Icons.help_rounded : Icons.info_outline_rounded, color: c, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(f.detail, style: TextStyle(fontSize: 12.5, color: context.tokens.ink2)),
          ])),
        ]),
      ),
    );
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
          const SizedBox(height: 6),
          for (final h in r.hits.take(6))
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
