import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/format.dart' show formatDistance;

/// Where an incoming SOS was heard: server alerts from SSE and heartbeats are
/// `server`, Bluetooth mesh alerts are `ble`.
enum IncomingSosSource { server, ble }

/// Someone else's SOS as the full-screen page needs it (contract C-10).
class IncomingSos {
  const IncomingSos({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.source,
    this.hasLocation = true,
    this.locationAgeSec,
    this.reason,
    this.distanceM,
    this.trailId,
    this.message,
  });

  /// [SosAlertModel.dedupeKey]: `csos:<clientSosId>` or `id:<serverId>`.
  final String id;

  /// Requester name; empty when the hiker gave none.
  final String name;
  final double lat;
  final double lon;
  final IncomingSosSource source;
  final bool hasLocation;
  final int? locationAgeSec;

  /// [SosReason.apiValue] (`lost`, `injury`, `exhaustion`, `other`).
  final String? reason;

  /// Distance from this phone when the alert was first heard.
  final double? distanceM;
  final String? trailId;

  /// The hiker's own words, if any.
  final String? message;

  factory IncomingSos.fromAlert(SosAlertModel sos, {double? distanceM}) {
    final msg = sos.message.trim();
    final trail = sos.trailId?.trim();
    final hasLoc = sos.hasLocation;
    return IncomingSos(
      id: sos.dedupeKey,
      name: sos.requesterName.trim(),
      lat: hasLoc ? sos.lat : 0.0,
      lon: hasLoc ? sos.lon : 0.0,
      source: sos.viaBluetooth
          ? IncomingSosSource.ble
          : IncomingSosSource.server,
      hasLocation: hasLoc,
      locationAgeSec: hasLoc ? sos.locationAgeSec : null,
      reason: sos.reason.apiValue,
      distanceM: (hasLoc &&
              distanceM != null &&
              distanceM.isFinite &&
              distanceM >= 0)
          ? distanceM
          : null,
      trailId: (trail != null && trail.isNotEmpty) ? trail : null,
      message: msg.isEmpty ? null : msg,
    );
  }

  bool get hasPlausibleCoordinates =>
      lat.isFinite && lon.isFinite && lat.abs() <= 90 && lon.abs() <= 180;

  bool get hasValidPosition =>
      hasLocation &&
      hasPlausibleCoordinates &&
      !(lat == 0 && lon == 0);

  static final RegExp _cidPattern = RegExp(r'^[0-9a-fA-F]{16}$');

  /// The `{id}` for `POST /live/sos/{id}/respond`: the 16-hex client id
  /// (the server looks it up, `db/routes/trail_live.go`) or the server
  /// record id. Null for alerts the server cannot know (`ble-…`, `local-…`).
  String? get respondKey {
    if (id.startsWith('csos:')) {
      final cid = id.substring(5);
      return _cidPattern.hasMatch(cid) ? cid.toLowerCase() : null;
    }
    if (id.startsWith('id:')) {
      final sid = id.substring(3);
      if (sid.isEmpty || sid.startsWith('ble-') || sid.startsWith('local-')) {
        return null;
      }
      return sid;
    }
    return null;
  }

  /// A [SosAlertModel] with the same dedupe key, for navigation's rescue flow
  /// when navigation never saw this alert itself.
  SosAlertModel toAlertModel() {
    final cid = id.startsWith('csos:') ? id.substring(5) : null;
    final serverId = id.startsWith('id:') ? id.substring(3) : null;
    final String modelId;
    if (serverId != null && serverId.isNotEmpty) {
      modelId = serverId;
    } else if (cid != null && cid.isNotEmpty) {
      modelId = source == IncomingSosSource.ble ? 'ble-$cid' : cid;
    } else {
      modelId = 'local-$id';
    }
    return SosAlertModel(
      id: modelId,
      clientSosId: (cid != null && cid.isNotEmpty) ? cid : null,
      trailId: trailId,
      reason: SosReason.fromApi(reason),
      message: message ?? '',
      requesterName: name,
      lat: hasValidPosition ? lat : 0.0,
      lon: hasValidPosition ? lon : 0.0,
      viaBluetooth: source == IncomingSosSource.ble,
      locationAgeSec: hasValidPosition ? locationAgeSec : null,
    );
  }

