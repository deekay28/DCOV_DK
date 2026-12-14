import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../theme/dcov_theme.dart';
import 'brands_watchlist_screen.dart';
import 'bulk_check_screen.dart';
import 'component_check_screen.dart';
import 'reference_photos_screen.dart';

/// What parts each kind of drone has, how likely each is to be Chinese, and
/// what to check on it. Works offline.
class ComponentsGuideScreen extends StatefulWidget {
  final AppState app;
  const ComponentsGuideScreen({super.key, required this.app});
  @override
  State<ComponentsGuideScreen> createState() => _ComponentsGuideScreenState();
}

class _ComponentsGuideScreenState extends State<ComponentsGuideScreen> {
  String _cls = 'all';

  @override
  Widget build(BuildContext context) {
    final kb = widget.app.componentKb;
    final t = context.tokens;
    final b = Theme.of(context).brightness;
    DroneClass? cls;
    for (final c in kb.classes) {
      if (c.id == _cls) cls = c;
    }
    final types = cls == null
        ? kb.types.where((x) => x.id != 'other').toList()
        : cls.parts.map(kb.type).whereType<ComponentType>().toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Drone parts guide'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => startComponentPhotoCheck(context, widget.app),
        icon: const Icon(Icons.add_a_photo_rounded),
        label: Text(context.tr('CHECK A PART BY PHOTO'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
        Row(children: [
          for (final (icon, label, screen) in <(IconData, String, Widget Function())>[
            (Icons.burst_mode_rounded, 'Bulk photos / Word file', () => BulkCheckScreen(app: widget.app)),
            (Icons.list_alt_rounded, 'Chinese brands & models', () => BrandsWatchlistScreen(app: widget.app)),
            (Icons.photo_library_rounded, 'Reference photos', () => ReferencePhotosScreen(app: widget.app)),
          ]) Expanded(child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Card(child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen())),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                child: Column(children: [
                  Icon(icon, color: t.accent, size: 26),
                  const SizedBox(height: 6),
                  Text(context.tr(label), textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            )),
          )),
        ]),
        const SizedBox(height: 14),
        Text(context.tr('Choose the type of drone to see the parts it has and how likely each one is '
            'to be Chinese.'), style: TextStyle(color: t.ink2)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(label: Text(context.tr('All parts')), selected: _cls == 'all',
              onSelected: (_) => setState(() => _cls = 'all')),
          for (final c in kb.classes)
            ChoiceChip(label: Text(context.tr(c.name)), selected: _cls == c.id,
                onSelected: (_) => setState(() => _cls = c.id)),
        ]),
        if (cls != null) ...[
          const SizedBox(height: 10),
          Text(cls.description, style: TextStyle(fontSize: 12.5, color: t.ink2)),
        ],
        const SizedBox(height: 12),
        for (final ty in types)
          Card(
            child: ExpansionTile(
              leading: Icon(Icons.memory_rounded, color: DcovColors.forBanner(
                  ty.risk == 'medium' ? 'YELLOW' : 'RED', b)),
              title: Text(ty.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${context.tr('China risk')}: ${ty.riskLabel}'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ty.where, style: TextStyle(fontSize: 12.5, color: t.ink2)),
                const SizedBox(height: 6),
                Text(ty.riskNote, style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 8),
                Text(context.tr('What to look for'), style: const TextStyle(fontWeight: FontWeight.w700)),
                for (final l in ty.lookFor)
                  Padding(padding: const EdgeInsets.only(top: 3),
                      child: Text('• $l', style: const TextStyle(fontSize: 12.5))),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in kb.makersOf(ty.id)) BrandChip(m),
                ]),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(children: [
          for (final (banner, label) in const [
            ('RED', 'Chinese company'), ('YELLOW', 'Made in China'), ('GREY', 'Non-Chinese brand'),
          ]) ...[
            Container(width: 10, height: 10, decoration: BoxDecoration(
                color: DcovColors.forBanner(banner, b), shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Flexible(child: Text(context.tr(label), style: const TextStyle(fontSize: 11.5))),
            const SizedBox(width: 12),
          ],
        ]),
        const SizedBox(height: 6),
        Text(context.tr('Brand origins are a screening guide, not proof. A non-Chinese brand is '
            'never a clearance.'), style: TextStyle(fontSize: 11.5, color: t.ink2)),
      ]),
    );
  }
}
