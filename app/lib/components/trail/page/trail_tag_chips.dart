import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Client-side derived trail highlight tags (`RD3-2`, `RD3-6`), computed
/// strictly from real structured `Trail` fields, tags, and waypoints.
enum TrailFeatureTag { views, train, water, loop, cabin, dogsOk, family }

final RegExp _nonWordRun = RegExp(r'[^a-z0-9]+');

final RegExp _waterPattern = RegExp(
  r'\b(izvor\w*|apa|cascad\w*|water\w*|spring\w*|gorge\w*|chei\w*)\b',
);
final RegExp _viewsPattern = RegExp(
  r'\b(belveder\w*|panoram\w*|creast\w*|varf\w*|privelist\w*|viewpoint\w*|summit\w*|peak\w*)\b',
);
final RegExp _cabinPattern = RegExp(
  r'\b(caban\w*|refugi\w*|hut\w*|shelter\w*)\b',
);
final RegExp _dogsPattern = RegExp(r'\b(cain\w*|dog\w*|pets?)\b');
final RegExp _familyPattern = RegExp(r'\b(famili\w*|copii\w*|family|kids?)\b');

String _normalizeTagText(String raw) {
  if (raw.isEmpty) return '';
  final buf = StringBuffer();
  final lower = raw.toLowerCase();
  for (var i = 0; i < lower.length; i++) {
    final ch = lower[i];
    switch (ch) {
      case 'ă':
      case 'â':
      case 'à':
      case 'á':
      case 'ä':
        buf.write('a');
      case 'î':
      case 'ì':
      case 'í':
      case 'ï':
        buf.write('i');
      case 'ș':
      case 'ş':
        buf.write('s');
      case 'ț':
      case 'ţ':
        buf.write('t');
      case 'é':
      case 'è':
      case 'ê':
      case 'ë':
        buf.write('e');
      case 'ó':
      case 'ò':
      case 'ô':
      case 'ö':
        buf.write('o');
      case 'ú':
      case 'ù':
      case 'û':
      case 'ü':
        buf.write('u');
      default:
        buf.write(ch);
    }
  }
  return buf.toString().replaceAll(_nonWordRun, ' ').trim();
}

/// Derives verified [TrailFeatureTag] chips from real [trail] metadata, tags,
/// and waypoints. Returns an empty list when no backing data exists.
List<TrailFeatureTag> deriveTrailTagChips(Trail trail) {
  final normalizedTags = <String>[
    for (final t in trail.tags) _normalizeTagText(t),
    for (final t in trail.summaryTags ?? const <String>[]) _normalizeTagText(t),
    for (final t in trail.expand?.tags ?? const []) _normalizeTagText(t.name),
  ].where((s) => s.isNotEmpty).toList(growable: false);

  final normalizedWaypoints = <String>[
    for (final w in trail.expand?.waypointsViaTrail ?? const [])
      if (w.name != null) _normalizeTagText(w.name!),
  ].where((s) => s.isNotEmpty).toList(growable: false);

  bool matchesAny(List<String> sources, RegExp pattern) {
    for (final s in sources) {
      if (pattern.hasMatch(s)) return true;
    }
    return false;
  }

  final tagsAndWaypoints = <String>[...normalizedTags, ...normalizedWaypoints];

  final hasViews = matchesAny(tagsAndWaypoints, _viewsPattern);
  final hasTrain =
      trail.trainAccessible || trail.railStationName.trim().isNotEmpty;
  final hasWater =
      trail.isWaterGorge || matchesAny(tagsAndWaypoints, _waterPattern);
  final hasLoop = trail.isLoop;
  final hasCabin = matchesAny(tagsAndWaypoints, _cabinPattern);
  final hasDogsOk = matchesAny(normalizedTags, _dogsPattern);
  final hasFamily = matchesAny(normalizedTags, _familyPattern);

  return <TrailFeatureTag>[
    if (hasViews) TrailFeatureTag.views,
    if (hasTrain) TrailFeatureTag.train,
    if (hasWater) TrailFeatureTag.water,
    if (hasLoop) TrailFeatureTag.loop,
    if (hasCabin) TrailFeatureTag.cabin,
    if (hasDogsOk) TrailFeatureTag.dogsOk,
    if (hasFamily) TrailFeatureTag.family,
  ];
}

class TrailTagChips extends StatelessWidget {
  const TrailTagChips({super.key, required this.trail});

  final Trail trail;

  static String _labelFor(AppLocalizations l10n, TrailFeatureTag tag) {
    return switch (tag) {
      TrailFeatureTag.views => l10n.trail_tag_views,
      TrailFeatureTag.train => l10n.trail_tag_train,
      TrailFeatureTag.water => l10n.trail_tag_water,
      TrailFeatureTag.loop => l10n.trail_tag_loop,
      TrailFeatureTag.cabin => l10n.trail_tag_cabin,
      TrailFeatureTag.dogsOk => l10n.trail_tag_dogs_ok,
      TrailFeatureTag.family => l10n.trail_tag_family,
    };
  }

  static IconData _iconFor(TrailFeatureTag tag) {
    return switch (tag) {
      TrailFeatureTag.views => Icons.landscape_outlined,
      TrailFeatureTag.train => Icons.train_outlined,
      TrailFeatureTag.water => Icons.water_drop_outlined,
      TrailFeatureTag.loop => Icons.loop_rounded,
      TrailFeatureTag.cabin => Icons.cabin_outlined,
      TrailFeatureTag.dogsOk => Icons.pets_outlined,
      TrailFeatureTag.family => Icons.family_restroom_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final tags = deriveTrailTagChips(trail);
    if (tags.isEmpty) return const SizedBox.shrink();

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final theme = Theme.of(context);

    return Wrap(
      key: const ValueKey('trail-tag-chips'),
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tag in tags)
          Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_iconFor(tag), size: 16, color: tokens.inkSecondary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _labelFor(l10n, tag),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (theme.textTheme.labelMedium ?? const TextStyle())
                        .copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontSize: 13,
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
