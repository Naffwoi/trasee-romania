import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:maplibre/maplibre.dart' as ml;

/// Romania plus the Republic of Moldova, with a small margin (DE-6).
const double kRomaniaWest = 19.8;
const double kRomaniaSouth = 43.3;
const double kRomaniaEast = 30.3;
const double kRomaniaNorth = 48.6;

/// Lowest zoom the user can reach: the whole country fits a portrait phone.
const double kRomaniaMinZoom = 5;

/// `bounds` for raster sources ([west, south, east, north]).
const List<double> kRomaniaRasterBounds = <double>[
  kRomaniaWest,
  kRomaniaSouth,
  kRomaniaEast,
  kRomaniaNorth,
];

const ml.LngLatBounds _kCenterBounds = ml.LngLatBounds(
  longitudeWest: kRomaniaWest,
  longitudeEast: kRomaniaEast,
  latitudeSouth: kRomaniaSouth,
  latitudeNorth: kRomaniaNorth,
);

/// iOS limits the visible screen (MLNMapView.maximumScreenBounds), so the box
/// must be taller and wider than the country or zoom 5 is unreachable.
const ml.LngLatBounds _kScreenBounds = ml.LngLatBounds(
  longitudeWest: 16.0,
  longitudeEast: 34.0,
  latitudeSouth: 39.5,
  latitudeNorth: 52.5,
);

/// Android limits the camera centre; iOS limits the visible screen.
ml.LngLatBounds romaniaCameraBounds([TargetPlatform? platform]) =>
    (platform ?? defaultTargetPlatform) == TargetPlatform.iOS
        ? _kScreenBounds
        : _kCenterBounds;

bool isInsideRomania(double lat, double lon) =>
    lat >= kRomaniaSouth &&
    lat <= kRomaniaNorth &&
    lon >= kRomaniaWest &&
    lon <= kRomaniaEast;
