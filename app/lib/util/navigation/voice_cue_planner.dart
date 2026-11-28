import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';

enum VoiceCueKind {
  turnApproach,
  turnNow,
  offTrailWarning,
  backOnTrail,
  summitOrPass,
  solarWarning,
  gpsLostWarning,
  wrongDirection,
  offGridApproach,
  offGridEntered,
}

@immutable
class VoiceCueEvent {
  const VoiceCueEvent({
    required this.id,
    required this.kind,
    required this.spokenText,
    required this.priority,
    required this.createdAt,
  });

  final String id;
  final VoiceCueKind kind;
  final String spokenText;
  final int priority; // 1 = info, 2 = maneuver, 3 = safety
  final DateTime createdAt;
}

/// Deterministic offline voice cue planner (`CI-9`, `DI-6`).
///
/// Pure Dart: tracks per-maneuver and per-session announcements without
/// duplicating turn prompts, enforces cooldown between non-urgent cues, and
/// lets priority-3 safety alerts (off-trail, ridge sunset, GPS loss) bypass
/// the maneuver cooldown immediately.
class VoiceCuePlanner {
  VoiceCuePlanner({
    String localeCode = 'ro',
    this.approachDistanceM = 150.0,
    this.turnNowDistanceM = 35.0,
    this.passedToleranceM = 15.0,
    this.solarWarningThresholdMinutes = 60,
    this.offGridApproachDistanceM = 120.0,
  }) {
    _localeCode = localeCode;
  }

  late String _localeCode;
  final double approachDistanceM;
  final double turnNowDistanceM;
  final double passedToleranceM;
  final int solarWarningThresholdMinutes;
  final double offGridApproachDistanceM;

  final Set<String> _announcedKeys = <String>{};
  DateTime? _lastSpokenAt;
  bool _inOffTrailEpisode = false;
  bool _announcedCheckInInEpisode = false;
  bool _inGpsLostEpisode = false;
  bool _inWrongDirectionEpisode = false;
  int _offTrailEpisodeCount = 0;
  int _gpsLostEpisodeCount = 0;
  int _wrongDirectionEpisodeCount = 0;

  NavigateResponse? _cachedResponse;
  List<double> _cachedManeuverStartM = const <double>[];

  bool get _isRo => _localeCode.toLowerCase().startsWith('ro');

  void setLocaleCode(String localeCode) {
    _localeCode = localeCode;
  }

  void reset() {
    _announcedKeys.clear();
    _lastSpokenAt = null;
    _inOffTrailEpisode = false;
    _announcedCheckInInEpisode = false;
    _inGpsLostEpisode = false;
    _inWrongDirectionEpisode = false;
    _offTrailEpisodeCount = 0;
    _gpsLostEpisodeCount = 0;
    _wrongDirectionEpisodeCount = 0;
    _cachedResponse = null;
    _cachedManeuverStartM = const <double>[];
  }

