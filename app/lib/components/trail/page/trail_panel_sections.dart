import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart' as html;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/components/trail/trail_how_it_rides_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/surface_verdict_repository.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/watch_gpx_exporter.dart';

final RegExp _generatedStatsLinePattern = RegExp(
  r'^(?:[-•*]\s*)?(?:lungime|altitudine|diferen[țţ][ăa](?:\s+de\s+nivel)?|durat[ăa]|dificultate|length|elevation(?:\s+gain)?|duration|difficulty)\s*:',
  caseSensitive: false,
);

final RegExp _importedMetadataLinePattern = RegExp(
  r'^(?:[-•*]\s*)?(?:marcaj\s+turistic|traseu|diferen[țţ][ăa](?:\s+de\s+nivel)?|re[țţ]ea|acces\s+cu\s+trenul|lungime|altitudine|durat[ăa]|dificultate|length|elevation(?:\s+gain)?|duration|difficulty)\s*:',
  caseSensitive: false,
);

final RegExp _sourceLinePattern = RegExp(
  r'^(?:[-•*]\s*)?(?:surs[ăa]|source)\s*:\s*(.+)$',
  caseSensitive: false,
);

final RegExp _osmParenIdPattern = RegExp(
  r'\s*\(osm:[^)]*\)',
  caseSensitive: false,
);

/// Splits [rawDescription] into narrative text, auto-generated stats
/// boilerplate (`Lungime: ...`), and cleaned bottom source attribution
/// (`"OpenStreetMap"` without raw `(osm:relation:...)`), stripping imported
/// metadata lines (`Marcaj turistic:`, `Traseu:`, `Rețea:`, `Acces cu trenul:`).
({String narrative, List<String> statsLines, String? sourceAttribution})
splitTrailDescription(String rawDescription) {
  final plain = formatHtmlAsText(rawDescription);
  if (plain.isEmpty) {
    return (narrative: '', statsLines: const [], sourceAttribution: null);
  }
  final statsLines = <String>[];
  final narrativeLines = <String>[];
  String? sourceAttribution;
  for (final line in plain.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      if (narrativeLines.isNotEmpty && narrativeLines.last.isNotEmpty) {
        narrativeLines.add('');
      }
      continue;
    }
    final sourceMatch = _sourceLinePattern.firstMatch(trimmed);
    if (sourceMatch != null) {
      final cleaned = sourceMatch
          .group(1)!
          .replaceAll(_osmParenIdPattern, '')
          .trim();
      if (cleaned.isNotEmpty) sourceAttribution ??= cleaned;
      continue;
    }
    if (_generatedStatsLinePattern.hasMatch(trimmed)) {
      statsLines.add(trimmed);
    } else if (_importedMetadataLinePattern.hasMatch(trimmed)) {
      continue;
    } else {
      narrativeLines.add(trimmed);
    }
  }
  final narrative = narrativeLines.join('\n').trim();
  return (
    narrative: narrative,
    statsLines: statsLines,
    sourceAttribution: sourceAttribution,
  );
}

/// Outlined button exporting and sharing a GPX copy suitable for GPS watches.
class TrailWatchGpxExportButton extends StatelessWidget {
  const TrailWatchGpxExportButton({super.key, required this.trail});

