import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show fitnessPaceProvider;
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;
import 'package:hiiko/util/route/trip_assistant_scorer.dart';

/// Injectable candidate pool for [TripAssistantScreen]. Defaults to offline
/// library trails (`trailLibraryProvider`), degrading safely to empty in
/// headless widget tests without an initialized ObjectBox store.
final tripAssistantCandidatesProvider =
    Provider<List<TripAssistantCandidate>>((ref) {
      try {
        final trails = ref.watch(trailLibraryProvider);
        return [for (final t in trails) TripAssistantCandidate(trail: t)];
      } catch (_) {
        return const <TripAssistantCandidate>[];
      }
    });

/// Offline-first 3-section Trip Assistant wizard (`I4-1`).
class TripAssistantScreen extends ConsumerStatefulWidget {
  const TripAssistantScreen({super.key});

  @override
  ConsumerState<TripAssistantScreen> createState() =>
      _TripAssistantScreenState();
}

class _TripAssistantScreenState extends ConsumerState<TripAssistantScreen> {
  String? _selectedMassifName;
  int? _maxDurationMinutes = 240; // 4h default
  int? _departureHour; // null => Now
  String? _preferredDifficulty; // null | easy | moderate | hard
  bool _requireSunsetSafe = true;
  bool _requireFamilyOrWater = false;
  bool _requireTrain = false;
  bool _hasEvaluated = false;
  TripAssistantEvaluation? _cachedEvaluation;
  Object? _lastEvalKey;
  int _evalNonce = 0;

  DateTime _resolveDepartureTime() {
    final now = DateTime.now();
    if (_departureHour == null) return now;
    return DateTime(now.year, now.month, now.day, _departureHour!, 0);
  }

  TripAssistantQuery _buildQuery(FitnessPaceLevel paceLevel) =>
      TripAssistantQuery(
        massifName: _selectedMassifName,
        maxDurationMinutes: _maxDurationMinutes,
        preferredDifficulty: _preferredDifficulty,
        departureTime: _resolveDepartureTime(),
        requireFamilyFriendlyOrWater: _requireFamilyOrWater,
        requireSunsetSafe: _requireSunsetSafe,
        requireTrainAccessible: _requireTrain,
        paceLevel: paceLevel,
      );

  String _safetyLabel(LightSafetyStatus status, bool isRo) {
    switch (status) {
      case LightSafetyStatus.daylightSafe:
        return isRo ? 'Bună' : 'Safe';
      case LightSafetyStatus.ridgeShade:
        return isRo ? 'Umbră creastă' : 'Ridge shade';
      case LightSafetyStatus.twilightWarning:
        return isRo ? 'La limită' : 'Tight';
      case LightSafetyStatus.nightDanger:
        return isRo ? 'Risc noapte' : 'Night risk';
    }
  }

