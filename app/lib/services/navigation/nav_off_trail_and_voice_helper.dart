import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_climbs_and_motion_helper.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/navigation/offline_voice_coach.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/voice_cue_planner.dart';

class NavOffTrailAndVoiceHelper {
  NavOffTrailAndVoiceHelper({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._trackProgress,
    required this._alertNotificationService,
    required this._gpsWatchdog,
    required this._climbsHelper,
    required this._hostController,
    required this._localeCode,
    required this._ro,
    required this._cachedL10n,
    required this._cachedUnit,
    required this._mapShown,
    required this._activeResponse,
    required this._isSwitchedResponse,
    required this._switchedManeuverStartM,
    required this._hasSynthesizedAlternateManeuvers,
    required this._cachedTrailMarkingLabel,
    required this._readBreadcrumb,
    required this._onSyncLockScreenSnapshot,
    required this._onRouteSwitchAccepted,
    required this._onRouteSwitchKept,
    required this._onSosButtonPressed,
  }) : _context = contextGetter;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final NavTrackProgressController _trackProgress;
  final NavAlertNotificationService _alertNotificationService;
  final GpsHealthWatchdog Function() _gpsWatchdog;
  final NavClimbsAndMotionHelper _climbsHelper;
  final ActiveNavigationHostController? Function() _hostController;
  final String Function() _localeCode;
  final bool Function() _ro;
  final AppLocalizations? Function() _cachedL10n;
  final String Function() _cachedUnit;
  final bool Function() _mapShown;
  final NavigateResponse Function() _activeResponse;
  final bool Function() _isSwitchedResponse;
  final List<double> Function() _switchedManeuverStartM;
  final bool Function() _hasSynthesizedAlternateManeuvers;
  final String? Function() _cachedTrailMarkingLabel;
  final List<Wpt> Function() _readBreadcrumb;
  final VoidCallback _onSyncLockScreenSnapshot;
  final VoidCallback _onRouteSwitchAccepted;
  final VoidCallback _onRouteSwitchKept;
  final Future<void> Function(BuildContext context) _onSosButtonPressed;

  bool _isOffTrailSheetShowing = false;
  bool _isCheckInDialogShowing = false;
  bool pendingOpenOffTrailSheetOnResume = false;

  SmartOutdoorPrefs outdoorPrefs = const SmartOutdoorPrefs();
  final ValueNotifier<bool> voiceCoachEnabledNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<ScreenTimeoutMode> screenTimeoutModeNotifier =
      ValueNotifier<ScreenTimeoutMode>(ScreenTimeoutMode.systemDefault);
  late final VoiceCuePlanner voicePlanner;
  late final OfflineVoiceCoach voiceCoach;
  bool _didShowMissingVoiceHint = false;
  bool _savingTimeoutMode = false;

  void applyOutdoorPrefs(SmartOutdoorPrefs prefs) {
    if (!_isMounted()) return;
    final prevTimeoutMode = outdoorPrefs.screenTimeoutMode;
    final prevClimbMode = outdoorPrefs.climbsAutoSwitchMode;
    final prevSportMode = outdoorPrefs.preferredSportMode;
    outdoorPrefs = prefs;
    voiceCoachEnabledNotifier.value = prefs.voiceCoachEnabled;
    if (prefs.voiceCoachEnabled) {
      unawaited(ensureVoiceCoachReady());
    }
    if (screenTimeoutModeNotifier.value != prefs.screenTimeoutMode) {
      screenTimeoutModeNotifier.value = prefs.screenTimeoutMode;
    }
    if (prevTimeoutMode != prefs.screenTimeoutMode) {
      unawaited(_climbsHelper.turnWakeController.setMode(prefs.screenTimeoutMode));
      _climbsHelper.evaluateTurnWake();
    }
    if (prevClimbMode != prefs.climbsAutoSwitchMode) {
      _climbsHelper.evaluateClimbsAndWaypoints();
    }
    if (prevSportMode != prefs.preferredSportMode) {
      if (!prefs.preferredSportMode.isWinterSnow) {
        _climbsHelper.resetWinterSummary();
      } else {
        _climbsHelper.refreshWinterSummary(_readBreadcrumb(), force: true);
      }
    }
  }

  Future<void> ensureVoiceCoachReady() async {
    await voiceCoach.init(localeCode: _localeCode());
    if (!_isMounted()) return;
    if (voiceCoach.missingPreferredVoice &&
        _ro() &&
        !_didShowMissingVoiceHint) {
      _didShowMissingVoiceHint = true;
      ScaffoldMessenger.maybeOf(_context())?.showSnackBar(
        const SnackBar(
          content: Text('Instalează vocea română în setările telefonului'),
        ),
      );
    }
  }

