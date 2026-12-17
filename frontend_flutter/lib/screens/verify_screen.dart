import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:vibration/vibration.dart';
import 'component_check_screen.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/marking.dart';
import '../services/matching.dart';
import '../services/ocr_ranking.dart';
import '../services/ocr_service.dart';
import '../services/online_lookup.dart';
import '../l10n/strings.dart';
import '../widgets/photo_source.dart';
import '../services/pdf_reports.dart';
import '../widgets/report_meta_dialog.dart';
import '../theme/dcov_theme.dart';
import '../widgets/online_lookup_card.dart';
import 'web_lookup_screen.dart';
import '../widgets/verdict_widgets.dart';

/// How the Verify tab should start when opened from Home or the Catalogue.
enum VerifyStart { none, type, scan, photo }

class VerifyScreen extends StatefulWidget {
  final AppState app;
  /// Marking to check straight away (e.g. a row tapped in the Catalogue).
  final String initialMarking;
  final VerifyStart start;
  const VerifyScreen({super.key, required this.app, this.initialMarking = '',
      this.start = VerifyStart.none});
  @override
  State<VerifyScreen> createState() => _VerifyScreenState();
}

class _VerifyScreenState extends State<VerifyScreen> {
  final _controller = TextEditingController();
  /// Other lines printed on the package (country / lot / site codes). Feeds
  /// the anti-remark marking check; optional for typed entries.
  final _extraLines = TextEditingController();
  final _focus = FocusNode();
  VerifyOutcome? _outcome;
  bool _busy = false;