  /// Notification payload: the whole alert, so a cold start can show it.
  String toPayload() => jsonEncode(<String, Object?>{
    'type': 'sos',
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
    'hasLocation': hasValidPosition,
    if (hasValidPosition && locationAgeSec != null)
      'locationAgeSec': locationAgeSec,
    'source': source.name,
    if (reason != null) 'reason': reason,
    if (hasValidPosition && distanceM != null) 'distanceM': distanceM,
    if (trailId != null) 'trailId': trailId,
    if (message != null) 'message': message,
  });

  static IncomingSos? tryParsePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final raw = jsonDecode(payload);
      if (raw is! Map || raw['type'] != 'sos') return null;
      final id = raw['id'];
      final rawHasLocation = raw['hasLocation'];
      final lat = raw['lat'];
      final lon = raw['lon'];
      if (id is! String || id.isEmpty) return null;
      final double parsedLat;
      final double parsedLon;
      if (lat is num && lon is num) {
        parsedLat = lat.toDouble();
        parsedLon = lon.toDouble();
      } else if (rawHasLocation == false && lat == null && lon == null) {
        parsedLat = 0.0;
        parsedLon = 0.0;
      } else {
        return null;
      }
      final bool hasLoc = rawHasLocation is bool
          ? (rawHasLocation && !(parsedLat == 0.0 && parsedLon == 0.0))
          : !(parsedLat == 0.0 && parsedLon == 0.0);
      final rawAge = raw['locationAgeSec'];
      final dist = raw['distanceM'];
      final sourceName = raw['source'];
      final sos = IncomingSos(
        id: id,
        name: raw['name'] is String ? raw['name'] as String : '',
        lat: hasLoc ? parsedLat : 0.0,
        lon: hasLoc ? parsedLon : 0.0,
        hasLocation: hasLoc,
        locationAgeSec: (hasLoc && rawAge is int && rawAge >= 0) ? rawAge : null,
        source: IncomingSosSource.values.firstWhere(
          (s) => s.name == sourceName,
          orElse: () => IncomingSosSource.server,
        ),
        reason: raw['reason'] is String ? raw['reason'] as String : null,
        distanceM: (hasLoc && dist is num && dist.isFinite && dist >= 0)
            ? dist.toDouble()
            : null,
        trailId: raw['trailId'] is String ? raw['trailId'] as String : null,
        message: raw['message'] is String ? raw['message'] as String : null,
      );
      return sos.hasPlausibleCoordinates ? sos : null;
    } catch (_) {
      return null;
    }
  }
}

enum IncomingSosActionKind { coming, navigate }

/// A button pressed on the SOS page that navigation carries out.
class IncomingSosActionRequest {
  const IncomingSosActionRequest(this.id, this.kind);
  final String id;
  final IncomingSosActionKind kind;
}

/// The one place every incoming SOS passes through (contract C-10).
class IncomingSosBus extends ChangeNotifier {
  IncomingSosBus();

  /// The app's bus. Replaced in tests; [incomingSosBusProvider] returns it.
  static IncomingSosBus instance = IncomingSosBus();

  final StreamController<IncomingSos> _events =
      StreamController<IncomingSos>.broadcast();
  final StreamController<IncomingSosActionRequest> _actions =
      StreamController<IncomingSosActionRequest>.broadcast();
  final Map<String, IncomingSos> _known = <String, IncomingSos>{};
  final List<String> _open = <String>[];
  final Set<String> _resolved = <String>{};

  /// True while the app is in the foreground and the presenter shows new
  /// alerts itself; then no OS notification is posted.
  bool presentsInApp = false;

