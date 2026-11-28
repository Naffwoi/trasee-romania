import 'dart:convert';

import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

/// Pure GeoJSON serialization helpers for navigation map sources.
String encodeBreadcrumbGeoJson(List<Wpt> pts) {
  final coords = <List<double>>[
    for (final p in pts)
      if (p.lat != null && p.lon != null && p.lat!.isFinite && p.lon!.isFinite)
        <double>[p.lon!, p.lat!],
  ];
  if (coords.length < 2) {
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode(<String, Object?>{
    'type': 'Feature',
    'properties': <String, Object?>{},
    'geometry': <String, Object?>{
      'type': 'LineString',
      'coordinates': coords,
    },
  });
}

String encodeOffTrailGeoJson(OffTrailRerouteResult? reroute) {
  if (reroute == null || reroute.points.length < 2) {
    return jsonEncode(<String, Object?>{
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode(<String, Object?>{
    'type': 'Feature',
    'properties': <String, Object?>{},
    'geometry': <String, Object?>{
      'type': 'LineString',
      'coordinates': <List<double>>[
        for (final p in reroute.points) <double>[p.lon, p.lat],
      ],
    },
  });
}

String encodeOffTrailCandidatesGeoJson({
  required bool sheetOpen,
  required OffTrailReturnChoice selectedChoice,
  BacktrackRoute? backtrack,
  OffTrailRerouteResult? shortest,
  OffTrailRerouteResult? minClimb,
}) {
  Map<String, Object?>? buildFeature(
    List<List<double>> coords, {
    required String option,
    required String color,
    required bool selected,
  }) {
    if (coords.length < 2) return null;
    return <String, Object?>{
      'type': 'Feature',
      'properties': <String, Object?>{
        'option': option,
        'color': color,
        'selected': selected,
      },
      'geometry': <String, Object?>{
        'type': 'LineString',
        'coordinates': coords,
      },
    };
  }

  final backFeature = backtrack == null
      ? null
      : buildFeature(
          <List<double>>[
            for (final g in backtrack.points) <double>[g.lon, g.lat],
          ],
          option: 'backtrack',
          color: '#1F5A4E',
          selected: selectedChoice == OffTrailReturnChoice.backtrack,
        );
  final shortFeature = shortest == null
      ? null
      : buildFeature(
          <List<double>>[
            for (final p in shortest.points) <double>[p.lon, p.lat],
          ],
          option: 'shortest',
          color: '#EA580C',
          selected: selectedChoice == OffTrailReturnChoice.shortest,
        );
  final flatFeature = minClimb == null
      ? null
      : buildFeature(
          <List<double>>[
            for (final p in minClimb.points) <double>[p.lon, p.lat],
          ],
          option: 'minClimb',
          color: '#4A9183',
          selected: selectedChoice == OffTrailReturnChoice.minClimb,
        );

  final features = <Map<String, Object?>>[];
  if (sheetOpen) {
    final ordered = <(OffTrailReturnChoice, Map<String, Object?>?)>[
      (OffTrailReturnChoice.backtrack, backFeature),
      (OffTrailReturnChoice.shortest, shortFeature),
      (OffTrailReturnChoice.minClimb, flatFeature),
    ];
    for (final (choice, feat) in ordered) {
      if (choice != selectedChoice && feat != null) features.add(feat);
    }
    for (final (choice, feat) in ordered) {
      if (choice == selectedChoice && feat != null) features.add(feat);
    }
  } else {
    final chosen = switch (selectedChoice) {
      OffTrailReturnChoice.backtrack =>
        backFeature ?? shortFeature ?? flatFeature,
      OffTrailReturnChoice.shortest =>
        shortFeature ?? flatFeature ?? backFeature,
      OffTrailReturnChoice.minClimb =>
        flatFeature ?? shortFeature ?? backFeature,
    };
    if (chosen != null) features.add(chosen);
  }

  return jsonEncode(<String, Object?>{
    'type': 'FeatureCollection',
    'features': features,
  });
}

String encodeActiveRouteGeoJson(List<NavTrackPoint>? route) {
  if (route == null || route.length < 2) {
    return jsonEncode(const <String, Object?>{
      'type': 'FeatureCollection',
      'features': <Object?>[],
    });
  }
  return jsonEncode(<String, Object?>{
    'type': 'FeatureCollection',
    'features': <Object?>[
      <String, Object?>{
        'type': 'Feature',
        'properties': const <String, Object?>{},
        'geometry': <String, Object?>{
          'type': 'LineString',
          'coordinates': <List<double>>[
            for (final p in route) <double>[p.lon, p.lat],
          ],
        },
      },
    ],
  });
}
