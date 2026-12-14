import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/ocr_service.dart';
import '../theme/dcov_theme.dart';
import '../widgets/photo_source.dart';
import 'component_check_screen.dart';

/// One view of the part.
class CaptureView {
  final String key, title, tip;
  final IconData icon;
  const CaptureView(this.key, this.title, this.tip, this.icon);
}

const captureViews = [
  CaptureView('front', 'Front', 'The whole part, filling the frame, on a plain background.',
      Icons.crop_free_rounded),
  CaptureView('back', 'Back', 'Turn it over: connectors, screws and any sticker.',
      Icons.flip_rounded),
  CaptureView('label', 'Label / serial', 'Close-up of the label, logo or serial number. '
      'Hold steady, no glare - the text is read from this photo.', Icons.qr_code_2_rounded),
];

/// Step 1 of a photo check: up to three photos of the part (front, back,
/// label). More views give a more reliable check: photo matching needs the
/// same side, and the label photo gives the text.
class CaptureScreen extends StatefulWidget {
  final AppState app;
  const CaptureScreen({super.key, required this.app});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  final _photos = <String, (Uint8List, String)>{};
  bool _busy = false;

  Future<void> _take(CaptureView v) async {
    final f = await pickPhoto(context, title: '${context.tr('Photo')}: ${context.tr(v.title)}');
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    setState(() => _photos[v.key] = (bytes, f.path));
  }

  Future<void> _check() async {
    if (_photos.isEmpty) return;
    setState(() => _busy = true);
    final ordered = [for (final v in captureViews) if (_photos[v.key] != null) _photos[v.key]!];
    final texts = <String>[];
    if (OnDeviceOcr.supported) {
      // Label first: its text is the most useful.
      for (final k in ['label', 'front', 'back']) {
        final p = _photos[k];
        if (p == null || p.$2.isEmpty) continue;
        try {
          final r = await OnDeviceOcr.read(p.$2);
          final txt = r.lines.join('\n').trim();
          if (txt.isNotEmpty) texts.add(txt);
        } catch (_) {/* a photo that cannot be read adds no text */}
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => ComponentCheckScreen(app: widget.app, photo: ordered.first.$1,
            photoPath: ordered.first.$2, extraPhotos: [for (final p in ordered.skip(1)) p.$1],
            readText: texts.join('\n'))));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final n = _photos.length;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Photograph a part'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        _Steps(step: 1),
        const SizedBox(height: 14),
        Text(context.tr('Take up to three photos. One is enough to start; three make the check '
            'more reliable.'), style: TextStyle(color: t.ink2, fontSize: 13)),
        const SizedBox(height: 14),
        for (final v in captureViews) Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _Slot(view: v, photo: _photos[v.key]?.$1, onTap: () => _take(v),
              onClear: () => setState(() => _photos.remove(v.key))),
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: n == 0 || _busy ? null : _check,
          icon: _busy
              ? const SizedBox(width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.fact_check_rounded),
          label: Text(_busy ? context.tr('READING THE PHOTOS...')
              : '${context.tr('CHECK THIS PART')}${n == 0 ? '' : ' ($n ${context.tr(n == 1 ? 'photo' : 'photos')})'}'),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Icon(Icons.lock_rounded, size: 15, color: t.silk),
          const SizedBox(width: 6),
          Expanded(child: Text(context.tr('Photos are checked on this phone. Nothing is sent '
              'unless you choose image search.'), style: TextStyle(fontSize: 11.5, color: t.silk))),
        ]),
      ]),
    );
  }
}

class _Slot extends StatelessWidget {
  final CaptureView view;
  final Uint8List? photo;
  final VoidCallback onTap, onClear;
  const _Slot({required this.view, required this.photo, required this.onTap, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final done = photo != null;
    return Material(
      color: t.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: done ? t.accent : t.rule, width: done ? 1.6 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(width: 84, height: 84, color: t.panel2,
                  child: done ? Image.memory(photo!, fit: BoxFit.cover, cacheWidth: 252)
                      : Icon(view.icon, color: t.silk, size: 34)),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(context.tr(view.title), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                const SizedBox(width: 8),
                if (done) Icon(Icons.check_circle_rounded, size: 18, color: t.accent),
              ]),
              const SizedBox(height: 3),
              Text(context.tr(view.tip), style: TextStyle(fontSize: 12, color: t.ink2)),
            ])),
            if (done)
              IconButton(tooltip: context.tr('Remove'), onPressed: onClear,
                  icon: const Icon(Icons.close_rounded))
            else
              Icon(Icons.add_a_photo_rounded, color: t.accent),
          ]),
        ),
      ),
    );
  }
}

/// "Photos - Check - Result" progress line.
class _Steps extends StatelessWidget {
  final int step;
  const _Steps({required this.step});
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    Widget dot(int i, String label) {
      final on = i <= step;
      return Expanded(child: Column(children: [
        Container(height: 5, decoration: BoxDecoration(
            color: on ? t.accent : t.rule, borderRadius: BorderRadius.circular(3))),
        const SizedBox(height: 6),
        Text(context.tr(label), style: TextStyle(fontSize: 11.5,
            fontWeight: on ? FontWeight.w800 : FontWeight.w500, color: on ? t.ink : t.silk)),
      ]));
    }
    return Row(children: [
      dot(1, '1 Photos'), const SizedBox(width: 8),
      dot(2, '2 Check'), const SizedBox(width: 8),
      dot(3, '3 Result'),
    ]);
  }
}
