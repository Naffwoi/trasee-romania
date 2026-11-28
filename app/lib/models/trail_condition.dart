import 'package:hiiko/i18n/app_localizations.dart';

/// Standardized hike-report and trail-review conditions (wire values match
/// PocketBase multi-select options on `comments.conditions`).
enum TrailCondition {
  markingGood('marcaj_bun'),
  markingFaded('marcaj_sters'),
  mud('noroi'),
  ice('gheata'),
  snow('zapada'),
  fallenTree('copac_cazut'),
  springFlows('izvorul_curge'),
  crowded('aglomerat'),
  quiet('liniste');

  const TrailCondition(this.wire);

  final String wire;

  static TrailCondition? fromWire(String wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }
}

/// Localized label for a [TrailCondition] pill/chip.
String trailConditionLabel(AppLocalizations l10n, TrailCondition c) {
  switch (c) {
    case TrailCondition.markingGood:
      return l10n.trail_condition_marcaj_bun;
    case TrailCondition.markingFaded:
      return l10n.trail_condition_marcaj_sters;
    case TrailCondition.mud:
      return l10n.trail_condition_noroi;
    case TrailCondition.ice:
      return l10n.trail_condition_gheata;
    case TrailCondition.snow:
      return l10n.trail_condition_zapada;
    case TrailCondition.fallenTree:
      return l10n.trail_condition_copac_cazut;
    case TrailCondition.springFlows:
      return l10n.trail_condition_izvorul_curge;
    case TrailCondition.crowded:
      return l10n.trail_condition_aglomerat;
    case TrailCondition.quiet:
      return l10n.trail_condition_liniste;
  }
}