  Future<void> toggleVoiceCoach() async {
    final nextEnabled = !outdoorPrefs.voiceCoachEnabled;
    final persisted = await _ref
        .read(smartOutdoorPrefsProvider.notifier)
        .update((p) => p.copyWith(voiceCoachEnabled: nextEnabled));
    if (_isMounted()) {
      outdoorPrefs = persisted;
      voiceCoachEnabledNotifier.value = persisted.voiceCoachEnabled;
    }
    if (!nextEnabled) {
      await voiceCoach.stop();
    } else {
      await ensureVoiceCoachReady();
      evaluateVoiceCues();
    }
  }

  Future<void> toggleScreenTimeoutMode() async {
    if (_savingTimeoutMode) return;
    _savingTimeoutMode = true;
    try {
      final cur = screenTimeoutModeNotifier.value;
      final nextMode = switch (cur) {
        ScreenTimeoutMode.systemDefault => ScreenTimeoutMode.wakeForTurns,
        ScreenTimeoutMode.wakeForTurns => ScreenTimeoutMode.keepOn,
        ScreenTimeoutMode.keepOn => ScreenTimeoutMode.systemDefault,
      };
      final persisted = await _ref
          .read(smartOutdoorPrefsProvider.notifier)
          .update((p) => p.copyWith(screenTimeoutMode: nextMode));
      if (_isMounted()) {
        outdoorPrefs = persisted;
        screenTimeoutModeNotifier.value = persisted.screenTimeoutMode;
      }
    } finally {
      _savingTimeoutMode = false;
    }
  }

  void onProgressVoiceTick() {
    evaluateVoiceCues();
    _climbsHelper.evaluateTurnWake();
    _climbsHelper.evaluateClimbsAndWaypoints();
  }

  void onWrongDirectionChanged() {
    final prompt = _trackProgress.wrongDirectionPrompt.value;
    if (prompt != null && prompt.isWrongDirection) {
      evaluateVoiceCues();
    }
    _climbsHelper.evaluateTurnWake();
  }

  void onWatchdogSnapshotForVoice() {
    if (_gpsWatchdog().snapshot.issue == GpsHealthIssueKind.noLocation) {
      evaluateVoiceCues();
    }
  }

  void evaluateVoiceCues({OffTrailAlert offTrailAlert = OffTrailAlert.none}) {
    if (!_isMounted() || !outdoorPrefs.voiceCoachEnabled) return;
    voicePlanner.setLocaleCode(_localeCode());
    final alongTrackM =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value;
    final forecast = _trackProgress.solarForecastListenable.value;
    final ridgeSunset =
        forecast?.finishRidgeSunset.ridgeSunset ??
        forecast?.finishRidgeSunset.astroSunset;
    final minutesToRidgeSunset = ridgeSunset
        ?.difference(DateTime.now())
        .inMinutes;
    final response =
        (alongTrackM != null &&
            (_trackProgress.lastReplaceReason !=
                    RouteReplaceReason.alternatePath ||
                _hasSynthesizedAlternateManeuvers()))
        ? _activeResponse()
        : null;
    final starts = _isSwitchedResponse() ? _switchedManeuverStartM() : null;
    final isWrongDirection =
        _trackProgress.wrongDirectionPrompt.value?.isWrongDirection == true;

    final cues = voicePlanner.plan(
      alongTrackM: alongTrackM ?? 0.0,
      response: response,
      maneuverStartMeters: starts,
      offTrailAlert: offTrailAlert,
      trailMarkingLabel: _cachedTrailMarkingLabel(),
      minutesToRidgeSunset: minutesToRidgeSunset,
      gpsHealthIssue: _gpsWatchdog().snapshot.issue,
      isWrongDirection: isWrongDirection,
      prefs: outdoorPrefs,
    );
    for (final cue in cues) {
      unawaited(voiceCoach.speak(cue.spokenText, localeCode: _localeCode()));
    }
  }