  /// New alerts only, each id once.
  Stream<IncomingSos> get events => _events.stream;

  /// „Vin” / „Du-mă la el” for navigation to carry out.
  Stream<IncomingSosActionRequest> get actions => _actions.stream;

  /// True while a navigation screen listens to [actions].
  bool get hasNavigationResponder => _actions.hasListener;

  /// The newest alert not yet dismissed.
  IncomingSos? get current => _open.isEmpty ? null : _known[_open.last];

  IncomingSos? byId(String id) => _known[id];

  bool isOpen(String id) => _open.contains(id);

  bool isResolved(String id) => _resolved.contains(id);

  void add(IncomingSos sos) {
    if (sos.id.isEmpty || !sos.hasPlausibleCoordinates) return;
    if (_known.containsKey(sos.id)) return;
    _known[sos.id] = sos;
    _resolved.remove(sos.id);
    _open.add(sos.id);
    if (!_events.isClosed) _events.add(sos);
    notifyListeners();
  }

  void restore(IncomingSos sos) {
    if (sos.id.isEmpty || !sos.hasPlausibleCoordinates) return;
    _known[sos.id] = sos;
    _resolved.remove(sos.id);
    _open
      ..remove(sos.id)
      ..add(sos.id);
    notifyListeners();
  }

  void dismiss(String id) {
    if (_open.remove(id)) notifyListeners();
  }

  void resolve(String id) {
    final had = _known.remove(id) != null;
    _open.remove(id);
    if (had) {
      _resolved.add(id);
      notifyListeners();
    }
  }

  void requestAction(String id, IncomingSosActionKind kind) {
    if (!_actions.isClosed) _actions.add(IncomingSosActionRequest(id, kind));
  }

  @override
  void dispose() {
    unawaited(_events.close());
    unawaited(_actions.close());
    super.dispose();
  }
}

final incomingSosBusProvider = Provider<IncomingSosBus>(
  (ref) => IncomingSosBus.instance,
);

typedef DevicePosition = ({double lat, double lon});

/// The platform's cached fix, or null. Never starts the GPS.
Future<DevicePosition?> lastKnownDevicePosition() async {
  try {
    final p = await geo.Geolocator.getLastKnownPosition();
    if (p == null || !p.latitude.isFinite || !p.longitude.isFinite) {
      return null;
    }
    return (lat: p.latitude, lon: p.longitude);
  } catch (_) {
    return null;
  }
}

/// Great-circle metres, or null when any value is unusable.
double? sosDistanceMeters(
  double? fromLat,
  double? fromLon,
  double toLat,
  double toLon,
) {
  if (fromLat == null ||
      fromLon == null ||
      !fromLat.isFinite ||
      !fromLon.isFinite ||
      !toLat.isFinite ||
      !toLon.isFinite ||
      (fromLat == 0.0 && fromLon == 0.0) ||
      (toLat == 0.0 && toLon == 0.0)) {
    return null;
  }
  final d = ml.SphericalGreatCircle(ml.Geographic(lat: fromLat, lon: fromLon))
      .distanceTo(ml.Geographic(lat: toLat, lon: toLon));
  return d.isFinite ? d : null;
}

/// `640 m`, `1,3 km` (ro) / `1.3 km` (en).
String formatSosDistance(double meters, String localeName) =>
    formatDistance(meters, fractionDigits: 1, locale: localeName);

/// Notification id for an alert key, the same in every app run.
int sosNotificationId(String key) {
  var h = 0x811c9dc5;
  for (final unit in utf8.encode(key)) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return 0x5050000 + (h & 0xFFFF);
}

