import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Opens [TrailViewViewerSheet] as a modal bottom sheet.
Future<void> showTrailViewViewerSheet(
  BuildContext context, {
  required List<TrailViewPhoto> photos,
  String? initialPhotoId,
  TrailSeasonFilter initialSeason = TrailSeasonFilter.all,
  FutureOr<void> Function(TrailViewPhoto photo)? onUpvote,
  FutureOr<void> Function(TrailViewPhoto photo, TrailViewReportReason reason)?
  onReport,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => FractionallySizedBox(
      heightFactor: 0.78,
      child: TrailViewViewerSheet(
        photos: photos,
        initialPhotoId: initialPhotoId,
        initialSeason: initialSeason,
        onUpvote: onUpvote,
        onReport: onReport,
        onClose: () => Navigator.of(ctx).pop(),
      ),
    ),
  );
}

/// Interactive seasonal Trail View photo carousel sheet (`J3-2`).
class TrailViewViewerSheet extends StatefulWidget {
  const TrailViewViewerSheet({
    super.key,
    required this.photos,
    this.initialPhotoId,
    this.initialSeason = TrailSeasonFilter.all,
    this.onUpvote,
    this.onReport,
    this.onClose,
  });

  final List<TrailViewPhoto> photos;
  final String? initialPhotoId;
  final TrailSeasonFilter initialSeason;
  final FutureOr<void> Function(TrailViewPhoto photo)? onUpvote;
  final FutureOr<void> Function(
    TrailViewPhoto photo,
    TrailViewReportReason reason,
  )?
  onReport;
  final VoidCallback? onClose;

  @override
  State<TrailViewViewerSheet> createState() => _TrailViewViewerSheetState();
}

class _TrailViewViewerSheetState extends State<TrailViewViewerSheet> {
  late TrailSeasonFilter _selectedSeason;
  late PageController _pageController;
  int _currentIndex = 0;
  final Set<String> _upvotedIds = <String>{};
  final Set<String> _inFlightUpvoteIds = <String>{};

  @override
  void initState() {
    super.initState();
    _selectedSeason = widget.initialSeason;
    final filtered = _filteredPhotos();
    var initialIdx = 0;
    if (widget.initialPhotoId != null) {
      final matched = filtered.indexWhere((p) => p.id == widget.initialPhotoId);
      if (matched >= 0) initialIdx = matched;
    }
    _currentIndex = initialIdx;
    _pageController = PageController(initialPage: initialIdx);
  }

