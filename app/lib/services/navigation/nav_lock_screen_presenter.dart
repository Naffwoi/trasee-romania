// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/format.dart';

class NavLockSnapshot {
  const NavLockSnapshot({
    this.instruction = '',
    this.distanceLabel = '',
    this.remainingLabel = '',
    this.etaLabel = '',
    this.sunsetLabel = '',
    this.isOffTrail = false,
    this.offTrailMeters = 0,
    this.completedDistanceM,
    this.totalTrailDistanceM,
    this.remainingAscentM,
  });

  final String instruction;
  final String distanceLabel;
  final String remainingLabel;
  final String etaLabel;
  final String sunsetLabel;
  final bool isOffTrail;
  final int offTrailMeters;
  final double? completedDistanceM;
  final double? totalTrailDistanceM;
  final double? remainingAscentM;
}

/// Concise 2-field navigation cue formatted for Wear OS (`NotificationCompat`
/// / `InboxStyleInformation` + compact action) and Apple Watch mirroring
/// (`iosSubtitle`).
class NavWearableCuePayload {
  const NavWearableCuePayload({
    required this.title,
    required this.summaryLine,
    this.arrowGlyph = '↑',
    this.compactActionLabel = 'Nav',
    this.isOffTrail = false,
  });

  final String title;
  final String summaryLine;
  final String arrowGlyph;
  final String compactActionLabel;
  final bool isOffTrail;

  /// Concise mirror text formatted for Wear OS / Apple Watch glance:
  /// e.g. `"↱ 120m · +180m · ETA 15:20"`.
  String get compactMirrorText => summaryLine;
}

class NavLockProgressPayload {
  const NavLockProgressPayload({
    required this.title,
    required this.text,
    required this.showProgress,
    required this.progress,
    required this.maxProgress,
    required this.indeterminate,
    this.iosSubtitle,
    this.wearableCue,
  });

  final String title;
  final String text;
  final bool showProgress;
  final int progress;
  final int maxProgress;
  final bool indeterminate;
  final String? iosSubtitle;
  final NavWearableCuePayload? wearableCue;

  NotificationDetails toNotificationDetails({
    String channelId = NavLockScreenPresenter.ongoingChannelId,
    String channelName = NavLockScreenPresenter.ongoingChannelName,
  }) {
    final cue = wearableCue;
    final inboxLines = cue == null
        ? null
        : <String>[
            cue.summaryLine,
            if (text.isNotEmpty && text != cue.summaryLine) text,
          ];

    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        onlyAlertOnce: true,
        showProgress: showProgress,
        maxProgress: showProgress ? maxProgress : 0,
        progress: showProgress ? progress : 0,
        indeterminate: indeterminate,
        subText: showProgress ? '$progress%' : null,
        color: HiikoTokens.forest,
        category: AndroidNotificationCategory.navigation,
        visibility: NotificationVisibility.public,
        ticker: cue?.summaryLine ?? (text.isNotEmpty ? text : title),
        styleInformation: inboxLines == null
            ? null
            : InboxStyleInformation(
                inboxLines,
                contentTitle: title,
                summaryText: showProgress ? '$progress%' : cue?.arrowGlyph,
              ),
        actions: cue == null
            ? null
            : <AndroidNotificationAction>[
                AndroidNotificationAction(
                  NavLockScreenPresenter.wearableActionId,
                  cue.compactActionLabel,
                  showsUserInterface: true,
                  cancelNotification: false,
                ),
              ],
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: false,
        presentBadge: false,
        presentSound: false,
        subtitle: iosSubtitle ?? cue?.summaryLine,
        threadIdentifier: channelId,
      ),
    );
  }
}

class NavFinishSnapshot {
  const NavFinishSnapshot({this.distanceLabel = '', this.durationLabel = ''});

  final String distanceLabel;
  final String durationLabel;
}

