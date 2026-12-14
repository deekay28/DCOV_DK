import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../services/pdf_reports.dart';
import '../theme/dcov_theme.dart';
import '../widgets/history_row.dart';
import '../widgets/report_meta_dialog.dart';

/// Every check made on this phone, newest first, with filters.
class HistoryScreen extends StatefulWidget {
  final AppState app;
  final void Function(String marking)? onOpen;
  const HistoryScreen({super.key, required this.app, this.onOpen});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _filter = 'all';
  final _search = TextEditingController();

  static const _filters = [
    ('all', 'All'), ('RED', 'Chinese'), ('YELLOW', 'Doubtful'),
    ('GREEN', 'Non-Chinese'), ('GREY', 'Not found'), ('photo', 'Photos'),
  ];

  bool _keep(HistoryEntry h) {
    if (_filter == 'photo' && h.method != 'component_photo') return false;
    if (_filter != 'all' && _filter != 'photo' && historyBanner(h) != _filter) return false;
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${h.raw} ${h.componentName} ${h.remarks} ${h.operator}'.toLowerCase().contains(q);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final t = context.tokens;
    final all = app.history;
    final items = all.where(_keep).toList();
    final pending = app.pendingSyncCount;
    int count(String f) => f == 'all' ? all.length
        : f == 'photo' ? all.where((h) => h.method == 'component_photo').length
        : all.where((h) => historyBanner(h) == f).length;

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(children: [
          Expanded(child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.tr('Search marking, part or remark')),
          )),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: context.tr('EXPORT PDF'),
            onPressed: items.isEmpty ? null : () async {
              final meta = await askReportMeta(context, app, subjectLabel: 'Drone / item ID');
              if (meta == null) return;
              final bytes = await buildHistoryPdf(items, meta, logoVariant: app.appIcon);
              await sharePdf(bytes, 'TrishaktiKavach_history');
            },
            icon: const Icon(Icons.picture_as_pdf_rounded)),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v != 'clear') return;
              final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                title: Text(c.tr('Clear history on this phone?')),
                content: Text(c.tr('Checks already synced to the server stay there.')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.tr('CANCEL'))),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('CLEAR')),
                ]));
              if (ok == true) await app.clearHistory();
            },
            itemBuilder: (_) => [const PopupMenuItem(value: 'clear', child: Text('Clear history'))],
          ),
        ]),
      ),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          children: [
            for (final (k, label) in _filters)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('${context.tr(label)} ${count(k)}'),
                  selected: _filter == k,
                  onSelected: (_) => setState(() => _filter = k),
                ),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
        child: Text(
          app.isLoggedIn
              ? (pending > 0 ? '$pending ${context.tr('check(s) waiting to sync to the server.')}'
                  : context.tr('Checks are kept on this phone and copied to the server audit trail.'))
              : context.tr('Checks are kept on this phone only.'),
          style: TextStyle(fontSize: 11.5, color: t.silk)),
      ),
      Expanded(child: items.isEmpty
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.inventory_2_outlined, color: t.silk, size: 40),
              const SizedBox(height: 8),
              Text(all.isEmpty ? context.tr('Nothing verified yet on this device')
                  : context.tr('No checks match this filter'), style: TextStyle(color: t.ink2)),
            ]))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              itemCount: items.length,
              separatorBuilder: (_, __) => Divider(color: t.rule, height: 1),
              itemBuilder: (_, i) {
                final h = items[i];
                return HistoryRow(app: app, h: h, showStatus: true,
                    onTap: h.method == 'component_photo' || widget.onOpen == null
                        ? null : () => widget.onOpen!(h.raw));
              },
            )),
    ]);
  }
}
