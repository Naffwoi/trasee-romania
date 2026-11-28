import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Opens the C07 offline trail download sheet.
Future<void> showTrailDownloadSheet(
  BuildContext context, {
  required String trailName,
  int estimatedMb = 38,
  double progress = 0.0,
  bool isDownloading = false,
  VoidCallback? onStartOrContinue,
  VoidCallback? onStop,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => TrailDownloadSheet(
      trailName: trailName,
      estimatedMb: estimatedMb,
      progress: progress,
      isDownloading: isDownloading,
      onStartOrContinue: onStartOrContinue,
      onStop: onStop,
    ),
  );
}

class TrailDownloadSheet extends StatefulWidget {
  final String trailName;
  final int estimatedMb;
  final double progress;
  final bool isDownloading;
  final VoidCallback? onStartOrContinue;
  final VoidCallback? onStop;

  const TrailDownloadSheet({
    super.key,
    required this.trailName,
    this.estimatedMb = 38,
    this.progress = 0.0,
    this.isDownloading = false,
    this.onStartOrContinue,
    this.onStop,
  });

  @override
  State<TrailDownloadSheet> createState() => _TrailDownloadSheetState();
}

class _TrailDownloadSheetState extends State<TrailDownloadSheet> {
  bool _wifiOnly = false;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final pct = (widget.progress.clamp(0.0, 1.0) * 100).round();
    final doneMb = (widget.estimatedMb * widget.progress.clamp(0.0, 1.0)).round();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.offline_sheet_title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.offline_sheet_subtitle,
              style: TextStyle(
                fontSize: 14,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              height: 130,
              decoration: BoxDecoration(
                color: tokens.actionPrimary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.actionPrimary.withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.map_outlined,
                      size: 32,
                      color: tokens.actionPrimary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.trailName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.offline_sheet_radius(widget.estimatedMb),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: widget.isDownloading ? widget.progress : 0.0,
                minHeight: 6,
                backgroundColor: tokens.surfaceElevated,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.actionPrimary),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.offline_sheet_downloading(pct),
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                  ),
                ),
                Text(
                  l10n.offline_sheet_mb_progress(doneMb, widget.estimatedMb),
                  style: TextStyle(
                    fontSize: 12,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              l10n.offline_sheet_mobile_data,
              style: TextStyle(
                fontSize: 13,
                color: tokens.inkSecondary,
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                l10n.offline_sheet_wifi_only,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.inkPrimary,
                ),
              ),
              subtitle: Text(
                l10n.offline_sheet_wifi_wait,
                style: TextStyle(
                  fontSize: 12,
                  color: tokens.inkSecondary,
                ),
              ),
              value: _wifiOnly,
              activeTrackColor: tokens.actionPrimary,
              onChanged: (v) => setState(() => _wifiOnly = v),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('offline-sheet-stop-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25),
                      ),
                    ),
                    onPressed: () {
                      widget.onStop?.call();
                      Navigator.of(context).pop();
                    },
                    child: Text(l10n.offline_sheet_stop),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('offline-sheet-continue-btn'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.actionPrimary,
                      foregroundColor: tokens.onActionPrimary,
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25),
                      ),
                    ),
                    onPressed: () {
                      widget.onStartOrContinue?.call();
                      Navigator.of(context).pop();
                    },
                    child: Text(l10n.offline_sheet_continue_bg),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
