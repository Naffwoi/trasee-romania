import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/map/location_marker_layer.dart';
import 'package:hiiko/components/map/screen_marker_layer.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/util/map/heading_math.dart' show normalizeHeading;

class _RelativeConeHeadingListenable extends ValueNotifier<double?> {
  _RelativeConeHeadingListenable(
    this._source, {
    required bool headingUp,
    required double effectiveBearing,
  }) : _headingUp = headingUp,
       _effectiveBearing = effectiveBearing,
       super(_compute(_source.value, headingUp, effectiveBearing)) {
    _source.addListener(_onSourceChanged);
  }

  final ValueListenable<double?> _source;
  bool _headingUp;
  double _effectiveBearing;

  static double? _compute(
    double? raw,
    bool headingUp,
    double effectiveBearing,
  ) {
    if (headingUp) return 0.0;
    if (raw == null || !raw.isFinite) return null;
    return normalizeHeading(raw - effectiveBearing);
  }

  void updateCamera({
    required bool headingUp,
    required double effectiveBearing,
  }) {
    if (_headingUp == headingUp &&
        (_effectiveBearing - effectiveBearing).abs() < 0.25) {
      return;
    }
    _headingUp = headingUp;
    _effectiveBearing = effectiveBearing;
    value = _compute(_source.value, _headingUp, _effectiveBearing);
  }

  void _onSourceChanged() {
    value = _compute(_source.value, _headingUp, _effectiveBearing);
  }

  @override
  void dispose() {
    _source.removeListener(_onSourceChanged);
    super.dispose();
  }
}

/// Custom location marker replacing the native MapLibre location puck, sized
/// at `96x96` (`48px` radius) so the directional cone extends cleanly beyond
/// the `20px` blue dot.
class NavLocationMarkerLayer extends StatefulWidget {
  const NavLocationMarkerLayer({
    super.key,
    required this.position,
    required this.headingListenable,
    required this.headingUp,
    this.mapBearing = 0.0,
  });

  final ValueNotifier<LocationMarkerPosition?> position;
  final ValueListenable<double?> headingListenable;
  final bool headingUp;
  final double mapBearing;

  @override
  State<NavLocationMarkerLayer> createState() => _NavLocationMarkerLayerState();
}

class _NavLocationMarkerLayerState extends State<NavLocationMarkerLayer> {
  late _RelativeConeHeadingListenable _coneHeading;

  @override
  void initState() {
    super.initState();
    _coneHeading = _RelativeConeHeadingListenable(
      widget.headingListenable,
      headingUp: widget.headingUp,
      effectiveBearing: widget.mapBearing,
    );
  }

