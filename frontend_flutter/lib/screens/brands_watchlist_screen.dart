import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../theme/dcov_theme.dart';
import 'home_screen.dart' show DonutPainter;
import 'login_screen.dart';

/// The Chinese drone brands and models the photo checks look for: the unit's
/// list, curated entries, and entries added on this phone (editable).
class BrandsWatchlistScreen extends StatefulWidget {
  final AppState app;
  const BrandsWatchlistScreen({super.key, required this.app});
  @override
  State<BrandsWatchlistScreen> createState() => _BrandsWatchlistScreenState();
}

class _BrandsWatchlistScreenState extends State<BrandsWatchlistScreen> {
  final _q = TextEditingController();
  String _filter = 'chinese';

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  bool _keep(ComponentBrand b) {
    final ok = switch (_filter) {
      'chinese' => !b.nonChinese,
      'unit' => b.source.startsWith('Unit list'),
      'phone' => b.custom || b.source.contains('added on this phone'),
      'other' => b.nonChinese,
      _ => true,
    };
    if (!ok) return false;
    return _matches(b);
  }

  bool _matches(ComponentBrand b) {
    final q = _q.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [b.name, b.company, b.country, ...b.aliases, ...b.models, ...b.weakModels]
        .any((x) => x.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        final removed = _filter == 'removed';
        final list = (removed ? widget.app.removedBrands : widget.app.componentKb.brands.where(_keep))
            .where((b) => !removed || _matches(b)).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return Scaffold(
          appBar: AppBar(title: Text(context.tr('Chinese brands & models'))),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => editBrand(context, widget.app),
            icon: const Icon(Icons.add_rounded),
            label: Text(context.tr('ADD BRAND / MODEL'))),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
            Text(context.tr('Photo checks flag these names and models wherever they are read on an '
                'item, in a Word file caption, or in an image-search result. Add a brand or model '
                'you find (for example from an image search) and every later check uses it.'),
                style: TextStyle(fontSize: 12.5, color: context.tokens.ink2)),
            const SizedBox(height: 12),
            _WatchlistDashboard(app: widget.app),
            const SizedBox(height: 12),
            TextField(
              controller: _q,
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded),
                  hintText: context.tr('Search brand, company or model'), isDense: true),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (id, label) in const [
                ('chinese', 'Chinese'), ('unit', 'Unit list'), ('phone', 'Added on this phone'),
                ('other', 'Non-Chinese'), ('all', 'All'), ('removed', 'Removed'),
              ])
                ChoiceChip(label: Text(context.tr(label)), selected: _filter == id,
                    onSelected: (_) => setState(() => _filter = id)),
            ]),
            const SizedBox(height: 8),
            Text('${list.length} ${context.tr('entries')}',
                style: TextStyle(fontSize: 12, color: context.tokens.ink2)),
            if (removed && list.isEmpty)
              Padding(padding: const EdgeInsets.only(top: 16),
                  child: Text(context.tr('Nothing has been removed from the watchlist.'))),
            for (final b in list) _BrandTile(app: widget.app, brand: b, removed: removed),
          ]),
        );
      },
    );
  }
}

class _BrandTile extends StatelessWidget {
  final AppState app;
  final ComponentBrand brand;
  final bool removed;
  const _BrandTile({required this.app, required this.brand, this.removed = false});