  // Online lookup (items not in the catalogue) - see services/online_lookup.dart.
  OnlineLookupResult? _online;
  bool _onlineBusy = false;
  String? _onlineError;
  /// The photo behind the current result, if it came from the camera: an
  /// online lookup then sends the picture, not just the marking text.
  Uint8List? _photo;
  String _lastRaw = '';
  /// Bumped on every new verification so a slow lookup for an earlier item
  /// never lands on a newer result.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialMarking.trim().isEmpty && widget.start == VerifyStart.none) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.initialMarking.trim().isNotEmpty) {
        _controller.text = widget.initialMarking;
        _runVerify(widget.initialMarking);
        return;
      }
      switch (widget.start) {
        case VerifyStart.scan: _scanCode(); break;
        case VerifyStart.photo: _photographChip(); break;
        case VerifyStart.type: _focus.requestFocus(); break;
        case VerifyStart.none: break;
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _extraLines.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _verifyTyped() {
    _photo = null;
    final extra = _extraLines.text.trim();
    _runVerify(_controller.text,
        ocrText: extra.isEmpty ? '' : '${_controller.text.trim()}\n$extra');
  }

  Future<void> _runVerify(String raw, {String mode = 'manual', String ocrText = '',
      String imageRef = '', String symbology = ''}) async {
    if (raw.trim().isEmpty) return;
    _generation++;
    _photoLines = null;
    _lastRaw = raw;
    _codeIsSerial = false;
    _otherLineChecks = null;
    setState(() {
      _busy = true;
      _online = null;
      _onlineError = null;
      _onlineBusy = false;
    });
    VerifyOutcome outcome;
    try {
      outcome = await widget.app.verify(raw, mode: mode, ocrText: ocrText,
          imageRef: imageRef, symbology: symbology);
    } catch (e) {
      // verify() handles network failure itself; anything reaching here is a
      // genuine fault - report it instead of leaving the spinner running.
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Verification failed: $e')));
      }
      return;
    }
    if (outcome.verdict.vibrate) {
      // vibration has no Windows/Linux/web implementation - never let a
      // missing platform channel break the verify flow itself.
      try {
        if (await Vibration.hasVibrator()) {
          Vibration.vibrate(pattern: [0, 90, 60, 90, 60, 180]);
        }
      } catch (_) {/* not supported on this platform - the banner still shows */}
    }
    if (!mounted) return;
    setState(() {
      _outcome = outcome;
      _busy = false;
    });
    // Not in the catalogue: check the maker table at once (offline), and the
    // web too when automatic web search is on (Settings > Origin lookup).
    if (ocrText.trim().isNotEmpty) _checkOtherLines(raw, ocrText);
    if (outcome.verdict.result == 'not_found') {
      // A barcode on a module usually holds a serial / lot number, not the
      // part number. Searching the web for it only wastes a search, so check
      // the offline maker table only and tell the inspector what to do.
      final codeScan = mode == 'barcode' || mode == 'qr';
      if (codeScan && !isPartNumberLike(raw.split(RegExp(r'\s')).first)) {
        setState(() => _codeIsSerial = true);
        _searchOnline(web: false);
      } else {
        _searchOnline(web: widget.app.onlineAutoSearch);
      }
    }
  }

  bool _codeIsSerial = false;

  Widget _serialHint(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.14),
        border: Border.all(color: Colors.amber.shade700),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, color: Colors.amber.shade800),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr('This code is a serial / lot number, not the part number'),
              style: TextStyle(fontWeight: FontWeight.w800, color: t.ink)),
          const SizedBox(height: 4),
          Text(context.tr('Barcodes and 2-D codes on modules (u-blox, Quectel, ...) usually carry '
              'the serial number for traceability, so they are not in any catalogue. The scan '
              'itself worked. Tap CHIP PHOTO and photograph the printed label, or type the top '
              'line of the label (for example NEO-M8P-0-11).'),
              style: TextStyle(fontSize: 12.5, color: t.ink2, height: 1.3)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton.tonalIcon(onPressed: _photographChip,
                icon: const Icon(Icons.photo_camera_rounded, size: 18),
                label: Text(context.tr('CHIP PHOTO'))),
            OutlinedButton.icon(onPressed: () { _controller.clear(); _focus.requestFocus(); },
                icon: const Icon(Icons.keyboard_rounded, size: 18),
                label: Text(context.tr('TYPE THE LABEL'))),
          ]),
        ])),
      ]),
    );
  }

  Future<void> _searchOnline({bool web = true}) async {
    final gen = _generation;
    setState(() { _onlineBusy = true; _onlineError = null; });
    OnlineLookupResult? r;
    String? err;
    try {
      r = await widget.app.onlineLookupMarking(_lastRaw, web: web);
    } catch (e) {
      err = e.toString();
    }
    if (!mounted || gen != _generation) return;
    if (r != null && r.chineseFound) {
      try {
        if (await Vibration.hasVibrator()) {
          Vibration.vibrate(pattern: [0, 300, 120, 300, 120, 300, 120, 600]);
        }
      } catch (_) {/* no vibrator on this platform */}
    }
    if (!mounted || gen != _generation) return;
    setState(() { _onlineBusy = false; _online = r; _onlineError = err; });
  }

  // ---- photo of a board / module: check every marking read from it -------- //
  List<PhotoLine>? _photoLines;
  bool _photoBusy = false;

  /// Every marking the on-device OCR read from the photo is checked against
  /// the catalogue and the offline maker table first (instant, no network);
  /// then the web is searched only for those still unknown. The photo itself
  /// never leaves the phone - only the marking text is searched.
  Future<void> _checkPhoto(Uint8List bytes, List<String> markings) async {
    final gen = ++_generation;
    final lines = <PhotoLine>[];
    setState(() {
      _photo = bytes; _outcome = null; _online = null; _onlineError = null;
      _otherLineChecks = null;
      _photoLines = lines; _photoBusy = true;
    });
    final ok = await _checkMarkings(markings, lines, gen);
    if (!ok) return;
    final app = widget.app;
    final red = lines.any((l) => l.isRed);
    if (red) {
      app.pushNotification(level: 'error', title: 'Chinese origin found in photo',
          body: lines.where((l) => l.isRed).map((l) => l.marking).join(', '),
          route: 'history');
      try {
        if (await Vibration.hasVibrator()) {
          Vibration.vibrate(pattern: [0, 300, 120, 300, 120, 300, 120, 600]);
        }
      } catch (_) {/* no vibrator on this platform */}
    }
    if (!mounted || gen != _generation) return;
    setState(() => _photoBusy = false);
  }

  /// Shared by the photo check and the "other lines" check. Returns false if
  /// the screen moved on to another check meanwhile.
  Future<bool> _checkMarkings(List<String> markings, List<PhotoLine> lines, int gen) async {
    final app = widget.app;
    bool live() => mounted && gen == _generation;
    final list = markings.map((e) => e.trim()).where((e) => e.length >= 2).toSet().take(25);
    // 1. Catalogue + offline maker table for every marking: instant.
    for (final m in list) {
      final (_, v) = app.quickCheck(m);
      final line = PhotoLine(m, v);
      if (v.result == 'not_found') {
        try {
          line.online = await app.onlineLookupMarking(m, web: false, notify: false);
        } catch (_) {/* stays catalogue-only */}
      }
      lines.add(line);
      if (!live()) return false;
      setState(() {});
    }
    _sortLines(lines);
    // 2. Web search only for what is still unknown, spaced out so DuckDuckGo
    // does not take a burst of searches for a robot.
    if (app.onlineAutoSearch) {
      // Part-number-shaped markings first: they are the most searchable.
      final unknown = [
        ...lines.where((l) => _unidentified(l) && isPartNumberLike(l.marking)),
        ...lines.where((l) => _unidentified(l) && !isPartNumberLike(l.marking)),
      ].take(8).toList();
      for (var i = 0; i < unknown.length; i++) {
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 1500));
        if (!live()) return false;
        try {
          unknown[i].online = await app.onlineLookupMarking(unknown[i].marking, notify: false);
        } catch (_) {}
        if (!live()) return false;
        setState(() {});
      }
      _sortLines(lines);
    }
    return live();
  }

  static bool _unidentified(PhotoLine l) =>
      l.catalogue.result == 'not_found' && (l.online?.components.isEmpty ?? true);

  /// Chinese first, then identified, then the rest (reading order kept).
  static void _sortLines(List<PhotoLine> lines) {
    int rank(PhotoLine l) => l.isRed ? 0 : _unidentified(l) ? 2 : 1;
    final order = {for (var i = 0; i < lines.length; i++) lines[i]: i};
    lines.sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
  }

  /// Google inside the app for one marking of a photo / other-lines check.
  Future<void> _googleLine(PhotoLine line) async {
    final gen = _generation;
    final r = await Navigator.of(context).push<OnlineLookupResult>(MaterialPageRoute(
        builder: (_) => WebLookupScreen(app: widget.app, marking: line.marking)));
    if (r == null || !mounted || gen != _generation) return;
    setState(() {
      line.online = r;
      if (_photoLines != null) _sortLines(_photoLines!);
      if (_otherLineChecks != null) _sortLines(_otherLineChecks!);
    });
    if (r.chineseFound) {
      try {
        if (await Vibration.hasVibrator()) {
          Vibration.vibrate(pattern: [0, 300, 120, 300, 120, 300, 120, 600]);
        }
      } catch (_) {}
    }
  }

  /// Google, one marking after another, for every line still not identified.
  /// Back skips a marking; USE RESULTS keeps what was read.
  Future<void> _googleAll(List<PhotoLine> lines) async {
    final gen = _generation;
    for (final l in lines.where(_unidentified).take(10).toList()) {
      if (!mounted || gen != _generation) return;
      final r = await Navigator.of(context).push<OnlineLookupResult>(MaterialPageRoute(
          builder: (_) => WebLookupScreen(app: widget.app, marking: l.marking)));
      if (!mounted || gen != _generation) return;
      if (r != null) setState(() => l.online = r);
    }
    if (!mounted || gen != _generation) return;
    setState(() => _sortLines(lines));
  }

  // ---- other lines of a typed / photographed marking ---------------------- //
  List<PhotoLine>? _otherLineChecks;
  bool _otherBusy = false;

  /// Each word of the other lines (maker name, second code, lot ...) is
  /// checked too: any of them can show the maker or a Chinese link.
  Future<void> _checkOtherLines(String main, String ocrText) async {
    final gen = _generation;
    final mainKey = normalizePart(main);
    final words = <String>[];
    for (final w in ocrText.toUpperCase().split(RegExp(r'[\s,;]+'))) {
      final k = w.replaceFirst(RegExp(r'^(LOT|L/N|LN|S/N|SN|P/N|PN)[:#.]'), '')
          .replaceAll(RegExp(r'[^A-Z0-9\-]'), '');
      final n = normalizePart(k);
      if (n.length < 3 || n == mainKey || mainKey.contains(n)) continue;
      if (RegExp(r'^\d{1,4}$').hasMatch(n) || classifyMarking(n) == 'noise') continue;
      if (!words.contains(k)) words.add(k);
    }
    if (words.isEmpty) return;
    final lines = <PhotoLine>[];
    setState(() { _otherLineChecks = lines; _otherBusy = true; });
    final ok = await _checkMarkings(words, lines, gen);
    if (!ok) return;
    setState(() => _otherBusy = false);
  }

  static bool get _cameraScanSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  Future<void> _scanCode() async {
    if (!_cameraScanSupported) {
      // mobile_scanner has no Windows/Linux camera implementation. A USB or
      // Bluetooth barcode scanner works anywhere: it types into the field.
      _focus.requestFocus();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          duration: Duration(seconds: 6),
          content: Text('Camera barcode scanning is not available on this platform. '
              'Use a USB/Bluetooth barcode scanner (it types into the marking field), '
              'or type the code.')));
      return;
    }
    final result = await Navigator.of(context).push<(String, String)>(
      MaterialPageRoute(builder: (_) => const _CodeScannerPage()),
    );
    if (result != null) {
      _controller.text = result.$1.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
      _extraLines.clear();
      _photo = null;
      _runVerify(result.$1, mode: result.$2 == 'qrCode' ? 'qr' : 'barcode',
          symbology: result.$2);
    }
  }

  Future<void> _photographChip() async {
    final file = await pickPhoto(context, title: 'Photograph a chip or PCB');
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    _showOcrSheet(bytes, file.path);
  }

  void _showOcrSheet(Uint8List bytes, String path) {
    showModalBottomSheet(
      context: context, isScrollControlled: true,
      builder: (_) => _OcrUploadSheet(
        app: widget.app, bytes: bytes, path: path,
        onCheckAll: (markings) {
          Navigator.pop(context);
          _checkPhoto(bytes, markings);
        },
        onResolved: (raw, fullText, imageRef) {
          Navigator.pop(context);
          _photo = bytes;
          _controller.text = raw;
          // Show what OCR read so the inspector can see/correct the other lines.
          _extraLines.text = fullText;
          _runVerify(raw, mode: 'ocr', ocrText: fullText, imageRef: imageRef);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final samples = _sampleChips(widget.app.catalog.index);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _EntryCard(
          controller: _controller, extraLines: _extraLines, focus: _focus, busy: _busy,
          onVerify: _verifyTyped,
          onScan: _scanCode, onPhoto: _photographChip,
          onPart: () => startComponentPhotoCheck(context, widget.app),
          catalogCount: widget.app.catalog.count,
        ),
        // Wrapped in its own AnimatedBuilder rather than the whole screen -
        // activeInspectionId can change from the Inspections screen while
        // this one stays mounted underneath the bottom nav's IndexedStack,
        // and this is the one piece of UI here that depends on AppState
        // rather than this widget's own local _busy/_outcome state.
        AnimatedBuilder(
          animation: widget.app,
          builder: (context, _) => widget.app.activeInspectionId == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      border: Border.all(color: DcovColors.forBanner(
                          'GREEN', Theme.of(context).brightness)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(children: [
                      Icon(Icons.radio_button_checked, size: 13,
                          color: DcovColors.forBanner('GREEN', Theme.of(context).brightness)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(
                          'Scans tagged to ${widget.app.activeInspectionNumber}',
                          style: const TextStyle(fontSize: 12))),
                      TextButton(
                          // Same fix as the VERIFY/CLEAR button crashes -
                          // this Row sits under a Column
                          // (crossAxisAlignment: start) that can hand it
                          // unbounded constraints; an explicit style with
                          // minimumSize is the proven fix in this codebase,
                          // applied here pre-emptively rather than waiting
                          // for this specific button to crash on tap.
                          style: TextButton.styleFrom(minimumSize: const Size(50, 32)),
                          onPressed: widget.app.clearActiveInspection,
                          child: const Text('STOP', style: TextStyle(fontSize: 11))),
                    ]),
                  ),
                ),
        ),
        const SizedBox(height: 14),
        Card(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('DEMO MARKINGS \u2014 TAP TO TRY'), style: dcovLabel(t.silk)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: samples.map((s) => OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () {
                _controller.text = s.$1; _extraLines.clear(); _photo = null; _runVerify(s.$1);
              },
              child: Text.rich(TextSpan(children: [
                TextSpan(text: s.$1, style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 12)),
                TextSpan(text: '  \u00b7 ${s.$2}', style: TextStyle(color: t.silk, fontSize: 12)),
              ])),
            )).toList()),
          ]),
        )),
        if (_outcome == null && _photoLines != null) ...[
          const SizedBox(height: 14),
          if (_photo != null) ClipRRect(borderRadius: BorderRadius.circular(12),
              child: Image.memory(_photo!, height: 160, fit: BoxFit.contain)),
          const SizedBox(height: 8),
          PhotoCheckCard(lines: _photoLines!, busy: _photoBusy,
              onGoogle: _googleLine, onGoogleAll: () => _googleAll(_photoLines!)),
        ],
        if (_outcome != null) ...[
          const SizedBox(height: 14),
          _StatusStrip(outcome: _outcome!),
          const SizedBox(height: 8),
          VerdictBanner(verdict: _outcome!.verdict),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: _exportPdf,
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
              label: Text(context.tr('PDF REPORT')))),
          if (_codeIsSerial && _outcome!.verdict.result == 'not_found') ...[
            const SizedBox(height: 14),
            _serialHint(context),
          ],
          if (_online != null || _onlineBusy || _onlineError != null ||
              const {'not_found', 'unknown_origin'}.contains(_outcome!.verdict.result)) ...[
            const SizedBox(height: 14),
            _onlineCard(),
          ],
          const SizedBox(height: 14),
          if (_otherLineChecks != null && _otherLineChecks!.isNotEmpty) ...[
            PhotoCheckCard(lines: _otherLineChecks!, busy: _otherBusy, title: 'OTHER LINES CHECKED',
                onGoogle: _googleLine, onGoogleAll: () => _googleAll(_otherLineChecks!)),
            const SizedBox(height: 14),
          ],
          _EvidenceCard(outcome: _outcome!),
          if (_outcome!.marking.findings.isNotEmpty) ...[
            const SizedBox(height: 14),
            _MarkingFindingsCard(analysis: _outcome!.marking),
          ],
          const SizedBox(height: 14),
          ReadoutPanel(
            asRead: normalizeMarking(_outcome!.entry.raw), searched: _outcome!.match.normalizedInput,
            elapsedMs: _outcome!.elapsedMs, method: _outcome!.match.method,
            score: _outcome!.match.score, trace: _outcome!.match.trace,
          ),
          const SizedBox(height: 14),
          _ComponentCard(match: _outcome!.match),
        ],
      ]),
    );
  }

  Future<void> _exportPdf() async {
    final o = _outcome;
    if (o == null) return;
    final app = widget.app;
    final meta = await askReportMeta(context, app, subjectLabel: 'Drone / item ID');
    if (meta == null) return;
    final v = o.verdict;
    final c = o.match.component;
    String f(String k) => c?[k]?.toString() ?? '';
    final rec = CheckRecord(
      marking: o.entry.raw, banner: v.banner, headline: v.headline,
      explanation: bannerSubFor(v), action: v.escalate ? 'Escalate. ${v.escalationNote}' : v.action,
      component: f('component_name'), manufacturer: f('manufacturer'),
      country: f('country_of_origin'), subsystem: f('drone_subsystem'),
      criticality: v.criticality.isNotEmpty ? v.criticality : f('criticality'),
      method: o.match.method, score: o.match.score,
      evidence: v.evidenceDetail.isNotEmpty ? v.evidenceDetail : v.originEvidence,
      online: _online == null ? '' : '${_online!.verdict.headline}. ${_online!.summary}',
      scanId: o.scanId, at: o.at,
    );
    final bytes = await buildCheckPdf(rec, meta, logoVariant: app.appIcon);
    await sharePdf(bytes, 'TrishaktiKavach_check_${o.entry.raw}');
  }

  Widget _onlineCard() => OnlineLookupCard(
        result: _online, busy: _onlineBusy, error: _onlineError,
        marking: _lastRaw,
        onSearch: _lastRaw.trim().isNotEmpty ? () => _searchOnline() : null,
        onSearchHere: _lastRaw.trim().isNotEmpty ? _searchHere : null,
      );

  Future<void> _searchHere() async {
    final gen = _generation;
    final r = await Navigator.of(context).push<OnlineLookupResult>(MaterialPageRoute(
        builder: (_) => WebLookupScreen(app: widget.app, marking: _lastRaw)));
    if (r == null || !mounted || gen != _generation) return;
    if (r.chineseFound) {
      try {
        if (await Vibration.hasVibrator()) {
          Vibration.vibrate(pattern: [0, 300, 120, 300, 120, 300, 120, 600]);
        }
      } catch (_) {}
    }
    if (!mounted || gen != _generation) return;
    setState(() { _online = r; _onlineError = null; });
  }

  List<(String, String)> _sampleChips(ComponentIndex index) {
    ComponentRow? pick(String v) => index.rows.cast<ComponentRow?>().firstWhere(
        (r) => r?['is_chinese'] == v && ((r?['chip_number'] as String?)?.length ?? 0) > 5,
        orElse: () => null);
    final out = <(String, String)>[];
    final cn = pick('YES');
    final nc = pick('NO');
    final unk = pick('UNKNOWN');
    if (cn != null) {
      out.add((cn['chip_number'] as String, 'Chinese'));
    }
    if (nc != null) {
      out.add(((nc['chip_number'] as String?)?.isNotEmpty == true
          ? nc['chip_number'] as String : nc['part_number'] as String, 'Non-Chinese'));
    }
    if (unk != null) {
      out.add((unk['chip_number'] as String, 'Unknown'));
    }
    out.add(('stm32 f3o2-c8t6', 'OCR misread'));
    out.add(('STM32G4A1KCU6 GQ23J 1B9U', 'With lot code'));
    out.add(('SN74LVC1G08', 'Not in catalogue'));
    return out;
  }
}

