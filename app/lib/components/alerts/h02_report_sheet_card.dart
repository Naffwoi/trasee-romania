import 'package:flutter/material.dart';

import '../../i18n/app_localizations.dart';
import '../../theme/hiiko_tokens.dart';

/// Item descriptor for the H02 3x3 report grid.
class H02ReportOption {
  const H02ReportOption({
    required this.id,
    required this.label,
    required this.ttlLabel,
    required this.icon,
    required this.isHazard,
  });

  final String id;
  final String label;
  final String ttlLabel;
  final IconData icon;
  final bool isHazard;
}

/// H02 — Raportează sheet/card with 3x3 grid, optional detail, and offline note.
class H02ReportSheetCard extends StatelessWidget {
  const H02ReportSheetCard({
    super.key,
    required this.options,
    this.selectedId,
    this.noteController,
    this.onSelect,
    this.onSubmit,
    this.onClose,
  });

  final List<H02ReportOption> options;
  final String? selectedId;
  final TextEditingController? noteController;
  final ValueChanged<String>? onSelect;
  final VoidCallback? onSubmit;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted;
    final forest = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final onForest = isDark ? HiikoTokens.darkOnPrimary : HiikoTokens.surface;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final mint = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;

    final hasSelection = selectedId != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 32),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      l10n.alert_report_question,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.alert_report_subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close, size: 18, color: ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: options.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.92,
            ),
            itemBuilder: (context, index) {
              final opt = options[index];
              final isSelected = opt.id == selectedId;
              return InkWell(
                onTap: () => onSelect?.call(opt.id),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected ? forest : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: opt.isHazard ? dangerBg : mint,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          opt.icon,
                          size: 18,
                          color: opt.isHazard ? dangerText : forest,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        opt.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        opt.ttlLabel,
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Icon(Icons.edit_outlined, size: 18, color: muted),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: noteController,
                    style: TextStyle(fontSize: 14, color: ink),
                    decoration: InputDecoration(
                      hintText: l10n.alert_report_detail_hint,
                      hintStyle: TextStyle(fontSize: 14, color: muted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: hasSelection ? onSubmit : null,
              style: FilledButton.styleFrom(
                backgroundColor: forest,
                disabledBackgroundColor: forest.withValues(alpha: 0.4),
                foregroundColor: onForest,
                disabledForegroundColor: onForest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              child: Text(
                l10n.alert_report_submit,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.wifi, size: 14, color: muted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  l10n.alert_report_offline_note,
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
