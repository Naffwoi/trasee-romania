import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart'
    show sosReasonLabel;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/image_cache.dart';
import 'package:hiiko/util/io/atomic_write.dart';

/// Generates a cryptographically random 64-char lowercase hex device token.
String generateLiveDeviceToken() {
  final rng = math.Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < 32; i++) {
    sb.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

final RegExp _validDeviceTokenPattern = RegExp(r'^[0-9a-fA-F]{32,128}$');

/// Persists and returns the installation's anonymous 64-char hex device token
/// in `<ApplicationSupportDirectory>/hiiko_live_device_token.txt`.
class LiveDeviceTokenStore {
  static String? _cachedToken;
  static Future<String>? _inFlightLoad;
  static const String _fileName = 'hiiko_live_device_token.txt';

  static Future<String> getOrCreateToken() {
    final existing = _cachedToken;
    if (existing != null) return Future<String>.value(existing);
    return _inFlightLoad ??= _loadOrMint().whenComplete(() {
      _inFlightLoad = null;
    });
  }

  static Future<String> _loadOrMint() async {
    try {
      if (!kIsWeb) {
        final dir = await getApplicationSupportDirectory();
        final file = File('${dir.path}${Platform.pathSeparator}$_fileName');
        if (await file.exists()) {
          final stored = (await file.readAsString()).trim();
          if (_validDeviceTokenPattern.hasMatch(stored)) {
            _cachedToken = stored;
            return stored;
          }
        }
        final minted = generateLiveDeviceToken();
        await file.writeAsString(minted, flush: true);
        _cachedToken = minted;
        return minted;
      }
    } catch (_) {
      // Fallback to in-memory token when path_provider is unavailable (e.g. unit tests).
    }
    final fallback = generateLiveDeviceToken();
    _cachedToken = fallback;
    return fallback;
  }
}

/// Android `Notification.FLAG_INSISTENT`: the sound repeats until answered.
const int _androidFlagInsistent = 4;

/// The incoming-SOS notification: rings like a call (alarm audio, insistent,
/// full-screen on a locked Android phone, time-sensitive on iOS).
NotificationDetails buildSosAlarmNotificationDetails(
  AppLocalizations l10n, {
  bool quiet = false,
}) {
  final android = AndroidNotificationDetails(
    SosLocalNotificationHelper.alarmChannelId,
    l10n.incoming_sos_channel_name,
    channelDescription: l10n.incoming_sos_channel_description,
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.public,
    fullScreenIntent: !quiet,
    ongoing: !quiet,
    autoCancel: true,
    playSound: true,
    sound: const RawResourceAndroidNotificationSound('sos_alarm'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
    vibrationPattern: Int64List.fromList(<int>[0, 1000, 500, 1000, 500, 1000]),
    silent: quiet,
    additionalFlags: quiet
        ? null
        : Int32List.fromList(<int>[_androidFlagInsistent]),
    actions: <AndroidNotificationAction>[
      AndroidNotificationAction(
        SosLocalNotificationHelper.goActionId,
        l10n.incoming_sos_navigate,
        showsUserInterface: true,
      ),
      AndroidNotificationAction(
        SosLocalNotificationHelper.seenActionId,
        l10n.incoming_sos_seen,
        showsUserInterface: true,
      ),
    ],
  );
  final ios = DarwinNotificationDetails(
    presentAlert: true,
    presentBanner: true,
    presentList: true,
    presentBadge: false,
    presentSound: !quiet,
    sound: 'sos_alarm.caf',
    interruptionLevel: InterruptionLevel.timeSensitive,
    categoryIdentifier: sosNotificationCategoryId,
  );
  return NotificationDetails(android: android, iOS: ios);
}

/// OS notification for a nearby SOS. The full-screen page (D2) is the alert
/// while the app is in front; this covers background and locked phones.
class SosLocalNotificationHelper {
  SosLocalNotificationHelper({
    @visibleForTesting FlutterLocalNotificationsPlugin? plugin,
    @visibleForTesting Future<bool> Function()? ensureInitializedOverride,
    @visibleForTesting bool? isAndroidOverride,
    @visibleForTesting this.quietAfter = const Duration(minutes: 2),
    this._chosenLocale,
    @visibleForTesting Locale Function()? deviceLocale,
    @visibleForTesting AppLocalizations Function(Locale)? l10nLookup,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _ensureInitializedOverride = ensureInitializedOverride,
       _isAndroid =
           isAndroidOverride ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       _deviceLocale = deviceLocale ?? currentDeviceLocale,
       _l10nLookup = l10nLookup ?? lookupAppLocalizations;

  static const String alarmChannelId = 'sos_alarm_v2';
  static const String legacyChannelId = 'sos_emergency_alerts';
  static const String goActionId = sosNotificationGoActionId;
  static const String seenActionId = sosNotificationSeenActionId;

  /// After this the notification stops ringing but stays in the shade.
  final Duration quietAfter;

  /// Shared by every helper: the page's canceller must stop the timer the
  /// service's helper started.
  static final Map<int, Timer> _quietTimers = <int, Timer>{};

  final FlutterLocalNotificationsPlugin _plugin;
  final Future<bool> Function()? _ensureInitializedOverride;
  final bool _isAndroid;
  final Locale? _chosenLocale;
  final Locale Function() _deviceLocale;
  final AppLocalizations Function(Locale) _l10nLookup;
  bool _initialized = false;

  Future<bool> _ensureInitialized({Locale? chosenLocale}) async {
    if (_initialized) return true;
    final override = _ensureInitializedOverride;
    _initialized = override != null
        ? await override()
        : await ensureLocalNotificationsInitialized(
            _plugin,
            requestSoundPermission: true,
            chosenLocale: chosenLocale ?? _chosenLocale,
          );
    return _initialized;
  }

  /// Shows a high-priority local notification for a nearby SOS alert.
  ///
  /// [isRo] is ignored and retained solely for caller/mock compatibility;
  /// language is always resolved via [resolveAppLocale] from [chosenLocale]
  /// and the device locale across all supported app languages.
  Future<void> showNearbySosNotification({
    required SosAlertModel sos,
    double? distanceMeters,
    bool? isRo, // Ignored; kept for caller/mock compatibility.
    Locale? chosenLocale,
  }) async {
    try {
      final effectiveChosen = chosenLocale ?? _chosenLocale;
      final effectiveLocale = resolveAppLocale(
        effectiveChosen,
        _deviceLocale(),
      );
      if (!await _ensureInitialized(chosenLocale: effectiveChosen)) return;
      final l10n = _l10nLookup(effectiveLocale);
      final name = sos.requesterName.trim();
      final title = l10n.incoming_sos_title(
        name.isEmpty ? l10n.incoming_sos_someone : name,
      );
      final message = sos.message.trim();
      final body = <String>[
        sosReasonLabel(l10n, sos.reason),
        if (distanceMeters != null && distanceMeters.isFinite)
          formatSosDistance(distanceMeters, l10n.localeName),
        if (message.isNotEmpty) '„$message”',
      ].join(' · ');
      final payload = IncomingSos.fromAlert(
        sos,
        distanceM: distanceMeters,
      ).toPayload();
      final id = sosNotificationId(sos.dedupeKey);

      await _plugin.show(
        id,
        title,
        body,
        buildSosAlarmNotificationDetails(l10n),
        payload: payload,
      );
      if (!_isAndroid) return;
      _quietTimers.remove(id)?.cancel();
      _quietTimers[id] = Timer(quietAfter, () async {
        _quietTimers.remove(id);
        try {
          await _plugin.cancel(id);
          await _plugin.show(
            id,
            title,
            body,
            buildSosAlarmNotificationDetails(l10n, quiet: true),
            payload: payload,
          );
        } catch (e) {
          debugPrint('SosLocalNotificationHelper: quiet repost failed — $e');
        }
      });
    } catch (e) {
      debugPrint('SosLocalNotificationHelper: notification failed — $e');
    }
  }

  /// Removes the notification of alert [key] (an `IncomingSos.id`).
  Future<void> cancelForKey(String key) async {
    final id = sosNotificationId(key);
    _quietTimers.remove(id)?.cancel();
    try {
      if (!await _ensureInitialized()) return;
      await _plugin.cancel(id);
    } catch (e) {
      debugPrint('SosLocalNotificationHelper: cancel failed — $e');
    }
  }
}

/// Client service for `/api/v1/live/*` (Waze trail reports, permanent landmarks,
/// 30-minute privacy-preserving presence, and 5 km community SOS rescue).
/// One alert of this device in the answer of `GET /live/sos/mine`.
class MySosServerEntry {
  const MySosServerEntry({
    required this.id,
    required this.clientSosId,
    required this.status,
    this.createdAt,
  });

  factory MySosServerEntry.fromJson(Map<String, dynamic> json) =>
      MySosServerEntry(
        id: (json['id'] ?? '').toString(),
        clientSosId: (json['clientSosId'] ?? json['client_sos_id'] ?? '')
            .toString()
            .trim()
            .toLowerCase(),
        status: (json['status'] ?? '').toString().trim().toLowerCase(),
        createdAt: DateTime.tryParse((json['createdAt'] ?? '').toString()),
      );

  final String id;
  final String clientSosId;
  final String status;
  final DateTime? createdAt;

  /// Only an entry whose status is `active` is a live alert; `resolved` /
  /// `cancelled` mean it was closed; `expired` means the server let it lapse.
  bool get isActive => status == 'active';

  /// Lapsed on the server by itself: not a rescue.
  bool get isExpired => status == 'expired';
}

class _TrackedOnlineSos {
  _TrackedOnlineSos({
    required this.ids,
    required this.trackedAt,
    this.serverLookupId,
  });

  final Set<String> ids;
  DateTime trackedAt;
  String? serverLookupId;
  DateTime? lastCheckedAt;
}

class TrailLiveService {
  TrailLiveService({
    required Dio dio,
    Future<String> Function()? tokenLoader,
    SosLocalNotificationHelper? notificationHelper,
    this.onSosNotificationCallback,
    Future<File?> Function()? notifiedStoreFile,
    DateTime Function()? nowForNotified,
    @visibleForTesting DateTime Function()? clock,
    Locale? chosenLocale,
    @visibleForTesting Locale Function()? deviceLocale,
  }) : _dio = dio,
       _notifiedStoreFile = notifiedStoreFile ?? _defaultNotifiedStoreFile,
       _notifiedNow = nowForNotified ?? clock ?? DateTime.now,
       _clock = clock ?? nowForNotified ?? DateTime.now,
       _tokenLoader = tokenLoader ?? LiveDeviceTokenStore.getOrCreateToken,
       _chosenLocale = chosenLocale,
       _deviceLocaleOverride = deviceLocale,
       _notificationHelper =
           notificationHelper ??
           SosLocalNotificationHelper(
             deviceLocale: deviceLocale,
           );

  final Dio _dio;
  final Future<String> Function() _tokenLoader;
  final SosLocalNotificationHelper _notificationHelper;
  Locale? _chosenLocale;
  final Locale Function()? _deviceLocaleOverride;
  final DateTime Function() _clock;

  /// Updates the user's in-app language override used when callers omit
  /// `chosenLocale`. Pass `null` to follow the device language.
  void setChosenLocale(Locale? locale) => _chosenLocale = locale;

  @visibleForTesting
  Locale? get chosenLocaleForTest => _chosenLocale;

  /// Optional test hook invoked whenever a new nearby `!isMine` SOS triggers a
  /// high-importance notification.
  final Future<void> Function(SosAlertModel sos, double? distanceMeters)?
  onSosNotificationCallback;

  /// Alerts a notification was already shown for, key -> last time (epoch ms)
  /// the alert was seen active. Persisted in a small JSON file so a new app
  /// session does not notify again for alerts that are still open. Entries
  /// unseen for [_notifiedRetention] are dropped; an alert seen closed or
  /// expired is forgotten at once so a re-activation notifies again.
  final Map<String, int> _notifiedSosIds = <String, int>{};

  /// Online/server SOS keys (`dedupeKey` -> tracking metadata) seen active in
  /// server responses (`sendHeartbeat` / `connectStream`). Kept distinct from
  /// BLE-only SOS alerts (`notifyBleNearbySos`) so online heartbeats never
  /// interfere with offline BLE-only SOS alerts. Entries absent from a
  /// heartbeat are NEVER resolved by absence alone; they are only closed when
  /// [fetchSosStatus] explicitly confirms a closed status (`resolved`,
  /// `cancelled`, or `expired`), and silently dropped from tracking after
  /// [_onlineSosTrackRetention] without cancelling or resolving.
  final Map<String, _TrackedOnlineSos> _onlineNotifiedSosKeys =
      <String, _TrackedOnlineSos>{};

  static const Duration _onlineSosTrackRetention = Duration(hours: 24);
  static const int _maxClosureChecksPerHeartbeat = 5;
  static const Duration _onlineSosCheckCooldown = Duration(minutes: 2);
  static const String _trackedOnlineStoreKey = '__trackedOnline';
  static final RegExp _clientSosIdPattern = RegExp(r'^[0-9a-fA-F]{16}$');

  final Set<String> _inFlightClosureKeys = <String>{};
  final Set<Future<void>> _pendingClosureChecks = <Future<void>>{};

  @visibleForTesting
  void resetOnlineNotifiedSosKeysForTest() {
    _onlineNotifiedSosKeys.clear();
    _inFlightClosureKeys.clear();
  }

  @visibleForTesting
  int get onlineNotifiedSosCountForTest => _onlineNotifiedSosKeys.length;

  @visibleForTesting
  Future<void> flushPendingSosClosureChecksForTest() async {
    while (_pendingClosureChecks.isNotEmpty) {
      await Future.wait(List<Future<void>>.of(_pendingClosureChecks));
    }
  }

  static String? _sosServerLookupId(SosAlertModel sos) {
    final cid = sos.clientSosId?.trim();
    if (cid != null && _clientSosIdPattern.hasMatch(cid)) {
      return cid.toLowerCase();
    }
    final id = sos.id.trim();
    if (id.isEmpty || id.startsWith('ble-') || id.startsWith('local-')) {
      return null;
    }
    return id;
  }

  static bool _isClosedSosStatus(String? status) =>
      status == 'resolved' || status == 'cancelled' || status == 'expired';

  final Future<File?> Function() _notifiedStoreFile;
  final DateTime Function() _notifiedNow;
  Future<void>? _notifiedLoaded;
  Future<void> _notifiedWrite = Future<void>.value();
  static const Duration _notifiedRetention = Duration(days: 7);

  static Future<File?> _defaultNotifiedStoreFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File(
        '${dir.path}${Platform.pathSeparator}hiiko_sos_notified.json',
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _ensureNotifiedLoaded() => _notifiedLoaded ??= () async {
    try {
      final file = await _notifiedStoreFile();
      if (file == null || !await file.exists()) return;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map) return;
      for (final e in raw.entries) {
        final v = e.value;
        if (e.key is String && e.key != _trackedOnlineStoreKey && v is int) {
          _notifiedSosIds.putIfAbsent(e.key as String, () => v);
        }
      }
      final rawTracked = raw[_trackedOnlineStoreKey];
      if (rawTracked is Map) {
        for (final e in rawTracked.entries) {
          final dedupeKey = e.key;
          final entryRaw = e.value;
          if (dedupeKey is! String || dedupeKey.isEmpty || entryRaw is! Map) {
            continue;
          }
          final trackedAtMs = entryRaw['trackedAtMs'];
          final rawIds = entryRaw['ids'];
          if (trackedAtMs is! int || rawIds is! List) continue;
          final ids = <String>{
            for (final item in rawIds)
              if (item is String && item.isNotEmpty) item,
          };
          if (ids.isEmpty) continue;
          final rawLookupId = entryRaw['serverLookupId'];
          final lookupId =
              (rawLookupId is String && rawLookupId.trim().isNotEmpty)
              ? rawLookupId.trim()
              : null;
          _onlineNotifiedSosKeys.putIfAbsent(
            dedupeKey,
            () => _TrackedOnlineSos(
              ids: ids,
              trackedAt: DateTime.fromMillisecondsSinceEpoch(
                trackedAtMs,
                isUtc: true,
              ),
              serverLookupId: lookupId,
            ),
          );
        }
      }
    } catch (_) {
      // A missing or unreadable file means nothing was notified yet.
    }
  }();

  void _pruneNotified() {
    final cutoff = _notifiedNow().subtract(_notifiedRetention);
    _notifiedSosIds.removeWhere(
      (_, ms) => DateTime.fromMillisecondsSinceEpoch(ms).isBefore(cutoff),
    );
  }

  Future<void> _persistNotified() {
    final snapshot = <String, Object?>{
      ..._notifiedSosIds,
      if (_onlineNotifiedSosKeys.isNotEmpty)
        _trackedOnlineStoreKey: <String, Object?>{
          for (final e in _onlineNotifiedSosKeys.entries)
            e.key: <String, Object?>{
              'ids': e.value.ids.toList(growable: false),
              'trackedAtMs': e.value.trackedAt.millisecondsSinceEpoch,
              if (e.value.serverLookupId != null)
                'serverLookupId': e.value.serverLookupId,
            },
        },
    };
    return _notifiedWrite = _notifiedWrite.then((_) async {
      try {
        final file = await _notifiedStoreFile();
        if (file == null) return;
        await atomicWriteString(file, jsonEncode(snapshot));
      } catch (_) {
        // Best effort: worst case one repeated notification after a restart.
      }
    });
  }

  /// Server time minus this phone's time, from the HTTP `Date` header of the
  /// latest live response; null until one was seen. The phone's clock can be
  /// hours wrong, so an alert's `expiresAt` (server time) is only ever
  /// compared with `DateTime.now() + serverClockOffset`.
  Duration? _serverClockOffset;
  Duration? get serverClockOffset => _serverClockOffset;

  /// Updates [serverClockOffset] from [response]'s `Date` header.
  void _noteServerDate(Response<Object?> response) {
    final raw = response.headers.value('date');
    if (raw == null) return;
    try {
      final serverNow = HttpDate.parse(raw);
      _serverClockOffset = serverNow.difference(DateTime.now().toUtc());
    } catch (_) {
      // An unreadable header leaves the previous estimate.
    }
  }

  TrailLiveSummary? _lastHeartbeatSummary;
  double? _lastHeartbeatLat;
  double? _lastHeartbeatLon;
  static const int _kMaxCachedGroupSessions = 32;
  final Map<String, GroupSessionModel> _cachedGroupSessions =
      <String, GroupSessionModel>{};

  void _putCachedGroupSession(String code, GroupSessionModel session) {
    _cachedGroupSessions.remove(code);
    _cachedGroupSessions[code] = session;
    while (_cachedGroupSessions.length > _kMaxCachedGroupSessions) {
      _cachedGroupSessions.remove(_cachedGroupSessions.keys.first);
    }
  }

  static double _quantize6(double v) =>
      (v * 1000000.0).roundToDouble() / 1000000.0;
  static double _quantize1(double v) => (v * 10.0).roundToDouble() / 10.0;

  /// Applies +-30% jitter (`[0.7 * baseMs, 1.3 * baseMs]`) to avoid reconnect storms.
  static int computeJitteredBackoffMs(int baseMs, {double? randomUnit}) {
    final u = (randomUnit ?? math.Random().nextDouble()).clamp(0.0, 1.0);
    return math.max(500, (baseMs * (0.7 + 0.6 * u)).round());
  }

  bool get isConfigured {
    final host = Uri.tryParse(_dio.options.baseUrl)?.host ?? '';
    return host.isNotEmpty;
  }

  TrailReportModel _normalizeReport(TrailReportModel report) => isConfigured
      ? report.withResolvedPhotoUrls(_dio.options.baseUrl)
      : report;

  TrailLiveSummary _normalizeSummary(TrailLiveSummary summary) {
    if (!isConfigured || summary.reports.isEmpty) return summary;
    final resolvedReports = summary.reports
        .map(_normalizeReport)
        .toList(growable: false);
    return summary.copyWith(reports: resolvedReports);
  }

  /// Returns the installation's persistent anonymous device token.
  Future<String> getDeviceToken() => _tokenLoader();

  Future<Options> _liveOptions({
    Map<String, dynamic>? extraHeaders,
    ResponseType? responseType,
    Duration? receiveTimeout,
  }) async {
    final token = await _tokenLoader();
    return Options(
      headers: <String, dynamic>{
        'X-Device-Token': token,
        if (extraHeaders != null) ...extraHeaders,
      },
      responseType: responseType,
      receiveTimeout: receiveTimeout,
    );
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return const <String, dynamic>{};
  }

  Future<void> notifyBleNearbySos(
    SosAlertModel sos, {
    double? userLat,
    double? userLon,
    bool? isRo, // Ignored; kept for caller/mock compatibility.
    Locale? chosenLocale,
  }) {
    return _maybeNotifyNearbySos(
      sos,
      userLat: userLat,
      userLon: userLon,
      chosenLocale: chosenLocale,
    );
  }

  Future<void> _maybeNotifyNearbySos(
    SosAlertModel? sos, {
    double? userLat,
    double? userLon,
    Locale? chosenLocale,
    bool fromOnline = false,
  }) async {
    if (sos == null || sos.id.isEmpty || sos.isMine) return;
    await _ensureNotifiedLoaded();
    final keys = <String>[sos.dedupeKey, 'id:${sos.id}'];
    if (!sos.isActiveAt(
      _clock(),
      serverClockOffset: _serverClockOffset,
    )) {
      // Seen closed or expired: forget it, a re-activation notifies again.
      var changed = false;
      for (final k in keys) {
        changed = _notifiedSosIds.remove(k) != null || changed;
      }
      final trackedOnline = _onlineNotifiedSosKeys.remove(sos.dedupeKey);
      if (trackedOnline != null) {
        changed = true;
        for (final k in trackedOnline.ids) {
          changed = _notifiedSosIds.remove(k) != null || changed;
        }
      }
      if (changed) await _persistNotified();
      final bus = IncomingSosBus.instance;
      final onBus = bus.byId(sos.dedupeKey) != null;
      bus.resolve(sos.dedupeKey);
      // Its OS notification goes too, even when the page was never opened.
      // Only for alerts this phone notified (persisted) or still shows: the
      // heartbeat lists closed alerts on every beat.
      if (changed || onBus || trackedOnline != null) {
        await _notificationHelper.cancelForKey(sos.dedupeKey);
      }
      return;
    }
    if (fromOnline) {
      final lookupId = _sosServerLookupId(sos);
      final existing = _onlineNotifiedSosKeys[sos.dedupeKey];
      if (existing != null) {
        existing.ids.addAll(keys);
        existing.trackedAt = _clock();
        existing.serverLookupId ??= lookupId;
      } else {
        _onlineNotifiedSosKeys[sos.dedupeKey] = _TrackedOnlineSos(
          ids: Set<String>.of(keys),
          trackedAt: _clock(),
          serverLookupId: lookupId,
        );
      }
    }
    final nowMs = _notifiedNow().millisecondsSinceEpoch;
    final already = keys.any(_notifiedSosIds.containsKey);
    for (final k in keys) {
      _notifiedSosIds[k] = nowMs;
    }
    _pruneNotified();
    await _persistNotified();
    if (already) return;

    final distM = sosDistanceMeters(userLat, userLon, sos.lat, sos.lon);

    // Every source (heartbeat, SSE, Bluetooth) ends here exactly once per
    // alert: the bus drives the full-screen page.
    final bus = IncomingSosBus.instance;
    bus.add(IncomingSos.fromAlert(sos, distanceM: distM));

    if (onSosNotificationCallback != null) {
      await onSosNotificationCallback!(sos, distM);
    }
    // In the foreground the page and its alarm are the alert; an OS
    // notification on top would ring twice.
    if (bus.presentsInApp) return;
    final effectiveChosen = chosenLocale ?? _chosenLocale;
    final helperChosenLocale =
        effectiveChosen ??
        (_deviceLocaleOverride != null
            ? resolveAppLocale(null, _deviceLocaleOverride())
            : null);
    await _notificationHelper.showNearbySosNotification(
      sos: sos,
      distanceMeters: distM,
      chosenLocale: helperChosenLocale,
    );
  }

  Future<TrailLiveSummary?> sendHeartbeat({
    String? trailId,
    required double lat,
    required double lon,
    double? ele,
    bool inNavigation = false,
    bool stationary = false,
    bool presence = true,
    String? stateHash,
    bool? isRo, // Ignored; kept for caller/mock compatibility.
    Locale? chosenLocale,
  }) async {
    if (!isConfigured) return null;
    final options = await _liveOptions();
    final qLat = _quantize6(lat);
    final qLon = _quantize6(lon);
    final cleanTrailId = trailId?.trim() ?? '';

    String? effectiveStateHash = stateHash?.trim();
    if ((effectiveStateHash == null || effectiveStateHash.isEmpty) &&
        _lastHeartbeatSummary != null &&
        (_lastHeartbeatSummary!.trailId ?? '') == cleanTrailId &&
        _lastHeartbeatSummary!.stateHash != null &&
        _lastHeartbeatLat != null &&
        _lastHeartbeatLon != null) {
      final distM = ml.SphericalGreatCircle(ml.Geographic(lat: qLat, lon: qLon))
          .distanceTo(
            ml.Geographic(lat: _lastHeartbeatLat!, lon: _lastHeartbeatLon!),
          );
      if (distM <= 250.0) {
        effectiveStateHash = _lastHeartbeatSummary!.stateHash;
      }
    }

    final response = await _dio.post<Object?>(
      '/live/heartbeat',
      data: <String, Object?>{
        if (cleanTrailId.isNotEmpty) 'trailId': cleanTrailId,
        'lat': qLat,
        'lon': qLon,
        if (ele != null && ele.isFinite) 'ele': _quantize1(ele),
        'inNavigation': inNavigation,
        if (stationary) 'stationary': true,
        if (!presence) 'presence': false,
        if (effectiveStateHash != null && effectiveStateHash.isNotEmpty)
          'stateHash': effectiveStateHash,
      },
      options: options,
    );
    _noteServerDate(response);
    final bodyMap = _asMap(response.data);
    final TrailLiveSummary summary;
    if (bodyMap['unchanged'] == true) {
      if (_lastHeartbeatSummary != null) {
        final nextHikers = (bodyMap['activeHikers30m'] is num)
            ? math.max(0, (bodyMap['activeHikers30m'] as num).round())
            : _lastHeartbeatSummary!.activeHikers30m;
        final nextHash = (bodyMap['stateHash'] as Object?)?.toString().trim();
        summary = _lastHeartbeatSummary!.copyWith(
          activeHikers30m: nextHikers,
          stateHash: (nextHash != null && nextHash.isNotEmpty)
              ? nextHash
              : _lastHeartbeatSummary!.stateHash,
          unchanged: true,
        );
      } else {
        summary = TrailLiveSummary.fromJson(bodyMap).copyWith(
          trailId: cleanTrailId.isNotEmpty ? cleanTrailId : null,
          unchanged: true,
        );
      }
    } else {
      summary = _normalizeSummary(
        TrailLiveSummary.fromJson(bodyMap).copyWith(
          trailId: cleanTrailId.isNotEmpty ? cleanTrailId : null,
          unchanged: false,
        ),
      );
    }
    _lastHeartbeatSummary = summary;
    _lastHeartbeatLat = qLat;
    _lastHeartbeatLon = qLon;

    final now = _clock();
    final activeOnlineKeys = <String>{};
    for (final sos in summary.sosAlerts) {
      if (sos.id.isEmpty || sos.isMine) continue;
      if (sos.isActiveAt(now, serverClockOffset: _serverClockOffset)) {
        activeOnlineKeys.add(sos.dedupeKey);
      }
      await _maybeNotifyNearbySos(
        sos,
        userLat: lat,
        userLon: lon,
        chosenLocale: chosenLocale,
        fromOnline: true,
      );
    }
    // Critical invariant (H.2-1b): an SOS is NEVER cancelled or resolved merely
    // because it is absent from a heartbeat response (e.g., user moved > 5 km,
    // switched trail, or got an empty/degraded body). We only close an absent
    // tracked SOS when `GET /live/sos/{lookupId}` explicitly returns a closed
    // status (`resolved`, `cancelled`, or `expired`). Entries tracked for >= 24h
    // are dropped from internal tracking silently (no cancel, no resolve).
    if (!summary.unchanged) {
      await _ensureNotifiedLoaded();
    }
    if (!summary.unchanged && _onlineNotifiedSosKeys.isNotEmpty) {
      final hasSosSnapshot =
          bodyMap['sosAlerts'] is List || bodyMap['activeSosAlerts'] is List;
      final absentKeys = _onlineNotifiedSosKeys.keys
          .where((key) => !activeOnlineKeys.contains(key))
          .toList(growable: false);
      if (absentKeys.isNotEmpty) {
        var trackedDropped = false;
        final candidates =
            <({String key, _TrackedOnlineSos entry, String lookupId})>[];
        for (final key in absentKeys) {
          final entry = _onlineNotifiedSosKeys[key];
          if (entry == null) continue;
          if (now.difference(entry.trackedAt) >= _onlineSosTrackRetention) {
            _onlineNotifiedSosKeys.remove(key);
            trackedDropped = true;
            continue;
          }
          if (!hasSosSnapshot) continue;
          final lookupId = entry.serverLookupId;
          if (lookupId == null) continue;
          if (_inFlightClosureKeys.contains(key)) continue;
          final lastChecked = entry.lastCheckedAt;
          if (lastChecked != null &&
              now.difference(lastChecked) < _onlineSosCheckCooldown) {
            continue;
          }
          candidates.add((key: key, entry: entry, lookupId: lookupId));
        }
        if (trackedDropped) {
          await _persistNotified();
        }
        if (candidates.isNotEmpty) {
          candidates.sort((a, b) {
            final aAt = a.entry.lastCheckedAt;
            final bAt = b.entry.lastCheckedAt;
            if (aAt == null && bAt == null) return 0;
            if (aAt == null) return -1;
            if (bAt == null) return 1;
            return aAt.compareTo(bAt);
          });
          final batch = candidates
              .take(_maxClosureChecksPerHeartbeat)
              .toList(growable: false);
          for (final item in batch) {
            item.entry.lastCheckedAt = now;
            _inFlightClosureKeys.add(item.key);
          }
          late final Future<void> checkFuture;
          checkFuture = _verifyAbsentSosClosures(batch).whenComplete(() {
            _pendingClosureChecks.remove(checkFuture);
          });
          _pendingClosureChecks.add(checkFuture);
          unawaited(checkFuture);
        }
      }
    }
    return summary;
  }

  Future<void> _verifyAbsentSosClosures(
    List<({String key, _TrackedOnlineSos entry, String lookupId})> batch,
  ) async {
    final checkedAtByKey = <String, DateTime?>{
      for (final item in batch) item.key: item.entry.lastCheckedAt,
    };
    final confirmedClosed = <String>{};
    await Future.wait(
      batch.map((item) async {
        try {
          final status = await fetchSosStatus(item.lookupId);
          if (_isClosedSosStatus(status)) {
            confirmedClosed.add(item.key);
          }
        } catch (_) {
          // Best-effort background closure check.
        } finally {
          _inFlightClosureKeys.remove(item.key);
        }
      }),
    );
    if (confirmedClosed.isEmpty) return;
    var changed = false;
    try {
      await _ensureNotifiedLoaded();
      for (final item in batch) {
        if (!confirmedClosed.contains(item.key)) continue;
        final entry = _onlineNotifiedSosKeys[item.key];
        if (entry == null) continue;
        final checkedAt = checkedAtByKey[item.key];
        // Seen active again after this check was issued: the closed answer is stale.
        if (!identical(entry, item.entry) ||
            (checkedAt != null && entry.trackedAt.isAfter(checkedAt))) {
          continue;
        }
        _onlineNotifiedSosKeys.remove(item.key);
        changed = true;
        for (final k in entry.ids) {
          _notifiedSosIds.remove(k);
        }
        IncomingSosBus.instance.resolve(item.key);
        try {
          await _notificationHelper.cancelForKey(item.key);
        } catch (_) {
          // Notification may already be gone; state below is still persisted.
        }
      }
    } catch (_) {
      // Best-effort cleanup in background closure check.
    } finally {
      if (changed) {
        try {
          await _persistNotified();
        } catch (_) {}
      }
    }
  }

  /// Queries `GET /live/sos/{lookupId}` for an alert's authoritative server
  /// status (`active`, `resolved`, `cancelled`, `expired`). Returns `null` on
  /// any network error, non-200 response, empty/missing status, or unconfigured
  /// service.
  Future<String?> fetchSosStatus(String lookupId) async {
    final cleanId = lookupId.trim();
    if (cleanId.isEmpty || !isConfigured) return null;
    try {
      final options = await _liveOptions();
      final response = await _dio.get<Object?>(
        '/live/sos/${Uri.encodeComponent(cleanId)}',
        options: options,
      );
      _noteServerDate(response);
      if (response.statusCode != 200) return null;
      final body = _asMap(response.data);
      final rawStatus = body['status'];
      if (rawStatus is! String) return null;
      final status = rawStatus.trim().toLowerCase();
      return status.isEmpty ? null : status;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearHeartbeat() async {
    if (!isConfigured) return;
    try {
      final options = await _liveOptions();
      await _dio.delete<Object?>('/live/heartbeat', options: options);
    } catch (_) {
      // Best-effort presence cleanup on background/exit.
    }
  }

  Future<TrailLiveSummary?> fetchTrailSummary(
    String trailId, {
    double? lat,
    double? lon,
  }) async {
    final trimmed = trailId.trim();
    if (trimmed.isEmpty || !isConfigured) return null;
    final options = await _liveOptions();
    final queryParams = <String, dynamic>{
      if (lat != null && lat.isFinite && lon != null && lon.isFinite) ...{
        'lat': lat,
        'lon': lon,
      },
    };
    final response = await _dio.get<Object?>(
      '/live/trail/${Uri.encodeComponent(trimmed)}/summary',
      queryParameters: queryParams.isEmpty ? null : queryParams,
      options: options,
    );
    _noteServerDate(response);
    return _normalizeSummary(TrailLiveSummary.fromJson(_asMap(response.data)));
  }

  Future<TrailReportModel> createReport({
    String? trailId,
    required TrailReportCategory category,
    String? note,
    required double lat,
    required double lon,
    double? ele,
    double? alongTrackM,
    Uint8List? photoJpegBytes,
    bool photoVerified = false,
  }) async {
    final options = await _liveOptions();
    final trimmedNote = note?.trim() ?? '';
    final safeNote = trimmedNote.length > 160
        ? trimmedNote.substring(0, 160)
        : trimmedNote;
    final safeEle = (ele != null && ele.isFinite) ? ele : 0.0;

    final Object requestData;
    if (photoJpegBytes != null && photoJpegBytes.isNotEmpty) {
      requestData = FormData.fromMap(<String, dynamic>{
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        'category': category.apiValue,
        if (safeNote.isNotEmpty) 'note': safeNote,
        'lat': lat.toString(),
        'lon': lon.toString(),
        'ele': safeEle.toString(),
        if (alongTrackM != null && alongTrackM.isFinite)
          'alongTrackM': alongTrackM.toString(),
        'photoVerified': photoVerified ? 'true' : 'false',
        'photo': MultipartFile.fromBytes(
          photoJpegBytes,
          filename: 'report.jpg',
          contentType: DioMediaType('image', 'jpeg'),
        ),
      });
    } else {
      requestData = <String, Object?>{
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        'category': category.apiValue,
        if (safeNote.isNotEmpty) 'note': safeNote,
        'lat': lat,
        'lon': lon,
        'ele': safeEle,
        if (alongTrackM != null && alongTrackM.isFinite)
          'alongTrackM': alongTrackM,
      };
    }

    final response = await _dio.post<Object?>(
      '/live/reports',
      data: requestData,
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawReport = body['report'];
    if (rawReport is Map) {
      return _normalizeReport(
        TrailReportModel.fromJson(Map<String, dynamic>.from(rawReport)),
      );
    }
    return _normalizeReport(TrailReportModel.fromJson(body));
  }

  Future<TrailReportModel> voteReport({
    required String reportId,
    required TrailReportVoteType vote,
  }) async {
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/reports/${Uri.encodeComponent(reportId)}/vote',
      data: <String, Object?>{'vote': vote.apiValue},
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawReport = body['report'];
    if (rawReport is Map) {
      return _normalizeReport(
        TrailReportModel.fromJson(Map<String, dynamic>.from(rawReport)),
      );
    }
    return _normalizeReport(TrailReportModel.fromJson(body));
  }

  Future<SosAlertModel> triggerSos({
    String? trailId,
    required SosReason reason,
    String? message,
    String? requesterName,
    double? lat,
    double? lon,
    double? ele,
    String? clientSosId,
    String? sosClaimSecret,
    int? packetEpochSec,
    int? packetAgeSec,
    int? locationAgeSec,
  }) async {
    final options = await _liveOptions();
    final cleanMsg = (message ?? '').trim();
    final safeMsg = cleanMsg.length > 200
        ? cleanMsg.substring(0, 200)
        : cleanMsg;
    final cleanName = (requesterName ?? '').trim();
    final safeName = cleanName.length > 40
        ? cleanName.substring(0, 40)
        : cleanName;
    final cleanClientId = clientSosId?.trim().toLowerCase();
    final cleanSecret = sosClaimSecret?.trim().toLowerCase();
    final hasCoords =
        lat != null &&
        lon != null &&
        lat.isFinite &&
        lon.isFinite &&
        !(lat == 0.0 && lon == 0.0);

    final response = await _dio.post<Object?>(
      '/live/sos',
      data: <String, Object?>{
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        'reason': reason.apiValue,
        if (safeMsg.isNotEmpty) 'message': safeMsg,
        if (safeName.isNotEmpty) 'requesterName': safeName,
        if (hasCoords) ...<String, Object?>{
          'lat': lat,
          'lon': lon,
          'ele': (ele != null && ele.isFinite) ? ele : 0.0,
          if (locationAgeSec != null && locationAgeSec >= 0)
            'locationAgeSec': locationAgeSec,
        } else
          'location': null,
        if (cleanClientId != null && cleanClientId.isNotEmpty)
          'clientSosId': cleanClientId,
        if (cleanSecret != null && cleanSecret.isNotEmpty)
          'sosClaimSecret': cleanSecret,
        // The owner's strictly increasing packet stamp (`nextPacketStamp`); the
        // server keeps the newest one it has seen. Never judged as an absolute
        // phone clock.
        if (packetEpochSec != null && packetEpochSec > 0)
          'packetEpochSec': packetEpochSec,
        // Age measured entirely on this phone's clock (retries only); the
        // server answers `expired` above 6 h. Absent on the first attempt.
        if (packetAgeSec != null && packetAgeSec > 0)
          'packetAgeSec': packetAgeSec,
      },
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawSos = body['sos'];
    final parsed = rawSos is Map
        ? SosAlertModel.fromJson(Map<String, dynamic>.from(rawSos))
        : SosAlertModel.fromJson(body);
    return parsed.copyWith(
      isMine: true,
      clientSosId: parsed.clientSosId ?? cleanClientId,
      localClaimSecret: cleanSecret,
    );
  }

  /// The device's own alerts of the last 6 h as the server holds them
  /// (`GET /live/sos/mine`): read only, no side effects (it is not a
  /// heartbeat). The list includes resolved / cancelled alerts, so callers
  /// filter by [MySosServerEntry.isActive]. Throws on network errors and on a
  /// 503 (the server's live store is not ready: that is NOT "resolved").
  Future<List<MySosServerEntry>> fetchMySosEntries() async {
    final options = await _liveOptions();
    final response = await _dio.get<Object?>(
      '/live/sos/mine',
      options: options,
    );
    _noteServerDate(response);
    final raw = _asMap(response.data)['active'];
    if (raw is! List) return const <MySosServerEntry>[];
    return <MySosServerEntry>[
      for (final item in raw)
        if (item is Map)
          MySosServerEntry.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  Future<SosAlertModel> updateSos({
    required String sosId,
    String? status,
    double? lat,
    double? lon,
    double? ele,
    String? sosClaimSecret,
    int? packetEpochSec,
  }) async {
    final options = await _liveOptions();
    final cleanSecret = sosClaimSecret?.trim().toLowerCase();
    final response = await _dio.patch<Object?>(
      '/live/sos/${Uri.encodeComponent(sosId)}',
      data: <String, Object?>{
        if (status != null && status.isNotEmpty) 'status': status,
        if (lat != null && lat.isFinite) 'lat': lat,
        if (lon != null && lon.isFinite) 'lon': lon,
        if (ele != null && ele.isFinite) 'ele': ele,
        if (cleanSecret != null && cleanSecret.isNotEmpty)
          'sosClaimSecret': cleanSecret,
        // The owner's strictly increasing packet stamp: the server keeps the
        // newest one it has seen.
        if (packetEpochSec != null && packetEpochSec > 0)
          'packetEpochSec': packetEpochSec,
      },
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawSos = body['sos'];
    return rawSos is Map
        ? SosAlertModel.fromJson(Map<String, dynamic>.from(rawSos))
        : SosAlertModel.fromJson(body);
  }

  Future<SosAlertModel> updateSosStatus({
    required String sosId,
    required String status,
    String? sosClaimSecret,
  }) {
    return updateSos(
      sosId: sosId,
      status: status,
      sosClaimSecret: sosClaimSecret,
    );
  }

  /// Uploads a Store-and-Forward BLE SOS packet (`active` or preimage-verified
  /// `resolved`) to `POST /api/v1/live/sos/relay`.
  Future<SosAlertModel?> relaySos(Map<String, dynamic> relayPayload) async {
    if (!isConfigured) return null;
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/sos/relay',
      data: relayPayload,
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawSos = body['sos'];
    if (rawSos is Map) {
      return SosAlertModel.fromJson(Map<String, dynamic>.from(rawSos));
    }
    if (body['id'] != null) {
      return SosAlertModel.fromJson(body);
    }
    return null;
  }

  Future<SosAlertModel> respondToSos({
    required String sosId,
    required String status,
    required double lat,
    required double lon,
    double? ele,
    double? distanceM,
    int? etaSec,
  }) async {
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/sos/${Uri.encodeComponent(sosId)}/respond',
      data: <String, Object?>{
        'status': status,
        'lat': lat,
        'lon': lon,
        'ele': (ele != null && ele.isFinite) ? ele : 0.0,
        if (distanceM != null && distanceM.isFinite) 'distanceM': distanceM,
        if (etaSec != null && etaSec >= 0) 'etaSec': etaSec,
      },
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final rawSos = body['sos'];
    final parsed = rawSos is Map
        ? SosAlertModel.fromJson(Map<String, dynamic>.from(rawSos))
        : SosAlertModel.fromJson(body);
    return parsed.copyWith(amResponding: status == 'coming');
  }

  String _normalizeGroupCode(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

  String _sanitizeDisplayName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'Drumeț';
    return trimmed.length > 24 ? trimmed.substring(0, 24) : trimmed;
  }

  Future<GroupSessionModel> createGroup({
    String? trailId,
    required String displayName,
    String? preferredCode,
  }) async {
    final options = await _liveOptions();
    final cleanPrefCode = preferredCode?.trim();
    final response = await _dio.post<Object?>(
      '/live/groups',
      data: <String, Object?>{
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        'displayName': _sanitizeDisplayName(displayName),
        if (cleanPrefCode != null && cleanPrefCode.isNotEmpty)
          'preferredCode': _normalizeGroupCode(cleanPrefCode),
      },
      options: options,
    );
    _noteServerDate(response);
    final parsed = GroupSessionModel.fromJson(_asMap(response.data));
    if (parsed.code.isNotEmpty) {
      _putCachedGroupSession(parsed.code, parsed);
    }
    return parsed;
  }

  Future<GroupSessionModel> getGroup(String code) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    final response = await _dio.get<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}',
      options: options,
    );
    _noteServerDate(response);
    final parsed = GroupSessionModel.fromJson(_asMap(response.data));
    _putCachedGroupSession(normalized, parsed);
    return parsed;
  }

  Future<GroupSessionModel> joinGroup({
    required String code,
    required String displayName,
  }) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}/join',
      data: <String, Object?>{'displayName': _sanitizeDisplayName(displayName)},
      options: options,
    );
    _noteServerDate(response);
    final parsed = GroupSessionModel.fromJson(_asMap(response.data));
    _putCachedGroupSession(normalized, parsed);
    return parsed;
  }

  Future<GroupSessionModel> pingGroup({
    required String code,
    required double lat,
    required double lon,
    double? ele,
    required double accuracy,
    double? heading,
    double? speed,
    double? alongTrackM,
    bool inNavigation = true,
    bool stationary = false,
    bool offTrail = false,
    bool ackOnly = false,
  }) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}/ping',
      queryParameters: ackOnly ? const <String, Object?>{'ack': '1'} : null,
      data: <String, Object?>{
        'lat': _quantize6(lat),
        'lon': _quantize6(lon),
        'ele': (ele != null && ele.isFinite) ? _quantize1(ele) : 0.0,
        'accuracy': (accuracy.isFinite && accuracy > 0.0)
            ? _quantize1(accuracy)
            : 15.0,
        if (heading != null && heading.isFinite && heading >= 0.0)
          'heading': _quantize1(heading),
        if (speed != null && speed.isFinite && speed >= 0.0)
          'speed': _quantize1(speed),
        if (alongTrackM != null && alongTrackM.isFinite)
          'alongTrackM': _quantize1(alongTrackM),
        'inNavigation': inNavigation,
        'stationary': stationary,
        'offTrail': offTrail,
      },
      options: options,
    );
    _noteServerDate(response);
    final bodyMap = _asMap(response.data);
    if (bodyMap['ok'] == true && bodyMap['members'] is! List) {
      final existing = _cachedGroupSessions[normalized];
      final respSelfId = (bodyMap['selfMemberId'] ?? bodyMap['self_member_id'])
          ?.toString()
          .trim();
      final rawExpires = (bodyMap['expiresAt'] ?? bodyMap['expires_at'])
          ?.toString()
          .trim();
      final respExpires = (rawExpires != null && rawExpires.isNotEmpty)
          ? DateTime.tryParse(rawExpires)?.toUtc()
          : null;
      if (existing != null) {
        return existing.copyWith(
          selfMemberId: (respSelfId != null && respSelfId.isNotEmpty)
              ? respSelfId
              : existing.selfMemberId,
          expiresAt: respExpires ?? existing.expiresAt,
          hasMembersSnapshot: false,
        );
      }
      return GroupSessionModel(
        code: normalized,
        selfMemberId: respSelfId ?? '',
        expiresAt: respExpires,
        hasMembersSnapshot: false,
      );
    }
    final parsed = GroupSessionModel.fromJson(bodyMap);
    _putCachedGroupSession(normalized, parsed);
    return parsed;
  }

  Future<void> leaveGroup(String code) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    await _dio.post<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}/leave',
      data: const <String, Object?>{},
      options: options,
    );
    _cachedGroupSessions.remove(normalized);
  }

  /// Connects to `/api/v1/live/stream` via Server-Sent Events (`ResponseType.stream`),
  /// emitting real-time report, SOS, and private group member updates and firing
  /// OS emergency notifications whenever a new nearby `!isMine` SOS alert arrives.
  Stream<TrailLiveSseEvent> connectStream({
    required double lat,
    required double lon,
    String? trailId,
    String? groupCode,
    String? lastEventId,
    CancelToken? cancelToken,
    bool? isRo, // Ignored; kept for caller/mock compatibility.
    Locale? chosenLocale,
  }) async* {
    if (!isConfigured) return;
    final token = await _tokenLoader();
    final effectiveCancel = cancelToken ?? CancelToken();
    final cleanGroupCode = groupCode?.trim();
    final cleanLastEventId = lastEventId?.trim();
    final response = await _dio.get<ResponseBody>(
      '/live/stream',
      queryParameters: <String, Object?>{
        'lat': _quantize6(lat),
        'lon': _quantize6(lon),
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        if (cleanGroupCode != null && cleanGroupCode.isNotEmpty)
          'groupCode': _normalizeGroupCode(cleanGroupCode),
        if (cleanLastEventId != null && cleanLastEventId.isNotEmpty)
          'lastEventId': cleanLastEventId,
      },
      cancelToken: effectiveCancel,
      options: Options(
        headers: <String, dynamic>{
          'X-Device-Token': token,
          'Accept': 'text/event-stream',
          'Cache-Control': 'no-cache',
          if (cleanLastEventId != null && cleanLastEventId.isNotEmpty)
            'Last-Event-ID': cleanLastEventId,
        },
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(hours: 2),
      ),
    );
    _noteServerDate(response);

    final body = response.data;
    if (body == null) return;

    String? currentEvent;
    String? currentEventId;
    final dataLines = <String>[];

    await for (final line
        in body.stream
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (effectiveCancel.isCancelled) break;

      if (line.isEmpty) {
        if (dataLines.isNotEmpty) {
          final parsed = TrailLiveSseEvent.tryParse(
            eventName: currentEvent,
            eventId: currentEventId,
            data: dataLines.join('\n'),
          );
          currentEvent = null;
          currentEventId = null;
          dataLines.clear();
          if (parsed != null) {
            if (parsed.type == TrailLiveSseEvent.resyncRequired) {
              _lastHeartbeatSummary = null;
            }
            if (parsed.sos != null) {
              await _maybeNotifyNearbySos(
                parsed.sos,
                userLat: lat,
                userLon: lon,
                chosenLocale: chosenLocale,
                fromOnline: true,
              );
            }
            yield isConfigured
                ? parsed.withResolvedPhotoUrls(_dio.options.baseUrl)
                : parsed;
          }
        } else {
          currentEvent = null;
          currentEventId = null;
        }
        continue;
      }

      if (line.startsWith(':')) {
        // SSE comment. `: keepalive` (server, every ~20 s) is passed on so
        // listeners can tell a live stream from a stalled one; others
        // (`: connected`) are skipped.
        if (line.substring(1).trim() == TrailLiveSseEvent.keepalive) {
          yield TrailLiveSseEvent.keepaliveEvent;
        }
        continue;
      }
      if (line.startsWith('id:')) {
        currentEventId = line.substring(3).trim();
      } else if (line.startsWith('event:')) {
        currentEvent = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }

    if (dataLines.isNotEmpty) {
      final parsed = TrailLiveSseEvent.tryParse(
        eventName: currentEvent,
        eventId: currentEventId,
        data: dataLines.join('\n'),
      );
      if (parsed != null) {
        if (parsed.type == TrailLiveSseEvent.resyncRequired) {
          _lastHeartbeatSummary = null;
        }
        if (parsed.sos != null) {
          await _maybeNotifyNearbySos(
            parsed.sos,
            userLat: lat,
            userLon: lon,
            chosenLocale: chosenLocale,
            fromOnline: true,
          );
        }
        yield isConfigured
            ? parsed.withResolvedPhotoUrls(_dio.options.baseUrl)
            : parsed;
      }
    }
  }

  Future<({String token, String url, DateTime? expiresAt})> createWatchLink(
    String code,
  ) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    final response = await _dio.post<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}/watch',
      data: const <String, Object?>{},
      options: options,
    );
    _noteServerDate(response);
    final body = _asMap(response.data);
    final token = (body['token'] ?? '').toString().trim();
    var url = (body['url'] ?? '').toString().trim();
    if (url.isNotEmpty &&
        !url.startsWith('http://') &&
        !url.startsWith('https://') &&
        isConfigured) {
      url = Uri.tryParse(_dio.options.baseUrl)?.resolve(url).toString() ?? url;
    } else if (url.isEmpty && token.isNotEmpty && isConfigured) {
      url =
          Uri.tryParse(_dio.options.baseUrl)
              ?.resolve('/unde/${Uri.encodeComponent(token)}')
              .toString() ??
          '';
    }
    final rawExpires = (body['expiresAt'] ?? body['expires_at'])
        ?.toString()
        .trim();
    final expiresAt = (rawExpires != null && rawExpires.isNotEmpty)
        ? DateTime.tryParse(rawExpires)?.toUtc()
        : null;
    final cached = _cachedGroupSessions[normalized];
    if (cached != null) {
      _cachedGroupSessions[normalized] = cached.copyWith(watchActive: true);
    }
    return (token: token, url: url, expiresAt: expiresAt);
  }

  Future<void> revokeWatchLink(String code) async {
    final normalized = _normalizeGroupCode(code);
    final options = await _liveOptions();
    final response = await _dio.delete<Object?>(
      '/live/groups/${Uri.encodeComponent(normalized)}/watch',
      options: options,
    );
    _noteServerDate(response);
    final cached = _cachedGroupSessions[normalized];
    if (cached != null) {
      _cachedGroupSessions[normalized] = cached.copyWith(watchActive: false);
    }
  }
}

/// Provides a configured [TrailLiveService] when [apiProvider] is available and
/// pointed at a real hiiko server, or `null` in unconfigured/test harnesses.
final trailLiveServiceProvider = Provider<TrailLiveService?>((ref) {
  if (HiikoImageCacheManager.cookieJar == null && !ref.exists(apiProvider)) {
    return null;
  }
  try {
    final dio = ref.watch(apiProvider);
    final host = Uri.tryParse(dio.options.baseUrl)?.host ?? '';
    if (host.isEmpty) return null;
    final service = TrailLiveService(dio: dio);
    try {
      ref.listen<Locale?>(
        localeProvider,
        (_, next) => service.setChosenLocale(next),
        fireImmediately: true,
      );
    } catch (_) {
      // Test harnesses without ObjectBox / localSettings keep device locale.
    }
    return service;
  } catch (_) {
    return null;
  }
});