class _EntryCard extends StatelessWidget {
  final TextEditingController controller;
  final TextEditingController extraLines;
  final FocusNode focus;
  final bool busy;
  final VoidCallback onVerify, onScan, onPhoto, onPart;
  final int catalogCount;
  const _EntryCard({required this.controller, required this.extraLines, required this.focus,
      required this.busy,
      required this.onVerify, required this.onScan, required this.onPhoto, required this.onPart, required this.catalogCount});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(gradient: t.heroGradient, borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.memory_rounded, color: Colors.white, size: 26)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr('Check a component'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(context.tr('Type the marking as etched, or scan / photograph it. '
                 'Case, spaces and dashes are ignored.'),
                style: TextStyle(fontSize: 12.5, color: t.ink2, height: 1.35)),
          ])),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(
            controller: controller, focusNode: focus,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 16, letterSpacing: 1),
            decoration: const InputDecoration(hintText: 'STM32F302C8T6'),
            onSubmitted: (_) => onVerify(),
          )),
          const SizedBox(width: 8),
          ElevatedButton(
              // Was `SizedBox(height: 52, child: ElevatedButton(...))` -
              // a real runtime crash, not a lint: inside a Row, a SizedBox
              // with only `height` set passes UNBOUNDED width through to
              // its child (Row gives non-Expanded children maxWidth:
              // infinity), and ElevatedButton's internal layout cannot
              // resolve an infinite width - "BoxConstraints forces an
              // infinite width" the moment this screen first rendered.
              // Sizing via the button's own style avoids the whole
              // class of bug: the button computes its own bounded
              // intrinsic width instead of inheriting the Row's.
              style: ElevatedButton.styleFrom(minimumSize: const Size(64, 52)),
              onPressed: busy ? null : onVerify,
              child: busy
                  ? const SizedBox(width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(context.tr('VERIFY'))),
        ]),
        const SizedBox(height: 8),
        TextField(
          controller: extraLines,
          minLines: 1, maxLines: 3,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 13, letterSpacing: 0.5),
          decoration: InputDecoration(
            isDense: true,
            labelText: context.tr('Other lines (optional)'),
            hintText: 'e.g.  CHN 30 2B1',
            helperText: context.tr('Country and site codes are cross-checked to catch re-marked chips.'),
            helperMaxLines: 2,
          ),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _ActionTile(icon: Icons.qr_code_scanner_rounded, label: context.tr('SCAN CODE'),
              caption: context.tr('Barcode or QR'), onTap: onScan)),
          const SizedBox(width: 10),
          Expanded(child: _ActionTile(icon: Icons.photo_camera_rounded, label: context.tr('CHIP PHOTO'),
              caption: context.tr('Reads the printed text'), onTap: onPhoto)),
        ])),
        const SizedBox(height: 10),
        _ActionTile(icon: Icons.add_a_photo_rounded, label: context.tr('PHOTOGRAPH WHOLE PART'),
            caption: context.tr('Motor, GPS, flight controller, remote, gimbal, propeller...'),
            onTap: onPart),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.storage_rounded, size: 15, color: t.silk),
          const SizedBox(width: 6),
          Expanded(child: Text('$catalogCount records loaded \u00b7 works with no network. Nothing you '
               'type leaves this device unless you are signed in and online.',
              style: TextStyle(fontSize: 11.5, color: t.ink2))),
        ]),
      ]),
    ));
  }
}

