import 'package:flutter/material.dart';
import '../services/app_state.dart';
import '../services/local_inspections.dart';
import '../services/local_reports.dart';
import '../services/pdf_reports.dart';
import '../theme/dcov_theme.dart';
import '../widgets/report_meta_dialog.dart';
import 'local_analytics_view.dart' show OnThisPhoneBanner;

String _statusBanner(String s) => switch (s) {
      'escalated' => 'RED',
      'completed' => 'GREEN',
      _ => 'GREY',
    };

/// Inspections kept on this phone: create, make active (checks get
/// tagged), sign off, and export as PDF. No server or sign-in needed.
class LocalInspectionsList extends StatelessWidget {
  final AppState app;
  const LocalInspectionsList({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = app.localInspections;
    return ListView(padding: const EdgeInsets.only(bottom: 96), children: [
      const OnThisPhoneBanner('Inspections are kept on this phone. Start one, and every check you '
          'make is added to it until you stop or sign it off.'),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 48, 32, 0),
          child: Column(children: [
            Icon(Icons.assignment_outlined, size: 40, color: t.silk),
            const SizedBox(height: 14),
            const Text('No inspections yet', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Tap NEW INSPECTION, fill in the drone details, then check its parts.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: t.ink2, height: 1.5)),
          ]),
        ),
      for (final insp in items)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: DcovColors.bgForBanner(_statusBanner(insp.status), Theme.of(context).brightness),
                child: Icon(insp.isOpen ? Icons.assignment_rounded
                    : insp.status == 'escalated' ? Icons.report_rounded : Icons.verified_rounded,
                    color: DcovColors.forBanner(_statusBanner(insp.status), Theme.of(context).brightness)),
              ),
              title: Text(insp.number, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${insp.label == insp.number ? '' : '${insp.label} - '}'
                  '${app.checksFor(insp.id).length} checks - '
                  '${app.activeInspectionId == insp.id ? 'ACTIVE' : insp.status.toUpperCase()}',
                  style: TextStyle(fontSize: 12, color: t.ink2)),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LocalInspectionDetail(app: app, insp: insp))),
            ),
          ),
        ),
    ]);
  }
}

class LocalInspectionDetail extends StatelessWidget {
  final AppState app;
  final LocalInspection insp;
  const LocalInspectionDetail({super.key, required this.app, required this.insp});

  List<(String, String)> _details() => [
        ('Inspection', insp.number),
        ('Platform / drone', insp.platform),
        ('Serial / tail no.', insp.serialNumber),
        ('Location', insp.location),
        ('Title', insp.title),
        ('Started', '${dateTime(insp.createdAt)}${insp.createdBy.isEmpty ? '' : ' by ${insp.createdBy}'}'),
        ('Remarks', insp.remarks),
        ('Status', insp.status.toUpperCase()),
        if (!insp.isOpen) ('Signed off', '${insp.signedBy}, ${insp.signedAt == null ? '' : dateTime(insp.signedAt!)}'),
        if (insp.signRemarks.isNotEmpty) ('Sign-off remarks', insp.signRemarks),
      ];

  Future<void> _pdf(BuildContext context) async {
    final checks = app.checksFor(insp.id);
    final meta = await askReportMeta(context, app, subjectLabel: 'Drone / item ID',
        subject: [insp.platform, insp.serialNumber].where((s) => s.isNotEmpty).join(' '));
    if (meta == null) return;
    final r = buildInspectionReport(number: insp.number, label: insp.label,
        details: _details(), checks: checks);
    final red = checks.where((h) => bannerOf(h) == 'RED').length;
    final withVerdict = TableReport(
      title: r.title, summary: r.summary, details: r.details, stats: r.stats, tables: r.tables,
      verdict: insp.status == 'escalated'
          ? ('RED', 'ESCALATED', 'Signed off as escalated: Chinese-origin or unresolved parts found.')
          : insp.status == 'completed'
              ? ('GREEN', 'COMPLETED', red == 0 ? 'No Chinese-origin part found.'
                  : '$red Chinese-origin finding(s) recorded.')
              : ('GREY', 'OPEN', 'Not yet signed off.'),
    );
    final bytes = await buildTablePdf(withVerdict, meta, logoVariant: app.appIcon);
    await sharePdf(bytes, 'TrishaktiKavach_${insp.number}');
  }

