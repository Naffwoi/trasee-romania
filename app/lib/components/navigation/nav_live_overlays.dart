import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/my_sos_overlay.dart'
    show SosSendFailedCard;
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/navigation/waze_nearby_prompt.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/services/trail_live_service.dart'
    show trailLiveServiceProvider;
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

/// Live SOS banners (requester's own active SOS + nearby hiker SOS responder).
class NavLiveSosOverlays extends ConsumerWidget {
  const NavLiveSosOverlays({
    super.key,
    required this.liveActionBusyListenable,
    required this.myActiveSosListenable,
    required this.nearbySosAlertsListenable,
    required this.rescueRouteListenable,
    required this.currentPositionListenable,
    required this.fallbackHeading,
    required this.isRo,
    required this.onResolveMySos,
    required this.onRespondComing,
    required this.onCancelRespond,
    this.onResendMySos,
    this.resendPendingListenable,
    this.sosSendFailedListenable,
    this.onDismissSosFailed,
  });

  final ValueListenable<bool> liveActionBusyListenable;
  final ValueListenable<SosAlertModel?> myActiveSosListenable;
  final ValueListenable<List<SosAlertModel>> nearbySosAlertsListenable;
  final ValueListenable<OffTrailRerouteResult?> rescueRouteListenable;
  final ValueListenable<LocationMarkerPosition?> currentPositionListenable;
  final double? Function() fallbackHeading;
  final bool isRo;
  final ValueChanged<SosAlertModel> onResolveMySos;
  final ValueChanged<SosAlertModel> onRespondComing;
  final ValueChanged<SosAlertModel> onCancelRespond;

  /// "Resend SOS" of the phone's own alert after the server let it expire.
  final VoidCallback? onResendMySos;

  /// True while a tapped "Resend SOS" waits for the server.
  final ValueListenable<bool>? resendPendingListenable;

  /// True when the last SOS reached nobody: shows the persistent
  /// "call 112 / Salvamont" message.
  final ValueListenable<bool>? sosSendFailedListenable;
  final VoidCallback? onDismissSosFailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOnline = ref.watch(onlineStatusProvider);
    final salvamontDs = ref.watch(salvamontDatasetProvider).value;
    final localeCode = isRo ? 'ro' : 'en';

