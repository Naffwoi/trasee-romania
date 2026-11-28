import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/journal/massifs.dart';

/// Canonical list of the 32 Romanian Carpathian massifs used as fallback when
/// `assets/data/ro_massifs_v1.json` is unavailable (e.g. isolated widget tests).
///
/// Aliases [kDefaultRomaniaMassifs] so UI and journal code share one canonical
/// catalog with full peak anchors.
const List<Massif> kDefaultRomanianMassifs = kDefaultRomaniaMassifs;

/// Loads the 32 Romanian massifs from `assets/data/ro_massifs_v1.json`, falling
/// back to [kDefaultRomanianMassifs] if the asset cannot be decoded.
final massifCatalogProvider = FutureProvider<List<Massif>>(
  (ref) => loadMassifs(),
);