  @override
  Widget build(BuildContext context) {
    final b = brand;
    final br = Theme.of(context).brightness;
    final c = DcovColors.forBanner(b.chinese ? 'RED' : b.chinaMade ? 'YELLOW' : 'GREY', br);
    final models = [...b.models, ...b.weakModels];
    final phone = b.custom || b.source.contains('added on this phone');
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: removed ? () => restoreBrandAsk(context, app, b) : () => editBrand(context, app, existing: b),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 10, height: 10,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              if (phone) Icon(Icons.phone_android_rounded, size: 16, color: context.tokens.accent),
              if (removed)
                TextButton.icon(onPressed: () => restoreBrandAsk(context, app, b),
                    icon: const Icon(Icons.restore_rounded, size: 18), label: Text(context.tr('RESTORE')))
              else
                IconButton(
                  tooltip: context.tr('Remove from the watchlist'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, size: 20, color: context.tokens.ink2),
                  onPressed: () => removeBrandAsk(context, app, b)),
            ]),
            const SizedBox(height: 3),
            Text(b.company.isNotEmpty ? '${b.company} · ${b.country}' : b.country,
                style: TextStyle(fontSize: 12.5, color: context.tokens.ink2)),
            if (models.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final m in models)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: c.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(999)),
                    child: Text(m, style: TextStyle(fontSize: 11.5, color: c, fontWeight: FontWeight.w600))),
              ]),
            ],
            if (b.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(b.note, style: const TextStyle(fontSize: 11.5)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Asks for an administrator / database manager sign-in when needed.
Future<bool> _ensureWatchlistRights(BuildContext context, AppState app) =>
    ensureWatchlistRights(context, app);

/// Asks for an administrator or database-manager sign-in when needed.
Future<bool> ensureWatchlistRights(BuildContext context, AppState app, {String? why}) async {
  if (app.canEditWatchlist) return true;
  final go = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
    icon: const Icon(Icons.lock_rounded),
    title: Text(c.tr('Sign-in needed')),
    content: Text(c.tr(why ?? 'Removing or restoring watchlist entries changes what is flagged as Chinese. '
        'Sign in as an administrator or database manager (an offline account on this phone works).')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('SIGN IN'))),
    ],
  ));
  if (go != true || !context.mounted) return false;
  await Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true,
      builder: (ctx) => LoginScreen(app: app, onSkip: () => Navigator.pop(ctx))));
  if (!context.mounted) return false;
  if (!app.canEditWatchlist) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(
        'Only an administrator or database manager can do this.'))));
    return false;
  }
  return true;
}

Future<void> removeBrandAsk(BuildContext context, AppState app, ComponentBrand b) async {
  if (!await _ensureWatchlistRights(context, app) || !context.mounted) return;
  final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
    icon: const Icon(Icons.delete_outline_rounded),
    title: Text('${c.tr('Remove')} ${b.name}?'),
    content: Text(c.tr(b.custom
        ? 'This entry was added on this phone and will be deleted. Checks stop flagging it.'
        : 'Checks stop flagging this brand and its models on this phone. You can restore it '
            'later from the "Removed" filter.')),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
      FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(c.tr('REMOVE'))),
    ],
  ));
  if (ok != true) return;
  final done = await app.removeBrand(b);
  if (done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${b.name} ${context.tr('removed from the watchlist.')}')));
  }
}

Future<void> restoreBrandAsk(BuildContext context, AppState app, ComponentBrand b) async {
  if (!await _ensureWatchlistRights(context, app)) return;
  final done = await app.restoreBrand(b.name);
  if (done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${b.name} ${context.tr('is back on the watchlist.')}')));
  }
}

