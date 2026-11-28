import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// 4-column grid of 8 Romanian massifs (done first) on the Eu tab.
class MassifGrid extends StatelessWidget {
  const MassifGrid({
    super.key,
    required this.massifIdsDone,
    required this.totalMassifs,
    this.massifs = kDefaultRomanianMassifs,
  });

  final Set<String> massifIdsDone;
  final int totalMassifs;
  final List<Massif> massifs;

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

    final doneList = <Massif>[];
    final todoList = <Massif>[];
    for (final m in massifs) {
      if (massifIdsDone.contains(m.id)) {
        doneList.add(m);
      } else {
        todoList.add(m);
      }
    }
    final visible = [...doneList, ...todoList].take(8).toList(growable: false);

    final doneBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final doneFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final todoBg = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final todoFg = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    final radius = BorderRadius.circular(18);

    return Material(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/journal#massifs'),
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.me_massifs_title,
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
                  Text(
                    l10n.me_massifs_count(massifIdsDone.length, totalMassifs),
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 14,
                      color: textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var rowStart = 0; rowStart < visible.length; rowStart += 4) ...[
                if (rowStart > 0) const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: rowStart + i < visible.length
                            ? _MassifTile(
                                massif: visible[rowStart + i],
                                done: massifIdsDone.contains(
                                  visible[rowStart + i].id,
                                ),
                                doneBg: doneBg,
                                doneFg: doneFg,
                                todoBg: todoBg,
                                todoFg: todoFg,
                                border: border,
                              )
                            : const SizedBox(height: 58),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MassifTile extends StatelessWidget {
  const _MassifTile({
    required this.massif,
    required this.done,
    required this.doneBg,
    required this.doneFg,
    required this.todoBg,
    required this.todoFg,
    required this.border,
  });

  final Massif massif;
  final bool done;
  final Color doneBg;
  final Color doneFg;
  final Color todoBg;
  final Color todoFg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: done ? doneBg : todoBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: done ? doneFg.withValues(alpha: 0.32) : border,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.terrain,
            size: 18,
            color: done ? doneFg : todoFg.withValues(alpha: 0.75),
          ),
          const SizedBox(height: 4),
          Text(
            massif.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: done ? doneFg : todoFg,
              fontWeight: done ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
