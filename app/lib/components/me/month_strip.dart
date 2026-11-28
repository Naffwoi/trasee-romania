import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Formats a short month label for [month] in [localeTag], stripping any
/// trailing period and capitalising the first character (e.g. `"Ian"`, `"Nov"`).
String formatShortMonthLabel(DateTime month, String localeTag) {
  String raw;
  try {
    raw = DateFormat('LLL', localeTag).format(month);
  } catch (_) {
    raw = DateFormat('LLL').format(month);
  }
  final cleaned = raw.trim().replaceAll(RegExp(r'\.+$'), '');
  if (cleaned.isEmpty) return '';
  return cleaned[0].toUpperCase() + cleaned.substring(1);
}

/// 7-month "O tură pe lună" streak strip card on the Eu tab.
class MonthStrip extends StatelessWidget {
  const MonthStrip({
    super.key,
    required this.months,
    required this.streak,
  });

  final List<MonthCell> months;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final unfilledBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final localeTag = Localizations.localeOf(context).toLanguageTag();

    final filledColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final filledIconColor = isDark ? HiikoTokens.darkOnPrimary : Colors.white;

    return Material(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.me_month_title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.me_month_streak(streak),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 14,
                      color: streak > 0 ? filledColor : textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final cell in months)
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: cell.hasHike
                                ? filledColor
                                : unfilledBg.withValues(
                                    alpha: cell.isFuture ? 0.55 : 1.0,
                                  ),
                            borderRadius: BorderRadius.circular(10),
                            border: cell.hasHike
                                ? null
                                : Border.all(
                                    color: border.withValues(
                                      alpha: cell.isFuture ? 0.55 : 1.0,
                                    ),
                                  ),
                          ),
                          child: cell.hasHike
                              ? Icon(
                                  Icons.check,
                                  size: 16,
                                  color: filledIconColor,
                                )
                              : null,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatShortMonthLabel(cell.month, localeTag),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: cell.isFuture
                                ? textSecondary.withValues(alpha: 0.65)
                                : textSecondary,
                          ),
                        ),
                      ],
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
