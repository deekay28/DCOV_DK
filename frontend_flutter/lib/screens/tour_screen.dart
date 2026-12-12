import 'package:flutter/material.dart';
import '../l10n/strings.dart';
import '../theme/dcov_theme.dart';
import '../widgets/app_logo.dart';

/// First-launch tour: four short pages explaining what the app does.
/// Shown once; Settings > Show app tour again brings it back.
class TourScreen extends StatefulWidget {
  final VoidCallback onDone;
  const TourScreen({super.key, required this.onDone});
  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _Page {
  final IconData? icon;
  final String title, body;
  const _Page(this.icon, this.title, this.body);
}

const _pages = [
  _Page(null, 'Welcome to Trishakti Kavach',
      'Finds Chinese-origin parts in drones, fully offline. Three powers protect every check: '
      'the catalogue, the marking analysis and the online origin search.'),
  _Page(Icons.qr_code_scanner_rounded, 'Check any part in seconds',
      'Scan its label, photograph the chip, or type the marking. Red means Chinese origin, '
      'green means no Chinese record, amber means origin unknown.'),
  _Page(Icons.precision_manufacturing_rounded, 'Check a whole drone',
      'Load the drone\'s parts list to check every component at once and get a '
      'PASS / REVIEW / FAIL scorecard.'),
  _Page(Icons.picture_as_pdf_rounded, 'Reports you can sign',
      'Create a PDF of any check, a drone scorecard or the history, and share it on '
      'WhatsApp, email or print it.'),
];

class _TourScreenState extends State<TourScreen> {
  final _ctrl = PageController();
  int _i = 0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_i == _pages.length - 1) {
      widget.onDone();
    } else {
      _ctrl.nextPage(duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final last = _i == _pages.length - 1;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: t.heroGradient),
        child: SafeArea(child: Column(children: [
          Align(alignment: Alignment.centerRight, child: TextButton(
              onPressed: widget.onDone,
              child: Text(context.tr('SKIP'), style: const TextStyle(color: Colors.white70)))),
          Expanded(child: PageView.builder(
            controller: _ctrl,
            itemCount: _pages.length,
            onPageChanged: (i) => setState(() => _i = i),
            itemBuilder: (context, i) {
              final p = _pages[i];
              return Center(child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (p.icon == null)
                      const AppLogo(size: 120)
                    else
                      Container(
                        width: 120, height: 120,
                        decoration: BoxDecoration(shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.12),
                            border: Border.all(color: Colors.white24, width: 2)),
                        child: Icon(p.icon, size: 60, color: Colors.white)),
                    const SizedBox(height: 32),
                    Text(context.tr(p.title), textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 24,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 14),
                    Text(context.tr(p.body), textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 15.5, height: 1.5)),
                  ]),
                ),
              ));
            },
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Row(children: [
              for (var i = 0; i < _pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.only(right: 6),
                  width: i == _i ? 22 : 8, height: 8,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(4),
                      color: i == _i ? Colors.white : Colors.white38)),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0B1A3A), minimumSize: const Size(130, 48)),
                onPressed: _next,
                child: Text(context.tr(last ? 'START' : 'NEXT'),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ])),
      ),
    );
  }
}
