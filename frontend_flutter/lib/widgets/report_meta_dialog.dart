import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/app_state.dart';
import '../services/pdf_reports.dart';

/// Asks for the details printed at the top of a PDF report. The unit is
/// remembered; the inspector defaults to the signed-in user.
Future<ReportMeta?> askReportMeta(BuildContext context, AppState app,
    {String subjectLabel = 'Drone / item ID', String subject = ''}) {
  final unit = TextEditingController(text: app.store.reportUnit);
  final inspector = TextEditingController(text: app.isLoggedIn
      ? app.session!.username
      : app.isLocalSignedIn ? app.localUser!.username : '');
  final subj = TextEditingController(text: subject);
  final remarks = TextEditingController();
  return showDialog<ReportMeta>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.tr('PDF report details')),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: unit, decoration: InputDecoration(labelText: ctx.tr('Unit / organisation'))),
        const SizedBox(height: 10),
        TextField(controller: inspector, decoration: InputDecoration(labelText: ctx.tr('Inspected by (name / rank)'))),
        const SizedBox(height: 10),
        TextField(controller: subj, decoration: InputDecoration(labelText: ctx.tr(subjectLabel))),
        const SizedBox(height: 10),
        TextField(controller: remarks, minLines: 2, maxLines: 4,
            decoration: InputDecoration(labelText: ctx.tr('Remarks (optional)'))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('CANCEL'))),
        FilledButton.icon(
          icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
          onPressed: () {
            app.store.setReportUnit(unit.text.trim());
            Navigator.pop(ctx, ReportMeta(unit: unit.text.trim(), inspector: inspector.text.trim(),
                subject: subj.text.trim(), remarks: remarks.text.trim()));
          },
          label: Text(ctx.tr('CREATE PDF')),
        ),
      ],
    ),
  );
}
