import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/component_photo_check.dart';
import '../theme/dcov_theme.dart';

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
        final list = widget.app.componentKb.brands.where(_keep).toList()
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
            const SizedBox(height: 10),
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
                ('other', 'Non-Chinese'), ('all', 'All'),
              ])
                ChoiceChip(label: Text(context.tr(label)), selected: _filter == id,
                    onSelected: (_) => setState(() => _filter = id)),
            ]),
            const SizedBox(height: 8),
            Text('${list.length} ${context.tr('entries')}',
                style: TextStyle(fontSize: 12, color: context.tokens.ink2)),
            for (final b in list) _BrandTile(app: widget.app, brand: b),
          ]),
        );
      },
    );
  }
}

class _BrandTile extends StatelessWidget {
  final AppState app;
  final ComponentBrand brand;
  const _BrandTile({required this.app, required this.brand});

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
        onTap: () => editBrand(context, app, existing: b),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 10, height: 10,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              if (phone) Icon(Icons.phone_android_rounded, size: 16, color: context.tokens.accent),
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