/// Large tappable tile with an icon on a tinted accent square.
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String label, caption;
  final VoidCallback onTap;
  const _ActionTile({required this.icon, required this.label, required this.caption,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: t.accent.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(children: [
            Icon(icon, color: t.accent, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, maxLines: 2, softWrap: true, overflow: TextOverflow.visible,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.ink, height: 1.15)),
              const SizedBox(height: 2),
              Text(caption, maxLines: 2, softWrap: true, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: t.ink2, height: 1.2)),
            ])),
          ]),
        ),
      ),
    );
  }
}

class _ComponentCard extends StatelessWidget {
  final MatchResult match;
  const _ComponentCard({required this.match});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = match.component;
    if (c == null) {
      return Card(child: Padding(padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('NO RECORD', style: dcovLabel(t.silk)),
          const SizedBox(height: 8),
          Text(
            ['conflict', 'ambiguous_prefix', 'ambiguous_fuzzy'].contains(match.method)
                ? 'The catalogue holds more than one candidate and they do not agree. '
                  'Pick the correct record by eye, or refer it for adjudication.'
                : 'Photograph the package, note where it was fitted, and queue it for '
                  'the database manager. An unknown part is a gap in the catalogue, not a pass.',
            style: TextStyle(fontSize: 13, color: t.ink2)),
          if (match.notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...match.notes.map((n) => Padding(padding: const EdgeInsets.only(bottom: 4),
                child: Text('\u2022 $n', style: TextStyle(fontSize: 12, color: t.ink2)))),
          ],
        ]),
      ));
    }
    final comp = Component.fromMap(c);
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('CATALOGUE RECORD', style: dcovLabel(t.silk)),
        const SizedBox(height: 8),
        Text(comp.componentName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(children: [
          Tag(comp.componentId),
          if (comp.criticality == 'CRITICAL') const Tag('Critical subsystem', critical: true)
          else Tag(comp.criticality),
          if (comp.militaryGrade == 'YES') const Tag('Mil grade'),
        ]),
        SpecList(specs: [
          MapEntry('Marking', comp.chipNumber.isNotEmpty ? comp.chipNumber : comp.partNumber),
          MapEntry('Manufacturer', comp.manufacturer),
          MapEntry('Country of origin', comp.countryOfOrigin.isEmpty ? 'Not established' : comp.countryOfOrigin),
          MapEntry('Subsystem', comp.droneSubsystem),
          MapEntry('Function', comp.function),
          MapEntry('Acceptance policy', comp.criticalityPolicy),
          MapEntry('Found in', comp.supplier),
          MapEntry('Remarks', comp.remarks),
          MapEntry('Evidence', comp.verificationSource),
          MapEntry('Confidence', '${comp.confidenceScore.toStringAsFixed(0)}%'),
          MapEntry('Barcode', comp.barcode),
        ]),
        if (comp.alternatives.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('APPROVED ALTERNATIVES', style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
              letterSpacing: 1.4, color: t.silk)),
          const SizedBox(height: 6),
          ...comp.alternatives.map((a) => Padding(padding: const EdgeInsets.only(bottom: 2),
              child: Text(a, style: const TextStyle(fontSize: 13)))),
        ],
        if (match.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          ...match.notes.map((n) => Padding(padding: const EdgeInsets.only(bottom: 4),
              child: Text('\u2022 $n', style: TextStyle(fontSize: 12, color: t.ink2)))),
        ],
      ]),
    ));
  }
}

