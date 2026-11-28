import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/nearby_trail_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Opens the "Alege traseul" bottom sheet when tapping a tight or zoomed-in
/// map cluster so the user can pick one of its trails without zooming forever.
Future<void> showClusterTrailPickerSheet(
  BuildContext context, {
  required List<TrailSearchResult> trails,
  required ValueChanged<TrailSearchResult> onSelect,
}) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => ClusterTrailPickerSheet(
      trails: trails,
      onSelect: (trail) {
        Navigator.of(sheetContext).pop();
        onSelect(trail);
      },
    ),
  );
}

/// Bottom sheet listing the trails inside a tapped map cluster.
class ClusterTrailPickerSheet extends StatelessWidget {
  const ClusterTrailPickerSheet({
    super.key,
    required this.trails,
    required this.onSelect,
  });

  final List<TrailSearchResult> trails;
  final ValueChanged<TrailSearchResult> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.55;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final handleColor = isDark
        ? HiikoTokens.darkBorder
        : HiikoTokens.borderStrong;
    final closeBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: handleColor,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.map_choose_trail,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('cluster-picker-close'),
                  tooltip: l10n.close,
                  onPressed: () => Navigator.of(context).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: closeBg,
                    foregroundColor: ink,
                    minimumSize: const Size(36, 36),
                    padding: EdgeInsets.zero,
                  ),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(16, 4, 16, bottomInset + 16),
              itemCount: trails.length,
              separatorBuilder: (_, _) => const SizedBox(height: 2),
              itemBuilder: (context, index) {
                final trail = trails[index];
                return NearbyTrailRow(
                  key: ValueKey('cluster-picker-row-${trail.id}'),
                  trail: trail,
                  onTap: () => onSelect(trail),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