/// Bluetooth SOS packets, heard anywhere in the app, into the bus.
///
/// Same filters as navigation's handler: not my own alert, not one this phone
/// saw cancelled, not a stale echo. Everything else goes through
/// [notify] (`TrailLiveService.notifyBleNearbySos`), whose persisted dedupe
/// decides whether it is new.
///
/// Verified "SOS resolved" packets close the alert on the bus and cancel its
/// OS notification ([handleResolved]), also when no navigation screen runs.
class IncomingSosBleBridge {
  IncomingSosBleBridge({
    required Stream<BleSosAlertPacket> packets,
    required String? Function() myClientSosId,
    required bool Function(String clientSosId) isCancelled,
    required Future<void> Function(
      SosAlertModel sos, {
      double? userLat,
      double? userLon,
    })
    notify,
    required Future<DevicePosition?> Function() lastKnownPosition,
    DateTime Function()? clock,
    BleHeardTracker? heard,
    Stream<BleSosResolvedPacket>? resolvedPackets,
    void Function(String key)? resolve,
    Future<void> Function(String key)? cancelNotification,
  }) : _packets = packets,
       _myClientSosId = myClientSosId,
       _isCancelled = isCancelled,
       _notify = notify,
       _lastKnownPosition = lastKnownPosition,
       _clock = clock ?? DateTime.now,
       _heard = heard ?? BleHeardTracker(now: clock),
       _resolvedPackets = resolvedPackets,
       _resolve = resolve,
       _cancelNotification = cancelNotification;

  final Stream<BleSosAlertPacket> _packets;
  final String? Function() _myClientSosId;
  final bool Function(String clientSosId) _isCancelled;
  final Future<void> Function(
    SosAlertModel sos, {
    double? userLat,
    double? userLon,
  })
  _notify;
  final Future<DevicePosition?> Function() _lastKnownPosition;
  final DateTime Function() _clock;
  final BleHeardTracker _heard;
  final Stream<BleSosResolvedPacket>? _resolvedPackets;
  final void Function(String key)? _resolve;
  final Future<void> Function(String key)? _cancelNotification;
  final Set<String> _resolvedKeys = <String>{};
  StreamSubscription<BleSosAlertPacket>? _sub;
  StreamSubscription<BleSosResolvedPacket>? _resolvedSub;

  void start() {
    _sub ??= _packets.listen((pkt) => unawaited(handle(pkt)));
    _resolvedSub ??= _resolvedPackets?.listen(
      (pkt) => unawaited(handleResolved(pkt)),
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    await _resolvedSub?.cancel();
    _resolvedSub = null;
  }

  /// A verified "SOS resolved" packet (the engine checked the claim token):
  /// closes the incoming alert on the bus and removes its OS notification,
  /// with or without a navigation screen. Each alert once; returns false for
  /// a repeat. Navigation's own handler still runs; both are idempotent.
  @visibleForTesting
  Future<bool> handleResolved(BleSosResolvedPacket pkt) async {
    try {
      final cid = pkt.clientSosId;
      if (cid.isEmpty) return false;
      final key = 'csos:$cid';
      if (!_resolvedKeys.add(key)) return false;
      _resolve?.call(key);
      await _cancelNotification?.call(key);
      return true;
    } catch (e) {
      debugPrint('IncomingSosBleBridge: resolve dropped — $e');
      return false;
    }
  }

  /// Returns the model passed on, or null when the packet was dropped.
  @visibleForTesting
  Future<SosAlertModel?> handle(BleSosAlertPacket pkt) async {
    try {
      final mine = _myClientSosId();
      if (mine != null && mine == pkt.clientSosId) return null;
      if (_isCancelled(pkt.clientSosId)) return null;
      // Heard resolved already: a late echo must not re-open the page.
      if (_resolvedKeys.contains('csos:${pkt.clientSosId}')) return null;
      final fresh = _heard.noteHeard(pkt.clientSosId, pkt.createdEpochSec);
      if (!fresh && _heard.isStale(pkt.clientSosId)) return null;
      final split = pkt.splitRequesterAndMessage();
      final model = SosAlertModel(
        id: 'ble-${pkt.clientSosId}',
        clientSosId: pkt.clientSosId,
        status: 'active',
        reason: pkt.reason,
        message: split.message,
        requesterName: split.requesterName,
        lat: pkt.hasLocation ? pkt.lat : 0.0,
        lon: pkt.hasLocation ? pkt.lon : 0.0,
        ele: pkt.eleM.toDouble(),
        isMine: false,
        viaBluetooth: true,
        bleHopCount: pkt.hopCount,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          pkt.createdEpochSec * 1000,
          isUtc: true,
        ),
        lastSeenAt: fresh ? _clock().toUtc() : null,
      );
      final pos = await _lastKnownPosition();
      await _notify(model, userLat: pos?.lat, userLon: pos?.lon);
      return model;
    } catch (e) {
      debugPrint('IncomingSosBleBridge: packet dropped — $e');
      return null;
    }
  }
}

