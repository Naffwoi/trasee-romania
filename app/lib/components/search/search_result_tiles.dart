import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/trail_photo_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/search/global_search_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/format.dart';

// One tile per search result type. Shared by the search screens' live
// results and their search history so every row matches the B01 canvas design.

Widget? _buildDistanceTrailing(
  BuildContext context,
  double? distanceMeters,
  String unit,
) {
  if (distanceMeters == null || !distanceMeters.isFinite) return null;
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final muted = isDark
      ? HiikoTokens.darkTextSecondary
      : HiikoTokens.textSecondary;
  final locale = Localizations.localeOf(context).toString();
  return Text(
    formatDistance(distanceMeters, unit: unit, locale: locale),
    style: HiikoTokens.numbers.copyWith(
      color: muted,
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
    ),
  );
}

class SearchTrailTile extends ConsumerWidget {
  final TrailSearchResult trail;
  final String unit;
  final double? distanceMeters;
  final bool isHistory;
  final VoidCallback onTap;

  const SearchTrailTile({
    super.key,
    required this.trail,
    required this.unit,
    this.distanceMeters,
    this.isHistory = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final locale = Localizations.localeOf(context).toString();
    final diff = trailDifficultyStyle(context, trail.difficulty);
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isHistory
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage)
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
    final iconFg = isHistory
        ? muted
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final effectiveDistance = trail.geoDistanceM ?? distanceMeters;

    final subtitleParts = <String>[
      l10n.trail(1),
      diff.label,
      formatDistance(trail.distance, unit: unit, locale: locale),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(
              isHistory ? Icons.schedule_rounded : Icons.terrain_rounded,
              size: 20,
              color: iconFg,
            ),
          ),
          title: Text(
            trail.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitleParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HiikoTokens.numbers.copyWith(color: muted, fontSize: 13.5),
          ),
          trailing: _buildDistanceTrailing(context, effectiveDistance, unit),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchListTile extends StatelessWidget {
  final ListSearchResult list;
  final VoidCallback onTap;

  const SearchListTile({super.key, required this.list, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final iconFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(Icons.list_alt_rounded, size: 20, color: iconFg),
          ),
          onTap: onTap,
          title: Text(
            list.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            '${list.trails} ${l10n.trail(list.trails)}${list.authorName.isNotEmpty ? ' · ${list.authorName}' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 13.5),
          ),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchLocationTile extends StatelessWidget {
  final LocationSearchResult location;
  final String unit;
  final double? distanceMeters;
  final bool isHistory;
  final VoidCallback onTap;

  const SearchLocationTile({
    super.key,
    required this.location,
    this.unit = 'metric',
    this.distanceMeters,
    this.isHistory = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isHistory
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage)
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
    final iconFg = isHistory
        ? muted
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(
              isHistory ? Icons.schedule_rounded : Icons.location_on_outlined,
              size: 20,
              color: iconFg,
            ),
          ),
          title: Text(
            location.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: location.description.isNotEmpty
              ? Text(
                  location.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 13.5),
                )
              : null,
          trailing: _buildDistanceTrailing(context, distanceMeters, unit),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchMassifTile extends StatelessWidget {
  final Massif massif;
  final String unit;
  final double? distanceMeters;
  final VoidCallback onTap;

  const SearchMassifTile({
    super.key,
    required this.massif,
    required this.unit,
    this.distanceMeters,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final iconFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    MassifAnchor? topAnchor;
    for (final anchor in massif.anchors) {
      if (topAnchor == null || (anchor.ele ?? 0) > (topAnchor.ele ?? 0)) {
        topAnchor = anchor;
      }
    }
    final topEle = topAnchor?.ele;
    final subtitleParts = <String>[
      l10n.search_massif_type,
      if (topAnchor != null) ...[
        topAnchor.peak,
        if (topEle != null && topEle > 0)
          formatElevation(topEle.toDouble(), unit: unit),
      ],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(Icons.terrain_outlined, size: 20, color: iconFg),
          ),
          title: Text(
            massif.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitleParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HiikoTokens.numbers.copyWith(color: muted, fontSize: 13.5),
          ),
          trailing: _buildDistanceTrailing(context, distanceMeters, unit),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchCabinTile extends StatelessWidget {
  final LocationSearchResult cabin;
  final String unit;
  final double? distanceMeters;
  final VoidCallback onTap;

  const SearchCabinTile({
    super.key,
    required this.cabin,
    required this.unit,
    this.distanceMeters,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final iconFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(Icons.home_outlined, size: 20, color: iconFg),
          ),
          title: Text(
            cabin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: cabin.description.isNotEmpty
              ? Text(
                  cabin.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 13.5),
                )
              : null,
          trailing: _buildDistanceTrailing(context, distanceMeters, unit),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchStationTile extends StatelessWidget {
  final StationSearchResult station;
  final String unit;
  final double? distanceMeters;
  final VoidCallback onTap;

  const SearchStationTile({
    super.key,
    required this.station,
    required this.unit,
    this.distanceMeters,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final rawName = station.name.trim();
    final norm = stripRomanianDiacritics(rawName, asciiOnly: false)
        .toLowerCase();
    final title = norm.startsWith('gara ')
        ? rawName
        : l10n.rail_station_label(rawName);
    final subtitle = station.trailCount > 0
        ? l10n.explore_count(station.trailCount)
        : (station.description.isNotEmpty ? station.description : null);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(Icons.train_outlined, size: 20, color: ink),
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: subtitle != null
              ? Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HiikoTokens.numbers.copyWith(
                    color: muted,
                    fontSize: 13.5,
                  ),
                )
              : null,
          trailing: _buildDistanceTrailing(context, distanceMeters, unit),
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}

class SearchActorTile extends StatelessWidget {
  final ActorSearchResult actor;
  final VoidCallback onTap;

  const SearchActorTile({super.key, required this.actor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final iconBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final iconFg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final displayName = actor.username.isNotEmpty
        ? actor.username
        : actor.preferredUsername;
    final subtitle =
        '@${actor.preferredUsername}${actor.isLocal ? "" : "@${actor.domain}"}';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: iconBg,
            child: Icon(Icons.person_outline_rounded, size: 20, color: iconFg),
          ),
          title: Text(
            displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: muted, fontSize: 13.5),
          ),
          onTap: onTap,
        ),
        Divider(height: 1, indent: 72, endIndent: 16, color: borderColor),
      ],
    );
  }
}