/// Full-screen barcode/QR reader. Pops with (payload, symbology).
class _CodeScannerPage extends StatefulWidget {
  const _CodeScannerPage();
  @override
  State<_CodeScannerPage> createState() => _CodeScannerPageState();
}

class _CodeScannerPageState extends State<_CodeScannerPage> {
  final _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.code39,
      BarcodeFormat.code93, BarcodeFormat.ean13, BarcodeFormat.ean8,
      BarcodeFormat.upcA, BarcodeFormat.upcE, BarcodeFormat.dataMatrix,
      BarcodeFormat.pdf417, BarcodeFormat.aztec, BarcodeFormat.itf,
    ],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _handled = false;
  List<Barcode> _choices = const [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(Barcode b) {
    if (_handled) return;
    _handled = true;
    Navigator.pop(context, (b.rawValue ?? '', b.format.name));
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final codes = capture.barcodes.where((b) => (b.rawValue ?? '').isNotEmpty).toList();
    if (codes.isEmpty) return;
    final distinct = <String, Barcode>{for (final b in codes) b.rawValue!: b};
    if (distinct.length == 1) {
      _finish(codes.first);
    } else {
      // Several codes in view (reel label: part no., lot, qty...). Do not
      // guess which one is the component - let the inspector pick.
      setState(() => _choices = distinct.values.toList());
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SCAN CODE'), actions: [
        IconButton(icon: const Icon(Icons.flash_on), tooltip: 'Torch',
            onPressed: () => _controller.toggleTorch()),
      ]),
      body: Stack(children: [
        MobileScanner(controller: _controller, onDetect: _onDetect),
        // Permission denied / camera busy / unsupported: explain instead of a
        // black screen. Read from the controller state (stable across
        // mobile_scanner 5-7), not the version-specific errorBuilder.
        ValueListenableBuilder<MobileScannerState>(
          valueListenable: _controller,
          builder: (context, state, _) {
            final err = state.error;
            if (err == null) return const SizedBox.shrink();
            final denied = err.errorCode == MobileScannerErrorCode.permissionDenied;
            return Container(
              color: Theme.of(context).scaffoldBackgroundColor,
              padding: const EdgeInsets.all(24),
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(denied ? Icons.no_photography : Icons.error_outline, size: 40),
                const SizedBox(height: 12),
                Text(denied ? 'Camera permission denied' : 'Camera not available',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(denied
                    ? 'Allow camera access in Settings > Apps > Trishakti Kavach > Permissions, then '
                      'come back. You can also type the code or use a USB/Bluetooth scanner.'
                    : 'The camera could not be started (${err.errorCode.name}). Close other '
                      'camera apps and try again, or type the code.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                OutlinedButton(onPressed: () => Navigator.pop(context),
                    child: const Text('BACK')),
                if (!denied) TextButton(onPressed: () => _controller.start(),
                    child: const Text('RETRY')),
              ]),
            );
          },
        ),
        if (_choices.isNotEmpty)
          Positioned(left: 0, right: 0, bottom: 0, child: Material(
            color: Theme.of(context).cardColor,
            child: SafeArea(top: false, child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Several codes detected - choose the one to verify:',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (final b in _choices)
                  ListTile(dense: true,
                      title: Text(b.rawValue!.replaceAll(RegExp(r'[\x00-\x1f]'), ' '),
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'RobotoMono')),
                      subtitle: Text(b.format.name),
                      onTap: () => _finish(b)),
                TextButton(onPressed: () {
                  setState(() => _choices = const []);
                  _controller.start();
                }, child: const Text('SCAN AGAIN')),
              ]),
            )),
          )),
      ]),
    );
  }
}

