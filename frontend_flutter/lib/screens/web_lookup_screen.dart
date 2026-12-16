import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/online_lookup.dart';
import '../theme/dcov_theme.dart';

/// Web search of a marking inside the app. The results page opens here like
/// in any browser - the inspector is the one searching - and its visible text
/// is read on the phone for the maker and any China link, exactly as the
/// automatic search does. Only the marking words go to the search engine.
class WebLookupScreen extends StatefulWidget {
  final AppState app;
  final String marking;
  const WebLookupScreen({super.key, required this.app, required this.marking});

  @override
  State<WebLookupScreen> createState() => _WebLookupScreenState();
}

class _WebLookupScreenState extends State<WebLookupScreen> {
  WebViewController? _web;
  int _progress = 0;
  String _status = 'Opening the search...';
  String _pageText = '';
  OnlineLookupResult? _result;
  Timer? _poll;
  int _reads = 0;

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
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onPageFinished: (_) => _startReading(),
          onWebResourceError: (e) {
            if ((e.isForMainFrame ?? true) && mounted) {
              setState(() => _status = 'Could not open the search (${e.description}). Check the internet.');
            }
          },
        ));
      final ua = await c.getUserAgent();
      if (ua != null && ua.contains('; wv')) {
        await c.setUserAgent(ua.replaceAll('; wv', '').replaceAll(RegExp(r'Version/[\d.]+ '), ''));
      }
      await c.loadRequest(FreeOriginLookup.googleSearchUri(widget.marking));
      if (!mounted) return;
      setState(() { _web = c; _status = 'Searching...'; });
    } catch (e) {
      if (mounted) setState(() => _status = 'The search could not start: $e');
    }
  }

  void _startReading() {
    _poll?.cancel();
    _reads = 0;
    _read();
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (t) {
      _reads++;
      _read();
      if (_reads >= 4) t.cancel();
    });
  }

  Future<void> _read() async {
    final c = _web;
    if (c == null) return;
    try {
      final r = await c.runJavaScriptReturningResult('document.body ? document.body.innerText : ""');
      var text = r is String ? r : r.toString();
      if (text.length > 1 && text.startsWith('"')) {
        try {
          text = jsonDecode(text) as String;
        } catch (_) {}
      }
      if (text.length > 60000) text = text.substring(0, 60000);
      if (text == _pageText && _result != null) return;
      final res = await widget.app.freeLookup.lookupFromPageText(widget.marking, text);
      if (!mounted) return;
      setState(() {
        _pageText = text;
        _result = res;
        _status = res.components.isEmpty
            ? 'No maker found in these results yet. Scroll, open a result, or tap USE RESULTS.'
            : res.summary;
      });
    } catch (e) {
      debugPrint('Web page read failed: $e');
    }
  }

  Future<void> _use() async {
    _poll?.cancel();
    if (_pageText.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final r = await widget.app.onlineLookupFromPage(widget.marking, _pageText);
    if (mounted) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final br = Theme.of(context).brightness;
    final r = _result;
    final colour = DcovColors.forBanner(r == null || r.components.isEmpty ? 'GREY'
        : r.chineseFound ? 'RED' : 'YELLOW', br);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Web search')),
        actions: [
          IconButton(tooltip: context.tr('Read the results again'),
              onPressed: _web == null ? null : _read, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: Column(children: [
        if (_progress > 0 && _progress < 100) LinearProgressIndicator(value: _progress / 100),
        Expanded(child: _web == null
            ? Center(child: Padding(padding: const EdgeInsets.all(24),
                child: Text(context.tr(_status), textAlign: TextAlign.center)))
            : WebViewWidget(controller: _web!)),
        Material(
          elevation: 8,
          color: t.panel,
          child: SafeArea(top: false, child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (r != null && r.components.isNotEmpty)
                Text(r.verdict.headline, style: TextStyle(fontWeight: FontWeight.w800, color: colour, fontSize: 15)),
              Text(context.tr(_status), style: TextStyle(fontSize: 12.5, color: t.ink2)),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _use,
                icon: const Icon(Icons.check_rounded),
                label: Text(context.tr('USE RESULTS IN THE CHECK')))),
            ]),
          )),
        ),
      ]),
    );
  }
}