/// Formats and throttles Android ongoing lock-screen navigation notification
/// updates (including `[0..100]` progress bar on target trails) and posts the
/// final hike-finished notification via [NavAlertNotificationService].
///
/// Android ongoing notification only — iOS Live Activity is intentionally
/// omitted (no ActivityKit / LiveActivities dependency).
class NavLockScreenPresenter {
  NavLockScreenPresenter({
    TraceletPositionSource? positionSource,
    NavAlertNotificationService? alertService,
    FlutterLocalNotificationsPlugin? ongoingNotificationsPlugin,
    AppLocalizations? l10n,
    Locale? locale,
    @visibleForTesting Locale Function()? deviceLocale,
    @visibleForTesting DateTime Function()? clock,
    @visibleForTesting Duration throttleInterval = const Duration(seconds: 30),
    @visibleForTesting
    Future<void> Function(String title, String text)?
    updateNotificationOverride,
    @visibleForTesting
    Future<void> Function(NavLockProgressPayload payload)?
    updateProgressNotificationOverride,
    @visibleForTesting
    Future<void> Function()? resetOngoingNotificationOverride,
    this.defaultTitle = 'hiiko',
    this.defaultOngoingText = '',
    this.finishPayload,
  }) : _positionSource = positionSource,
       _alertService = alertService,
       _ongoingNotificationsPlugin = ongoingNotificationsPlugin,
       _l10n =
           l10n ??
           lookupAppLocalizations(
             resolveAppLocale(locale, (deviceLocale ?? currentDeviceLocale)()),
           ),
       _clock = clock ?? DateTime.now,
       _throttleInterval = throttleInterval,
       _updateNotificationOverride = updateNotificationOverride,
       _updateProgressNotificationOverride = updateProgressNotificationOverride,
       _resetOngoingNotificationOverride = resetOngoingNotificationOverride;

  static const int ongoingProgressNotificationId = 48;
  static const String ongoingChannelId = 'nav_ongoing_progress';
  static const String ongoingChannelName = 'hiiko · Progres tură activă';
  static const String wearableActionId = 'nav_wear_open';

  final TraceletPositionSource? _positionSource;
  final NavAlertNotificationService? _alertService;
  final FlutterLocalNotificationsPlugin? _ongoingNotificationsPlugin;
  final AppLocalizations _l10n;
  final DateTime Function() _clock;
  final Duration _throttleInterval;
  final Future<void> Function(String title, String text)?
  _updateNotificationOverride;
  final Future<void> Function(NavLockProgressPayload payload)?
  _updateProgressNotificationOverride;
  final Future<void> Function()? _resetOngoingNotificationOverride;
  final String defaultTitle;
  final String defaultOngoingText;
  final String? finishPayload;

  DateTime? _lastSentAt;
  String? _lastInstruction;
  bool? _lastIsOffTrail;
  String? _lastTitle;
  String? _lastText;
  int? _lastProgress;
  bool _finished = false;
  bool _finishPosted = false;

