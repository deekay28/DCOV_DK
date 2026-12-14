import 'brands_watchlist_screen.dart';
import 'bulk_check_screen.dart';
import 'component_check_screen.dart';
import 'components_guide_screen.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/app_state.dart';
import '../l10n/strings.dart';
import '../theme/dcov_theme.dart';
import '../widgets/app_logo.dart';
import '../widgets/history_row.dart';
import 'reference_photos_screen.dart';
import 'about_screen.dart';
import 'analytics_screen.dart';
import 'bom_screen.dart';
import 'inspections_screen.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'verify_screen.dart';

/// Landing tab: status at a glance, one-tap ways to start a check, the
/// catalogue's make-up, recent checks and every tool in the app.
class HomeScreen extends StatelessWidget {
  final AppState app;
  final void Function(VerifyStart start) onStart;
  final void Function(String marking) onOpen;
  final void Function(int tab) onTab;
  const HomeScreen({super.key, required this.app, required this.onStart,
      required this.onOpen, required this.onTab});

  void _push(BuildContext context, Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final wide = MediaQuery.of(context).size.width >= 840;

    void photoGo() => startComponentPhotoCheck(context, app);
    void openBom() => _push(context, BomScreen(app: app, onOpen: onOpen));
    final quick = [
      _QuickAction(Icons.qr_code_scanner_rounded, 'Scan code', 'Barcode / QR label',
          () => onStart(VerifyStart.scan), const Color(0xFF0EA5E9)),
      _QuickAction(Icons.memory_rounded, 'Photograph chip', 'Chip or whole PCB',
          () => onStart(VerifyStart.photo), const Color(0xFF8B5CF6)),
      _QuickAction(Icons.keyboard_rounded, 'Type marking', 'Chip or label text',
          () => onStart(VerifyStart.type), const Color(0xFF14B8A6)),
      _QuickAction(Icons.flight_rounded, 'Whole drone', 'Parts list or photos', openBom,
          const Color(0xFFF97316)),
      _QuickAction(Icons.burst_mode_rounded, 'Bulk photos', 'Gallery / Word file',
          () => _push(context, BulkCheckScreen(app: app)), const Color(0xFFEC4899)),
      _QuickAction(Icons.menu_book_rounded, 'Parts guide', 'What to check, by drone',
          () => _push(context, ComponentsGuideScreen(app: app)), const Color(0xFF6366F1)),
    ];

    final tools = [
      _Tool(Icons.list_alt_rounded, 'Chinese brands',
          () => _push(context, BrandsWatchlistScreen(app: app))),
      _Tool(Icons.photo_library_rounded, 'Reference photos',
          () => _push(context, ReferencePhotosScreen(app: app))),
      _Tool(Icons.manage_search_rounded, 'Catalogue', () => onTab(2)),
      _Tool(Icons.history_rounded, 'History', () => onTab(3)),
      _Tool(Icons.insights_rounded, 'Insights', () => onTab(4)),
      _Tool(Icons.assignment_rounded, 'Inspections', () => _push(context, InspectionsScreen(app: app))),
      _Tool(Icons.description_rounded, 'Reports', () => _push(context, ReportsScreen(app: app))),
      _Tool(Icons.query_stats_rounded, 'Analytics', () => _push(context, AnalyticsScreen(app: app))),
      _Tool(Icons.notifications_rounded, 'Alerts', () => _push(context, NotificationsScreen(app: app)),
          badge: app.unreadNotificationCount),
      _Tool(Icons.tune_rounded, 'Settings', () => _push(context, SettingsScreen(app: app))),
      _Tool(Icons.info_rounded, 'About & limits', () => _push(context, Scaffold(
          appBar: AppBar(title: const Text('About & limits')), body: AboutScreen(app: app)))),
      _Tool(app.presentationMode ? Icons.cast_connected_rounded : Icons.cast_rounded,
          app.presentationMode ? 'Presenting' : 'Present',
          () => app.setPresentationMode(!app.presentationMode),
          highlighted: app.presentationMode),
    ];

    final left = <Widget>[
      _Hero(app: app),
      const SizedBox(height: 14),
      _TodayStrip(app: app),
      const SizedBox(height: 18),
      _SectionTitle('Start a check'),
      const SizedBox(height: 10),
      _PhotoHero(onTap: photoGo),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 620 ? 3 : 2;
        return GridView.count(
          crossAxisCount: cols, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10, crossAxisSpacing: 10,
          childAspectRatio: cols == 3 ? 2.2 : 1.55,
          children: [for (final q in quick) _QuickTile(q)],
        );
      }),
      if (app.activeInspectionId != null) ...[
        const SizedBox(height: 10),
        _InspectionStrip(app: app),
      ],
      if (!wide) ...[
        const SizedBox(height: 18),
        _RecentCard(app: app, onOpen: onOpen, onAll: () => onTab(3)),
      ],
      const SizedBox(height: 18),
      _SectionTitle('Tools'),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, c) {
        final cols = math.max(3, math.min(5, (c.maxWidth / 120).floor()));
        return GridView.count(
          crossAxisCount: cols, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: cols >= 4 ? 1.35 : 1.05,
          children: [for (final tool in tools) _ToolTile(tool)],
        );
      }),
    ];

    final right = <Widget>[
      if (wide) ...[
        _RecentCard(app: app, onOpen: onOpen, onAll: () => onTab(3)),
        const SizedBox(height: 18),
      ],
      _CatalogueCard(app: app),
    ];

    if (wide) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
          const SizedBox(width: 24),
          Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
        ]),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [...left, const SizedBox(height: 18), ...right,
        const SizedBox(height: 8),
        Center(child: Text(context.tr('Screening support only — a green result is not a clearance.'),
            style: TextStyle(fontSize: 11.5, color: t.silk))),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);
  @override
  Widget build(BuildContext context) => Text(context.tr(text),
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: 0.1));
}