/// Bottom sheet for photo-based lookup: on-device OCR (ML Kit, Android/iOS,
/// no network) runs immediately; server OCR (Tesseract ensemble) is offered
/// as a second opinion when the server is reachable. The inspector always
/// confirms or corrects the marking before it is verified - OCR never
/// silently picks the part number.
class _OcrUploadSheet extends StatefulWidget {
  final AppState app;
  final Uint8List bytes;
  final String path;
  final void Function(String raw, String fullText, String imageRef) onResolved;
  /// Identify the photo online instead (modules, PCBs, unmarked parts).
  /// Check every marking read from the photo (boards, modules).
  final void Function(List<String> markings) onCheckAll;
  const _OcrUploadSheet({required this.app, required this.bytes, required this.path,
      required this.onResolved, required this.onCheckAll});
  @override
  State<_OcrUploadSheet> createState() => _OcrUploadSheetState();
}

class _OcrUploadSheetState extends State<_OcrUploadSheet> {
  bool _deviceBusy = false;
  bool _serverBusy = false;
  String? _error;
  List<String> _candidates = [];
  List<String> _otherText = [];
  List<String> _warnings = [];
  String _fullText = '';
  String _source = '';
  String _imageRef = '';
  final _manual = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Post-frame: setState may not be called while initState is running.
    if (OnDeviceOcr.supported) {
      _deviceBusy = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _runDeviceOcr());
    }
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  /// Everything worth checking: part numbers first, then maker names, codes
  /// and other words (any of them can reveal a Chinese link), then what the
  /// inspector typed. Bare short numbers and 1-2 letter fragments are left out.
  List<String> get _allMarkings {
    final out = <String>[];
    void add(String m) {
      final v = m.trim();
      if (v.isEmpty || out.contains(v)) return;
      out.add(v);
    }
    for (final c in _candidates) { add(c); }
    for (final c in _otherText) {
      final v = c.trim();
      if (v.length < 3 || RegExp(r'^\d{1,4}$').hasMatch(v)) continue;
      add(v);
    }
    add(_manual.text);
    return out.take(25).toList();
  }

  void _apply(RankedOcr r, String source) {
    _candidates = r.partNumbers;
    _otherText = r.otherText;
    _warnings = r.warnings;
    _fullText = r.fullText;
    _source = source;
    // Pre-fill only when exactly one part number is evident. With several,
    // the inspector must choose.
    if (r.partNumbers.isNotEmpty && !r.multipleParts && _manual.text.isEmpty) {
      _manual.text = r.partNumbers.first;
    }
  }

  Future<void> _runDeviceOcr() async {
    setState(() { _deviceBusy = true; _error = null; });
    final r = await OnDeviceOcr.read(widget.path);
    if (!mounted) return;
    setState(() { _deviceBusy = false; _apply(r, 'on-device OCR'); });
  }

  Future<void> _runServerOcr() async {
    setState(() { _serverBusy = true; _error = null; });
    try {
      await widget.app.ensureFreshToken();
      final result = await widget.app.api.scanImage(
        clientUuid: 'img-${DateTime.now().microsecondsSinceEpoch}',
        imageBytes: widget.bytes, filename: 'chip.jpg', deviceId: widget.app.store.deviceId,
        autoLookup: false, inspectionId: widget.app.serverInspectionId,
      );
      final ocr = (result['ocr'] as Map?)?.cast<String, dynamic>() ?? const {};
      final all = ((ocr['candidates'] as List?) ?? const []).map((e) => e.toString()).toList();
      final cands = all.where(isPartNumberLike).toList();
      final full = ocr['full_text']?.toString() ?? '';
      final warns = ((ocr['warnings'] as List?) ?? const []).map((e) => e.toString()).toList();
      if (!mounted) return;
      setState(() {
        _serverBusy = false;
        _imageRef = result['image_path']?.toString() ?? '';
        _candidates = cands;
        _otherText = all.where((c) => !isPartNumberLike(c)).toList();
        _fullText = full;
        _warnings = warns;
        _source = 'server OCR';
        final best = ocr['best']?.toString() ?? '';
        if (best.isNotEmpty && ocr['multiple_parts'] != true) _manual.text = best;
      });
    } catch (e) {
      if (mounted) setState(() { _serverBusy = false; _error = 'Server OCR unavailable: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final yellow = DcovColors.forBanner('YELLOW', Theme.of(context).brightness);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        initialChildSize: 0.8, minChildSize: 0.5, maxChildSize: 0.95, expand: false,
        builder: (_, controller) => Container(
          decoration: BoxDecoration(color: t.panel,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12))),
          padding: const EdgeInsets.all(16),
          child: ListView(controller: controller, children: [
            ClipRRect(borderRadius: BorderRadius.circular(12),
                child: Image.memory(widget.bytes, height: 220, fit: BoxFit.contain)),
            const SizedBox(height: 12),
            if (_deviceBusy)
              const Row(children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10), Text('Reading marking on this device…'),
              ])
            else if (!OnDeviceOcr.supported)
              Text('On-device OCR is not available on this platform.',
                  style: TextStyle(color: t.ink2, fontSize: 12.5)),
            const SizedBox(height: 8),
            if (widget.app.online && widget.app.isLoggedIn)
              OutlinedButton.icon(
                onPressed: _serverBusy ? null : _runServerOcr,
                icon: _serverBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.document_scanner, size: 18),
                label: Text(_serverBusy ? 'READING…' : 'SECOND OPINION: SERVER OCR'))
            else
              Text(OnDeviceOcr.supported
                  ? 'Server OCR (second opinion) needs a signed-in connection to the server.'
                  : 'Offline - server OCR needs a connection. Type the marking below.',
                  style: TextStyle(color: t.ink2, fontSize: 12)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: yellow, fontSize: 12.5))),
            for (final w in _warnings) Padding(padding: const EdgeInsets.only(top: 6),
                child: Text('⚠ $w', style: TextStyle(color: yellow, fontSize: 12.5))),
            if (_candidates.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('${_candidates.length == 1 ? 'PART NUMBER FOUND' : 'PART NUMBERS FOUND - TAP THE ONE YOU ARE CHECKING'}'
                  '${_source.isEmpty ? '' : '  ·  ${_source.toUpperCase()}'}',
                  style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
                      letterSpacing: 1.4, color: t.silk)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: _candidates.map((c) => ActionChip(
                label: Text(c, style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 13,
                    fontWeight: FontWeight.w700)),
                onPressed: () => setState(() => _manual.text = c),
              )).toList()),
            ] else if (!_deviceBusy && _otherText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('No part number found in the text read. Type the top line printed on the chip, '
                  'or photograph it closer.', style: TextStyle(color: yellow, fontSize: 12.5)),
            ],
            if (_otherText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('OTHER TEXT READ - MAKER NAMES, CODES, WORDS (ALSO CHECKED BY CHECK ALL)',
                  style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
                      letterSpacing: 1.2, color: t.silk)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: _otherText.map((c) => ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(c, style: TextStyle(fontFamily: 'RobotoMono', fontSize: 11, color: t.ink2)),
                onPressed: () => setState(() => _manual.text = c),
              )).toList()),
            ],
            if (_fullText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('ALL LINES READ', style: TextStyle(fontFamily: 'RobotoMono', fontSize: 10,
                  letterSpacing: 1.4, color: t.silk)),
              const SizedBox(height: 4),
              Text(_fullText, style: const TextStyle(fontFamily: 'RobotoMono', fontSize: 12)),
            ],
            const SizedBox(height: 14),
            TextField(controller: _manual, textCapitalization: TextCapitalization.characters,
                style: const TextStyle(fontFamily: 'RobotoMono'),
                decoration: const InputDecoration(labelText: 'Marking to search (confirm or correct)')),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                if (_manual.text.trim().isNotEmpty) {
                  widget.onResolved(_manual.text.trim(), _fullText, _imageRef);
                }
              },
              child: const Text('VERIFY THIS MARKING')),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _candidates.isEmpty && _manual.text.trim().isEmpty ? null
                  : () => widget.onCheckAll(_allMarkings),
              icon: const Icon(Icons.grid_view, size: 18),
              label: Text(_allMarkings.length <= 1
                  ? 'CHECK THIS PHOTO'
                  : 'CHECK ALL ${_allMarkings.length} MARKINGS IN PHOTO')),
            const SizedBox(height: 4),
            Text('For a PCB, flight controller or module: every marking read from the photo '
                '(part numbers, maker names, codes) is checked against the catalogue, the maker '
                'table and the free origin lookup, because any of them can reveal a Chinese link. '
                'The photo stays on this phone; only the marking text is searched online.',
                style: TextStyle(fontSize: 11.5, color: t.ink2)),
          ]),
        ),
      ),
    );
  }
}