  @override
  void didUpdateWidget(covariant TrailViewViewerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final filtered = _filteredPhotos();
    if (_currentIndex >= filtered.length) {
      _currentIndex = filtered.isEmpty ? 0 : filtered.length - 1;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<TrailViewPhoto> _filteredPhotos() {
    return widget.photos
        .where((p) => _selectedSeason.matchesMonth(p.capturedMonth))
        .toList(growable: false);
  }

  void _selectSeason(TrailSeasonFilter season) {
    if (_selectedSeason == season) return;
    setState(() {
      _selectedSeason = season;
      _currentIndex = 0;
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
  }

  Future<void> _handleUpvote(TrailViewPhoto photo) async {
    if (_upvotedIds.contains(photo.id) ||
        _inFlightUpvoteIds.contains(photo.id)) {
      return;
    }
    _inFlightUpvoteIds.add(photo.id);
    setState(() => _upvotedIds.add(photo.id));
    try {
      await widget.onUpvote?.call(photo);
    } catch (_) {
      if (mounted) {
        setState(() => _upvotedIds.remove(photo.id));
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.something_went_wrong)),
        );
      }
    } finally {
      _inFlightUpvoteIds.remove(photo.id);
    }
  }

  Future<void> _openReportDialog(
    BuildContext context,
    TrailViewPhoto photo,
    AppLocalizations l10n,
  ) async {
    final reason = await showDialog<TrailViewReportReason>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(l10n.trailViewReportTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('trail-view-report-outdated'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history_outlined),
              title: Text(l10n.trailViewReportOutdated),
              onTap: () =>
                  Navigator.of(dialogCtx).pop(TrailViewReportReason.outdated),
            ),
            ListTile(
              key: const ValueKey('trail-view-report-wrong-position'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.wrong_location_outlined),
              title: Text(l10n.trailViewReportWrongPosition),
              onTap: () => Navigator.of(
                dialogCtx,
              ).pop(TrailViewReportReason.wrongPosition),
            ),
            ListTile(
              key: const ValueKey('trail-view-report-access-blocked'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.block_outlined),
              title: Text(l10n.trailViewReportAccessBlocked),
              onTap: () => Navigator.of(
                dialogCtx,
              ).pop(TrailViewReportReason.accessBlocked),
            ),
          ],
        ),
      ),
    );
    if (reason != null) {
      await widget.onReport?.call(photo, reason);
    }
  }

  String _seasonLabel(AppLocalizations l10n, TrailSeasonFilter season) {
    return switch (season) {
      TrailSeasonFilter.all => l10n.trailViewFilterSeasonAll,
      TrailSeasonFilter.spring => l10n.trailViewFilterSpring,
      TrailSeasonFilter.summer => l10n.trailViewFilterSummer,
      TrailSeasonFilter.autumn => l10n.trailViewFilterAutumn,
      TrailSeasonFilter.winter => l10n.trailViewFilterWinter,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final localeStr = Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';
    final filtered = _filteredPhotos();
    final activeIndex = filtered.isEmpty
        ? 0
        : _currentIndex.clamp(0, filtered.length - 1);
    final activePhoto = filtered.isEmpty ? null : filtered[activeIndex];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: tokens.hairlineBorder,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  size: 18,
                  color: tokens.statusSafe,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.trailViewTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                if (filtered.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '${activeIndex + 1} / ${filtered.length}',
                      style: tabularMetricStyle(
                        theme.textTheme.labelMedium!.copyWith(
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                if (widget.onClose != null)
                  IconButton(
                    key: const ValueKey('trail-view-close-btn'),
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final season in TrailSeasonFilter.values) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        key: ValueKey('trail-view-filter-${season.wireValue}'),
                        label: Text(_seasonLabel(l10n, season)),
                        selected: _selectedSeason == season,
                        selectedColor: tokens.statusSafe.withValues(
                          alpha: 0.16,
                        ),
                        checkmarkColor: tokens.statusSafe,
                        side: BorderSide(
                          color: _selectedSeason == season
                              ? tokens.statusSafe
                              : tokens.hairlineBorder,
                          width: tokens.borderWidth,
                        ),
                        onSelected: (_) => _selectSeason(season),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (filtered.isEmpty)
              Expanded(
                child: Center(
                  child: Text(
                    l10n.trailHighlightsEmpty,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: tokens.inkSecondary,
                    ),
                  ),
                ),
              )
            else ...[
              Expanded(
                child: Stack(
                  children: [
                    PageView.builder(
                      controller: _pageController,
                      itemCount: filtered.length,
                      onPageChanged: (idx) =>
                          setState(() => _currentIndex = idx),
                      itemBuilder: (ctx, idx) =>
                          _PhotoSlide(photo: filtered[idx], tokens: tokens),
                    ),
                    if (filtered.length > 1 && activeIndex > 0)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton.filledTonal(
                          key: const ValueKey('trail-view-prev-btn'),
                          onPressed: () => _pageController.previousPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          ),
                          icon: const Icon(Icons.chevron_left),
                        ),
                      ),
                    if (filtered.length > 1 && activeIndex < filtered.length - 1)
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton.filledTonal(
                          key: const ValueKey('trail-view-next-btn'),
                          onPressed: () => _pageController.nextPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ),
                  ],
                ),
              ),
              if (activePhoto != null) ...[
                const SizedBox(height: 10),
                _PhotoMetadataFooter(
                  photo: activePhoto,
                  localeStr: localeStr,
                  l10n: l10n,
                  tokens: tokens,
                  hasLocalUpvote: _upvotedIds.contains(activePhoto.id),
                  onUpvote: () => _handleUpvote(activePhoto),
                  onReport: () => _openReportDialog(context, activePhoto, l10n),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PhotoSlide extends StatelessWidget {
  const _PhotoSlide({required this.photo, required this.tokens});

  final TrailViewPhoto photo;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final localPath = photo.localFilePath;
    final url = photo.photoUrl.isNotEmpty
        ? photo.photoUrl
        : photo.photoThumbUrl;

    Widget fallbackBox() => Container(
      color: tokens.surfaceCard,
      alignment: Alignment.center,
      child: Icon(
        Icons.landscape_outlined,
        size: 48,
        color: tokens.inkSecondary,
      ),
    );

    final Widget imageWidget;
    if (localPath != null && localPath.isNotEmpty) {
      imageWidget = Image.file(
        File(localPath),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallbackBox(),
      );
    } else if (url.startsWith('http://') || url.startsWith('https://')) {
      imageWidget = Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallbackBox(),
      );
    } else {
      imageWidget = fallbackBox();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            imageWidget,
            if (photo.caption.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 18, 12, 10),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xCC0F172A), Color(0x000F172A)],
                    ),
                  ),
                  child: Text(
                    photo.caption,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PhotoMetadataFooter extends StatelessWidget {
  const _PhotoMetadataFooter({
    required this.photo,
    required this.localeStr,
    required this.l10n,
    required this.tokens,
    required this.hasLocalUpvote,
    required this.onUpvote,
    required this.onReport,
  });

  final TrailViewPhoto photo;
  final String localeStr;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;
  final bool hasLocalUpvote;
  final VoidCallback onUpvote;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthName = DateFormat.MMMM(
      localeStr,
    ).format(DateTime(2026, photo.capturedMonth.clamp(1, 12)));
    final kmStr =
        '${formatDecimal(photo.alongTrackM / 1000.0, maxDecimals: 1, fixedDecimals: true, locale: localeStr)} km';
    final eleStr = formatElevation(photo.ele);
    final displayUpvotes = photo.upvotes + (hasLocalUpvote ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$monthName · $kmStr · $eleStr',
              style: tabularMetricStyle(
                theme.textTheme.labelMedium!.copyWith(
                  color: tokens.inkSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (photo.gpsVerified)
              Container(
                key: const ValueKey('trail-view-gps-verified-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.statusSafe.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: tokens.statusSafe.withValues(alpha: 0.45),
                    width: tokens.borderWidth,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_outlined,
                      size: 13,
                      color: tokens.statusSafe,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.trailHighlightGpsVerifiedLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.statusSafe,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              key: const ValueKey('trail-view-upvote-btn'),
              onPressed: onUpvote,
              style: OutlinedButton.styleFrom(
                foregroundColor: hasLocalUpvote
                    ? tokens.statusSafe
                    : tokens.inkPrimary,
                side: BorderSide(
                  color: hasLocalUpvote
                      ? tokens.statusSafe
                      : tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.thumb_up_alt_outlined, size: 15),
              label: Text(l10n.trailHighlightHelpfulCount(displayUpvotes)),
            ),
            const Spacer(),
            IconButton(
              key: const ValueKey('trail-view-report-btn'),
              tooltip: l10n.trailViewReportTitle,
              onPressed: onReport,
              icon: Icon(
                Icons.flag_outlined,
                size: 19,
                color: tokens.inkSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
