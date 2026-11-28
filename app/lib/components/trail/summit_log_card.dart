import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/trail/comment_card.dart'
    show VerifiedBadgePill, formatActorDisplayHeader;
import 'package:hiiko/components/trail/photo_collage.dart';
import 'package:hiiko/components/trail/stat_chip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';

class SummitLogCard extends ConsumerWidget {
  final SummitLog summitLog;

  const SummitLogCard({super.key, required this.summitLog});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = ref.watch(unitProvider);
    final author = summitLog.expand?.author;

    final bool hasStats =
        (summitLog.distance != null && summitLog.distance! > 0) ||
        (summitLog.duration != null && summitLog.duration! > 0) ||
        (summitLog.elevationGain != null && summitLog.elevationGain! > 0) ||
        (summitLog.elevationLoss != null && summitLog.elevationLoss! > 0);

    DateTime? parsedDate;
    try {
      parsedDate = DateTime.parse(summitLog.date);
    } catch (_) {}

    final String locale = Localizations.localeOf(context).toString();
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final isVerified = summitLog.gpsVerified || summitLog.ascentVerified;

    final allPhotos = summitLog.photos
        .map(
          (p) => PhotoSource.network(summitLog.getFileUrl(kDefaultServerUrl, p)),
        )
        .toList();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      child: Material(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.grey.withValues(alpha: 0.2),
              width: 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PhotoGalleryScreen(
                              photos: allPhotos,
                              initialIndex: 0,
                              title: '',
                            ),
                          ),
                        );
                      },
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 80,
                          height: 80,
                          child: HiikoPhoto.network(
                            summitLog.photos.isNotEmpty
                                ? summitLog.getFileUrl(
                                        kDefaultServerUrl,
                                        summitLog.photos.first,
                                      ) ??
                                      ''
                                : '',
                            errorBuilder: _buildPlaceholder,
                          ),
                        ),
                      ),
                    ),
                    if (summitLog.photos.length > 1)
                      Positioned(
                        bottom: 4,
                        right: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const FaIcon(
                                FontAwesomeIcons.images,
                                size: 9,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${summitLog.photos.length}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              parsedDate != null
                                  ? dateFormatYMMMMd(locale).format(parsedDate)
                                  : summitLog.date,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (summitLog.gpx?.isNotEmpty == true)
                            FaIcon(
                              FontAwesomeIcons.route,
                              size: 13,
                              color: Colors.grey[500],
                            ),
                        ],
                      ),

                      const SizedBox(height: 3),
                      if (author != null) ...[
                        Row(
                          children: [
                            Text(
                              AppLocalizations.of(context)?.by ?? 'by',
                              style: TextStyle(
                                color: Colors.grey[500],
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 4),
                            ActorAvatar.fromActor(actor: author, radius: 9),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                formatActorDisplayHeader(author),
                                style: TextStyle(
                                  color: Colors.grey[500],
                                  fontSize: 11,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],

                      if (summitLog.text.isNotEmpty) ...[
                        Html(data: summitLog.text),
                        const SizedBox(height: 6),
                      ],

                      if (isVerified) ...[
                        VerifiedBadgePill(
                          key: const ValueKey('summit-log-verified-badge'),
                          label: l10n.verifiedCompletionBadge,
                        ),
                        const SizedBox(height: 6),
                      ],

                      if (hasStats)
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (summitLog.distance != null &&
                                summitLog.distance! > 0)
                              StatChip(
                                icon: FontAwesomeIcons.ruler,
                                label: formatDistance(
                                  summitLog.distance!,
                                  unit: unit,
                                ),
                              ),
                            if (summitLog.duration != null &&
                                summitLog.duration! > 0)
                              StatChip(
                                icon: FontAwesomeIcons.clock,
                                label: formatDurationSeconds(summitLog.duration),
                              ),
                            if (summitLog.elevationGain != null &&
                                summitLog.elevationGain! > 0)
                              StatChip(
                                icon: FontAwesomeIcons.arrowTrendUp,
                                label: formatElevation(
                                  summitLog.elevationGain!,
                                  unit: unit,
                                ),
                              ),
                            if (summitLog.elevationLoss != null &&
                                summitLog.elevationLoss! > 0)
                              StatChip(
                                icon: FontAwesomeIcons.arrowTrendDown,
                                label: formatElevation(
                                  summitLog.elevationLoss!,
                                  unit: unit,
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    return SvgPicture.asset(
      "assets/svgs/empty_state_trail_${Theme.of(context).brightness.name}.svg",
      semanticsLabel: 'hiiko',
      height: 80,
    );
  }
}