/// Charts at the top of the watchlist: origin split, where the entries come
/// from, and which kinds of part the Chinese makers supply.
class _WatchlistDashboard extends StatelessWidget {
  final AppState app;
  const _WatchlistDashboard({required this.app});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final br = Theme.of(context).brightness;
    final all = app.componentKb.brands;
    final cn = all.where((b) => b.chinese).length;
    final made = all.where((b) => b.chinaMade).length;
    final other = all.where((b) => b.nonChinese).length;
    final unit = all.where((b) => b.source.startsWith('Unit list')).length;
    final phone = all.where((b) => b.custom || b.source.contains('added on this phone')).length;
    final models = all.where((b) => !b.nonChinese)
        .fold<int>(0, (n, b) => n + b.models.length + b.weakModels.length);
    final parts = [
      ('Chinese companies', cn, DcovColors.forBanner('RED', br)),
      ('Made in China', made, DcovColors.forBanner('YELLOW', br)),
      ('Non-Chinese', other, DcovColors.forBanner('GREEN', br)),
    ];
    final byType = <String, int>{};
    for (final b in all.where((b) => !b.nonChinese)) {
      for (final ty in b.types) {
        byType[ty] = (byType[ty] ?? 0) + 1;
      }
    }
    final top = byType.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxN = top.isEmpty ? 1 : top.first.value;
    final red = DcovColors.forBanner('RED', br);
    Widget stat(String n, String label, IconData icon) => Expanded(child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: t.panel2, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: t.accent),
        const SizedBox(height: 4),
        Text(n, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        Text(context.tr(label), style: TextStyle(fontSize: 11, color: t.ink2)),
      ]),
    ));
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('Watchlist at a glance'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Row(children: [
          SizedBox(width: 112, height: 112, child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, k, _) => CustomPaint(
              painter: DonutPainter([for (final p in parts) (p.$2.toDouble(), p.$3)], k, t.panel2),
              child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${all.length}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                Text(context.tr('brands'), style: TextStyle(fontSize: 11, color: t.ink2)),
              ])),
            ),
          )),
          const SizedBox(width: 16),
          Expanded(child: Column(children: [
            for (final p in parts) Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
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
        Row(children: [
          stat('$unit', 'Unit list', Icons.fact_check_rounded),
          const SizedBox(width: 8),
          stat('$models', 'Chinese models', Icons.memory_rounded),
          const SizedBox(width: 8),
          stat('$phone', 'Added on this phone', Icons.phone_android_rounded),
        ]),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(context.tr('Chinese makers by kind of part'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 8),
          for (final e in top.take(8)) Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              SizedBox(width: 130, child: Text(
                  (app.componentKb.type(e.key)?.name ?? e.key).split(' (').first.split(' / ').first,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: t.ink2))),
              Expanded(child: LayoutBuilder(builder: (c, box) => Align(
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: e.value / maxN),
                  duration: const Duration(milliseconds: 800), curve: Curves.easeOutCubic,
                  builder: (c, k, _) => Container(height: 12, width: box.maxWidth * k,
                      decoration: BoxDecoration(color: red.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(6)))),
              ))),
              SizedBox(width: 30, child: Text('${e.value}', textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
            ]),
          ),
        ],
      ]),
    ));
  }
}

const _typeChoices = [
  'flight_controller', 'gnss', 'motor', 'esc', 'propeller', 'battery', 'power_module',
  'rc_transmitter', 'rc_receiver', 'telemetry', 'video_tx', 'camera', 'gimbal', 'thermal',
  'companion', 'antenna', 'frame', 'servo', 'rangefinder', 'charger', 'payload', 'case',
];

