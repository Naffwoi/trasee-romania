import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

export 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show
        FitnessPaceNotifier,
        SmartOutdoorPrefsNotifier,
        avoidSteepHillsProvider,
        fitnessPaceProvider,
        maxSacGradeProvider,
        smartOutdoorPrefsProvider;

/// The route planner sheet's "Settings" tab: hosts the auto-routing toggle,
/// the unified 5-option travel-profile picker, and fitness pace / SAC / slope
/// preferences.
///
/// Reads/writes [routeAnchorsProvider] directly — no constructor params.
/// Never accepts the sheet's shared `scrollController` (flutter#55388):
/// `TabBarView` keeps every page mounted simultaneously, so only
/// [RouteAnchorListTab] may hold that controller. This tab manages its own
/// scroll via a plain [SingleChildScrollView].
class SettingsTab extends ConsumerWidget {
  final ScrollController? scrollController;

  const SettingsTab({super.key, this.scrollController});

  static String _paceLabel(AppLocalizations l10n, FitnessPaceLevel level) {
    switch (level) {
      case FitnessPaceLevel.relaxed:
        return l10n.plannerFitnessRelaxed;
      case FitnessPaceLevel.steady:
        return l10n.plannerFitnessSteady;
      case FitnessPaceLevel.moderate:
        return l10n.plannerFitnessModerate;
      case FitnessPaceLevel.fast:
        return l10n.plannerFitnessFast;
      case FitnessPaceLevel.veryFast:
        return l10n.plannerFitnessVeryFast;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(routeAnchorsProvider);
    final categories = ref.watch(categoryProvider).value ?? const [];
    final notifier = ref.read(routeAnchorsProvider.notifier);
    final selectedBucket = bucketForState(
      state.travelProfile,
      state.costingOptions,
    );
    final paceLevel = ref.watch(fitnessPaceProvider);
    final maxSacGrade = ref.watch(maxSacGradeProvider);
    final avoidSteepHills = ref.watch(avoidSteepHillsProvider);
    final isPedestrian =
        selectedBucket == RouteTravelBucket.hiking ||
        state.travelProfile == 'pedestrian';

    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    void onPaceSelected(FitnessPaceLevel nextPace) {
      if (paceLevel == nextPace) return;
      ref.read(fitnessPaceProvider.notifier).setPaceLevel(nextPace);
    }

    void onMaxSacSelected(SacHikingGrade? nextGrade) {
      if (maxSacGrade == nextGrade) return;
      ref.read(smartOutdoorPrefsProvider.notifier).setMaxSacGrade(nextGrade);
    }

    void onAvoidSteepChanged(bool nextAvoid) {
      if (avoidSteepHills == nextAvoid) return;
      ref.read(smartOutdoorPrefsProvider.notifier).setAvoidSteepHills(nextAvoid);
    }

    return SingleChildScrollView(
      controller: scrollController,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Text(
                l10n.auto_routing,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            subtitle: Text(l10n.auto_routing_hint),
            value: state.autoRoutingEnabled,
            onChanged: (_) => notifier.toggleAutoRouting(),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.travel_profile,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final bucket in RouteTravelBucket.values) ...[
            _BucketCard(
              bucket: bucket,
              l10n: l10n,
              icon: bucketIcon(
                bucket,
                categories,
                ref.watch(subcategoryProvider),
              ),
              selected: bucket == selectedBucket,
              // No-op on the already-active bucket — switchProfile clears
              // undo/redo and re-dispatches every segment, so re-tapping the
              // current selection must not pay that cost for nothing.
              onTap: bucket == selectedBucket
                  ? null
                  : () => notifier.switchProfile(
                      bucket.costing,
                      costingOptionsFor(
                        bucket,
                        paceLevel: paceLevel,
                        maxSacGrade: maxSacGrade,
                        avoidSteepHills: avoidSteepHills,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          Text(
            l10n.plannerFitnessLabel,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final level in FitnessPaceLevel.values)
                ChoiceChip(
                  key: ValueKey('planner-fitness-${level.name}'),
                  label: Text(_paceLabel(l10n, level)),
                  selected: paceLevel == level,
                  onSelected: (_) => onPaceSelected(level),
                ),
            ],
          ),
          if (isPedestrian) ...[
            const SizedBox(height: 16),
            Text(
              l10n.plannerMaxSacLabel,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  key: const ValueKey('planner-sac-none'),
                  label: Text(l10n.all),
                  selected: maxSacGrade == null,
                  onSelected: (_) => onMaxSacSelected(null),
                ),
                for (final grade in SacHikingGrade.values)
                  ChoiceChip(
                    key: ValueKey('planner-sac-${grade.name}'),
                    label: Text(grade.code),
                    selected: maxSacGrade == grade,
                    onSelected: (_) => onMaxSacSelected(
                      maxSacGrade == grade ? null : grade,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onAvoidSteepChanged(!avoidSteepHills),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.plannerAvoidSteepLabel,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Switch(
                    key: const ValueKey('planner-avoid-steep-switch'),
                    value: avoidSteepHills,
                    onChanged: onAvoidSteepChanged,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable travel-bucket card, visually matching
/// `travel_profile_sheet.dart`'s `_TravelProfileCard` (16px card radius,
/// `secondaryContainer` @ 40% alpha icon badge, `primary` icon tint) with an
/// added accent border/tint when [selected] is the current bucket.
class _BucketCard extends StatelessWidget {
  final RouteTravelBucket bucket;
  final AppLocalizations l10n;
  final Widget icon;
  final bool selected;
  final VoidCallback? onTap;

  const _BucketCard({
    required this.bucket,
    required this.l10n,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.outline,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer.withValues(
                    alpha: 0.4,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: icon,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bucket.localizedLabel(l10n),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      bucket.localizedDescription(l10n),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle,
                  color: theme.brightness == Brightness.light
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
