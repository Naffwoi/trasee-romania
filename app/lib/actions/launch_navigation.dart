import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/actions/request_background_location.dart';
import 'package:hiiko/components/navigation/trail_start_photo_prompt_sheet.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show extractNavTrackPoints;
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';
import 'package:hiiko/util/route/valhalla.dart';

/// Reads the cached [NavigateResponse] for [trailId] from ObjectBox, or null
/// if not found/decodable. Also used by `main.dart`'s launch-time resume flow.
///
/// Scoped to the signed-in account: trail rows are shared across accounts and
/// survive a logout (see `TrailEntity.savedByUserIds`), so an unfiltered read
/// would let one account navigate a trail only another account had downloaded.
NavigateResponse? readCachedNav(Store store, String trailId) {
  final userId = currentAccountId(store);
  if (userId == null) return null;

  final box = store.box<TrailEntity>();
  final query = box
      .query(
        TrailEntity_.id.equals(trailId) &
            TrailEntity_.savedByUserIds.containsElement(userId),
      )
      .build();
  final entity = query.findFirst();
  query.close();

  if (entity == null) return null;
  final json = entity.navCacheJson;
  if (json == null) return null;

  try {
    return NavigateResponse.fromJson(jsonDecode(json) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Reads the route a `nav` session carried on its own row, or null when the
/// row predates [ActiveNavigationEntity.navResponseJson] or its JSON is
/// unusable.
///
/// Preferred over [readCachedNav] on resume: this copy exists for any trail
/// that was navigated, where the trail cache exists only for one the account
/// downloaded.
NavigateResponse? readSessionNav(ActiveNavigationEntity row) {
  final json = row.navResponseJson;
  if (json == null || json.isEmpty) return null;
  try {
    return NavigateResponse.fromJson(jsonDecode(json) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

/// Silently re-caches [response] for [trailId] in ObjectBox. Swallows all
/// errors — a re-cache failure must never surface to the user. No-ops if
/// the trail isn't downloaded.
Future<void> _recacheNav(
  Store store,
  String trailId,
  NavigateResponse response,
) async {
  try {
    final box = store.box<TrailEntity>();
    final query = box.query(TrailEntity_.id.equals(trailId)).build();
    final entity = query.findFirst();
    query.close();

    if (entity == null) return;

    entity.navCacheJson = jsonEncode(response.toJson());
    store.runInTransaction(TxMode.write, () {
      box.put(entity);
    });
  } catch (_) {
    // Cache write is best-effort.
  }
}

/// Shows the approximate-location dialog when the phone only shares a coarse
/// position. "Enable precise location" asks iOS for temporary full accuracy
/// (purpose key `NavigationPreciseLocation` in Info.plist) or opens the app
/// settings on Android; "Continue anyway" and dismissing both carry on, so the
/// warning never blocks a hike. Platforms that cannot report accuracy skip it.
Future<void> _warnIfApproximateLocation(BuildContext context) async {
  LocationAccuracyStatus accuracy;
  try {
    accuracy = await Geolocator.getLocationAccuracy();
  } catch (_) {
    return;
  }
  if (accuracy != LocationAccuracyStatus.reduced || !context.mounted) return;

  final l10n = AppLocalizations.of(context)!;
  final enable = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.approx_location_title),
      content: Text(l10n.approx_location_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.approx_location_continue),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.approx_location_enable),
        ),
      ],
    ),
  );
  if (enable != true) return;

  try {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Geolocator.requestTemporaryFullAccuracy(
        purposeKey: 'NavigationPreciseLocation',
      );
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      await Geolocator.openAppSettings();
    }
  } catch (_) {
    // Best-effort: navigation still starts with whatever accuracy we have.
  }
}

