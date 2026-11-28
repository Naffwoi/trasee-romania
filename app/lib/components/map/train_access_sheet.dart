import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/actions/open_external_directions.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/colors.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart' show formatDistance;

typedef TrainUrlLauncher = Future<bool> Function(Uri uri, {LaunchMode mode});
typedef TrainDirectionsLauncher =
    Future<void> Function(BuildContext context, double lat, double lon);

const _diacriticMap = <String, String>{
  'ă': 'a',
  'Ă': 'A',
  'â': 'a',
  'Â': 'A',
  'î': 'i',
  'Î': 'I',
  'ș': 's',
  'Ș': 'S',
  'ş': 's',
  'Ş': 'S',
  'ț': 't',
  'Ț': 'T',
  'ţ': 't',
  'Ţ': 'T',
  'á': 'a',
  'Á': 'A',
  'à': 'a',
  'À': 'A',
  'ä': 'a',
  'Ä': 'A',
  'é': 'e',
  'É': 'E',
  'è': 'e',
  'È': 'E',
  'ë': 'e',
  'Ë': 'E',
  'ê': 'e',
  'Ê': 'E',
  'í': 'i',
  'Í': 'I',
  'ì': 'i',
  'Ì': 'I',
  'ï': 'i',
  'Ï': 'I',
  'ó': 'o',
  'Ó': 'O',
  'ò': 'o',
  'Ò': 'O',
  'ö': 'o',
  'Ö': 'O',
  'ô': 'o',
  'Ô': 'O',
  'ú': 'u',
  'Ú': 'U',
  'ù': 'u',
  'Ù': 'U',
  'ü': 'u',
  'Ü': 'U',
  'û': 'u',
  'Û': 'U',
};

/// Builds the CFR Infofer station timetable URL, stripping diacritics and
/// replacing whitespace runs with `-`.
Uri buildTrainTimetableUrl(String station) {
  final buffer = StringBuffer();
  for (final char in station.trim().split('')) {
    buffer.write(_diacriticMap[char] ?? char);
  }
  final slug = buffer.toString().replaceAll(RegExp(r'\s+'), '-');
  return Uri.parse(
    'https://mersultrenurilor.infofer.ro/ro-RO/Statie/${Uri.encodeComponent(slug)}',
  );
}

/// Formats walking distance from a train station (e.g. `900 m` or `1,2 km`).
String formatTrainWalkDistance(double distanceM, String locale) =>
    formatDistance(distanceM, locale: locale);

Future<void> showTrainAccessSheet(
  BuildContext context, {
  required String station,
  required double distanceM,
  required double stationLat,
  required double stationLon,
  TrainUrlLauncher? urlLauncher,
  TrainDirectionsLauncher? directionsLauncher,
}) {
  final launchExternal = urlLauncher ?? launchUrl;
  final launchDirections = directionsLauncher ?? openExternalDirections;
  final parentContext = context;

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final l10n = AppLocalizations.of(sheetContext)!;
      final locale = Localizations.localeOf(sheetContext).toString();
      final isDark = theme.brightness == Brightness.dark;
      final distanceLabel = formatTrainWalkDistance(distanceM, locale);

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isDark
                          ? HiikoTokens.darkSurfaceElevated
                          : HiikoTokens.mint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.train_outlined,
                      color: isDark
                          ? HiikoTokens.darkPrimary
                          : HiikoTokens.forest,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.train_sheet_title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.train_sheet_body(station, distanceLabel),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.72,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('train-go-station-btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: isDark
                            ? theme.colorScheme.primary
                            : AppColors.primaryLight,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        launchDirections(parentContext, stationLat, stationLon);
                      },
                      child: Text(
                        l10n.train_go_station,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('train-see-trains-btn'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        launchExternal(
                          buildTrainTimetableUrl(station),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      child: Text(
                        l10n.train_see_trains,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
