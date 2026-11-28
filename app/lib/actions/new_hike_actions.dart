import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/actions/import_trail_file.dart';
import 'package:hiiko/actions/request_background_location.dart';
import 'package:hiiko/components/route_planner/travel_profile_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/tracelet_position_source.dart';

/// Requests location permission (mirroring `launch_navigation.dart`'s
/// `launchNavigation` gate — `NavigationScreen` does not self-request it),
/// then waits for a real GPS fix before pushing the trail-less
/// GPS-recording session.
Future<void> startRecording(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<bool>? onLoadingChanged,
}) async {
  final l10n = AppLocalizations.of(context);
  if (l10n == null) return;

  final bucket = await showTravelProfileSheet(context);
  if (!context.mounted || bucket == null) return;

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
    if (!context.mounted) return;
    showError(l10n.location_services_disabled);
    return;
  }
  if (!context.mounted) return;

  var permission = await Geolocator.checkPermission();
  if (!context.mounted) return;
  if (permission == LocationPermission.deniedForever) {
    showError(l10n.location_permission_permanently_denied);
    return;
  }
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
    if (!context.mounted) return;
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      showError(l10n.location_permission_denied);
      return;
    }
  }

  // Background location keeps tracking alive when the app is cleared from
  // recents — tracelet stops on task removal without it. Shows Play's
  // required disclosure before the system prompt on Android; recording
  // proceeds either way if declined.
  permission = await requestBackgroundLocation(context, ref, permission);
  if (!context.mounted) return;

  onLoadingChanged?.call(true);
  try {
    unawaited(ref.read(onlineStatusProvider.notifier).refresh());
    final pos = await ref
        .read(foregroundPositionStreamProvider.notifier)
        .currentFix(timeout: const Duration(seconds: 20));
    if (!context.mounted) return;
    if (pos == null) {
      showError(l10n.location_unavailable);
      return;
    }
    context.push(
      '/record',
      extra: {
        'lat': pos.latitude,
        'lon': pos.longitude,
        'position': seedPositionFrom(pos),
        'costing': bucket.costing,
      },
    );
  } finally {
    onLoadingChanged?.call(false);
  }
}

/// Prompts for a travel profile, resolves the initial map center, and pushes
/// the route planner.
Future<void> openPlanner(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<bool>? onLoadingChanged,
}) async {
  final bucket = await showTravelProfileSheet(context);
  if (!context.mounted || bucket == null) return;

  onLoadingChanged?.call(true);
  try {
    final center = await _resolveInitialCenter(ref);
    if (!context.mounted) return;
    context.push(
      '/route-planner',
      extra: {
        'travelProfile': bucket.costing,
        'costingOptions': bucket.costingOptions,
        'lat': center.lat,
        'lon': center.lon,
      },
    );
  } finally {
    onLoadingChanged?.call(false);
  }
}

/// Opens the system file picker for supported trail formats and runs
/// [importTrailFile] on the selected file.
Future<void> pickAndImportTrailFile(
  BuildContext context,
  WidgetRef ref, {
  ValueChanged<bool>? onLoadingChanged,
}) async {
  final l10n = AppLocalizations.of(context);
  if (l10n == null) return;

  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: trailImportExtensions,
  );
  if (!context.mounted) return;
  final picked = result?.files.single;
  final path = picked?.path;
  if (picked == null || path == null) return;

  onLoadingChanged?.call(true);
  try {
    await importTrailFile(
      ref: ref,
      path: path,
      name: picked.name,
      navContext: context,
      l10n: l10n,
    );
  } finally {
    onLoadingChanged?.call(false);
  }
}

Future<Geographic> _resolveInitialCenter(WidgetRef ref) async {
  final settings = ref.read(settingsProvider);
  final fallback = _fallbackCenter(settings);

  if (settings?.behavior?.allowAutoGeolocate != true) return fallback;

  final pos = await ref
      .read(foregroundPositionStreamProvider.notifier)
      .currentFix(timeout: const Duration(seconds: 4));
  if (pos == null) return fallback;
  return Geographic(lat: pos.latitude, lon: pos.longitude);
}

Geographic _fallbackCenter(Settings? settings) {
  final loc = settings?.location;
  if (loc != null) return Geographic(lat: loc.lat, lon: loc.lon);

  return const Geographic(lat: 45.9, lon: 25.0);
}
