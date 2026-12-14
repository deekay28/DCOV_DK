import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/strings.dart';
import '../models/models.dart';
import '../services/app_state.dart';
import '../theme/dcov_theme.dart';
import 'verdict_widgets.dart';

/// Banner colour of a history entry.
String historyBanner(HistoryEntry h) => h.banner.isNotEmpty ? h.banner
    : h.result == 'chinese' ? 'RED' : h.result == 'non_chinese' ? 'GREEN'
    : h.result == 'unknown_origin' ? 'YELLOW' : 'GREY';

/// Short verdict word for a chip: CHINESE / NON-CHINESE / DOUBT / NOT FOUND.
String historyVerdictWord(HistoryEntry h) {
  final b = historyBanner(h);
  if (b == 'RED') return 'CHINESE';
  if (b == 'GREEN') return 'NON-CHINESE';
  if (b == 'YELLOW') return 'DOUBT';
  return 'NOT FOUND';
}

/// Coloured verdict chip.
class VerdictChip extends StatelessWidget {
  final String banner, label;
  const VerdictChip({super.key, required this.banner, required this.label});
  @override
  Widget build(BuildContext context) {
    final c = DcovColors.forBanner(banner, Theme.of(context).brightness);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999), border: Border.all(color: c.withValues(alpha: 0.6))),
      child: Text(context.tr(label), style: TextStyle(color: c, fontSize: 10.5,
          fontWeight: FontWeight.w800, letterSpacing: 0.6)),
    );
  }
}

/// One check in History / Home: photo (or verdict icon), what was checked,
/// the remark and a verdict chip.
class HistoryRow extends StatelessWidget {
  final AppState app;
  final HistoryEntry h;
  final VoidCallback? onTap;
  final bool showStatus;
  const HistoryRow({super.key, required this.app, required this.h, this.onTap,
      this.showStatus = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final banner = historyBanner(h);
    final color = DcovColors.forBanner(banner, Theme.of(context).brightness);
    final thumb = app.historyThumb(h);
    final photo = h.method == 'component_photo';
    final sub = photo
        ? h.componentName
        : h.method == 'none' || h.score == 0
            ? '${h.componentName.isNotEmpty ? h.componentName : context.tr('Not in catalogue')} · ${h.mode}'
            : '${h.componentName.isNotEmpty ? h.componentName : context.tr('No catalogue match')} · '
                '${h.method} · ${h.score.toStringAsFixed(0)}%';
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 48, height: 48, color: color.withValues(alpha: 0.14),
              child: thumb != null
                  ? Image.file(thumb, fit: BoxFit.cover, cacheWidth: 144)
                  : Icon(photo ? Icons.camera_alt_rounded : verdictIcon(banner), color: color, size: 24)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(h.raw, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: photo ? null : 'RobotoMono', fontSize: 14,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: t.ink2)),
            if (h.remarks.isNotEmpty)
              Text(h.remarks, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
          ])),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            VerdictChip(banner: banner, label: historyVerdictWord(h)),
            const SizedBox(height: 6),
            Text(DateFormat('dd MMM HH:mm').format(h.at),
                style: TextStyle(fontSize: 10.5, color: t.silk)),
            if (showStatus)
              Text(h.status == 'online_verified' ? 'SERVER'
                  : h.status == 'pending_sync' ? 'PENDING' : 'ON PHONE',
                  style: TextStyle(fontSize: 9, letterSpacing: 1, color: t.silk)),
          ]),
        ]),
      ),
    );
  }
}