  List<VoiceCueEvent> plan({
    required double alongTrackM,
    required NavigateResponse? response,
    required SmartOutdoorPrefs prefs,
    OffTrailAlert offTrailAlert = OffTrailAlert.none,
    String? trailMarkingLabel,
    int? minutesToRidgeSunset,
    GpsHealthIssueKind gpsHealthIssue = GpsHealthIssueKind.healthy,
    bool isWrongDirection = false,
    List<({double startM, double endM})> offGridRanges = const [],
    List<double>? maneuverStartMeters,
    DateTime? now,
  }) {
    if (!prefs.voiceCoachEnabled) return const <VoiceCueEvent>[];

    final ts = now ?? DateTime.now();
    final minInterval = Duration(
      seconds: math.max(0, prefs.voiceMinIntervalSeconds),
    );
    final cooldownOk =
        _lastSpokenAt == null || ts.difference(_lastSpokenAt!) >= minInterval;

    // 1. Priority-3 safety cues (bypass maneuver cooldown immediately).
    if (offTrailAlert == OffTrailAlert.leftTrail && !_inOffTrailEpisode) {
      _inOffTrailEpisode = true;
      _announcedCheckInInEpisode = false;
      _offTrailEpisodeCount++;
      _lastSpokenAt = ts;
      return <VoiceCueEvent>[
        VoiceCueEvent(
          id: 'off_trail:$_offTrailEpisodeCount',
          kind: VoiceCueKind.offTrailWarning,
          spokenText: _isRo
              ? 'Atenție, ai ieșit de pe traseu.'
              : 'Warning, you are off the trail.',
          priority: 3,
          createdAt: ts,
        ),
      ];
    }

    if (offTrailAlert == OffTrailAlert.checkIn && !_announcedCheckInInEpisode) {
      _inOffTrailEpisode = true;
      _announcedCheckInInEpisode = true;
      _offTrailEpisodeCount++;
      _lastSpokenAt = ts;
      return <VoiceCueEvent>[
        VoiceCueEvent(
          id: 'off_trail_checkin:$_offTrailEpisodeCount',
          kind: VoiceCueKind.offTrailWarning,
          spokenText: _isRo
              ? 'Verifică poziția: ești în afara traseului. E totul bine?'
              : 'Check your position: you are off trail. Are you okay?',
          priority: 3,
          createdAt: ts,
        ),
      ];
    }

    if (minutesToRidgeSunset != null &&
        minutesToRidgeSunset > 0 &&
        minutesToRidgeSunset < solarWarningThresholdMinutes &&
        !_announcedKeys.contains('solar_60m')) {
      _announcedKeys.add('solar_60m');
      _lastSpokenAt = ts;
      return <VoiceCueEvent>[
        VoiceCueEvent(
          id: 'solar_60m',
          kind: VoiceCueKind.solarWarning,
          spokenText: _isRo
              ? 'Atenție, mai sunt $minutesToRidgeSunset minute până la apusul după creastă.'
              : 'Warning, $minutesToRidgeSunset minutes until ridge sunset.',
          priority: 3,
          createdAt: ts,
        ),
      ];
    }

    if (gpsHealthIssue == GpsHealthIssueKind.noLocation) {
      if (!_inGpsLostEpisode) {
        _inGpsLostEpisode = true;
        _gpsLostEpisodeCount++;
        _lastSpokenAt = ts;
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: 'gps_lost:$_gpsLostEpisodeCount',
            kind: VoiceCueKind.gpsLostWarning,
            spokenText: _isRo
                ? 'Semnal GPS pierdut. Verifică telefonul.'
                : 'GPS signal lost. Check your phone.',
            priority: 3,
            createdAt: ts,
          ),
        ];
      }
    } else if (gpsHealthIssue == GpsHealthIssueKind.healthy) {
      _inGpsLostEpisode = false;
    }

    if (isWrongDirection) {
      if (!_inWrongDirectionEpisode) {
        _inWrongDirectionEpisode = true;
        _wrongDirectionEpisodeCount++;
        _lastSpokenAt = ts;
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: 'wrong_direction:$_wrongDirectionEpisodeCount',
            kind: VoiceCueKind.wrongDirection,
            spokenText: _isRo
                ? 'Atenție, mergi în sens invers față de traseu.'
                : 'Warning, you are heading in the wrong direction.',
            priority: 3,
            createdAt: ts,
          ),
        ];
      }
    } else {
      _inWrongDirectionEpisode = false;
    }

    for (var i = 0; i < offGridRanges.length; i++) {
      final range = offGridRanges[i];
      if (!range.startM.isFinite ||
          !range.endM.isFinite ||
          range.endM < range.startM) {
        continue;
      }
      if (alongTrackM >= range.startM && alongTrackM <= range.endM) {
        final enteredKey = 'offgrid_entered:$i';
        final approachKey = 'offgrid_approach:$i';
        if (_announcedKeys.contains(enteredKey)) continue;
        _announcedKeys
          ..add(enteredKey)
          ..add(approachKey);
        _lastSpokenAt = ts;
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: enteredKey,
            kind: VoiceCueKind.offGridEntered,
            spokenText: _isRo
                ? 'Ai intrat pe segmentul off-grid. Orientează-te atent după teren și busolă.'
                : 'Entering off-grid section. Navigate carefully by terrain and compass.',
            priority: 3,
            createdAt: ts,
          ),
        ];
      }
    }

    if (offTrailAlert == OffTrailAlert.backOnTrail) {
      _inOffTrailEpisode = false;
      _announcedCheckInInEpisode = false;
      if (cooldownOk) {
        _lastSpokenAt = ts;
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: 'back_on_trail:$_offTrailEpisodeCount',
            kind: VoiceCueKind.backOnTrail,
            spokenText: _isRo
                ? 'Ai revenit pe traseu.'
                : 'Back on the trail.',
            priority: 2,
            createdAt: ts,
          ),
        ];
      }
    }

    // 2. Off-grid approach & maneuver cues (respect cooldown).
    if (!cooldownOk) {
      return const <VoiceCueEvent>[];
    }

    for (var i = 0; i < offGridRanges.length; i++) {
      final range = offGridRanges[i];
      if (!range.startM.isFinite ||
          !range.endM.isFinite ||
          range.endM < range.startM) {
        continue;
      }
      final remainingM = range.startM - alongTrackM;
      if (remainingM > 0 && remainingM <= offGridApproachDistanceM) {
        final approachKey = 'offgrid_approach:$i';
        if (_announcedKeys.contains(approachKey)) continue;
        _announcedKeys.add(approachKey);
        _lastSpokenAt = ts;
        final meters = remainingM.round();
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: approachKey,
            kind: VoiceCueKind.offGridApproach,
            spokenText: _isRo
                ? 'Peste $meters de metri urmează un segment off-grid, nemarcat.'
                : 'In $meters meters, entering an off-grid unmapped section.',
            priority: 2,
            createdAt: ts,
          ),
        ];
      }
    }

    if (response == null || response.maneuvers.isEmpty) {
      return const <VoiceCueEvent>[];
    }

    final starts = maneuverStartMeters != null &&
            maneuverStartMeters.length == response.maneuvers.length
        ? maneuverStartMeters
        : _resolveManeuverStartMeters(response);

    final markingSuffix = (prefs.voiceAnnounceMarkings &&
            trailMarkingLabel != null &&
            trailMarkingLabel.trim().isNotEmpty)
        ? (_isRo
              ? '. Urmează ${trailMarkingLabel.trim()}'
              : '. Follow ${trailMarkingLabel.trim()}')
        : '';

    for (var i = 0; i < response.maneuvers.length; i++) {
      final m = response.maneuvers[i];
      if (i == 0 && m.type == TrailManeuverSynthesizer.typeStart) continue;

      final remainingM = starts[i] - alongTrackM;
      final turnNowKey = 'turnNow:$i';
      final approachKey = 'turnApproach:$i';

      if (remainingM <= turnNowDistanceM && remainingM >= -passedToleranceM) {
        if (_announcedKeys.contains(turnNowKey)) continue;
        _announcedKeys
          ..add(turnNowKey)
          ..add(approachKey);
        _lastSpokenAt = ts;
        final isLandmark = _isSummitOrWaypointInstruction(m.instruction);
        if (isLandmark) {
          return <VoiceCueEvent>[
            VoiceCueEvent(
              id: turnNowKey,
              kind: VoiceCueKind.summitOrPass,
              spokenText: m.instruction,
              priority: 1,
              createdAt: ts,
            ),
          ];
        }
        final isDestination = m.type == TrailManeuverSynthesizer.typeDestination;
        final text = isDestination
            ? m.instruction
            : (_isRo
                  ? 'Acum ${_lowercaseFirst(m.instruction)}$markingSuffix'
                  : 'Now ${_lowercaseFirst(m.instruction)}$markingSuffix');
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: turnNowKey,
            kind: VoiceCueKind.turnNow,
            spokenText: text,
            priority: 2,
            createdAt: ts,
          ),
        ];
      }

      if (remainingM > turnNowDistanceM && remainingM <= approachDistanceM) {
        if (_announcedKeys.contains(approachKey)) continue;
        _announcedKeys.add(approachKey);
        _lastSpokenAt = ts;
        final text = _isRo
            ? 'Peste 150 de metri, ${_lowercaseFirst(m.instruction)}'
            : 'In 150 meters, ${_lowercaseFirst(m.instruction)}';
        return <VoiceCueEvent>[
          VoiceCueEvent(
            id: approachKey,
            kind: VoiceCueKind.turnApproach,
            spokenText: text,
            priority: 2,
            createdAt: ts,
          ),
        ];
      }
    }

    return const <VoiceCueEvent>[];
  }

  List<double> _resolveManeuverStartMeters(NavigateResponse response) {
    if (identical(_cachedResponse, response) &&
        _cachedManeuverStartM.length == response.maneuvers.length) {
      return _cachedManeuverStartM;
    }

    final maneuvers = response.maneuvers;
    final starts = List<double>.filled(maneuvers.length, 0.0);

    if (response.shape.length >= 2) {
      final cumM = List<double>.filled(response.shape.length, 0.0);
      for (var i = 1; i < response.shape.length; i++) {
        final prev = response.shape[i - 1];
        final cur = response.shape[i];
        if (prev.length >= 2 && cur.length >= 2) {
          final d = SphericalGreatCircle(
            Geographic(lat: prev[0], lon: prev[1]),
          ).distanceTo(Geographic(lat: cur[0], lon: cur[1]));
          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
        } else {
          cumM[i] = cumM[i - 1];
        }
      }
      for (var i = 0; i < maneuvers.length; i++) {
        final idx = maneuvers[i].beginShapeIndex
            .clamp(0, response.shape.length - 1)
            .toInt();
        starts[i] = cumM[idx];
      }
    } else {
      var accM = 0.0;
      for (var i = 0; i < maneuvers.length; i++) {
        starts[i] = accM;
        final lenKm = maneuvers[i].length;
        if (lenKm.isFinite && lenKm > 0) {
          accM += lenKm * 1000.0;
        }
      }
    }

    _cachedResponse = response;
    _cachedManeuverStartM = starts;
    return starts;
  }

  static bool _isSummitOrWaypointInstruction(String instruction) {
    return instruction.contains('Vârf') ||
        instruction.contains('Summit') ||
        instruction.contains('Punct de reper') ||
        instruction.contains('Waypoint');
  }

  static String _lowercaseFirst(String s) {
    final trimmed = s.trim();
    if (trimmed.isEmpty) return trimmed;
    return trimmed[0].toLowerCase() + trimmed.substring(1);
  }
}
