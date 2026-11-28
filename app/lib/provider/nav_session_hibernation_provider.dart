import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';

/// A hike exists (visible or minimised). Replaces the old reference-counted
/// `navSessionHibernationProvider`: the host owns at most one session.
final navSessionActiveProvider = Provider<bool>(
  (ref) => ref.watch(activeNavigationHostProvider) != NavHostState.none,
);

/// The hike covers the app. Only then do the map tabs give up their native
/// map, compass and GPS (one GL surface, one sensor set). While the hike is
/// minimised the map tab keeps its map and reads the hike's position through
/// [ForegroundPositionStream.attachNavigationFeed].
final navScreenVisibleProvider = Provider<bool>(
  (ref) => ref.watch(activeNavigationHostProvider) == NavHostState.visible,
);

/// Returns `true` only when the enclosing route is visibly active
/// (`TickerMode`) AND the hike does not cover the app.
bool shouldAcquireForegroundMapSensors(BuildContext context, WidgetRef ref) {
  final tickersEnabled = TickerMode.valuesOf(context).enabled;
  final navVisible = ref.watch(navScreenVisibleProvider);
  return tickersEnabled && !navVisible;
}
