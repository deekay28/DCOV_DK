import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/ocr_service.dart';
import '../theme/dcov_theme.dart';
import '../services/component_photo_check.dart';
import '../services/visual_match.dart';
import '../widgets/photo_source.dart';
import '../widgets/step_ui.dart';
import 'component_check_screen.dart';

/// One view of the part.
class CaptureView {
  final String key, title, tip, short;
  final IconData icon;
  const CaptureView(this.key, this.title, this.tip, this.icon, this.short);
}

const captureViews = [
  CaptureView('front', 'Front', 'the whole part, filling the frame, on a plain background.',
      Icons.crop_free_rounded, 'front'),
  CaptureView('back', 'Back', 'turn it over - connectors, screws and any sticker.',
      Icons.flip_rounded, 'back'),
  CaptureView('label', 'Label', 'fill the frame with the sticker. Hold steady, no glare - '
      'the app reads the text from this photo.', Icons.qr_code_2_rounded, 'label'),
];

/// Step 1 of a photo check: up to three photos of the part (front, back,
/// label), as three square tiles. While the inspector takes them the phone
/// already reads the text and compares the photos, so the result is ready
/// when the last photo is in.
class CaptureScreen extends StatefulWidget {
  final AppState app;
  /// Photos (and text read) already taken, by view key: for previews and tests.
  @visibleForTesting
  final Map<String, Uint8List> initialPhotos;
  @visibleForTesting
  final Map<String, String> initialText;
  const CaptureScreen({super.key, required this.app, this.initialPhotos = const {},
      this.initialText = const {}});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  final _photos = <String, (Uint8List, String)>{};
  final _text = <String, String>{};
  final _skipped = <String>{};
  bool _busy = false;
  // Live checks shown in "Already known while you take photos".
  bool _ocrBusy = false, _matchBusy = false;
  int _refCount = 0;
  LookAlike? _closest;
  bool _compared = false;