/// Add a brand / model, or edit one added on this phone. For a built-in brand
/// it adds models to it (the built-in entry itself cannot be changed).
Future<void> editBrand(BuildContext context, AppState app,
    {ComponentBrand? existing, String presetName = '', String presetModel = ''}) async {
  final builtinOnly = existing != null && !existing.custom;
  ComponentBrand? own;
  if (builtinOnly) {
    for (final c in app.customBrands) {
      if (c.name.toLowerCase() == existing.name.toLowerCase()) own = c;
    }
  } else {
    own = existing;
  }
  final name = TextEditingController(text: existing?.name ?? presetName);
  final company = TextEditingController(text: builtinOnly ? '' : (own?.company ?? ''));
  final country = TextEditingController(text: builtinOnly ? '' : (own?.country ?? 'China'));
  final models = TextEditingController(
      text: [...?own?.models, if (presetModel.isNotEmpty) presetModel].join(', '));
  final note = TextEditingController(text: own?.note ?? '');
  var origin = own?.origin ?? 'chinese';
  final types = <String>{...?own?.types};
  final formKey = GlobalKey<FormState>();

  final saved = await showModalBottomSheet<bool>(
    context: context, isScrollControlled: true, showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
      child: Form(key: formKey, child: SingleChildScrollView(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(ctx.tr(builtinOnly ? 'Add models to this brand' : (own == null ? 'Add brand / model' : 'Edit entry')),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          if (builtinOnly) ...[
            const SizedBox(height: 6),
            Text('${existing.name} · ${existing.who}. ${ctx.tr('Built-in entries cannot be changed, but you can add models to them.')}',
                style: TextStyle(fontSize: 12.5, color: ctx.tokens.ink2)),
          ],
          const SizedBox(height: 12),
          if (!builtinOnly) ...[
            TextFormField(controller: name,
                decoration: InputDecoration(labelText: ctx.tr('Brand name *')),
                validator: (v) => (v ?? '').trim().length < 2 ? ctx.tr('Enter the brand name') : null),
            const SizedBox(height: 10),
            TextFormField(controller: company,
                decoration: InputDecoration(labelText: ctx.tr('Company (optional)'))),
            const SizedBox(height: 10),
            TextFormField(controller: country,
                decoration: InputDecoration(labelText: ctx.tr('Country / city'))),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final (id, label) in const [
                ('chinese', 'Chinese company'), ('china_made', 'Made in China'), ('non_chinese', 'Non-Chinese'),
              ])
                ChoiceChip(label: Text(ctx.tr(label)), selected: origin == id,
                    onSelected: (_) => setS(() => origin = id)),
            ]),
            const SizedBox(height: 10),
          ],
          TextFormField(controller: models,
              decoration: InputDecoration(labelText: ctx.tr('Models (separate with commas)'),
                  hintText: 'e.g. G12, H12 Pro'),
              validator: (v) => builtinOnly && (v ?? '').trim().isEmpty ? ctx.tr('Enter at least one model') : null),
          const SizedBox(height: 10),
          if (!builtinOnly) ...[
            Text(ctx.tr('Part types (optional)'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in _typeChoices)
                FilterChip(
                  label: Text(app.componentKb.type(t)?.name ?? t, style: const TextStyle(fontSize: 12)),
                  selected: types.contains(t),
                  onSelected: (s) => setS(() => s ? types.add(t) : types.remove(t))),
            ]),
            const SizedBox(height: 10),
          ],
          TextFormField(controller: note,
              decoration: InputDecoration(labelText: ctx.tr('Source / note (optional)'),
                  hintText: 'e.g. Google Lens match, 14 Dec 2026')),
          const SizedBox(height: 16),
          Row(children: [
            if (own != null)
              TextButton.icon(
                onPressed: () async {
                  if (!await _ensureWatchlistRights(ctx, app)) return;
                  await app.deleteCustomBrand(own!.id);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(ctx.tr(builtinOnly ? 'REMOVE ADDED MODELS' : 'DELETE'))),
            const Spacer(),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final ms = models.text.split(RegExp(r'[,;\n]')).map((m) => m.trim())
                    .where((m) => m.length >= 2).toSet().toList();
                final who = app.currentOperator;
                await app.saveCustomBrand(ComponentBrand(
                  builtinOnly ? existing.name : name.text.trim(),
                  builtinOnly ? existing.country : country.text.trim(),
                  builtinOnly ? existing.origin : origin,
                  builtinOnly ? const [] : [name.text.trim()], const [], types.toList(), note.text.trim(),
                  company: builtinOnly ? '' : company.text.trim(), models: ms,
                  source: 'Added on this phone${who.isEmpty ? '' : ' by $who'}',
                  custom: true, id: own?.id ?? 'custom:${const Uuid().v4()}'));
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(ctx.tr('SAVE'))),
          ]),
        ],
      ))),
    )),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Watchlist updated. New checks use it.'))));
  }
}
