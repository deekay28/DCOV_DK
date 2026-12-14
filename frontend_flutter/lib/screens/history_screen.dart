import 'package:intl/intl.dart';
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
  bool _searching = false;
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

    Future<void> exportPdf() async {
      final meta = await askReportMeta(context, app, subjectLabel: 'Drone / item ID');
      if (meta == null) return;
      final bytes = await buildHistoryPdf(items, meta, logoVariant: app.appIcon);
      await sharePdf(bytes, 'TrishaktiKavach_history');
    }

    // Group by day: TODAY, YESTERDAY, then the date.
    final now = DateTime.now();
    String dayOf(DateTime d) {
      final a = DateTime(d.year, d.month, d.day), b0 = DateTime(now.year, now.month, now.day);
      final diff = b0.difference(a).inDays;
      return diff == 0 ? context.tr('TODAY') : diff == 1 ? context.tr('YESTERDAY')
          : DateFormat('EEE d MMM yyyy').format(d).toUpperCase();
    }
    final groups = <(String, List<HistoryEntry>)>[];
    for (final h in items) {
      final d = dayOf(h.at);
      if (groups.isEmpty || groups.last.$1 != d) groups.add((d, []));
      groups.last.$2.add(h);
    }
    final b = Theme.of(context).brightness;
    Color chipColour(String k) => switch (k) {
      'RED' || 'YELLOW' || 'GREEN' => DcovColors.forBanner(k, b), _ => t.accent };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 2),
        child: Row(children: [
          Expanded(child: _searching
              ? TextField(
                  controller: _search, autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(isDense: true,
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: context.tr('Search marking, part or remark')))
              // The app bar already says "History".
              : Text('${all.length} ${context.tr('checks on this phone')}',
                  style: TextStyle(fontSize: 13, color: context.tokens.silk))),
          IconButton(
            tooltip: context.tr(_searching ? 'Close search' : 'Search'),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _search.clear();
            }),
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded, size: 28)),
          IconButton(
            tooltip: context.tr('EXPORT PDF'),
            onPressed: items.isEmpty ? null : exportPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 28)),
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
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          children: [
            for (final (k, label) in _filters)
              if (k == 'all' || count(k) > 0 || _filter == k)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _FilterChip(
                    label: '${context.tr(label)} ${count(k)}', colour: chipColour(k),
                    selected: _filter == k, onTap: () => setState(() => _filter = k)),
                ),
          ],
        ),
      ),
      Expanded(child: items.isEmpty
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.inventory_2_outlined, color: t.silk, size: 40),
              const SizedBox(height: 8),
              Text(all.isEmpty ? context.tr('Nothing verified yet on this device')
                  : context.tr('No checks match this filter'), style: TextStyle(color: t.ink2)),
            ]))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                for (final (day, rows) in groups) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                    child: Text(day, style: dcovLabel(t.silk).copyWith(fontSize: 13))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: t.panel, borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: t.rule)),
                    child: Column(children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: t.rule),
                        HistoryRow(app: app, h: rows[i], showStatus: true,
                            onTap: rows[i].method == 'component_photo' || widget.onOpen == null
                                ? null : () => widget.onOpen!(rows[i].raw)),
                      ],
                    ]),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  app.isLoggedIn
                      ? (pending > 0 ? '$pending ${context.tr('check(s) waiting to sync to the server.')}'
                          : context.tr('Checks are kept on this phone and copied to the server audit trail.'))
                      : context.tr('Checks are kept on this phone only.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: t.silk)),
              ],
            )),
    ]);
  }
}

/// Filter chip in the verdict colour, with its count.
class _FilterChip extends StatelessWidget {
  final String label;
  final Color colour;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChip({required this.label, required this.colour, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: colour.withValues(alpha: selected ? 0.30 : 0.13),
        shape: StadiumBorder(side: BorderSide(color: selected ? colour : Colors.transparent, width: 1.4)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(label, style: TextStyle(color: colour, fontWeight: FontWeight.w700, fontSize: 14.5)),
          ),
        ),
      );
}