  (String title, String text) _formatSnapshot(NavLockSnapshot s) {
    if (s.isOffTrail) {
      return (_l10n.off_trail_title, _l10n.off_trail_body(s.offTrailMeters));
    }

    final instruction = s.instruction.trim();
    final distance = s.distanceLabel.trim();
    final title = switch ((instruction.isNotEmpty, distance.isNotEmpty)) {
      (true, true) => _l10n.lock_nav_title(instruction, distance),
      (true, false) => instruction,
      (false, true) => distance,
      (false, false) => defaultTitle,
    };

    final totalM = s.totalTrailDistanceM;
    if (totalM != null && totalM.isFinite && totalM > 0) {
      final doneM = (s.completedDistanceM ?? 0.0).clamp(0.0, totalM);
      final localeCode = _l10n.localeName;
      final doneKm = formatDecimal(
        doneM / 1000.0,
        maxDecimals: 1,
        fixedDecimals: true,
        locale: localeCode,
      );
      final totalKm = formatDecimal(
        totalM / 1000.0,
        maxDecimals: 1,
        fixedDecimals: true,
        locale: localeCode,
      );
      final parts = <String>['$doneKm / $totalKm km'];
      final remAsc = s.remainingAscentM;
      if (remAsc != null && remAsc.isFinite) {
        parts.add('+${formatElevation(remAsc.clamp(0, 99999).toDouble())}');
      }
      final eta = s.etaLabel.trim();
      if (eta.isNotEmpty) {
        parts.add('ETA $eta');
      }
      return (title, parts.join(' · '));
    }

    final remaining = s.remainingLabel.trim();
    final eta = s.etaLabel.trim();
    final sunset = s.sunsetLabel.trim();

    String text;
    if (remaining.isEmpty && eta.isEmpty && sunset.isEmpty) {
      text = defaultOngoingText;
    } else if (sunset.isNotEmpty) {
      text = _l10n.lock_nav_text(
        remaining.isEmpty ? '—' : remaining,
        eta.isEmpty ? '—' : eta,
        sunset,
      );
    } else {
      final full = _l10n.lock_nav_text(
        remaining.isEmpty ? '—' : remaining,
        eta.isEmpty ? '—' : eta,
        '__NO_SUNSET__',
      );
      final sepIdx = full.lastIndexOf(' · ');
      text = sepIdx > 0 ? full.substring(0, sepIdx) : full;
    }

    return (title, text);
  }

  static String _resolveArrowGlyph(NavLockSnapshot s) {
    if (s.isOffTrail) return '⚠';
    final lower = s.instruction.trim().toLowerCase();
    if (lower.contains('destina') ||
        lower.contains('arrived') ||
        lower.contains('finish')) {
      return '⚑';
    }
    if (lower.contains('ușor dreapta') ||
        lower.contains('usor dreapta') ||
        lower.contains('slight right')) {
      return '↗';
    }
    if (lower.contains('dreapta') || lower.contains('right')) {
      return '↱';
    }
    if (lower.contains('ușor stânga') ||
        lower.contains('usor stanga') ||
        lower.contains('slight left')) {
      return '↖';
    }
    if (lower.contains('stânga') ||
        lower.contains('stanga') ||
        lower.contains('left')) {
      return '↰';
    }
    if (lower.contains('vârf') ||
        lower.contains('varf') ||
        lower.contains('summit') ||
        lower.contains('peak') ||
        lower.contains('urcar') ||
        lower.contains('climb')) {
      return '▲';
    }
    return '↑';
  }

  static String _compactDistanceLabel(String raw) {
    return raw
        .trim()
        .replaceAll(RegExp(r'\s+m$'), 'm')
        .replaceAll(RegExp(r'\s+km$'), 'km');
  }

  /// Builds a concise 2-field [NavWearableCuePayload] optimized for Wear OS
  /// cards and Apple Watch mirrored notifications (`"↱ 120m · +180m · ETA 15:20"`).
  NavWearableCuePayload buildWearableCue(NavLockSnapshot s) {
    final arrow = _resolveArrowGlyph(s);
    if (s.isOffTrail) {
      return NavWearableCuePayload(
        title: _l10n.off_trail_title,
        summaryLine: '$arrow ${s.offTrailMeters}m · ${_l10n.off_trail_title}',
        arrowGlyph: arrow,
        isOffTrail: true,
      );
    }

    final (title, _) = _formatSnapshot(s);
    final compactDist = _compactDistanceLabel(s.distanceLabel);
    final leadCue = compactDist.isNotEmpty ? '$arrow $compactDist' : arrow;
    final parts = <String>[leadCue];
    final remAsc = s.remainingAscentM;
    if (remAsc != null && remAsc.isFinite) {
      parts.add('+${remAsc.round().clamp(0, 99999)}m');
    }
    final eta = s.etaLabel.trim();
    if (eta.isNotEmpty) {
      parts.add('ETA $eta');
    } else {
      final rem = s.remainingLabel.trim();
      if (rem.isNotEmpty) {
        parts.add(rem);
      }
    }

    return NavWearableCuePayload(
      title: title,
      summaryLine: parts.join(' · '),
      arrowGlyph: arrow,
      isOffTrail: false,
    );
  }

