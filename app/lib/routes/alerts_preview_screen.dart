import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../components/alerts/h01_alert_ahead_card.dart';
import '../components/alerts/h02_report_sheet_card.dart';
import '../components/alerts/h03_map_alert_card.dart';
import '../components/alerts/h04_now_on_trail_card.dart';
import '../components/alerts/h05_ridge_wind_card.dart';
import '../i18n/app_localizations.dart';
import '../theme/hiiko_tokens.dart';

/// Internal debug-only preview page for alert cards H01–H05.
class AlertsPreviewScreen extends StatefulWidget {
  const AlertsPreviewScreen({super.key});

  @override
  State<AlertsPreviewScreen> createState() => _AlertsPreviewScreenState();
}

class _AlertsPreviewScreenState extends State<AlertsPreviewScreen> {
  bool _h01Voted = false;
  String? _h02Selected = 'bear';
  bool _h03Bookmarked = false;
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;

    final h02Options = [
      H02ReportOption(
        id: 'bear',
        label: 'Urs',
        ttlLabel: '3 h',
        icon: Icons.pets,
        isHazard: true,
      ),
      H02ReportOption(
        id: 'dogs',
        label: 'Câini de stână',
        ttlLabel: '3 h',
        icon: Icons.warning_amber_rounded,
        isHazard: true,
      ),
      H02ReportOption(
        id: 'ice',
        label: 'Gheață / noroi',
        ttlLabel: '12 h',
        icon: Icons.ac_unit,
        isHazard: true,
      ),
      H02ReportOption(
        id: 'tree',
        label: 'Copac căzut',
        ttlLabel: '24 h',
        icon: Icons.forest,
        isHazard: true,
      ),
      H02ReportOption(
        id: 'snow',
        label: 'Zăpadă',
        ttlLabel: '24 h',
        icon: Icons.cloudy_snowing,
        isHazard: true,
      ),
      H02ReportOption(
        id: 'wildlife',
        label: 'Animale',
        ttlLabel: '3 h',
        icon: Icons.visibility_outlined,
        isHazard: false,
      ),
      H02ReportOption(
        id: 'spring',
        label: 'Izvor',
        ttlLabel: l10n.alert_ttl_stays,
        icon: Icons.water_drop_outlined,
        isHazard: false,
      ),
      H02ReportOption(
        id: 'view',
        label: 'Priveliște',
        ttlLabel: l10n.alert_ttl_stays,
        icon: Icons.landscape_outlined,
        isHazard: false,
      ),
      H02ReportOption(
        id: 'shelter',
        label: 'Adăpost',
        ttlLabel: l10n.alert_ttl_stays,
        icon: Icons.cabin_outlined,
        isHazard: false,
      ),
    ];

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(l10n.alert_preview_title),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          H01AlertAheadCard(
            title: 'Urs în față',
            meta: 'la 400 m · acum 25 min · confirmat de 3 drumeți',
            note: 'A traversat poteca spre pădure, nu părea agresiv.',
            advice: 'Nu fugi. Retrage-te încet și fă zgomot ca să te audă.',
            voted: _h01Voted,
            onStillThere: () => setState(() => _h01Voted = true),
            onGone: () => setState(() => _h01Voted = true),
          ),
          const SizedBox(height: 20),
          H02ReportSheetCard(
            options: h02Options,
            selectedId: _h02Selected,
            noteController: _noteController,
            onSelect: (id) => setState(() => _h02Selected = id),
            onSubmit: () {},
          ),
          const SizedBox(height: 20),
          const Align(
            alignment: Alignment.centerLeft,
            child: H03MapAlertMarkerPill(label: 'Gheață'),
          ),
          const SizedBox(height: 10),
          H03MapAlertCard(
            title: 'Bușteni – Vf. Omu pe Valea Cerbului',
            meta: '★ 4,8 · Greu · 12,4 km · 6 h 10',
            alertCount: 2,
            hikersCount: 12,
            bookmarked: _h03Bookmarked,
            onBookmarkTap: () =>
                setState(() => _h03Bookmarked = !_h03Bookmarked),
          ),
          const SizedBox(height: 20),
          H04NowOnTrailCard(
            hikersCount: 12,
            hourlyCounts: const [2, 4, 7, 11, 14, 12, 9, 8, 10, 13, 15, 11, 6],
            currentHourIndex: 5,
            onReportTap: () {},
          ),
          const SizedBox(height: 20),
          const Align(
            alignment: Alignment.centerLeft,
            child: H05FreezingTrailChip(),
          ),
          const SizedBox(height: 10),
          H05RidgeWindCard(
            gustKmh: 65,
            peakHour: 14,
            minutesToRidge: 40,
            onAvoidRidge: () {},
            onUnderstood: () {},
          ),
        ],
      ),
    );
  }
}
