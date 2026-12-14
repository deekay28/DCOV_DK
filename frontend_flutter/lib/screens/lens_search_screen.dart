import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../services/visual_match.dart' show thumbnailJpeg;
import '../theme/dcov_theme.dart';

/// What the in-app image search found: the results page text, read on the
/// phone.
class LensOutcome {
  final String pageText;
  final ImageSearchReading reading;
  const LensOutcome(this.pageText, this.reading);
}

/// In-app image search works on Android and iOS (it needs a web view).
bool get inAppImageSearchSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Shrinks the photo for upload: at most [maxSide] px, JPEG. Returns the
/// bytes and the size.
Future<(Uint8List, int, int)> shrinkForUpload(Uint8List photo, {int maxSide = 1000}) async {
  final jpg = await thumbnailJpeg(photo, maxSide: maxSide);
  if (jpg == null) throw StateError('the photo could not be read');
  final codec = await ui.instantiateImageCodec(jpg);
  final frame = await codec.getNextFrame();
  final w = frame.image.width, h = frame.image.height;
  frame.image.dispose();
  return (jpg, w, h);
}

/// The page that hands the photo to Google Lens: a form posted by the web
/// view itself, exactly as a browser's "Search image with Google" does.
String lensUploadPage(Uint8List image, int w, int h, String mime) {
  final ts = DateTime.now().millisecondsSinceEpoch;
  return '''<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{font-family:sans-serif;background:#0b1220;color:#e6edf7;text-align:center;padding-top:35vh}</style>
</head><body><p>Sending the photo to Google Lens...</p>
<form id="f" method="POST" enctype="multipart/form-data"
 action="https://lens.google.com/v3/upload?hl=en&re=df&st=$ts&vpw=$w&vph=$h&ep=gsbubb">
<input type="file" name="encoded_image" id="i" style="display:none">
<input type="hidden" name="processed_image_dimensions" value="$w,$h">
</form>
<script>
try {
  var b = atob("${base64Encode(image)}");
  var u = new Uint8Array(b.length);
  for (var k = 0; k < b.length; k++) u[k] = b.charCodeAt(k);
  var file = new File([u], "part.${mime == 'image/png' ? 'png' : 'jpg'}", {type: "$mime"});
  var dt = new DataTransfer(); dt.items.add(file);
  document.getElementById("i").files = dt.files;
  document.getElementById("f").submit();
} catch (e) { document.body.innerHTML = "<p>Could not send the photo: " + e + "</p>"; }
</script></body></html>''';
}

/// Image search inside the app: the photo goes to Google Lens (after the
/// inspector agreed), the results open here, and the page text is read for
/// brands and models on the watchlist. Pops a [LensOutcome].
class LensSearchScreen extends StatefulWidget {
  final AppState app;
  final Uint8List photo;
  final String? typeId;
  const LensSearchScreen({super.key, required this.app, required this.photo, this.typeId});

  @override
  State<LensSearchScreen> createState() => _LensSearchScreenState();
}

