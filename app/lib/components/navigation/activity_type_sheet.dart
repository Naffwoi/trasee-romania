import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Returns the localized display label for a wire `activity_type` string
/// (`'hike'`, `'ski_touring'`, `'resort_ski'`, `'snowshoe'`).
String activityTypeLabel(AppLocalizations l10n, String? apiActivityType) =>
    switch (apiActivityType?.trim().toLowerCase()) {
      'ski_touring' => l10n.activity_type_ski_touring,
      'resort_ski' => l10n.activity_type_resort_ski,
      'snowshoe' => l10n.activity_type_snowshoe,
      _ => l10n.activity_type_hike,
    };

/// Returns the line icon corresponding to a wire `activity_type` string.
IconData activityTypeIcon(String? apiActivityType) =>
    switch (apiActivityType?.trim().toLowerCase()) {
      'ski_touring' => Icons.nordic_walking_outlined,
      'resort_ski' => Icons.downhill_skiing_outlined,
      'snowshoe' => Icons.snowshoeing_outlined,
      _ => Icons.hiking_outlined,
    };

/// Opens the hiiko activity picker modal bottom sheet (`RD12-1`, I1) and
/// returns the chosen [ActivitySportMode], or `null` if dismissed.
Future<ActivitySportMode?> showActivityTypeSheet(
  BuildContext context, {
  ActivitySportMode? selectedMode,
  ValueChanged<ActivitySportMode>? onSelected,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<ActivitySportMode>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => ActivityTypeSheet(
      selectedMode: selectedMode,
      onSelected: onSelected,
      popOnSelect: true,
    ),
  );
}

class _ActivityOption {
  const _ActivityOption({
    required this.apiValue,
    required this.mode,
    required this.icon,
    required this.title,
    required this.description,
  });

  final String apiValue;
  final ActivitySportMode mode;
  final IconData icon;
  final String title;
  final String description;
}

/// Selectable 4-activity picker sheet (`hike`, `ski_touring`, `resort_ski`,
/// `snowshoe`) styled with [HiikoTokens] light & dark palettes (`RD12-1`, I1).
class ActivityTypeSheet extends ConsumerWidget {
  const ActivityTypeSheet({
    super.key,
    this.selectedMode,
    this.onSelected,
    this.onClose,
    this.popOnSelect = false,
  });

  /// Explicit initial selection; when `null`, reads [preferredSportModeProvider].
  final ActivitySportMode? selectedMode;

  /// Optional custom callback invoked on selection. When `null`, updates
  /// `smartOutdoorPrefsProvider.notifier.setPreferredSportMode`.
  final ValueChanged<ActivitySportMode>? onSelected;

  /// Optional custom close handler. When `null`, calls `Navigator.maybePop`.
  final VoidCallback? onClose;

  /// When `true` (used by [showActivityTypeSheet]), pops the current route
  /// returning the chosen [ActivitySportMode] after handling selection.
  final bool popOnSelect;

  void _handleSelect(
    BuildContext context,
    WidgetRef ref,
    ActivitySportMode mode,
  ) {
    final customHandler = onSelected;
    if (customHandler != null) {
      customHandler(mode);
    } else {
      unawaited(
        ref
            .read(smartOutdoorPrefsProvider.notifier)
            .setPreferredSportMode(mode),
      );
    }
    if (popOnSelect) {
      Navigator.of(context).pop<ActivitySportMode>(mode);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ActivitySportMode activeMode =
        selectedMode ?? ref.watch<ActivitySportMode>(preferredSportModeProvider);
    final activeWire = activeMode.apiActivityType;

    final surfaceBg = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final accentColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final onAccentColor = isDark ? HiikoTokens.darkOnPrimary : Colors.white;
    final unselectedCardBg = isDark
        ? HiikoTokens.darkBackground
        : HiikoTokens.sage;
    final selectedCardBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final unselectedIconBg = isDark
        ? HiikoTokens.darkSurface
        : HiikoTokens.surface;

    final options = <_ActivityOption>[
      _ActivityOption(
        apiValue: 'hike',
        mode: ActivitySportMode.hiking,
        icon: activityTypeIcon('hike'),
        title: l10n.activity_type_hike,
        description: l10n.activity_type_hike_desc,
      ),
      _ActivityOption(
        apiValue: 'ski_touring',
        mode: ActivitySportMode.skiTouring,
        icon: activityTypeIcon('ski_touring'),
        title: l10n.activity_type_ski_touring,
        description: l10n.activity_type_ski_touring_desc,
      ),
      _ActivityOption(
        apiValue: 'resort_ski',
        mode: ActivitySportMode.alpineSki,
        icon: activityTypeIcon('resort_ski'),
        title: l10n.activity_type_resort_ski,
        description: l10n.activity_type_resort_ski_desc,
      ),
      _ActivityOption(
        apiValue: 'snowshoe',
        mode: ActivitySportMode.snowshoe,
        icon: activityTypeIcon('snowshoe'),
        title: l10n.activity_type_snowshoe,
        description: l10n.activity_type_snowshoe_desc,
      ),
    ];

    return Container(
      key: const ValueKey('activity-type-sheet'),
      color: surfaceBg,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: borderColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.activity_picker_title,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              fontWeight: FontWeight.w800,
                              color: inkColor,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            l10n.activity_picker_subtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: secondaryColor,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const ValueKey('activity-type-sheet-close'),
                    tooltip: l10n.close,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: Icon(Icons.close, color: inkColor),
                    onPressed:
                        onClose ?? () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _ActivityOptionCard(
                  option: options[i],
                  selected: activeWire == options[i].apiValue,
                  selectedBg: selectedCardBg,
                  unselectedBg: unselectedCardBg,
                  selectedBorder: accentColor,
                  unselectedBorder: borderColor,
                  accentColor: accentColor,
                  onAccentColor: onAccentColor,
                  unselectedIconBg: unselectedIconBg,
                  inkColor: inkColor,
                  secondaryColor: secondaryColor,
                  onTap: () => _handleSelect(context, ref, options[i].mode),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityOptionCard extends StatelessWidget {
  const _ActivityOptionCard({
    required this.option,
    required this.selected,
    required this.selectedBg,
    required this.unselectedBg,
    required this.selectedBorder,
    required this.unselectedBorder,
    required this.accentColor,
    required this.onAccentColor,
    required this.unselectedIconBg,
    required this.inkColor,
    required this.secondaryColor,
    required this.onTap,
  });

  final _ActivityOption option;
  final bool selected;
  final Color selectedBg;
  final Color unselectedBg;
  final Color selectedBorder;
  final Color unselectedBorder;
  final Color accentColor;
  final Color onAccentColor;
  final Color unselectedIconBg;
  final Color inkColor;
  final Color secondaryColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${option.title}. ${option.description}',
      child: Material(
        color: selected ? selectedBg : unselectedBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? selectedBorder : unselectedBorder,
            width: selected ? 1.5 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('activity-type-option-${option.apiValue}'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: selected ? accentColor : unselectedIconBg,
                      borderRadius: BorderRadius.circular(12),
                      border: selected
                          ? null
                          : Border.all(color: unselectedBorder),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      option.icon,
                      size: 22,
                      color: selected ? onAccentColor : accentColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          option.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w700,
                            color: inkColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          option.description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: secondaryColor,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.check_circle_rounded,
                      size: 22,
                      color: accentColor,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
