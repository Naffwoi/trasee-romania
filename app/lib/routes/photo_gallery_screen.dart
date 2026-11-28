import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/trail/photo_collage.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/photo_credit.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

class PhotoCreditChip extends StatelessWidget {
  const PhotoCreditChip({
    super.key,
    required this.credit,
    this.urlLauncher,
  });

  final PhotoCredit credit;
  final Future<bool> Function(Uri)? urlLauncher;

  Future<void> _launch(Uri uri) async {
    final launcher = urlLauncher;
    if (launcher != null) {
      await launcher(uri);
    } else {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Uri? _resolveCreditUri(String raw) =>
      credit.isUnsplash ? withUnsplashUtm(raw) : safeCreditUri(raw);

  String _formatText(AppLocalizations l10n) {
    final trimmedAuthor = credit.author.trim();
    if (credit.isUnsplash && trimmedAuthor.isNotEmpty) {
      return l10n.photo_credit_on_unsplash(trimmedAuthor);
    }
    if (credit.isPexels && trimmedAuthor.isNotEmpty) {
      return l10n.photo_credit_on_pexels(trimmedAuthor);
    }
    final label = creditLabel(
      author: credit.author,
      license: credit.license,
      sourceName: credit.sourceName,
    );
    if (label.isEmpty) return '';
    final prefix = l10n.photo_credit('', '').split('·').first.trimRight();
    return prefix.isNotEmpty ? '$prefix $label' : label;
  }

  Future<void> _openDetailsSheet(
    BuildContext context, {
    required AppLocalizations l10n,
    required Uri? authorUri,
    required Uri? licenseUri,
    required Uri? sourceUri,
  }) async {
    final trimmedAuthor = credit.author.trim();
    final trimmedLicense = credit.license.trim();
    final trimmedSourceName = credit.sourceName.trim();
    final trimmedNotice = credit.notice.trim();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final tokens = OutdoorTokens.of(sheetContext);
        final closeTooltip = MaterialLocalizations.of(
          sheetContext,
        ).closeButtonTooltip;
        return SafeArea(
          child: SingleChildScrollView(
            key: const ValueKey('photo-credit-details-sheet'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.photo_credit_details_title,
                        style: TextStyle(
                          fontFamily: HiikoTokens.fontFamily,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: closeTooltip,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        fixedSize: const Size(48, 48),
                      ),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 22,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ],
                ),
                if (trimmedAuthor.isNotEmpty || authorUri != null)
                  ListTile(
                    key: const ValueKey('photo-credit-author-row'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Text(
                      l10n.photo_credit_author_label,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    subtitle: Text(
                      trimmedAuthor.isNotEmpty
                          ? trimmedAuthor
                          : authorUri.toString(),
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: authorUri != null
                            ? tokens.actionPrimary
                            : tokens.inkPrimary,
                      ),
                    ),
                    trailing: authorUri != null
                        ? Icon(
                            Icons.open_in_new_rounded,
                            size: 18,
                            color: tokens.actionPrimary,
                          )
                        : null,
                    onTap: authorUri != null ? () => _launch(authorUri) : null,
                  ),
                if (trimmedLicense.isNotEmpty || licenseUri != null)
                  ListTile(
                    key: const ValueKey('photo-credit-license-row'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Text(
                      l10n.photo_credit_license_label,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    subtitle: Text(
                      trimmedLicense.isNotEmpty
                          ? trimmedLicense
                          : licenseUri.toString(),
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: licenseUri != null
                            ? tokens.actionPrimary
                            : tokens.inkPrimary,
                      ),
                    ),
                    trailing: licenseUri != null
                        ? Icon(
                            Icons.open_in_new_rounded,
                            size: 18,
                            color: tokens.actionPrimary,
                          )
                        : null,
                    onTap: licenseUri != null
                        ? () => _launch(licenseUri)
                        : null,
                  ),
                if (trimmedSourceName.isNotEmpty || sourceUri != null)
                  ListTile(
                    key: const ValueKey('photo-credit-source-row'),
                    contentPadding: EdgeInsets.zero,
                    minTileHeight: 48,
                    title: Text(
                      l10n.photo_credit_source_label,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                    subtitle: Text(
                      trimmedSourceName.isNotEmpty
                          ? trimmedSourceName
                          : l10n.photo_credit_open_source,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: sourceUri != null
                            ? tokens.actionPrimary
                            : tokens.inkPrimary,
                      ),
                    ),
                    trailing: sourceUri != null
                        ? Icon(
                            Icons.open_in_new_rounded,
                            size: 18,
                            color: tokens.actionPrimary,
                          )
                        : null,
                    onTap: sourceUri != null ? () => _launch(sourceUri) : null,
                  ),
                if (trimmedNotice.isNotEmpty)
                  Padding(
                    key: const ValueKey('photo-credit-notice'),
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      trimmedNotice,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12.5,
                        height: 1.4,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final text = _formatText(l10n);
    if (text.isEmpty) return const SizedBox.shrink();

    final authorUri = _resolveCreditUri(credit.authorUrl);
    final licenseUri = _resolveCreditUri(credit.licenseUrl);
    final sourceUri = _resolveCreditUri(credit.sourceUrl);
    final distinctUris = <Uri>[];
    for (final uri in [authorUri, licenseUri, sourceUri]) {
      if (uri != null && !distinctUris.contains(uri)) {
        distinctUris.add(uri);
      }
    }
    final hasNotice = credit.notice.trim().isNotEmpty;
    final opensSheet = hasNotice || distinctUris.length > 1;
    final VoidCallback? onTap = opensSheet
        ? () => _openDetailsSheet(
            context,
            l10n: l10n,
            authorUri: authorUri,
            licenseUri: licenseUri,
            sourceUri: sourceUri,
          )
        : (distinctUris.length == 1
              ? () => _launch(distinctUris.single)
              : null);

    return GestureDetector(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: HiikoTokens.ink.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

enum _GalleryFilter { recent, views, winter, trail }

class PhotoGalleryScreen extends StatefulWidget {
  final List<PhotoSource> photos;
  final int initialIndex;
  final String title;
  final Future<bool> Function(Uri)? urlLauncher;
  final VoidCallback? onAddPhoto;

  const PhotoGalleryScreen({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.title,
    this.urlLauncher,
    this.onAddPhoto,
  });

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  _GalleryFilter _activeFilter = _GalleryFilter.recent;

  void _openFullscreen(int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PhotoFullscreenViewer(
          photos: widget.photos,
          initialIndex: index,
          title: widget.title,
          urlLauncher: widget.urlLauncher,
        ),
      ),
    );
  }

  String _filterLabel(AppLocalizations l10n, _GalleryFilter filter) =>
      switch (filter) {
        _GalleryFilter.recent => l10n.gallery_filter_recent,
        _GalleryFilter.views => l10n.gallery_filter_views,
        _GalleryFilter.winter => l10n.gallery_filter_winter,
        _GalleryFilter.trail => l10n.gallery_filter_trail,
      };

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final photos = widget.photos;
    final subtitle = widget.title.trim().isNotEmpty ? widget.title.trim() : null;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        leading: HiikoHeaderIconButton(
          icon: Icons.close_rounded,
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleText: l10n.gallery_photos_count(photos.length),
        subtitle: subtitle,
        actions: widget.onAddPhoto != null
            ? [
                HiikoHeaderIconButton(
                  icon: Icons.camera_alt_outlined,
                  onPressed: widget.onAddPhoto,
                ),
              ]
            : null,
      ),
      body: Stack(
        children: [
          GridView.builder(
            key: const ValueKey('gallery-photo-grid'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 92),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.78,
            ),
            itemCount: photos.length,
            itemBuilder: (context, index) {
              final source = photos[index];
              final credit = source.credit;
              final hasCredit =
                  credit != null &&
                  creditLabel(
                    author: credit.author,
                    license: credit.license,
                    sourceName: credit.sourceName,
                  ).isNotEmpty;
              final dateLabel = source.dateLabel?.trim() ?? '';

              return GestureDetector(
                key: ValueKey('gallery-grid-tile-$index'),
                onTap: () => _openFullscreen(index),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: tokens.surfaceElevated,
                        child: source.buildImage(fit: BoxFit.cover),
                      ),
                      if (dateLabel.isNotEmpty)
                        Positioned(
                          left: 8,
                          top: hasCredit ? 8 : null,
                          bottom: hasCredit ? null : 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: HiikoTokens.ink.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              dateLabel,
                              style: const TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      if (hasCredit)
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 8,
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: PhotoCreditChip(
                              key: ValueKey('gallery-photo-credit-$index'),
                              credit: credit,
                              urlLauncher: widget.urlLauncher,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: SafeArea(
              top: false,
              child: Center(
                child: Container(
                  key: const ValueKey('gallery-filter-bar'),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: tokens.surfaceCard,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final filter in _GalleryFilter.values)
                          GestureDetector(
                            key: ValueKey('gallery-filter-${filter.name}'),
                            onTap: () =>
                                setState(() => _activeFilter = filter),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: _activeFilter == filter
                                    ? tokens.actionPrimary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _filterLabel(l10n, filter),
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: _activeFilter == filter
                                      ? tokens.onActionPrimary
                                      : tokens.inkPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoFullscreenViewer extends StatefulWidget {
  final List<PhotoSource> photos;
  final int initialIndex;
  final String title;
  final Future<bool> Function(Uri)? urlLauncher;

  const _PhotoFullscreenViewer({
    required this.photos,
    required this.initialIndex,
    required this.title,
    this.urlLauncher,
  });

  @override
  State<_PhotoFullscreenViewer> createState() => _PhotoFullscreenViewerState();
}

class _PhotoFullscreenViewerState extends State<_PhotoFullscreenViewer> {
  late PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    final maxIdx = widget.photos.isEmpty ? 0 : widget.photos.length - 1;
    _currentIndex = widget.initialIndex.clamp(0, maxIdx);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: HiikoPageHeader(
        backgroundColor: Colors.black,
        leading: HiikoHeaderIconButton(
          icon: Icons.arrow_back_rounded,
          iconColor: Colors.white,
          backgroundColor: Colors.white.withValues(alpha: 0.14),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: Text(
                '${_currentIndex + 1} / ${photos.length}',
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Main pager
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: photos.length,
              onPageChanged: (i) => setState(() => _currentIndex = i),
              itemBuilder: (context, index) {
                final source = photos[index];
                final credit = source.credit;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 4.0,
                      child: Center(
                        child: source.buildImage(fit: BoxFit.contain),
                      ),
                    ),
                    if (credit != null &&
                        creditLabel(
                          author: credit.author,
                          license: credit.license,
                          sourceName: credit.sourceName,
                        ).isNotEmpty)
                      Positioned(
                        left: 12,
                        bottom: 10,
                        child: PhotoCreditChip(
                          key: ValueKey('fullscreen-photo-credit-$index'),
                          credit: credit,
                          urlLauncher: widget.urlLauncher,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),

          // Thumbnail strip
          if (photos.length > 1)
            Container(
              height: 72,
              color: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: photos.length,
                itemBuilder: (context, index) {
                  final isSelected = index == _currentIndex;
                  return GestureDetector(
                    onTap: () {
                      _pageController.animateToPage(
                        index,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                      );
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 56,
                      height: 56,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.transparent,
                          width: 2,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Opacity(
                          opacity: isSelected ? 1.0 : 0.5,
                          child: photos[index].buildImage(fit: BoxFit.cover),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