/// Started once from `main.dart`; lives as long as the app.
final incomingSosBleBridgeProvider = Provider<IncomingSosBleBridge>((ref) {
  final engine = ref.watch(bleMeshEngineProvider);
  final outbox = ref.watch(sosOutboxProvider);
  final bridge = IncomingSosBleBridge(
    packets: engine.onSosAlertReceived,
    resolvedPackets: engine.onSosResolvedReceived,
    resolve: (key) => ref.read(incomingSosBusProvider).resolve(key),
    cancelNotification: SosLocalNotificationHelper().cancelForKey,
    myClientSosId: () => ref.read(mySosProvider).active?.clientSosId,
    isCancelled: outbox.isSosCancelled,
    lastKnownPosition: lastKnownDevicePosition,
    notify: (sos, {userLat, userLon}) async {
      Locale? chosen;
      try {
        chosen = ref.read(localeProvider);
      } catch (_) {
        chosen = null;
      }
      final service = ref.read(trailLiveServiceProvider);
      if (service != null) {
        await service.notifyBleNearbySos(
          sos,
          userLat: userLat,
          userLon: userLon,
          chosenLocale: chosen,
        );
        return;
      }
      ref
          .read(incomingSosBusProvider)
          .add(
            IncomingSos.fromAlert(
              sos,
              distanceM: sosDistanceMeters(userLat, userLon, sos.lat, sos.lon),
            ),
          );
    },
  )..start();
  ref.onDispose(() => unawaited(bridge.dispose()));
  return bridge;
});

/// Native side of the SOS page (D4): looping alarm + vibration, lock screen,
/// full-screen-intent check. Every call is best-effort.
abstract class SosAlarm {
  Future<void> start();
  Future<void> stop();

  /// Android: show the app over the lock screen and turn the screen on.
  Future<void> setLockScreen(bool show);

  /// Android: ask the system to unlock (PIN prompt) before leaving the page.
  Future<void> requestDismissKeyguard();

  /// Android 14+: `NotificationManager.canUseFullScreenIntent()`; true
  /// elsewhere and on older Android.
  Future<bool> canUseFullScreenIntent();
}

class MethodChannelSosAlarm implements SosAlarm {
  const MethodChannelSosAlarm();

  static const MethodChannel channel = MethodChannel(
    'ro.hiiko.app/sos_alarm',
  );

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('SosAlarm.$method failed — $e');
      return null;
    }
  }

  @override
  Future<void> start() => _call<bool>('start');

  @override
  Future<void> stop() => _call<void>('stop');

  @override
  Future<void> setLockScreen(bool show) =>
      _call<void>('setLockScreen', <String, Object?>{'show': show});

  @override
  Future<void> requestDismissKeyguard() =>
      _call<void>('requestDismissKeyguard');

  @override
  Future<bool> canUseFullScreenIntent() async {
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    return await _call<bool>('canUseFullScreenIntent') ?? true;
  }
}

final sosAlarmProvider = Provider<SosAlarm>(
  (ref) => const MethodChannelSosAlarm(),
);