  final Trail trail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        key: const ValueKey('trail-export-watch-gpx-btn'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          side: BorderSide(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: () async {
          try {
            await WatchGpxExporter.exportAndShare(trail: trail);
          } catch (_) {
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(context)
              ?..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(l10n.something_went_wrong)),
              );
          }
        },
        icon: Icon(
          Icons.watch_outlined,
          size: 18,
          color: tokens.actionPrimary,
        ),
        label: Text(
          l10n.exportWatchGpxButton,
          style: theme.textTheme.labelLarge?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: tokens.inkPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Expandable `'Despre traseu'` section rendering a 17 px bold heading and
/// narrative trail description in 15 px `inkSecondary` at 80% opacity,
/// stripping auto-generated `Lungime / Altitudine / Diferență` boilerplate.
class TrailDescriptionBlock extends StatefulWidget {
  const TrailDescriptionBlock({super.key, required this.description});

  final String description;

  @override
  State<TrailDescriptionBlock> createState() => _TrailDescriptionBlockState();
}

class _TrailDescriptionBlockState extends State<TrailDescriptionBlock> {
  static const _maxLength = 150;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final split = splitTrailDescription(widget.description);
    if (split.narrative.isEmpty) {
      return const SizedBox.shrink();
    }

    final hasBoilerplate =
        split.statsLines.isNotEmpty ||
        split.narrative != formatHtmlAsText(widget.description);
    final preview = formatHtmlAsTextPreview(split.narrative, _maxLength);
    final bodyStyle = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontFamily: HiikoTokens.fontFamily,
      fontSize: 15,
      height: 1.45,
      color: tokens.inkSecondary.withValues(alpha: 0.8),
    );

    return Column(
      key: const ValueKey('trail-about-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.trail_about_title,
          style: (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(height: 8),
        if (preview.truncated && !_expanded)
          Text('${preview.text}…', style: bodyStyle)
        else if (hasBoilerplate)
          Text(split.narrative, style: bodyStyle)
        else
          html.Html(
            data: widget.description,
            style: {
              'body': html.Style(
                margin: html.Margins.zero,
                padding: html.HtmlPaddings.zero,
                fontFamily: HiikoTokens.fontFamily,
                fontSize: html.FontSize(15),
                lineHeight: const html.LineHeight(1.45),
                color: tokens.inkSecondary.withValues(alpha: 0.8),
              ),
              'p': html.Style(
                margin: html.Margins.only(bottom: 8),
                padding: html.HtmlPaddings.zero,
              ),
            },
          ),
        if (preview.truncated)
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                _expanded ? l10n.show_less : l10n.trail_read_more,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: tokens.actionPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Lower `'Detalii tehnice'` section holding dual difficulty (`Efort F · Tehnic T`),
/// route type, extracted stats metadata, and watch GPX export.
class TrailTechnicalDetailsSection extends ConsumerWidget {
  const TrailTechnicalDetailsSection({
    super.key,
    required this.trail,
    this.dualDifficulty,
    this.isSkeleton = false,
  });

  final Trail trail;
  final TrailDualDifficultyResult? dualDifficulty;
  final bool isSkeleton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isSkeleton) return const SizedBox.shrink();
    final hasGpx = trail.expand?.gpx != null;
    final split = splitTrailDescription(trail.description);
    if (dualDifficulty == null && !hasGpx && split.statsLines.isEmpty) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final unit = _resolveUnit(ref);
    final localeStr = Localizations.localeOf(context).toString();

    return Container(
      key: const ValueKey('trail-technical-details'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trail_technical_details_title,
            style: (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
          if (dualDifficulty != null || trail.isLoop) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (dualDifficulty != null)
                  TrailDualDifficultyPill(
                    key: const ValueKey('trail-dual-difficulty-pill'),
                    result: dualDifficulty!,
                  ),
                if (trail.isLoop)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.hairlineBorder,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Text(
                      l10n.trail_type_loop,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (split.statsLines.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in split.statsLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  line,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
          ] else if (trail.distance > 0 || trail.elevationLoss > 0) ...[
            const SizedBox(height: 10),
            Text(
              [
                if (trail.distance > 0)
                  '${l10n.trail_stat_distance_label}: ${formatDistance(trail.distance, unit: unit, locale: localeStr)}',
                if (trail.elevationLoss > 0)
                  '-${formatElevation(trail.elevationLoss, unit: unit)}',
              ].join(' · '),
              style: tabularMetricStyle(
                (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
          ],
          if (hasGpx) ...[
            const SizedBox(height: 12),
            TrailWatchGpxExportButton(trail: trail),
          ],
        ],
      ),
    );
  }

  String _resolveUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (e) {
      if (!e.toString().contains('UnimplementedError')) rethrow;
      return 'metric';
    }
  }
}

/// Live surface/ride verdict card wrapper with optimistic vote state.
class TrailRideVerdictSlot extends ConsumerStatefulWidget {
  const TrailRideVerdictSlot({super.key, required this.trailId});

  final String trailId;

  @override
  ConsumerState<TrailRideVerdictSlot> createState() =>
      _TrailRideVerdictSlotState();
}

class _TrailRideVerdictSlotState extends ConsumerState<TrailRideVerdictSlot> {
  TrailRideVerdict? _optimisticVerdict;
  SurfaceFirmness? _selectedFirmness;
  bool _submitting = false;

  @override
  void didUpdateWidget(covariant TrailRideVerdictSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trailId != widget.trailId) {
      _optimisticVerdict = null;
      _selectedFirmness = null;
      _submitting = false;
    }
  }

  Future<void> _handleVote(SurfaceFirmness firmness) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _selectedFirmness = firmness;
    });
    try {
      final updated = await ref
          .read(surfaceVerdictRepositoryProvider)
          .submitVote(
            widget.trailId,
            firmness: firmness,
            cramponsNeeded: firmness == SurfaceFirmness.icy,
          );
      if (!mounted) return;
      setState(() {
        _optimisticVerdict = updated;
        _submitting = false;
      });
      ref.invalidate(trailRideVerdictProvider(widget.trailId));
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncVerdict = ref.watch(trailRideVerdictProvider(widget.trailId));
    final fetched = asyncVerdict.value;
    final verdict = _optimisticVerdict ?? fetched;
    if (verdict == null) {
      return const SizedBox.shrink();
    }
    final isMeaningful =
        verdict.trailId.isNotEmpty ||
        verdict.firmnessScores.isNotEmpty ||
        verdict.recentVotesCount > 0 ||
        verdict.isWeatherEstimated ||
        verdict.cramponsRecommended ||
        verdict.windHoldRisk ||
        verdict.snowDepthCm > 0;
    if (!isMeaningful) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TrailHowItRidesCard(
        verdict: verdict,
        isSubmitting: _submitting,
        selectedFirmness: _selectedFirmness,
        onVoteSelected: _handleVote,
      ),
    );
  }
}
