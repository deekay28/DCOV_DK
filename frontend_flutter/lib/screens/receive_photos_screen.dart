import 'dart:async';
import 'dart:io';

import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/bulk_photos.dart';
import '../services/photo_receiver.dart';
import 'bulk_check_screen.dart';

/// Receive photos from a phone over Wi-Fi, then pick one to check or check
/// them all at once. With [pickOne] the screen returns the chosen photo as
/// an [XFile]; otherwise it offers "check all" through the bulk check.
class ReceivePhotosScreen extends StatefulWidget {
  final AppState? app;
  final bool pickOne;
  /// Return the chosen photos (a list of files) instead of opening the bulk check.
  final bool returnMany;
  const ReceivePhotosScreen({super.key, this.app, this.pickOne = false, this.returnMany = false});
  @override
  State<ReceivePhotosScreen> createState() => _ReceivePhotosScreenState();
}

class _ReceivePhotosScreenState extends State<ReceivePhotosScreen> {
  final _rx = PhotoReceiver();
  StreamSubscription<File>? _sub;
  List<File> _files = const [];
  final Set<String> _fresh = {};
  final Set<String> _selected = {};
  String? _error;
  bool _starting = true;
  int _urlIndex = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _rx.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await _rx.start();
      _sub = _rx.arrivals.listen((f) {
        _fresh.add(f.path);
        _reload();
      });
    } catch (e) {
      _error = 'The receiver could not start: $e';
    }
    await _reload();
    if (mounted) setState(() => _starting = false);
  }

  Future<void> _reload() async {
    final l = await PhotoReceiver.list();
    if (mounted) setState(() => _files = l);
  }

  Future<void> _delete(List<File> files) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('Delete received photos?')),
        content: Text('${files.length} ${ctx.tr('photo(s) will be removed from this laptop.')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('CANCEL'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('DELETE'))),
        ],
      ),
    );
    if (ok != true) return;
    for (final f in files) {
      try {
        await f.delete();
      } catch (_) {}
      _selected.remove(f.path);
    }
    await _reload();
  }

  Future<void> _checkAll() async {
    final chosen = _selected.isEmpty ? _files : _files.where((f) => _selected.contains(f.path)).toList();
    if (chosen.isEmpty) return;
    if (widget.returnMany) {
      Navigator.pop(context, chosen);
      return;
    }
    final app = widget.app;
    if (app == null) return;
    final photos = <BulkPhoto>[
      for (final f in chosen)
        BulkPhoto(f.uri.pathSegments.last, await f.readAsBytes(), path: f.path),
    ];
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => BulkCheckScreen(
        app: app, initial: photos,
        initialSource: '${photos.length} ${context.tr('photos received from phone')}')));
  }

  void _tap(File f) {
    if (widget.pickOne) {
      Navigator.pop(context, XFile(f.path));
      return;
    }
    setState(() => _selected.contains(f.path) ? _selected.remove(f.path) : _selected.add(f.path));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final urls = _rx.running ? _rx.urls : const <String>[];
    final url = urls.isEmpty ? null : urls[_urlIndex.clamp(0, urls.length - 1)];
    final wide = MediaQuery.sizeOf(context).width > 820;

    final connect = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('Send photos from a phone'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(context.tr('1. Connect the phone to the same Wi-Fi as this laptop, or to this '
              'laptop\'s mobile hotspot. No internet is needed.\n'
              '2. Scan this code with the phone\'s camera and open the link.\n'
              '3. Tap "Take a photo" or "Choose photos". They appear here at once.'),
              style: TextStyle(color: cs.onSurfaceVariant, height: 1.4)),
          const SizedBox(height: 14),
          if (_starting)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_error != null)
            Text(_error!, style: TextStyle(color: cs.error))
          else if (url == null)
            Text(context.tr('This laptop is not on any network. Turn on Wi-Fi or the mobile '
                'hotspot, then reopen this screen.'), style: TextStyle(color: cs.error))
          else ...[
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                color: Colors.white,
                child: SizedBox(width: 220, height: 220, child: CustomPaint(painter: _QrPainter(url))),
              ),
            ),
            const SizedBox(height: 10),
            Center(
              child: SelectableText(url,
                  style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700)),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: url)),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(context.tr('COPY')),
              ),
              if (urls.length > 1)
                TextButton.icon(
                  onPressed: () => setState(() => _urlIndex = (_urlIndex + 1) % urls.length),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: Text('${context.tr('OTHER NETWORK')} (${_urlIndex + 1}/${urls.length})'),
                ),
            ]),
            const SizedBox(height: 6),
            Text(context.tr('If the phone cannot open the page: when Windows asks, allow '
                'Trishakti Kavach on Private networks; or try OTHER NETWORK. The receiver '
                'stops when you leave this screen.'),
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
        ]),
      ),
    );

    final grid = _files.isEmpty
        ? Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.tr('No photos received yet.'), style: TextStyle(color: cs.onSurfaceVariant))))
        : GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 170, mainAxisSpacing: 10, crossAxisSpacing: 10),
            itemCount: _files.length,
            itemBuilder: (_, i) {
              final f = _files[i];
              final sel = _selected.contains(f.path);
              return InkWell(
                onTap: () => _tap(f),
                borderRadius: BorderRadius.circular(12),
                child: Stack(fit: StackFit.expand, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(f, fit: BoxFit.cover, cacheWidth: 340,
                        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded)),
                  ),
                  if (sel)
                    Container(decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: cs.primary, width: 4))),
                  if (sel)
                    Positioned(right: 6, top: 6, child: Icon(Icons.check_circle_rounded, color: cs.primary)),
                  if (_fresh.contains(f.path))
                    Positioned(left: 6, top: 6, child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(6)),
                      child: Text(context.tr('NEW'), style: TextStyle(color: cs.onPrimary,
                          fontSize: 11, fontWeight: FontWeight.w800)),
                    )),
                ]),
              );
            },
          );

    final photos = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(children: [
          Expanded(child: Text(
            widget.pickOne
                ? context.tr('Tap a photo to check it')
                : '${_files.length} ${context.tr('received')}${_selected.isEmpty ? '' : ' - ${_selected.length} ${context.tr('selected')}'}',
            style: const TextStyle(fontWeight: FontWeight.w700))),
          if (_files.isNotEmpty)
            IconButton(
              tooltip: context.tr('Delete'),
              onPressed: () => _delete(_selected.isEmpty
                  ? _files
                  : _files.where((f) => _selected.contains(f.path)).toList()),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ]),
      ),
      Expanded(child: grid),
      if (!widget.pickOne && (widget.app != null || widget.returnMany))
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: _files.isEmpty ? null : _checkAll,
            icon: const Icon(Icons.fact_check_rounded),
            label: Text(_selected.isEmpty
                ? '${context.tr('CHECK ALL')} (${_files.length})'
                : '${context.tr('CHECK SELECTED')} (${_selected.length})'),
          ),
        ),
    ]);

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Receive from phone over Wi-Fi'))),
      body: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 380, child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12), child: connect)),
              Expanded(child: photos),
            ])
          : Column(children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
                child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: connect),
              ),
              Expanded(child: photos),
            ]),
    );
  }
}

class _QrPainter extends CustomPainter {
  final String data;
  _QrPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    for (final e in Barcode.qrCode().make(data, width: size.width, height: size.height, drawText: false)) {
      if (e is BarcodeBar && e.black) {
        canvas.drawRect(Rect.fromLTWH(e.left, e.top, e.width, e.height), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.data != data;
}