class _Hero extends StatelessWidget {
  final AppState app;
  const _Hero({required this.app});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    final who = app.isLoggedIn ? app.session!.username
        : app.isLocalSignedIn ? app.localUser!.username : null;
    final source = switch (app.catalog.source) {
      'bundled' => 'Bundled database',
      'device_import' => 'Imported database',
      _ => 'Synced database',
    };
    return Container(
      decoration: BoxDecoration(
        gradient: t.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: t.accent.withValues(alpha: 0.22), blurRadius: 22,
            offset: const Offset(0, 6))],
      ),
      child: Stack(children: [
        // Soft decorative circles.
        Positioned(right: -40, top: -50, child: _Bubble(170, Colors.white.withValues(alpha: 0.10))),
        Positioned(right: 40, bottom: -70, child: _Bubble(140, Colors.white.withValues(alpha: 0.07))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9),
                    shape: BoxShape.circle),
                child: const AppLogo(size: 54)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(who == null ? context.tr(greet) : '${context.tr(greet)}, $who',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13)),
                const SizedBox(height: 2),
                const FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                  child: Text('Trishakti Kavach', style: TextStyle(color: Colors.white, fontSize: 27,
                      fontWeight: FontWeight.w900, letterSpacing: 0.4, height: 1.1))),
                Text('\u0924\u094d\u0930\u093f\u0936\u0915\u094d\u0924\u093f \u0915\u0935\u091a  \u00b7  Drone Component Origin Verification',
                    maxLines: 2,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ])),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _HeroChip(app.online ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  app.online ? 'Online' : 'Offline', dot: app.online),
              _HeroChip(Icons.storage_rounded, '${context.tr(source)} · ${app.catalog.count}'),
              if (app.pendingSyncCount > 0)
                _HeroChip(Icons.cloud_upload_rounded, '${app.pendingSyncCount} ${context.tr('to sync')}'),
              if (app.presentationMode) const _HeroChip(Icons.cast_connected_rounded, 'Presentation mode'),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final double size;
  final Color color;
  const _Bubble(this.size, this.color);
  @override
  Widget build(BuildContext context) => Container(width: size, height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

class _HeroChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool dot;
  const _HeroChip(this.icon, this.text, {this.dot = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot) Container(width: 8, height: 8, margin: const EdgeInsets.only(right: 6),
              decoration: const BoxDecoration(color: Color(0xFF4ADE80), shape: BoxShape.circle)),
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Text(context.tr(text), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _QuickAction {
  final IconData icon;
  final String title, caption;
  final VoidCallback onTap;
  final Color color;
  const _QuickAction(this.icon, this.title, this.caption, this.onTap, this.color);
}

/// One check tile: coloured icon, name and a short hint.
class _QuickTile extends StatelessWidget {
  final _QuickAction a;
  const _QuickTile(this.a);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = t.tile(a.color);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: t.panel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.withValues(alpha: 0.35)),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [c.withValues(alpha: 0.16), t.panel]),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: a.onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Container(
                width: 38, height: 38,
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12),
                    boxShadow: [BoxShadow(color: c.withValues(alpha: 0.35), blurRadius: 10,
                        offset: const Offset(0, 3))]),
                child: Icon(a.icon, color: Colors.white, size: 21)),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr(a.title), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.ink, fontSize: 14, fontWeight: FontWeight.w800)),
                Text(context.tr(a.caption), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.ink2, fontSize: 11.5)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The main action: photograph any part.
