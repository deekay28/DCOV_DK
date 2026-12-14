import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/strings.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/dcov_theme.dart';

/// Banner colour of a history entry.
String historyBanner(HistoryEntry h) => h.banner.isNotEmpty ? h.banner
    : h.result == 'chinese' ? 'RED' : h.result == 'non_chinese' ? 'GREEN'
    : h.result == 'unknown_origin' ? 'YELLOW' : 'GREY';

/// Short verdict word for a chip: CHINESE / NON-CHINESE / DOUBT / NO LINK /
/// NOT FOUND.
String historyVerdictWord(HistoryEntry h) {
  final b = historyBanner(h);
  if (b == 'RED') return 'CHINESE';
  if (b == 'GREEN') return 'NON-CHINESE';
  if (b == 'YELLOW') return 'DOUBT';
  return h.result == 'no_link' ? 'NO LINK' : 'NOT FOUND';
}

/// How the check was made, for the meta line.
String historyHow(HistoryEntry h) => switch (h.mode) {
      'component_photo' => 'Photo', 'ocr' => 'Photo', 'barcode' || 'qr' => 'Scanned',
      _ => h.method == 'component_photo' ? 'Photo' : 'Typed' };

/// Coloured verdict chip.
class VerdictChip extends StatelessWidget {
  final String banner, label;
  const VerdictChip({super.key, required this.banner, required this.label});
  @override
  Widget build(BuildContext context) {
    final c = DcovColors.forBanner(banner, Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(999)),
      child: Text(context.tr(label), style: TextStyle(color: c, fontSize: 12.5,
          fontWeight: FontWeight.w800, letterSpacing: 0.3)),
    );
  }
}

/// One check in History / Home: photo (or a chip icon), what was checked,
/// the remark in the verdict colour, a meta line and a verdict chip.
class HistoryRow extends StatelessWidget {
  final AppState app;
  final HistoryEntry h;
  final VoidCallback? onTap;
  final bool showStatus;
  /// Show the date in the meta line (rows not grouped by day).
  final bool showDate;
  const HistoryRow({super.key, required this.app, required this.h, this.onTap,
      this.showStatus = false, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final banner = historyBanner(h);
    final color = DcovColors.forBanner(banner, Theme.of(context).brightness);
    final thumb = app.historyThumb(h);
    final photo = h.method == 'component_photo';
    final title = photo && h.componentName.isNotEmpty && !h.raw.toLowerCase().contains(h.componentName.toLowerCase())
        ? '${h.componentName} · ${h.raw}' : h.raw;
    final remark = h.remarks.isNotEmpty ? h.remarks
        : h.method == 'none' || h.score == 0
            ? (h.componentName.isNotEmpty ? h.componentName : context.tr('Not in catalogue'))
            : '${context.tr('Catalogue')}: ${h.componentName} · ${h.method} ${h.score.toStringAsFixed(0)}%';
    String? insp;
    if (h.inspectionId.isNotEmpty) {
      for (final i in app.localInspections) {
        if (i.id == h.inspectionId) insp = i.serialNumber.isNotEmpty ? i.serialNumber : i.number;
      }
    }
    final meta = [
      context.tr(historyHow(h)),
      if (insp != null) insp,
      if (h.operator.isNotEmpty) h.operator,
      DateFormat(showDate ? 'dd MMM HH:mm' : 'HH:mm').format(h.at),
      if (showStatus && h.status == 'pending_sync') context.tr('to sync'),
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 58, height: 58, color: thumb != null ? Colors.white : t.accent.withValues(alpha: 0.12),
              child: thumb != null
                  ? Image.file(thumb, fit: BoxFit.cover, cacheWidth: 174)
                  : Icon(photo ? Icons.camera_alt_rounded : Icons.memory_rounded, color: t.accent, size: 28)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: photo ? null : 'RobotoMono', fontSize: 15.5,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(remark, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: banner == 'GREY' || banner == 'GREEN' ? t.ink2 : color,
                    height: 1.25)),
            const SizedBox(height: 2),
            Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: t.silk)),
          ])),
          const SizedBox(width: 8),
          VerdictChip(banner: banner, label: historyVerdictWord(h)),
        ]),
      ),
    );
  }
}
