import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/trail/map_app_sheet.dart';
import 'package:hiiko/util/route/map_app.dart';

typedef ExternalDirectionsUrlLauncher =
    Future<bool> Function(Uri uri, {LaunchMode mode});

/// Opens an external maps application for directions to ([lat], [lon]).
///
/// On iOS, detects installed map apps and shows a chooser sheet when more than
/// one is available. On Android, launches a `geo:` intent so the system shows
/// its own chooser. Falls back to OpenStreetMap directions in a browser.
Future<void> openExternalDirections(
  BuildContext context,
  double lat,
  double lon, {
  bool? isIOS,
  Future<List<MapApp>> Function()? installedApps,
  Future<MapApp?> Function(BuildContext, List<MapApp>)? selectMapApp,
  Future<bool> Function(Uri)? canLaunch,
  ExternalDirectionsUrlLauncher? launch,
}) async {
  final onIOS = isIOS ?? Platform.isIOS;
  final canLaunchFn = canLaunch ?? canLaunchUrl;
  final launchFn = launch ?? launchUrl;

  if (onIOS) {
    // iOS has no system app chooser, so detect the installed map apps and
    // let the user pick. A lone result (normally just Apple Maps) skips the
    // sheet.
    final apps = await (installedApps ?? installedMapApps)();
    if (!context.mounted) return;

    final app = apps.length == 1
        ? apps.first
        : apps.isEmpty
        ? null
        : await (selectMapApp ?? showMapAppSheet)(context, apps);
    if (app == null) return;

    if (await launchFn(Uri.parse(app.directionsUrl(lat, lon)))) return;
  } else {
    // Android: a single geo: intent lets the system show its own chooser.
    final geoUrl = Uri.parse('geo:$lat,$lon?q=$lat,$lon');
    if (await canLaunchFn(geoUrl) && await launchFn(geoUrl)) return;
  }

  await launchFn(
    Uri.parse('https://www.openstreetmap.org/directions?to=$lat,$lon'),
    mode: LaunchMode.externalApplication,
  );
}
