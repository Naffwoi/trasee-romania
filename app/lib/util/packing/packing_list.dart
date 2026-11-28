import 'package:hiiko/i18n/app_localizations.dart';

enum PackSeason { summer, shoulder, winter }

enum PackDuration { hours, day, days }

enum PackAltitude { low, mid, high }

/// One item in the packing checklist, carrying a stable key and localized label.
class PackItem {
  const PackItem({required this.key, required this.label});

  final String key;
  final String Function(AppLocalizations l10n) label;
}

/// Maps a calendar date to the default Carpathian hiking season.
PackSeason defaultPackSeason(DateTime now) {
  return switch (now.month) {
    6 || 7 || 8 => PackSeason.summer,
    12 || 1 || 2 || 3 => PackSeason.winter,
    _ => PackSeason.shoulder,
  };
}

PackSeason? parsePackSeason(String? raw) => switch (raw?.trim().toLowerCase()) {
  'summer' => PackSeason.summer,
  'shoulder' => PackSeason.shoulder,
  'winter' => PackSeason.winter,
  _ => null,
};

PackDuration? parsePackDuration(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'hours' => PackDuration.hours,
      'day' => PackDuration.day,
      'days' => PackDuration.days,
      _ => null,
    };

PackAltitude? parsePackAltitude(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'low' => PackAltitude.low,
      'mid' => PackAltitude.mid,
      'high' => PackAltitude.high,
      _ => null,
    };

/// Computes the deterministic packing checklist for a given season, duration,
/// and altitude band.
List<PackItem> packingList(
  PackSeason season,
  PackDuration duration,
  PackAltitude altitude,
) {
  final items = <PackItem>[
    PackItem(key: 'pack_water', label: (l10n) => l10n.pack_water),
    PackItem(key: 'pack_food', label: (l10n) => l10n.pack_food),
    PackItem(key: 'pack_phone', label: (l10n) => l10n.pack_phone),
    PackItem(key: 'pack_map', label: (l10n) => l10n.pack_map),
    PackItem(key: 'pack_firstaid', label: (l10n) => l10n.pack_firstaid),
    PackItem(key: 'pack_whistle', label: (l10n) => l10n.pack_whistle),
  ];

  if (!(season == PackSeason.summer && duration == PackDuration.hours)) {
    items.add(
      PackItem(key: 'pack_headlamp', label: (l10n) => l10n.pack_headlamp),
    );
  }

  items.add(PackItem(key: 'pack_rain', label: (l10n) => l10n.pack_rain));

  if (season != PackSeason.summer ||
      altitude != PackAltitude.low ||
      duration != PackDuration.hours) {
    items.add(PackItem(key: 'pack_warm', label: (l10n) => l10n.pack_warm));
  }

  if (season == PackSeason.winter || altitude == PackAltitude.high) {
    items.add(
      PackItem(key: 'pack_hat_gloves', label: (l10n) => l10n.pack_hat_gloves),
    );
  }

  if (season == PackSeason.summer ||
      altitude == PackAltitude.high ||
      season == PackSeason.winter) {
    items.add(PackItem(key: 'pack_sun', label: (l10n) => l10n.pack_sun));
  }

  items.add(PackItem(key: 'pack_boots', label: (l10n) => l10n.pack_boots));

  if (duration != PackDuration.hours || altitude == PackAltitude.high) {
    items.add(PackItem(key: 'pack_poles', label: (l10n) => l10n.pack_poles));
  }

  if (season == PackSeason.winter ||
      (season == PackSeason.shoulder && altitude == PackAltitude.high)) {
    items.add(
      PackItem(key: 'pack_crampons', label: (l10n) => l10n.pack_crampons),
    );
  }

  if (season == PackSeason.winter) {
    items.add(
      PackItem(key: 'pack_gaiters', label: (l10n) => l10n.pack_gaiters),
    );
  }

  if (duration == PackDuration.days) {
    items.add(
      PackItem(key: 'pack_sleeping', label: (l10n) => l10n.pack_sleeping),
    );
    items.add(
      PackItem(key: 'pack_shelter', label: (l10n) => l10n.pack_shelter),
    );
    items.add(PackItem(key: 'pack_purify', label: (l10n) => l10n.pack_purify));
  }

  items.add(PackItem(key: 'pack_id_cash', label: (l10n) => l10n.pack_id_cash));
  items.add(PackItem(key: 'pack_trash', label: (l10n) => l10n.pack_trash));

  return List.unmodifiable(items);
}