  void onOffTrailAlertWithSide(
    OffTrailAlert alert,
    double crossTrackMeters,
    OffTrailSide side,
  ) {
    if (alert != OffTrailAlert.none) {
      evaluateVoiceCues(offTrailAlert: alert);
    }
    final ctx = _context();
    final l10n =
        (_isMounted() ? AppLocalizations.of(ctx) : null) ?? _cachedL10n();
    switch (alert) {
      case OffTrailAlert.leftTrail:
        unawaited(() async {
          await HapticFeedback.heavyImpact();
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (_isMounted()) await HapticFeedback.heavyImpact();
        }());
        if (l10n != null) {
          unawaited(
            _alertNotificationService.showOffTrail(
              title: l10n.off_trail_title,
              body: l10n.off_trail_body_side(
                crossTrackMeters.round(),
                side.name,
              ),
            ),
          );
        }
        _onSyncLockScreenSnapshot();
        final offerShown =
            _trackProgress.routeSwitchOffer.value != null ||
            _trackProgress.routeSwitchOfflineOffer.value != null;
        if (offerShown) {
          // The banner already asks; don't stack the sheet on top of it.
        } else if (_mapShown()) {
          unawaited(openOffTrailSheet());
        } else {
          // Minimised or backgrounded: the notification + mini bar carry the
          // alert; the sheet opens when the hike is shown again.
          pendingOpenOffTrailSheetOnResume = true;
        }
      case OffTrailAlert.checkIn:
        unawaited(HapticFeedback.heavyImpact());
        if (l10n != null) {
          unawaited(
            _alertNotificationService.showOffTrailCheckIn(
              title: l10n.off_trail_checkin_title,
              body: l10n.off_trail_body_side(
                crossTrackMeters.round(),
                side.name,
              ),
              okLabel: l10n.off_trail_checkin_ok,
              helpLabel: l10n.off_trail_checkin_help,
            ),
          );
        }
        if (_isMounted()) {
          // A check-in needs an answer: bring the hike back so the dialog is
          // on screen, not inside the offstage navigator.
          _hostController()?.show();
          unawaited(openOffTrailCheckInDialog(crossTrackMeters, side));
        }
      case OffTrailAlert.backOnTrail:
        pendingOpenOffTrailSheetOnResume = false;
        unawaited(HapticFeedback.lightImpact());
        unawaited(_alertNotificationService.clearOffTrail());
        _onSyncLockScreenSnapshot();
        if (_isMounted()) {
          final messenger = ScaffoldMessenger.maybeOf(ctx);
          if (l10n != null && messenger != null) {
            messenger.hideCurrentSnackBar();
            messenger.showSnackBar(
              SnackBar(
                content: Text(l10n.off_trail_back),
                duration: const Duration(seconds: 3),
              ),
            );
          }
        }
      case OffTrailAlert.none:
        break;
    }
  }

  Future<void> openOffTrailSheet() async {
    if (!_isMounted() || _isOffTrailSheetShowing) return;
    _isOffTrailSheetShowing = true;
    _trackProgress.setOffTrailSheetOpen(true);
    try {
      final ctx = _context();
      final result = await showOffTrailSheet(
        ctx,
        optionsListenable: _trackProgress.offTrailOptions,
        unit: _cachedUnit(),
        initialChoice: _trackProgress.selectedOffTrailChoice,
        onPreviewChoice: (choice) => _trackProgress.selectOffTrailReturnChoice(
          choice,
          recomputeIfMissing: false,
        ),
        routeSwitchOffer: _trackProgress.routeSwitchOffer,
        onDeclineRouteSwitch: _onRouteSwitchKept,
        onSosPressed: () => unawaited(_onSosButtonPressed(ctx)),
      );
      if (!_isMounted()) return;
      if (result?.acceptedAlternate == true) {
        _onRouteSwitchAccepted();
      } else if (result?.snoozed == true) {
        _trackProgress.snoozeOffTrail();
        unawaited(_alertNotificationService.clearOffTrail());
      } else if (result?.choice != null) {
        _trackProgress.selectOffTrailReturnChoice(result!.choice!);
      }
    } finally {
      _isOffTrailSheetShowing = false;
      if (_isMounted()) {
        _trackProgress.setOffTrailSheetOpen(false);
      }
    }
  }

  Future<void> openOffTrailCheckInDialog(
    double crossTrackMeters,
    OffTrailSide side,
  ) async {
    if (!_isMounted() || _isCheckInDialogShowing) return;
    _isCheckInDialogShowing = true;
    try {
      final ctx = _context();
      final action = await showOffTrailCheckInDialog(
        ctx,
        crossTrackMeters: crossTrackMeters,
        side: side,
      );
      if (!_isMounted() || !ctx.mounted || action == null) return;
      switch (action) {
        case OffTrailCheckInAction.ok:
          _trackProgress.snoozeOffTrail();
          unawaited(_alertNotificationService.clearOffTrail());
        case OffTrailCheckInAction.needHelp:
          unawaited(_alertNotificationService.clearOffTrail());
          unawaited(_onSosButtonPressed(ctx));
      }
    } finally {
      _isCheckInDialogShowing = false;
    }
  }

  /// "Da, sunt bine" / "Am nevoie de ajutor" buttons of the check-in
  /// notification. Help only opens the SOS flow; it never sends an SOS.
  void onOffTrailNotificationAction(OffTrailNotificationAction action) {
    if (!_isMounted()) return;
    switch (action) {
      case OffTrailNotificationAction.ok:
        _trackProgress.snoozeOffTrail();
        unawaited(_alertNotificationService.clearOffTrail());
      case OffTrailNotificationAction.help:
        unawaited(_alertNotificationService.clearOffTrail());
        _hostController()?.show();
        unawaited(_onSosButtonPressed(_context()));
    }
  }

  void dispose() {
    unawaited(voiceCoach.dispose());
    voiceCoachEnabledNotifier.dispose();
    screenTimeoutModeNotifier.dispose();
  }
}