class _PhotoHero extends StatelessWidget {
  final VoidCallback onTap;
  const _PhotoHero({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: t.heroGradient,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [BoxShadow(color: t.accent.withValues(alpha: 0.30), blurRadius: 18,
              offset: const Offset(0, 6))],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
            child: Row(children: [
              Container(
                width: 58, height: 58,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.35))),
                child: const Icon(Icons.add_a_photo_rounded, color: Colors.white, size: 30)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.tr('Photograph a part'), style: const TextStyle(color: Colors.white,
                    fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text(context.tr('Motor, GPS, remote, gimbal, propeller... checked on the phone'),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 12.5)),
              ])),
              const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 30),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Today's checks at a glance (or the active inspection's).
class _TodayStrip extends StatelessWidget {
  final AppState app;
  const _TodayStrip({required this.app});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final now = DateTime.now();
    final insp = app.activeInspectionId;
    final items = app.history.where((h) => insp != null && insp.isNotEmpty
        ? h.inspectionId == insp
        : h.at.year == now.year && h.at.month == now.month && h.at.day == now.day).toList();
    final red = items.where((h) => historyBanner(h) == 'RED').length;
    final doubt = items.where((h) => historyBanner(h) == 'YELLOW').length;
    Widget stat(String v, String label, Color c) => Expanded(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(v, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: c, height: 1.1)),
      Text(context.tr(label), maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: t.ink2)),
    ]));
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.rule)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(insp != null && insp.isNotEmpty
            ? '${context.tr('INSPECTION')} ${app.activeInspectionNumber}'
            : context.tr('TODAY'), style: dcovLabel(t.silk)),
        const SizedBox(height: 8),
        Row(children: [
          stat('${items.length}', 'parts checked', t.accent),
          Container(width: 1, height: 34, color: t.rule, margin: const EdgeInsets.symmetric(horizontal: 10)),
          stat('$red', 'Chinese found', DcovColors.forBanner('RED', b)),
          Container(width: 1, height: 34, color: t.rule, margin: const EdgeInsets.symmetric(horizontal: 10)),
          stat('$doubt', 'doubtful', DcovColors.forBanner('YELLOW', b)),
        ]),
      ]),
    );
  }
}

class _Tool {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;
  final bool highlighted;
  const _Tool(this.icon, this.label, this.onTap, {this.badge = 0, this.highlighted = false});
}

class _ToolTile extends StatelessWidget {
  final _Tool tool;
  const _ToolTile(this.tool);

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final on = tool.highlighted;
    return Material(
      color: on ? t.accent.withValues(alpha: 0.16) : t.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: on ? t.accent : t.rule)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: tool.onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Badge(
              isLabelVisible: tool.badge > 0,
              label: Text('${tool.badge}'),
              child: Container(
                width: 42, height: 42,
                decoration: BoxDecoration(color: t.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(13)),
                child: Icon(tool.icon, color: t.accent, size: 23)),
            ),
            const SizedBox(height: 8),
            Text(context.tr(tool.label), textAlign: TextAlign.center, maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink)),
          ]),
        ),
      ),
    );
  }
}