  NavLockProgressPayload buildProgressPayload(NavLockSnapshot s) {
    final (title, text) = _formatSnapshot(s);
    final wearableCue = buildWearableCue(s);
    final totalM = s.totalTrailDistanceM;
    final hasTargetTrail =
        !s.isOffTrail && totalM != null && totalM.isFinite && totalM > 0;

    final int progress;
    if (hasTargetTrail) {
      final doneM = (s.completedDistanceM ?? 0.0).clamp(0.0, totalM);
      progress = ((doneM / totalM) * 100.0).round().clamp(0, 100);
    } else {
      progress = 0;
    }

    return NavLockProgressPayload(
      title: title,
      text: text,
      showProgress: hasTargetTrail,
      progress: progress,
      maxProgress: 100,
      indeterminate: false,
      iosSubtitle: text.isNotEmpty ? text : wearableCue.summaryLine,
      wearableCue: wearableCue,
    );
  }

  void update(NavLockSnapshot s) {
    if (_finished) return;

    final now = _clock();
    final payload = buildProgressPayload(s);
    final title = payload.title;
    final text = payload.text;

    final instructionChanged =
        _lastInstruction == null ||
        _lastInstruction != s.instruction ||
        _lastIsOffTrail != s.isOffTrail;
    final elapsedEnough =
        _lastSentAt == null ||
        now.difference(_lastSentAt!) >= _throttleInterval;

    if (!instructionChanged && !elapsedEnough) return;
    if (_lastTitle == title &&
        _lastText == text &&
        _lastProgress == (payload.showProgress ? payload.progress : null)) {
      return;
    }

    _lastSentAt = now;
    _lastInstruction = s.instruction;
    _lastIsOffTrail = s.isOffTrail;
    _lastTitle = title;
    _lastText = text;
    _lastProgress = payload.showProgress ? payload.progress : null;

    final updater =
        _updateNotificationOverride ??
        _positionSource?.setNotificationTitleAndText;
    if (updater != null) {
      unawaited(
        Future<void>.sync(() => updater(title, text)).catchError((_) {}),
      );
    }

    final progressOverride = _updateProgressNotificationOverride;
    if (progressOverride != null) {
      unawaited(
        Future<void>.sync(() => progressOverride(payload)).catchError((_) {}),
      );
    } else if (_ongoingNotificationsPlugin != null && payload.showProgress) {
      unawaited(
        _ongoingNotificationsPlugin
            .show(
              ongoingProgressNotificationId,
              payload.title,
              payload.text,
              payload.toNotificationDetails(),
            )
            .catchError((_) {}),
      );
    }
  }

  Future<void> finish(NavFinishSnapshot s) async {
    _finished = true;
    if (_finishPosted) return;
    _finishPosted = true;

    try {
      final reset = _resetOngoingNotificationOverride;
      if (reset != null) {
        await reset();
      } else if (_positionSource != null) {
        await _positionSource.setNotificationTitleAndText(
          defaultTitle,
          defaultOngoingText,
        );
      }
      if (_ongoingNotificationsPlugin != null) {
        await _ongoingNotificationsPlugin.cancel(ongoingProgressNotificationId);
      }
    } catch (_) {}

    final alerts = _alertService ?? NavAlertNotificationService();
    await alerts.showFinished(
      title: _l10n.lock_finished_title,
      body: _l10n.lock_finished_body(s.distanceLabel, s.durationLabel),
      payload: finishPayload,
    );
  }
}