  Color _safetyColor(LightSafetyStatus status, OutdoorTokens tokens) {
    switch (status) {
      case LightSafetyStatus.daylightSafe:
        return tokens.statusSafe;
      case LightSafetyStatus.ridgeShade:
      case LightSafetyStatus.twilightWarning:
        return tokens.statusWarning;
      case LightSafetyStatus.nightDanger:
        return tokens.statusDanger;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final isRo = Localizations.localeOf(context).languageCode == 'ro';
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final unit = ref.watch(unitProvider);
    final massifs =
        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
    final candidates = ref.watch(tripAssistantCandidatesProvider);
    final fitnessPace = ref.watch(fitnessPaceProvider);
    final demGrid = ref.watch(tileProxyServerProvider)?.terrainDemGrid;

    TripAssistantEvaluation? evaluation;
    if (_hasEvaluated) {
      final evalKey = Object.hash(
        _evalNonce,
        _selectedMassifName,
        _maxDurationMinutes,
        _departureHour,
        _preferredDifficulty,
        _requireSunsetSafe,
        _requireFamilyOrWater,
        _requireTrain,
        fitnessPace,
        isRo,
        identityHashCode(candidates),
        identityHashCode(demGrid),
      );
      if (_cachedEvaluation == null || _lastEvalKey != evalKey) {
        _cachedEvaluation = TripAssistantScorer.evaluate(
          query: _buildQuery(fitnessPace),
          candidates: candidates,
          dem: demGrid,
          isRo: isRo,
          paceLevel: fitnessPace,
        );
        _lastEvalKey = evalKey;
      }
      evaluation = _cachedEvaluation;
    }

    return Scaffold(
      appBar: HiikoPageHeader(titleText: l10n.tripAssistantTitle),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Section 1: Where?
              _SectionCard(
                tokens: tokens,
                title: isRo ? '1. Unde mergi?' : '1. Where?',
                child: SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: const ValueKey('trip-massif-any'),
                          label: Text(isRo ? 'Oriunde' : 'Anywhere'),
                          selected: _selectedMassifName == null,
                          onSelected: (_) =>
                              setState(() => _selectedMassifName = null),
                        ),
                      ),
                      for (final Massif m in massifs)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            key: ValueKey('trip-massif-${m.id}'),
                            label: Text(m.name),
                            selected: _selectedMassifName == m.name,
                            onSelected: (_) =>
                                setState(() => _selectedMassifName = m.name),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Section 2: Duration, departure & level
              _SectionCard(
                tokens: tokens,
                title: isRo
                    ? '2. Cât timp și ce nivel?'
                    : '2. Time budget & level',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in <({int? min, String label})>[
                          (min: 120, label: '2h'),
                          (min: 240, label: '4h'),
                          (min: 360, label: '6h'),
                          (min: 480, label: '8h+'),
                          (min: null, label: isRo ? 'Nelimitat' : 'Any'),
                        ])
                          ChoiceChip(
                            label: Text(entry.label),
                            selected: _maxDurationMinutes == entry.min,
                            onSelected: (_) =>
                                setState(() => _maxDurationMinutes = entry.min),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final dep in <({int? hour, String label})>[
                          (hour: null, label: isRo ? 'Acum' : 'Now'),
                          (hour: 7, label: '07:00'),
                          (hour: 9, label: '09:00'),
                          (hour: 11, label: '11:00'),
                          (hour: 14, label: '14:00'),
                        ])
                          ChoiceChip(
                            label: Text(dep.label),
                            selected: _departureHour == dep.hour,
                            onSelected: (_) =>
                                setState(() => _departureHour = dep.hour),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final diff in <({String? val, String label})>[
                          (val: null, label: isRo ? 'Orice nivel' : 'Any'),
                          (val: 'easy', label: l10n.easy),
                          (val: 'moderate', label: l10n.moderate),
                          (val: 'hard', label: l10n.difficult),
                        ])
                          ChoiceChip(
                            label: Text(diff.label),
                            selected: _preferredDifficulty == diff.val,
                            onSelected: (_) =>
                                setState(() => _preferredDifficulty = diff.val),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Section 3: Safety & preferences
              _SectionCard(
                tokens: tokens,
                title: isRo
                    ? '3. Siguranță & Preferințe'
                    : '3. Safety & Preferences',
                child: Column(
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        isRo ? 'Întoarcere pe lumină' : 'Return in daylight',
                      ),
                      value: _requireSunsetSafe,
                      onChanged: (v) => setState(() => _requireSunsetSafe = v),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        isRo
                            ? 'Potrivit familie / sursă de apă'
                            : 'Family-friendly / water source',
                      ),
                      value: _requireFamilyOrWater,
                      onChanged: (v) =>
                          setState(() => _requireFamilyOrWater = v),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(l10n.chip_by_train),
                      value: _requireTrain,
                      onChanged: (v) => setState(() => _requireTrain = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              HiikoButton(
                key: const ValueKey('trip-assistant-run-btn'),
                primary: true,
                onPressed: () => setState(() {
                  _hasEvaluated = true;
                  _evalNonce++;
                }),
                child: Text(l10n.tripAssistantRunButton),
              ),

              if (evaluation != null) ...[
                const SizedBox(height: 20),
                if (evaluation.exactMatches.isNotEmpty) ...[
                  Text(
                    isRo
                        ? 'Recomandări (${evaluation.exactMatches.length})'
                        : 'Recommendations (${evaluation.exactMatches.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in evaluation.exactMatches)
                    _ResultCard(
                      item: item,
                      tokens: tokens,
                      unit: unit,
                      l10n: l10n,
                      isRo: isRo,
                      safetyLabel: item.solarStatus != null
                          ? _safetyLabel(item.solarStatus!, isRo)
                          : '-',
                      safetyColor: item.solarStatus != null
                          ? _safetyColor(item.solarStatus!, tokens)
                          : tokens.statusInfo,
                      onTap: () =>
                          GoRouter.maybeOf(context)?.push('/trail/${item.trail.id}'),
                    ),
                ] else if (evaluation.nearMissAlternatives.isNotEmpty) ...[
                  Text(
                    isRo
                        ? 'Nicio potrivire exactă — alternative apropiate'
                        : 'No exact match — closest alternatives',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: tokens.statusWarning,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in evaluation.nearMissAlternatives)
                    _ResultCard(
                      item: item,
                      tokens: tokens,
                      unit: unit,
                      l10n: l10n,
                      isRo: isRo,
                      safetyLabel: item.solarStatus != null
                          ? _safetyLabel(item.solarStatus!, isRo)
                          : '-',
                      safetyColor: item.solarStatus != null
                          ? _safetyColor(item.solarStatus!, tokens)
                          : tokens.statusInfo,
                      onTap: () =>
                          GoRouter.maybeOf(context)?.push('/trail/${item.trail.id}'),
                    ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      isRo
                          ? 'Nu există trasee în cache. Descarcă un masiv sau explorează harta.'
                          : 'No cached trails available yet.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.tokens,
    required this.title,
    required this.child,
  });

  final OutdoorTokens tokens;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.item,
    required this.tokens,
    required this.unit,
    required this.l10n,
    required this.isRo,
    required this.safetyLabel,
    required this.safetyColor,
    required this.onTap,
  });

  final TripCandidateScore item;
  final OutdoorTokens tokens;
  final String unit;
  final AppLocalizations l10n;
  final bool isRo;
  final String safetyLabel;
  final Color safetyColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Trail trail = item.trail;
    final hours = item.estimatedDurationMinutes ~/ 60;
    final mins = item.estimatedDurationMinutes % 60;
    final durStr = hours > 0 ? '${hours}h ${mins}m' : '${mins}m';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: tokens.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      trail.name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.actionPrimary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${item.score.round()}/100',
                      style: tabularMetricStyle(
                        theme.textTheme.labelSmall!.copyWith(
                          color: tokens.actionPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${formatDistance(trail.distance, unit: unit)} · $durStr · +${formatElevation(trail.elevationGain, unit: unit)}',
                style: tabularMetricStyle(
                  theme.textTheme.bodySmall!.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (item.nearMissLabel != null)
                    _TagChip(
                      label: item.nearMissLabel!,
                      color: tokens.statusWarning,
                    ),
                  _TagChip(
                    label: l10n.tripAssistantSafetyBadge(safetyLabel),
                    color: safetyColor,
                  ),
                  for (final r in item.reasons)
                    _TagChip(label: r, color: tokens.statusInfo),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