class _LensSearchScreenState extends State<LensSearchScreen> {
  WebViewController? _web;
  String _status = 'Preparing the photo...';
  int _progress = 0;
  String _pageText = '';
  ImageSearchReading _reading = ImageSearchReading.empty;
  Timer? _poll;
  int _reads = 0;
  bool _onResults = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final (bytes, w, h) = await shrinkForUpload(widget.photo);
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onPageFinished: _pageFinished,
          onUrlChange: (u) => _urlChanged(u.url ?? ''),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? true) {
              if (mounted) setState(() => _status = 'Could not reach Google Lens (${e.description}).');
            }
          },
        ));
      // A web view announces itself as one ("; wv"); some Google pages then
      // show less. Present as the phone's own Chrome instead.
      final ua = await c.getUserAgent();
      if (ua != null && ua.contains('; wv')) {
        await c.setUserAgent(ua.replaceAll('; wv', '').replaceAll(RegExp(r'Version/[\d.]+ '), ''));
      }
      await c.loadHtmlString(lensUploadPage(bytes, w, h, 'image/jpeg'),
          baseUrl: 'https://lens.google.com/');
      if (!mounted) return;
      setState(() {
        _web = c;
        _status = 'Sending the photo to Google Lens...';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'Image search could not start: $e');
    }
  }

  String _resultsUrl = '';

  void _urlChanged(String url) {
    final u = Uri.tryParse(url);
    final results = u != null && u.host.contains('google.') && !u.path.contains('/upload') &&
        u.path.length > 1;
    if (results && url != _resultsUrl) {
      _resultsUrl = url;
      _onResults = true;
      _startReading();
    }
  }

  void _pageFinished(String url) {
    _urlChanged(url);
    if (_onResults) _read();
  }

  /// Results build up for a few seconds after the page opens: read the page
  /// text several times.
  void _startReading() {
    _poll?.cancel();
    _reads = 0;
    if (mounted) setState(() => _status = 'Reading the results...');
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (t) {
      _reads++;
      _read();
      if (_reads >= 8) t.cancel();
    });
  }

  Future<void> _read() async {
    final c = _web;
    if (c == null) return;
    try {
      final r = await c.runJavaScriptReturningResult('document.body ? document.body.innerText : ""');
      var text = r is String ? r : r.toString();
      // Android returns the string JSON-encoded.
      if (text.length > 1 && text.startsWith('"')) {
        try {
          text = jsonDecode(text) as String;
        } catch (_) {}
      }
      if (text.length > 60000) text = text.substring(0, 60000);
      final reading = readImageSearch(widget.app.componentKb, text, typeId: widget.typeId);
      if (!mounted) return;
      setState(() {
        _pageText = text;
        _reading = reading;
        _status = reading.isEmpty
            ? 'No watchlist brand in the results yet. Scroll the results, or tap USE RESULTS.'
            : 'Results read.';
      });
    } catch (e) {
      debugPrint('Lens page read failed: $e');
    }
  }

  void _finish() => Navigator.pop(context, LensOutcome(_pageText, _reading));

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final br = Theme.of(context).brightness;
    final r = _reading;
    final top = r.top;
    final cn = top != null && !top.$1.nonChinese;
    final colour = DcovColors.forBanner(top == null ? 'GREY' : cn ? 'RED' : 'GREEN', br);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Image search')),
        actions: [
          IconButton(tooltip: context.tr('Read the results again'),
              onPressed: _web == null ? null : _read, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(children: [
        if (_progress > 0 && _progress < 100) LinearProgressIndicator(value: _progress / 100),
        Expanded(child: _web == null
            ? Center(child: Padding(padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 14),
                  Text(context.tr(_status), textAlign: TextAlign.center),
                ])))
            : WebViewWidget(controller: _web!)),
        Material(
          elevation: 8,
          color: t.panel,
          child: SafeArea(top: false, child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (top == null)
                Text(context.tr(_status), style: TextStyle(fontSize: 12.5, color: t.ink2))
              else ...[
                Row(children: [
                  Icon(cn ? Icons.gpp_bad_rounded : Icons.info_rounded, color: colour),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                      '${context.tr(cn ? 'Looks like Chinese' : 'Looks like')} ${r.topName}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: colour, fontSize: 15))),
                ]),
                const SizedBox(height: 2),
                Text('${top.$1.who} · ${context.tr('named in')} ${top.$3} '
                    '${context.tr(top.$3 == 1 ? 'result' : 'results')}'
                    '${r.chineseShops > 0 ? ' · ${r.chineseShops} ${context.tr('Chinese marketplace results')}' : ''}',
                    style: TextStyle(fontSize: 12, color: t.ink2)),
                if (r.brands.length > 1)
                  Text('${context.tr('Also named')}: ${r.brands.skip(1).take(3).map((b) => '${b.$1.name} (${b.$3})').join(', ')}',
                      style: TextStyle(fontSize: 12, color: t.ink2)),
              ],
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _finish,
                icon: const Icon(Icons.check_rounded),
                label: Text(context.tr('USE RESULTS IN THE CHECK')))),
            ]),
          )),
        ),
      ]),
    );
  }
}