/// ONLINE VERIFIED / OFFLINE - PENDING SYNC / LOCAL ONLY, plus scan ID,
/// operator and time - so a device-only check is never mistaken for a
/// centrally recorded one.
class _StatusStrip extends StatelessWidget {
  final VerifyOutcome outcome;
  const _StatusStrip({required this.outcome});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final (label, band, icon) = switch (outcome.status) {
      ScanStatus.onlineVerified => ('ONLINE VERIFIED', 'GREEN', Icons.cloud_done),
      ScanStatus.pendingSync => ('OFFLINE — PENDING SYNCHRONISATION', 'YELLOW', Icons.cloud_queue),
      _ => ('LOCAL ONLY — NOT RECORDED CENTRALLY', 'GREY', Icons.cloud_off),
    };
    final c = DcovColors.forBanner(band, b);
    final when = DateFormat('yyyy-MM-dd HH:mm:ss').format(outcome.at);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(border: Border.all(color: c), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 16, color: c),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: TextStyle(color: c, fontFamily: 'RobotoMono',
              fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1))),
        ]),
        const SizedBox(height: 4),
        Text([
          'Scan ${outcome.scanId.isNotEmpty ? outcome.scanId : outcome.clientUuid.substring(0, 8)}',
          when,
          if (outcome.operator.isNotEmpty) 'operator ${outcome.operator}',
          outcome.serverVerdict != null ? 'server catalogue' : 'device catalogue',
        ].join('  ·  '), style: TextStyle(fontSize: 11.5, color: t.ink2)),
        if (outcome.status == ScanStatus.pendingSync)
          Text('Verdict computed on this device. It will be recorded on the server '
              'automatically when the connection returns.',
              style: TextStyle(fontSize: 11.5, color: t.ink2)),
        if (outcome.status == ScanStatus.localOnly && outcome.operator.isEmpty)
          Text('Not signed in: this result exists only on this device.',
              style: TextStyle(fontSize: 11.5, color: t.ink2)),
        if (outcome.syncError.isNotEmpty)
          Text(outcome.syncError, style: TextStyle(fontSize: 11.5, color: c)),
        if (outcome.repeatOf != null)
          Text('Repeat scan: the same marking was verified at '
              '${DateFormat('HH:mm:ss').format(outcome.repeatOf!.at)} '
              '(${outcome.repeatOf!.banner.isNotEmpty ? outcome.repeatOf!.banner : outcome.repeatOf!.result}). '
              'Recorded again as a separate scan.',
              style: TextStyle(fontSize: 11.5, color: t.ink2)),
        for (final n in outcome.serverNotes)
          Text('• $n', style: TextStyle(fontSize: 11.5, color: t.ink2)),
      ]),
    );
  }
}