  @override
  void didUpdateWidget(covariant NavLocationMarkerLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.headingListenable != widget.headingListenable) {
      _coneHeading.dispose();
      _coneHeading = _RelativeConeHeadingListenable(
        widget.headingListenable,
        headingUp: widget.headingUp,
        effectiveBearing: widget.mapBearing,
      );
    }
  }

  @override
  void dispose() {
    _coneHeading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBearing =
        ml.MapCamera.maybeOf(context)?.bearing ?? widget.mapBearing;
    _coneHeading.updateCamera(
      headingUp: widget.headingUp,
      effectiveBearing: effectiveBearing,
    );
    return ValueListenableBuilder<LocationMarkerPosition?>(
      valueListenable: widget.position,
      builder: (context, pos, _) {
        if (pos == null) return const SizedBox.shrink();
        return ml.WidgetLayer(
          markers: [
            ml.Marker(
              point: ml.Geographic(lat: pos.latitude, lon: pos.longitude),
              size: const Size(96, 96),
              child: LocationPuck(
                size: 96,
                dotSize: 20,
                headingListenable: _coneHeading,
                headingAccuracy: pos.headingAccuracy,
                showHeading: true,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Renders active community Waze reports, permanent landmarks, nearby SOS
/// emergency pins, and live hiking group friends on the navigation map using
/// [ScreenMarkerLayer].
class NavLiveCommunityMarkerLayer extends StatefulWidget {
  const NavLiveCommunityMarkerLayer({
    super.key,
    required this.reports,
    required this.sosAlerts,
    required this.groupSession,
    required this.selectedGroupMember,
    required this.userAlongTrackM,
    required this.userPosition,
    required this.isRo,
    this.serverClockOffset,
    required this.onReportTap,
    required this.onSosTap,
    required this.onGroupMemberTap,
  });

  final ValueNotifier<List<TrailReportModel>> reports;
  final ValueNotifier<List<SosAlertModel>> sosAlerts;
  final ValueNotifier<GroupSessionModel?> groupSession;
  final ValueNotifier<GroupMemberModel?> selectedGroupMember;
  final ValueNotifier<double?> userAlongTrackM;
  final ValueNotifier<LocationMarkerPosition?> userPosition;
  final bool isRo;

  /// Server time minus the phone's, to age an alert's last sign of life.
  final Duration? Function()? serverClockOffset;
  final ValueChanged<TrailReportModel> onReportTap;
  final ValueChanged<SosAlertModel> onSosTap;
  final ValueChanged<GroupMemberModel> onGroupMemberTap;

  @override
  State<NavLiveCommunityMarkerLayer> createState() =>
      _NavLiveCommunityMarkerLayerState();
}

class _NavLiveCommunityMarkerLayerState
    extends State<NavLiveCommunityMarkerLayer> {
  List<TrailReportModel>? _lastReports;
  List<SosAlertModel>? _lastSos;
  GroupSessionModel? _lastSession;
  GroupMemberModel? _lastSelectedFriend;
  bool? _lastIsRo;
  Brightness? _lastBrightness;
  List<ml.Marker> _cachedMarkers = const <ml.Marker>[];

  /// The red SOS marker; amber ring and a clock badge when the hiker gave no
  /// sign of life for more than an hour.
  Widget _sosMarkerChild(SosAlertModel sos) {
    final stale = sos.isSignStale(
      DateTime.now(),
      serverClockOffset: widget.serverClockOffset?.call(),
    );
    const red = Color(0xFFDC2626);
    const amber = Color(0xFFF59E0B);
    final ring = stale ? amber : red;
    return GestureDetector(
      key: ValueKey<String>('sos-${sos.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => widget.onSosTap(sos),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              key: stale ? const ValueKey<String>('sos-marker-stale') : null,
              decoration: BoxDecoration(
                color: red,
                shape: BoxShape.circle,
                border: Border.all(
                  color: stale ? amber : Colors.white,
                  width: stale ? 4 : 3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: ring.withValues(alpha: 0.55),
                    blurRadius: 8,
                    spreadRadius: 1,
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const Text('🆘', style: TextStyle(fontSize: 20)),
            ),
          ),
          if (stale)
            const Positioned(
              right: -2,
              bottom: -2,
              child: CircleAvatar(
                radius: 9,
                backgroundColor: amber,
                child: Icon(Icons.schedule, size: 13, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  List<ml.Marker> _resolveMarkers(
    ThemeData theme,
    List<TrailReportModel> reportList,
    List<SosAlertModel> sosList,
    GroupSessionModel? session,
    GroupMemberModel? selectedFriend,
  ) {
    if (identical(_lastReports, reportList) &&
        identical(_lastSos, sosList) &&
        identical(_lastSession, session) &&
        identical(_lastSelectedFriend, selectedFriend) &&
        _lastIsRo == widget.isRo &&
        _lastBrightness == theme.brightness) {
      return _cachedMarkers;
    }

    _lastReports = reportList;
    _lastSos = sosList;
    _lastSession = session;
    _lastSelectedFriend = selectedFriend;
    _lastIsRo = widget.isRo;
    _lastBrightness = theme.brightness;

    final peers = session?.peers ?? const <GroupMemberModel>[];
    final userPosVal = widget.userPosition.value;
    final userGeo = userPosVal != null
        ? ml.Geographic(lat: userPosVal.latitude, lon: userPosVal.longitude)
        : null;

    final isDark = theme.brightness == Brightness.dark;
    _cachedMarkers = <ml.Marker>[
      for (final report in reportList)
        ml.Marker(
          point: ml.Geographic(lat: report.lat, lon: report.lon),
          size: const Size(38, 38),
          child: GestureDetector(
            key: ValueKey<String>('rep-${report.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onReportTap(report),
            child: Opacity(
              opacity: report.isDryOrClosed ? 0.65 : 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: reportCategoryPalette(
                    report.category,
                    isDark: isDark,
                  ).bg,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: reportCategoryAccentColor(
                      report.category,
                      isDark: isDark,
                    ),
                    width: 2.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: ReportCategoryIcon(
                  category: report.category,
                  size: 19,
                  withWell: false,
                  isDark: isDark,
                ),
              ),
            ),
          ),
        ),
      for (final friend in peers)
        ml.Marker(
          point: ml.Geographic(lat: friend.lat, lon: friend.lon),
          size: selectedFriend?.memberId == friend.memberId
              ? const Size(164, 62)
              : const Size(36, 36),
          child: GestureDetector(
            key: ValueKey<String>('peer-${friend.memberId}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onGroupMemberTap(friend),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selectedFriend?.memberId == friend.memberId)
                  Container(
                    margin: const EdgeInsets.only(bottom: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: theme.colorScheme.outline.withValues(
                          alpha: 0.55,
                        ),
                      ),
                    ),
                    child: Text(
                      () {
                        final rel = formatRelativeGroupDistance(
                          member: friend,
                          userAlongTrackM: widget.userAlongTrackM.value,
                          userPos: userGeo,
                          isRo: widget.isRo,
                        );
                        final restSuffix = friend.isStationary ? ' · 💤' : '';
                        return rel.isNotEmpty
                            ? '${friend.displayName} · $rel$restSuffix'
                            : '${friend.displayName}$restSuffix';
                      }(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: parseGroupHexColor(friend.colorHex),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    friend.isStationary ? '💤' : friend.initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      for (final sos in sosList)
        ml.Marker(
          point: ml.Geographic(lat: sos.lat, lon: sos.lon),
          size: const Size(46, 46),
          child: _sosMarkerChild(sos),
        ),
    ];
    return _cachedMarkers;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.reports,
        widget.sosAlerts,
        widget.groupSession,
        widget.selectedGroupMember,
      ]),
      builder: (context, _) {
        final markers = _resolveMarkers(
          theme,
          widget.reports.value,
          widget.sosAlerts.value,
          widget.groupSession.value,
          widget.selectedGroupMember.value,
        );
        if (markers.isEmpty) return const SizedBox.shrink();
        return ScreenMarkerLayer(markers: markers);
      },
    );
  }
}
