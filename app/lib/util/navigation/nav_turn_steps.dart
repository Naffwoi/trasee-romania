import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

/// Builds the ordered list of navigation instruction steps from [steps].
///
/// Drops entries whose trimmed instruction is empty while preserving every
/// valid maneuver in order — crucially, consecutive same-direction turns (such
/// as right -> right or left -> left) are never coalesced or dropped (`RD4-1`).
List<NavigateManeuver> buildNavInstructionSteps(List<NavigateManeuver> steps) {
  if (steps.isEmpty) return const <NavigateManeuver>[];

  final result = <NavigateManeuver>[];
  for (final step in steps) {
    final trimmed = step.instruction.trim();
    if (trimmed.isEmpty) continue;
    result.add(
      trimmed == step.instruction ? step : step.copyWith(instruction: trimmed),
    );
  }
  return List<NavigateManeuver>.unmodifiable(result);
}

/// Synthesizes turn-by-turn instruction steps directly from [points] via
/// [TrailManeuverSynthesizer.fromNavPoints] and normalizes them with
/// [buildNavInstructionSteps].
List<NavigateManeuver> synthesizeRouteInstructionSteps(
  List<NavTrackPoint> points, {
  String localeCode = 'ro',
}) {
  if (points.length < 2) return const <NavigateManeuver>[];
  final maneuvers = TrailManeuverSynthesizer.fromNavPoints(
    points,
    localeCode: localeCode,
  ).maneuvers;
  return buildNavInstructionSteps(maneuvers);
}