/// Everything the verdict rests on, in one place: what was read, what it
/// matched, how, how confidently, where the origin claim comes from, and
/// what the configured policy says.
class _EvidenceCard extends StatelessWidget {
  final VerifyOutcome outcome;
  const _EvidenceCard({required this.outcome});

  static const _methodLabels = {
    'exact_code': 'Exact barcode/QR payload',
    'label_mpn': 'Reel/bag label - manufacturer part number',
    'normalized': 'Exact part number (case/spacing ignored)',
    'lot_code_stripped': 'Part number after discarding trailing lot/date code',
    'ocr_corrected': 'Single-character OCR correction',
    'ocr_folded': 'Multi-character OCR correction (approximate)',
    'ocr_folded_stripped': 'Multi-character OCR correction + lot code stripped (approximate)',
    'prefix': 'Partial marking (approximate)',
    'fuzzy': 'Closest similar part number (approximate)',
    'conflict': 'Conflicting records - manual adjudication',
    'ambiguous_prefix': 'Several possible parts - manual choice',
    'ambiguous_fuzzy': 'Several near-equal parts - manual choice',
    'none': 'No match',
  };
  static const _evidenceLabels = {
    'component': 'Documented for this component',
    'manufacturer': 'Manufacturer/OEM home country only',
    'unit_marking': 'Country code marked on this package',
    'none': 'No documented origin',
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final v = outcome.verdict;
    final m = outcome.match;
    final c = m.component;
    final comp = c == null ? null : Component.fromMap(c);
    final country = comp == null ? '' :
        (comp.countryOfOrigin.isEmpty ? 'Not established' : comp.countryOfOrigin);
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('EVIDENCE', style: dcovLabel(t.silk)),
        const SizedBox(height: 4),
        SpecList(specs: [
          MapEntry('Read', outcome.entry.raw.replaceAll(RegExp(r'[\x00-\x1f]'), ' ')),
          MapEntry('Searched as', m.normalizedInput),
          MapEntry('Component', comp == null ? 'No catalogue record'
              : '${comp.componentName} (${comp.componentId})'),
          MapEntry('Catalogue marking', comp == null ? '' :
              (comp.chipNumber.isNotEmpty ? comp.chipNumber : comp.partNumber)),
          MapEntry('Barcode', comp?.barcode ?? ''),
          MapEntry('Manufacturer', comp?.manufacturer ?? ''),
          MapEntry('Origin', country),
          MapEntry('Origin evidence', _evidenceLabels[v.originEvidence] ?? v.originEvidence),
          MapEntry('Evidence detail', v.evidenceDetail),
          MapEntry('Match method', _methodLabels[m.method] ?? m.method),
          MapEntry('Match score', '${m.score.toStringAsFixed(0)}%'),
          MapEntry('Confidence', '${v.confidence.toStringAsFixed(0)}%'),
          MapEntry('Subsystem', comp == null ? '' :
              '${comp.droneSubsystem} (${comp.criticality})'),
          MapEntry('Policy decision', v.policyDecision),
          MapEntry('Review', v.reviewRequired ? 'REQUIRED' : 'Not required'),
        ]),
      ]),
    ));
  }
}


/// Anti-remark findings - see lib/services/marking.dart.
class _MarkingFindingsCard extends StatelessWidget {
  final MarkingAnalysis analysis;
  const _MarkingFindingsCard({required this.analysis});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    String bandFor(String sev) => sev == 'red' ? 'RED' : sev == 'yellow' ? 'YELLOW' : 'GREY';
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('MARKING CONSISTENCY', style: dcovLabel(t.silk)),
        if (analysis.countryCode != null) ...[
          const SizedBox(height: 6),
          Text('Country code read: ${analysis.countryCode} (${analysis.country})',
              style: TextStyle(fontSize: 12.5, color: t.ink2)),
        ],
        for (final f in analysis.findings) ...[
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(f.severity == 'red' ? Icons.error_outline : Icons.warning_amber_rounded,
                size: 18, color: DcovColors.forBanner(bandFor(f.severity), b)),
            const SizedBox(width: 8),
            Expanded(child: Text(f.message,
                style: const TextStyle(fontSize: 12.5, height: 1.4))),
          ]),
        ],
      ]),
    ));
  }
}