  @override
  void initState() {
    super.initState();
    _countRefs();
    widget.initialPhotos.forEach((k, v) => _photos[k] = (v, ''));
    _text.addAll(widget.initialText);
    for (final p in widget.initialPhotos.values.take(1)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _compare(p));
    }
  }

  Future<void> _countRefs() async {
    try {
      final lib = await widget.app.references();
      final pack = await BuiltinReferences.load();
      if (mounted) setState(() => _refCount = lib.items.length + pack.items.length);
    } catch (_) {/* counts stay 0 */}
  }

  /// The slot to fill next (null when all are taken or skipped).
  CaptureView? get _next {
    for (final v in captureViews) {
      if (_photos[v.key] == null && !_skipped.contains(v.key)) return v;
    }
    return null;
  }

  Future<void> _take(CaptureView v) async {
    final f = await pickPhoto(context, title: '${context.tr('Photo')}: ${context.tr(v.title)}');
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    setState(() {
      _photos[v.key] = (bytes, f.path);
      _skipped.remove(v.key);
    });
    _read(v.key, f.path);
    _compare(bytes);
  }

  Future<void> _read(String key, String path) async {
    if (!OnDeviceOcr.supported || path.isEmpty) return;
    setState(() => _ocrBusy = true);
    try {
      final r = await OnDeviceOcr.read(path);
      _text[key] = r.lines.join('\n').trim();
    } catch (_) {/* a photo that cannot be read adds no text */}
    if (mounted) setState(() => _ocrBusy = false);
  }

  Future<void> _compare(Uint8List bytes) async {
    setState(() => _matchBusy = true);
    try {
      final e = await widget.app.embedder.embed(bytes);
      if (e != null) {
        final found = await widget.app.lookAlikesFor(e);
        if (found.isNotEmpty && (_closest == null || found.first.score > _closest!.score)) {
          _closest = found.first;
        }
        _compared = true;
      }
    } catch (_) {/* the result screen compares again */}
    if (mounted) setState(() => _matchBusy = false);
  }

  void _remove(CaptureView v) => setState(() {
        _photos.remove(v.key);
        _text.remove(v.key);
      });

  Future<void> _check() async {
    if (_photos.isEmpty) return;
    setState(() => _busy = true);
    // Wait for reading still running in the background.
    while ((_ocrBusy || _matchBusy) && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    final ordered = [for (final v in captureViews) if (_photos[v.key] != null) _photos[v.key]!];
    // Label first: its text is the most useful.
    final texts = [for (final k in ['label', 'front', 'back']) if ((_text[k] ?? '').isNotEmpty) _text[k]!];
    if (!mounted) return;
    setState(() => _busy = false);
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ComponentCheckScreen(app: widget.app, photo: ordered.first.$1,
            photoPath: ordered.first.$2, extraPhotos: [for (final p in ordered.skip(1)) p.$1],
            readText: texts.join('\n'))));
  }

  /// First line of text read on a photo, shortened.
  String _firstText(String key) {
    final t = (_text[key] ?? '').split('\n').map((l) => l.trim()).firstWhere((l) => l.length >= 2,
        orElse: () => '');
    return t.length > 18 ? '${t.substring(0, 18)}...' : t;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final next = _next;
    final n = _photos.length;
    final readKey = ['front', 'back', 'label'].firstWhere((k) => (_text[k] ?? '').isNotEmpty, orElse: () => '');
    final labelDone = _photos['label'] != null;
    final labelText = _text['label'] ?? '';
    final a = labelText.isEmpty ? null : widget.app.analyseComponentText(labelText);
    final codes = a == null ? 0 : a.fccIds.length + a.catalogueHits.length + a.models.length;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Check a part')), actions: [stepLabel(context, 1)]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        const StepBar(step: 1),
        const SizedBox(height: 20),
        Text(context.tr('Take 3 photos'), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800,
            height: 1.1)),
        const SizedBox(height: 6),
        Text(context.tr('Different sides catch what one photo misses. Everything stays on this phone.'),
            style: TextStyle(color: t.ink2, fontSize: 14, height: 1.3)),
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final v in captureViews) ...[
            if (v != captureViews.first) const SizedBox(width: 10),
            Expanded(child: _Tile(view: v, photo: _photos[v.key]?.$1, isNext: identical(v, next),
                skipped: _skipped.contains(v.key),
                onTap: () => _take(v), onRemove: () => _remove(v))),
          ],
        ]),
        const SizedBox(height: 16),
        _TipCard(view: next ?? captureViews.last),
        const SizedBox(height: 18),
        Text(context.tr('Already known while you take photos'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.rule)),
          child: Column(children: [
            _KnownRow(
              state: _ocrBusy ? _K.busy : readKey.isNotEmpty ? _K.done : _K.wait,
              label: readKey.isEmpty ? context.tr('Text read on the photos')
                  : '${context.tr('Text read on')} ${context.tr(readKey)}',
              value: _ocrBusy ? '...' : readKey.isEmpty
                  ? (n == 0 ? context.tr('after first photo') : OnDeviceOcr.supported ? context.tr('none found') : '-')
                  : '"${_firstText(readKey)}"',
            ),
            _KnownRow(
              state: _matchBusy ? _K.busy : _compared ? (_closest != null ? _K.warn : _K.done) : _K.wait,
              label: '${context.tr('Compared with')} ${_fmt(_refCount)} ${context.tr('reference photos')}',
              value: _matchBusy ? '...' : !_compared
                  ? context.tr(n == 0 ? 'after first photo' : 'on the result screen')
                  : _closest == null ? context.tr('no close match')
                  : '${_closest!.brand.split(' ').first} ${_closest!.model} ${_closest!.percent}%',
            ),
            _KnownRow(
              state: !labelDone ? _K.wait : _ocrBusy ? _K.busy : codes > 0 ? _K.done : _K.wait,
              label: context.tr('FCC ID / part numbers'),
              value: !labelDone ? context.tr('after label') : _ocrBusy ? '...'
                  : codes > 0 ? '$codes ${context.tr('found')}' : context.tr('none found'),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        if (next != null && n > 0)
          Row(children: [
            Expanded(flex: 5, child: OutlineAction(
                label: '${context.tr('Skip')} ${context.tr(next.short)}',
                onPressed: () => setState(() => _skipped.add(next.key)))),
            const SizedBox(width: 12),
            Expanded(flex: 7, child: GradientButton(
                label: '${context.tr('Take')} ${context.tr(next.short)} ${context.tr('photo')}',
                icon: Icons.photo_camera_rounded, onPressed: () => _take(next))),
          ])
        else if (next != null)
          GradientButton(label: '${context.tr('Take')} ${context.tr(next.short)} ${context.tr('photo')}',
              icon: Icons.photo_camera_rounded, onPressed: () => _take(next))
        else
          GradientButton(
              label: _busy ? context.tr('Reading the photos...')
                  : '${context.tr('Check this part')} ($n ${context.tr(n == 1 ? 'photo' : 'photos')})',
              icon: Icons.arrow_forward_rounded, busy: _busy, onPressed: n == 0 ? null : _check),
        if (next != null && n > 0) ...[
          const SizedBox(height: 6),
          Center(child: TextButton(onPressed: _busy ? null : _check,
              child: Text('${context.tr('Check now with')} $n ${context.tr(n == 1 ? 'photo' : 'photos')}'))),
        ],
      ]),
    );
  }

  static String _fmt(int n) {
    final s = n.toString();
    return s.length <= 3 ? s : '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
  }
}

