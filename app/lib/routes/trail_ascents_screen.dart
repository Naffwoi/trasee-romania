import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/trail/page/trail_ascents_section.dart';
import 'package:hiiko/components/trail/summit_log_list.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';

class TrailAscentsScreen extends StatelessWidget {
  final Trail trail;

  const TrailAscentsScreen({super.key, required this.trail});

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: HiikoPageHeader(titleText: l10n.ascents_title),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AscentLeaderboardView(
              trail: trail,
              maxRows: null,
              showSeeAllLink: false,
              showHeader: false,
            ),
            const SizedBox(height: 24),
            Text(
              l10n.summit_book,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            SummitLogList(trail: trail),
          ],
        ),
      ),
    );
  }
}