    NearestSalvamontResolution? resolveFor(
      double? lat,
      double? lon,
      double? ele,
    ) {
      if (salvamontDs == null ||
          !SosActiveCoordsBlock.hasValidCoordinates(lat, lon)) {
        return null;
      }
      return resolveNearestSalvamont(
        salvamontDs,
        lat!,
        lon!,
        userEle: (ele != null && ele > 0) ? ele : null,
        localeCode: localeCode,
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: liveActionBusyListenable,
      builder: (context, isBusy, _) {
        // Same cap as MySosOverlay: the banners never grow past 60 % of the
        // screen and scroll inside it, so the cancel row stays reachable.
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (sosSendFailedListenable != null)
                  ValueListenableBuilder<bool>(
                    valueListenable: sosSendFailedListenable!,
                    builder: (context, failed, _) {
                      if (!failed) return const SizedBox.shrink();
                      final mine = myActiveSosListenable.value;
                      final pos = mine == null
                          ? currentPositionListenable.value
                          : null;
                      final lat = mine?.lat ?? pos?.latitude;
                      final lon = mine?.lon ?? pos?.longitude;
                      final ele = mine?.ele;
                      final acc = currentPositionListenable.value?.accuracy;
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: SosSendFailedCard(
                          onDismiss: onDismissSosFailed,
                          onResolve: mine == null
                              ? null
                              : () => onResolveMySos(mine),
                          lat: lat,
                          lon: lon,
                          ele: ele,
                          accuracyM: acc,
                          salvamont: resolveFor(lat, lon, ele),
                          isRo: isRo,
                        ),
                      );
                    },
                  ),
                ValueListenableBuilder<bool>(
                  valueListenable:
                      sosSendFailedListenable ?? const _AlwaysFalse(),
                  builder: (context, failed, _) {
                    // After a failed send the failed card stands alone.
                    if (failed) return const SizedBox.shrink();
                    return ValueListenableBuilder<SosAlertModel?>(
                      valueListenable: myActiveSosListenable,
                      builder: (context, mine, _) {
                        if (mine == null) return const SizedBox.shrink();
                        final salvamont = resolveFor(
                          mine.lat,
                          mine.lon,
                          mine.ele,
                        );
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: ValueListenableBuilder<bool>(
                            valueListenable:
                                resendPendingListenable ?? const _AlwaysFalse(),
                            builder: (context, resendPending, _) =>
                                MyActiveSosBanner(
                                  sos: mine,
                                  isOnline: isOnline,
                                  isSubmitting: isBusy,
                                  isRo: isRo,
                                  onResolve: () => onResolveMySos(mine),
                                  onResend: onResendMySos,
                                  isResendPending: resendPending,
                                  salvamont: salvamont,
                                  accuracyM:
                                      currentPositionListenable.value?.accuracy,
                                ),
                          ),
                        );
                      },
                    );
                  },
                ),
                ValueListenableBuilder<List<SosAlertModel>>(
                  valueListenable: nearbySosAlertsListenable,
                  builder: (context, alerts, _) {
                    if (alerts.isEmpty) return const SizedBox.shrink();
                    final target =
                        alerts.firstWhereOrNull((s) => s.amResponding) ??
                        alerts.first;
                    return ValueListenableBuilder<OffTrailRerouteResult?>(
                      valueListenable: rescueRouteListenable,
                      builder: (context, rescueRoute, _) {
                        return ValueListenableBuilder<LocationMarkerPosition?>(
                          valueListenable: currentPositionListenable,
                          builder: (context, markerPos, _) {
                            double? directDist;
                            if (markerPos != null) {
                              directDist =
                                  ml.SphericalGreatCircle(
                                    ml.Geographic(
                                      lat: markerPos.latitude,
                                      lon: markerPos.longitude,
                                    ),
                                  ).distanceTo(
                                    ml.Geographic(
                                      lat: target.lat,
                                      lon: target.lon,
                                    ),
                                  );
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: NearbySosResponderBanner(
                                sos: target,
                                directDistanceMeters: directDist,
                                rescueRoute: target.amResponding
                                    ? rescueRoute
                                    : null,
                                userHeadingDeg:
                                    markerPos?.heading ?? fallbackHeading(),
                                isOnline: isOnline,
                                isSubmitting: isBusy,
                                isRo: isRo,
                                serverClockOffset: ref
                                    .read(trailLiveServiceProvider)
                                    ?.serverClockOffset,
                                onRespondComing: () => onRespondComing(target),
                                onCancelRespond: () => onCancelRespond(target),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Nearby Waze trail report vote prompt floating above the bottom sheet.
class NavNearbyWazePromptOverlay extends ConsumerWidget {
  const NavNearbyWazePromptOverlay({
    super.key,
    required this.nearbyPromptReportListenable,
    required this.liveActionBusyListenable,
    required this.isRo,
    required this.onVote,
    required this.onClose,
  });

  final ValueListenable<({TrailReportModel report, double? distanceM})?>
  nearbyPromptReportListenable;
  final ValueListenable<bool> liveActionBusyListenable;
  final bool isRo;
  final void Function(TrailReportModel report, TrailReportVoteType vote) onVote;
  final ValueChanged<TrailReportModel> onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<
      ({TrailReportModel report, double? distanceM})?
    >(
      valueListenable: nearbyPromptReportListenable,
      builder: (context, entry, _) {
        if (entry == null) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: liveActionBusyListenable,
          builder: (context, isBusy, _) {
            String? serverBaseUrl;
            try {
              final base = ref.read(apiProvider).options.baseUrl;
              if (base.isNotEmpty) serverBaseUrl = base;
            } catch (_) {}
            return Padding(
              padding: const EdgeInsets.only(top: 6, right: 64),
              child: WazeNearbyPrompt(
                report: entry.report,
                distanceMeters: entry.distanceM,
                isSubmitting: isBusy,
                isRo: isRo,
                serverBaseUrl: serverBaseUrl,
                onVote: (vote) => onVote(entry.report, vote),
                onClose: () => onClose(entry.report),
              ),
            );
          },
        );
      },
    );
  }
}

class _AlwaysFalse implements ValueListenable<bool> {
  const _AlwaysFalse();
  @override
  bool get value => false;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