/// A square photo tile: the photo with a green tick, or a dashed "tap to take".
class _Tile extends StatelessWidget {
  final CaptureView view;
  final Uint8List? photo;
  final bool isNext, skipped;
  final VoidCallback onTap, onRemove;
  const _Tile({required this.view, required this.photo, required this.isNext, required this.skipped,
      required this.onTap, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final green = DcovColors.forBanner('GREEN', Theme.of(context).brightness);
    final done = photo != null;
    final Widget box = done
        ? Stack(fit: StackFit.expand, children: [
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: green, width: 3)),
              child: ClipRRect(borderRadius: BorderRadius.circular(15),
                  child: Image.memory(photo!, fit: BoxFit.cover, cacheWidth: 360)),
            ),
            Positioned(top: 8, right: 8, child: Container(
              decoration: BoxDecoration(color: green, shape: BoxShape.circle),
              padding: const EdgeInsets.all(3),
              child: const Icon(Icons.check_rounded, size: 20, color: Colors.black),
            )),
          ])
        : CustomPaint(
            painter: DashedBorder(isNext ? t.accent : t.rule),
            child: Container(
              decoration: BoxDecoration(color: isNext ? t.accent.withValues(alpha: 0.08) : t.panel,
                  borderRadius: BorderRadius.circular(18)),
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(skipped ? Icons.remove_circle_outline_rounded : Icons.photo_camera_rounded,
                    size: 34, color: isNext ? t.accent : t.silk),
                const SizedBox(height: 6),
                Text(context.tr(skipped ? 'skipped' : 'tap to take'),
                    style: TextStyle(fontSize: 12.5, color: t.ink2)),
              ])),
            ),
          );
    return Column(children: [
      AspectRatio(aspectRatio: 1, child: Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap,
            onLongPress: done ? onRemove : null, child: box),
      )),
      const SizedBox(height: 8),
      Text(context.tr(view.title), textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
      if (done)
        GestureDetector(onTap: onRemove, child: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(context.tr('retake'), style: TextStyle(fontSize: 11.5, color: t.silk,
              decoration: TextDecoration.underline)),
        )),
    ]);
  }
}

/// Tip for the photo to take next.
class _TipCard extends StatelessWidget {
  final CaptureView view;
  const _TipCard({required this.view});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(18),
          border: Border.all(color: t.rule)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.lightbulb_rounded, color: DcovColors.forBanner('YELLOW', Theme.of(context).brightness)),
        const SizedBox(width: 10),
        Expanded(child: Text.rich(TextSpan(children: [
          TextSpan(text: '${context.tr(view.title)} ${context.tr('photo')}: ',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: context.tr(view.tip)),
        ]), style: TextStyle(fontSize: 14, height: 1.35, color: t.ink))),
      ]),
    );
  }
}

enum _K { wait, busy, done, warn }

class _KnownRow extends StatelessWidget {
  final _K state;
  final String label, value;
  const _KnownRow({required this.state, required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final Widget icon = switch (state) {
      _K.done => Icon(Icons.check_circle_rounded, color: DcovColors.forBanner('GREEN', b), size: 22),
      _K.warn => Icon(Icons.error_rounded, color: DcovColors.forBanner('YELLOW', b), size: 22),
      _K.busy => SizedBox(width: 22, height: 22, child: Padding(padding: const EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 2.4, color: DcovColors.forBanner('YELLOW', b)))),
      _K.wait => Icon(Icons.radio_button_unchecked_rounded, color: t.silk, size: 22),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        icon,
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14.5))),
        const SizedBox(width: 8),
        Flexible(child: Text(value, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13.5, color: state == _K.warn
                ? DcovColors.forBanner('YELLOW', b) : t.ink2, fontWeight: state == _K.warn
                ? FontWeight.w700 : FontWeight.w500))),
      ]),
    );
  }
}