/// Launches turn-by-turn navigation for [trail]. Requests a route from
/// Valhalla; on network failure falls back to a cached [NavigateResponse]
/// from ObjectBox if one exists, otherwise shows an error toast. Does not
/// manage loading spinners — that's the caller's responsibility.
Future<void> launchNavigation({
  required BuildContext context,
  required WidgetRef ref,
  required Trail trail,
}) async {
  final l10n = AppLocalizations.of(context)!;

  void showError(String text) => ref
      .read(toastProvider.notifier)
      .add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.triangleExclamation,
          text: text,
        ),
      );

  if (!await Geolocator.isLocationServiceEnabled()) {
    showError(l10n.location_services_disabled);
    return;
  }

  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.deniedForever) {
    showError(l10n.location_permission_permanently_denied);
    return;
  }
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      showError(l10n.location_permission_denied);
      return;
    }
  }
  // Background location is what keeps tracking alive when the app is cleared
  // from recents — tracelet stops on task removal without it. Shows Play's
  // required disclosure before the system prompt on Android; navigation
  // proceeds either way if declined.
  if (context.mounted) {
    permission = await requestBackgroundLocation(context, ref, permission);
  }

  // Navigation guides by exact position: an "approximate" grant (iOS reduced
  // accuracy) can be kilometres off. Offer the upgrade, but never block.
  if (context.mounted) {
    await _warnIfApproximateLocation(context);
  }

  Position? seedFix;
  try {
    seedFix = await Geolocator.getLastKnownPosition();
  } catch (_) {
    seedFix = null;
  }
  if (seedFix == null) {
    final pos = await ref
        .read(foregroundPositionStreamProvider.notifier)
        .currentFix(timeout: const Duration(seconds: 3));
    seedFix = pos == null ? null : seedPositionFrom(pos);
  }

  final gpx = trail.expand?.gpx;
  if (gpx == null) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.triangleExclamation,
            text: l10n.couldnt_start_navigation,
          ),
        );
    return;
  }

  final points = gpx.allPoints;
  if (points.length < 2) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.triangleExclamation,
            text: l10n.couldnt_start_navigation,
          ),
        );
    return;
  }

  // MPL-6: Optional non-blocking prompt at the trailhead (<= 80 m) to capture
  // a trail start photo. Safe in headless/unit tests where auth or camera
  // services are not wired.
  if (context.mounted) {
    try {
      await maybePromptForTrailStartPhoto(
        context: context,
        ref: ref,
        trail: trail,
        seedFix: seedFix,
      );
    } catch (_) {
      // Never block or fail navigation startup on prompt errors.
    }
  }
  if (!context.mounted) return;

  // Shared with downloadTrail so cache and live costing match.
  final costing = costingForTrail(
    trail,
    subcategories: ref.read(subcategoryProvider),
  );

  // Shared with downloadTrail so cached and online shapes are byte-identical.
  final shape = buildNavShape(points);

  NavigateResponse? fallbackNav() {
    try {
      final store = ref.read(objectBoxProvider);
      final cached = readCachedNav(store, trail.id);
      if (cached != null &&
          cached.maneuvers.isNotEmpty &&
          cached.shape.isNotEmpty) {
        return cached;
      }
    } catch (_) {
      // ObjectBox store unavailable (e.g. headless test); synthesize from GPX.
    }
    final synthesized = TrailManeuverSynthesizer.fromGpx(
      gpx,
      waypoints: trail.expand?.waypointsViaTrail,
      localeCode: l10n.localeName,
    );
    if (synthesized.maneuvers.isNotEmpty && synthesized.shape.isNotEmpty) {
      return synthesized;
    }
    return null;
  }

  void launchWith(NavigateResponse navResponse) {
    if (!context.mounted) return;
    // extra: (response, resumeSeed, seedFix) — null resumeSeed for a fresh
    // launch.
    context.push(
      '/trail/${trail.id}/navigate',
      extra: (navResponse, null, seedFix),
    );
    if (trail.id.isNotEmpty) {
      final alreadyDownloaded = ref
          .read(trailLibraryProvider)
          .any((t) => t.id == trail.id);
      if (!alreadyDownloaded) {
        unawaited(
          ref
              .read(downloadingTrailIdsProvider.notifier)
              .download(trail, silent: true),
        );
      }
    }
  }

  try {
    final api = ref.read(apiProvider);
    final res = await api.post(
      '/valhalla/navigate',
      data: {'shape': shape, 'costing': costing},
    );

    final response = NavigateResponse.fromJson(
      res.data as Map<String, dynamic>,
    );

    if (response.maneuvers.isEmpty || response.shape.isEmpty) {
      if (!context.mounted) return;
      final fallback = fallbackNav();
      if (fallback != null) {
        launchWith(fallback);
        return;
      }
      showError(l10n.couldnt_start_navigation);
      return;
    }

    if (!context.mounted) return;
    launchWith(response);

    try {
      final store = ref.read(objectBoxProvider);
      unawaited(_recacheNav(store, trail.id, response));
    } catch (_) {
      // Best-effort cache write.
    }
  } on DioException catch (_) {
    if (!context.mounted) return;
    final fallback = fallbackNav();
    if (fallback != null) {
      launchWith(fallback);
      return;
    }
    showError(l10n.couldnt_start_navigation);
  } catch (_) {
    if (!context.mounted) return;
    final fallback = fallbackNav();
    if (fallback != null) {
      launchWith(fallback);
      return;
    }
    showError(l10n.couldnt_start_navigation);
  }
}

/// What the main button of a trail page does while the app runs.
enum TrailPageNavAction { start, returnToHike, switchTrail }

TrailPageNavAction trailPageNavAction({
  required NavHostState hostState,
  required ActiveNavSession? session,
  required String trailId,
}) {
  if (hostState == NavHostState.none || session == null) {
    return TrailPageNavAction.start;
  }
  // A free recording has no trail to switch from; an unsynced trail has no
  // id the navigation stack can key on: both just go back to the hike.
  if (session.isRecordingOnly || trailId.isEmpty || session.trailId == trailId) {
    return TrailPageNavAction.returnToHike;
  }
  return TrailPageNavAction.switchTrail;
}

/// G6.4 „Schimbă pe traseul ăsta”: confirm, then continue the running hike
/// on [trail]. Failures are explained by the navigation screen's toasts.
Future<void> switchActiveNavigationToTrail({
  required BuildContext context,
  required WidgetRef ref,
  required Trail trail,
}) async {
  final l10n = AppLocalizations.of(context)!;

  void showError(String text) => ref
      .read(toastProvider.notifier)
      .add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.triangleExclamation,
          text: text,
        ),
      );

  final gpx = trail.expand?.gpx;
  if (gpx == null || trail.id.isEmpty) {
    showError(l10n.trail_switch_failed);
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.trail_switch_confirm_title),
      content: Text(l10n.trail_switch_confirm_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.trail_switch_confirm_no),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.trail_switch_confirm_yes),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final points = extractNavTrackPoints(gpx);
  if (points.length < 2) {
    showError(l10n.trail_switch_failed);
    return;
  }

  final ok = await ref
      .read(activeNavigationHostProvider.notifier)
      .switchTrail(trailId: trail.id, trailName: trail.name, trailPoints: points);
  if (!ok) return;

  // Same as launchWith: keep the new trail available offline.
  final alreadyDownloaded = ref
      .read(trailLibraryProvider)
      .any((t) => t.id == trail.id);
  if (!alreadyDownloaded) {
    unawaited(
      ref
          .read(downloadingTrailIdsProvider.notifier)
          .download(trail, silent: true),
    );
  }
}