  Future<void> _signOff(BuildContext context) async {
    final checks = app.checksFor(insp.id);
    final red = checks.where((h) => bannerOf(h) == 'RED').length;
    final res = await showDialog<(bool, String, String)>(
        context: context, builder: (_) => _LocalSignOffDialog(app: app, hasChinese: red > 0));
    if (res == null) return;
    await app.signLocalInspection(insp, escalate: res.$1, signedBy: res.$2, remarks: res.$3);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Inspection signed off.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final checks = app.checksFor(insp.id);
        final active = app.activeInspectionId == insp.id;
        final b = Theme.of(context).brightness;
        int n(String k) => checks.where((h) => bannerOf(h) == k).length;
        return Scaffold(
          appBar: AppBar(title: Text(insp.number), actions: [
            IconButton(tooltip: 'PDF report', icon: const Icon(Icons.picture_as_pdf_rounded),
                onPressed: () => _pdf(context)),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v != 'delete') return;
                final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
                  title: const Text('Delete this inspection?'),
                  content: const Text('Its checks stay in History; only the inspection record is removed.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('CANCEL')),
                    TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('DELETE')),
                  ],
                ));
                if (ok == true) {
                  await app.deleteLocalInspection(insp);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete'))],
            ),
          ]),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('DETAILS', style: dcovLabel(t.silk)),
                const SizedBox(height: 10),
                for (final d in _details())
                  if (d.$2.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 130, child: Text(d.$1, style: TextStyle(fontSize: 12.5, color: t.ink2))),
                        Expanded(child: Text(d.$2, style: const TextStyle(fontSize: 13))),
                      ]),
                    ),
              ]),
            )),
            const SizedBox(height: 10),
            Row(children: [
              for (final s in [('Checks', '${checks.length}', t.ink),
                ('Chinese', '${n('RED')}', DcovColors.forBanner('RED', b)),
                ('Non-Chinese', '${n('GREEN')}', DcovColors.forBanner('GREEN', b)),
                ('Unknown', '${n('YELLOW') + n('GREY')}', DcovColors.forBanner('YELLOW', b))])
                Expanded(child: Card(child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.$2, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: s.$3)),
                    Text(s.$1, style: TextStyle(fontSize: 11, color: t.ink2)),
                  ]),
                ))),
            ]),
            const SizedBox(height: 10),
            if (insp.isOpen) Wrap(spacing: 10, runSpacing: 10, children: [
              active
                  ? OutlinedButton.icon(onPressed: app.clearActiveInspection,
                      icon: const Icon(Icons.pause_circle_outline), label: const Text('STOP ADDING CHECKS'))
                  : FilledButton.icon(onPressed: () => app.setActiveInspection(insp.id, insp.number),
                      icon: const Icon(Icons.play_circle_outline), label: const Text('MAKE ACTIVE')),
              FilledButton.icon(onPressed: () => _signOff(context),
                  icon: const Icon(Icons.draw_rounded), label: const Text('SIGN OFF')),
            ]),
            if (active)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text('Active: every check you make now on the Verify tab (typed, scanned or photographed) '
                    'is added to this inspection.', style: TextStyle(fontSize: 12.5, color: t.ink2)),
              ),
            const SizedBox(height: 16),
            Text('CHECKS', style: dcovLabel(t.silk)),
            const SizedBox(height: 8),
            if (checks.isEmpty)
              Text(insp.isOpen ? 'No checks yet. Make it active, then check parts on the Verify tab.'
                  : 'No checks were recorded.', style: TextStyle(fontSize: 12.5, color: t.ink2)),
            for (final h in checks)
              Card(child: ListTile(
                dense: true,
                leading: Icon(Icons.circle, size: 14, color: DcovColors.forBanner(bannerOf(h), b)),
                title: Text(h.raw, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${h.componentName.isEmpty ? 'no catalogue match' : h.componentName} - '
                    '${resultLabel(bannerOf(h))} - ${dateTime(h.at)}',
                    style: TextStyle(fontSize: 11.5, color: t.ink2)),
              )),
          ]),
        );
      },
    );
  }
}

class _LocalSignOffDialog extends StatefulWidget {
  final AppState app;
  final bool hasChinese;
  const _LocalSignOffDialog({required this.app, required this.hasChinese});
  @override
  State<_LocalSignOffDialog> createState() => _LocalSignOffDialogState();
}

class _LocalSignOffDialogState extends State<_LocalSignOffDialog> {
  late bool _escalate = widget.hasChinese;
  late final _name = TextEditingController(text: widget.app.currentOperator);
  final _remarks = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    return AlertDialog(
      title: const Text('Sign off inspection'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (widget.hasChinese)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('Chinese-origin parts were found in this inspection.',
                style: TextStyle(color: DcovColors.forBanner('RED', b), fontWeight: FontWeight.w600)),
          ),
        RadioGroup<bool>(
          groupValue: _escalate,
          onChanged: (v) => setState(() => _escalate = v ?? false),
          child: const Column(children: [
            RadioListTile<bool>(value: false, contentPadding: EdgeInsets.zero,
                title: Text('Completed'), subtitle: Text('Checked; findings recorded')),
            RadioListTile<bool>(value: true, contentPadding: EdgeInsets.zero,
                title: Text('Escalate'), subtitle: Text('Chinese or unresolved parts need action')),
          ]),
        ),
        TextField(controller: _name,
            decoration: const InputDecoration(labelText: 'Signed by (name / rank)')),
        const SizedBox(height: 8),
        TextField(controller: _remarks, maxLines: 2,
            decoration: const InputDecoration(labelText: 'Remarks (optional)')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            Navigator.pop(context, (_escalate, _name.text.trim(), _remarks.text.trim()));
          },
          child: const Text('SIGN OFF'),
        ),
      ],
    );
  }
}