class _InspectionStrip extends StatelessWidget {
  final AppState app;
  const _InspectionStrip({required this.app});
  @override
  Widget build(BuildContext context) {
    final green = DcovColors.forBanner('GREEN', Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: green.withValues(alpha: 0.10),
          border: Border.all(color: green), borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(Icons.radio_button_checked, size: 16, color: green),
        const SizedBox(width: 10),
        Expanded(child: Text('Inspection ${app.activeInspectionNumber} is active — scans are tagged to it',
            style: const TextStyle(fontSize: 13))),
      ]),
    );
  }
}

class _CatalogueCard extends StatelessWidget {
  final AppState app;
  const _CatalogueCard({required this.app});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    final c = app.catalog.counts;
    final total = (c['total'] ?? 0);
    final parts = [
      ('Chinese origin', c['chinese'] ?? 0, DcovColors.forBanner('RED', b)),
      ('Non-Chinese', c['non_chinese'] ?? 0, DcovColors.forBanner('GREEN', b)),
      ('Origin unknown', c['unknown'] ?? 0, DcovColors.forBanner('YELLOW', b)),
    ];
    return Card(child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: _SectionTitle('Catalogue at a glance')),
          Icon(Icons.donut_large_rounded, color: t.accent, size: 20),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          SizedBox(width: 128, height: 128, child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, k, _) => CustomPaint(
              painter: DonutPainter([for (final p in parts) (p.$2.toDouble(), p.$3)], k, t.panel2),
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$total', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                Text(context.tr('records'), style: TextStyle(fontSize: 11, color: t.ink2)),
              ])),
            ),
          )),
          const SizedBox(width: 18),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final p in parts) Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Container(width: 10, height: 10,
                    decoration: BoxDecoration(color: p.$3, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 8),
                Expanded(child: Text(context.tr(p.$1), style: TextStyle(fontSize: 12.5, color: t.ink2))),
                Text('${p.$2}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
              ]),
            ),
          ])),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: DcovColors.bgForBanner('RED', b),
              borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Icon(Icons.warning_amber_rounded, color: DcovColors.forBanner('RED', b), size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text('${c['chinese_critical'] ?? 0} ${context.tr('Chinese-origin parts sit in CRITICAL subsystems')}',
                style: TextStyle(fontSize: 12.5, color: DcovColors.forBanner('RED', b),
                    fontWeight: FontWeight.w600))),
          ]),
        ),
      ]),
    ));
  }
}

class DonutPainter extends CustomPainter {
  final List<(double, Color)> parts;
  final double progress;
  final Color track;
  DonutPainter(this.parts, this.progress, this.track);

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 16.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final base = Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..color = track;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final total = parts.fold<double>(0, (a, p) => a + p.$1);
    if (total <= 0) return;
    var start = -math.pi / 2;
    for (final p in parts) {
      final sweep = (p.$1 / total) * math.pi * 2 * progress;
      if (sweep <= 0) continue;
      final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt..color = p.$2;
      canvas.drawArc(rect, start, math.max(0, sweep - 0.03), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(DonutPainter old) => old.progress != progress || old.parts != parts;
}

class _RecentCard extends StatelessWidget {
  final AppState app;
  final void Function(String marking) onOpen;
  final VoidCallback onAll;
  const _RecentCard({required this.app, required this.onOpen, required this.onAll});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = app.history.take(4).toList();
    return Card(child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: _SectionTitle('Recent checks')),
          if (app.history.isNotEmpty) TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(40, 32)),
              onPressed: onAll, child: Text(context.tr('See all'))),
        ]),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(child: Column(children: [
              Icon(Icons.inventory_2_outlined, color: t.silk, size: 34),
              const SizedBox(height: 8),
              Text(context.tr('No checks yet. Scan or type a marking to start.'),
                  style: TextStyle(color: t.ink2, fontSize: 12.5)),
            ])),
          )
        else
          for (final h in items) HistoryRow(app: app, h: h,
              onTap: h.method == 'component_photo' ? onAll : () => onOpen(h.raw)),
      ]),
    ));
  }
}
