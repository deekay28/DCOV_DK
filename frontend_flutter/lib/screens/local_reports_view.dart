import 'package:flutter/material.dart';
import '../services/app_state.dart';
import '../services/local_reports.dart';
import '../services/pdf_reports.dart';
import '../theme/dcov_theme.dart';
import '../widgets/report_meta_dialog.dart';
import 'local_analytics_view.dart' show OnThisPhoneBanner;

/// Reports made on the phone from its own checks and catalogue, as PDF
/// (signable) or CSV (opens in Excel). No server or sign-in needed.
class LocalReportsView extends StatelessWidget {
  final AppState app;
  const LocalReportsView({super.key, required this.app});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const OnThisPhoneBanner('Made on this phone from its own checks and catalogue. '
              'No sign-in or server needed. Inspection reports for one drone are under '
              'Inspections; a whole-drone scorecard is under Drone BOM.'),
          const SizedBox(height: 4),
          for (final d in localReportDefs) _LocalReportCard(app: app, def: d),
        ],
      );
}

class _LocalReportCard extends StatefulWidget {
  final AppState app;
  final LocalReportDef def;
  const _LocalReportCard({required this.app, required this.def});
  @override
  State<_LocalReportCard> createState() => _LocalReportCardState();
}

class _LocalReportCardState extends State<_LocalReportCard> {
  bool _busy = false;

  Future<void> _make(String fmt) async {
    var days = 30;
    if (widget.def.usesDateRange) {
      final picked = await showModalBottomSheet<int>(
        context: context,
        builder: (context) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in const [(7, 'Last 7 days'), (30, 'Last 30 days'), (90, 'Last 90 days'),
            (365, 'Last year')])
            ListTile(title: Text(o.$2), onTap: () => Navigator.pop(context, o.$1)),
        ])),
      );
      if (picked == null) return;
      days = picked;
    }
    if (!mounted) return;
    final app = widget.app;
    ReportMeta? meta;
    if (fmt == 'pdf') {
      meta = await askReportMeta(context, app, subjectLabel: 'Subject (optional)');
      if (meta == null) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final report = buildLocalReport(widget.def.key, app.history, app.catalog.index.rows, days);
      final name = 'TrishaktiKavach_${widget.def.key}';
      if (fmt == 'pdf') {
        await sharePdf(await buildTablePdf(report, meta!, logoVariant: app.appIcon), name);
      } else {
        await shareCsv(reportCsv(report), name);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not make the report: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.def.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(widget.def.description, style: TextStyle(fontSize: 12.5, color: t.ink2, height: 1.4)),
          const SizedBox(height: 12),
          _busy
              ? const SizedBox(height: 36, child: Center(child: SizedBox(height: 20, width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))))
              : Row(children: [
                  Expanded(child: FilledButton.icon(onPressed: () => _make('pdf'),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18), label: const Text('PDF'))),
                  const SizedBox(width: 10),
                  Expanded(child: OutlinedButton.icon(onPressed: () => _make('csv'),
                      icon: const Icon(Icons.table_chart_outlined, size: 18), label: const Text('CSV (EXCEL)'))),
                ]),
        ]),
      ),
    );
  }
}
