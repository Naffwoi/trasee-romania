import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/google_place_photos.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

typedef GooglePlacePhotoImageBuilder = Widget Function(
  BuildContext context,
  GooglePlacePhoto photo,
  String resolvedUrl,
);

/// Live, ToS-compliant Google Places Photos strip for a trail detail page.
///
/// Fetches photo metadata live from `GET /trails/<id>/google-photos` ONLY when
/// [googlePlaceId] is non-empty and the device is online. Renders images
/// ephemerally via `Image.network` (never disk-cached) with required Google
/// Maps & photographer attribution links.
class GooglePlacePhotosStrip extends ConsumerStatefulWidget {
  const GooglePlacePhotosStrip({
    super.key,
    required this.trailId,
    required this.googlePlaceId,
    this.initialPayload,
    this.imageBuilder,
    this.urlLauncher,
  });

  final String trailId;
  final String googlePlaceId;
  final GooglePlacePhotosPayload? initialPayload;
  final GooglePlacePhotoImageBuilder? imageBuilder;
  final Future<bool> Function(Uri uri)? urlLauncher;

  @override
  ConsumerState<GooglePlacePhotosStrip> createState() =>
      _GooglePlacePhotosStripState();
}

class _GooglePlacePhotosStripState
    extends ConsumerState<GooglePlacePhotosStrip> {
  GooglePlacePhotosPayload? _payload;
  bool _loading = false;
  int _fetchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _payload = widget.initialPayload;
    if (_payload == null) {
      unawaited(_maybeFetch());
    }
  }

  @override
  void didUpdateWidget(covariant GooglePlacePhotosStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identityChanged =
        oldWidget.trailId != widget.trailId ||
        oldWidget.googlePlaceId != widget.googlePlaceId;
    if (identityChanged || oldWidget.initialPayload != widget.initialPayload) {
      _fetchGeneration++;
      _loading = false;
      _payload = widget.initialPayload;
      if (_payload == null) {
        unawaited(_maybeFetch());
      }
    }
  }

  Future<void> _maybeFetch() async {
    final trailId = widget.trailId.trim();
    final placeId = widget.googlePlaceId.trim();
    if (trailId.isEmpty || placeId.isEmpty) return;
    if (!ref.read(onlineStatusProvider)) return;
    if (_loading) return;

    final gen = ++_fetchGeneration;
    _loading = true;
    try {
      final api = ref.read(apiProvider);
      final response = await api.get<Map<String, dynamic>>(
        '/trails/${Uri.encodeComponent(trailId)}/google-photos',
      );
      if (!mounted || gen != _fetchGeneration) return;
      final data = response.data;
      if (data is Map<String, dynamic>) {
        final parsed = GooglePlacePhotosPayload.fromJson(data);
        setState(() {
          _payload = parsed;
          _loading = false;
        });
      } else {
        setState(() {
          _payload = null;
          _loading = false;
        });
      }
    } catch (_) {
      if (!mounted || gen != _fetchGeneration) return;
      setState(() {
        _payload = null;
        _loading = false;
      });
    }
  }

  Future<void> _launchUri(Uri uri) async {
    try {
      final custom = widget.urlLauncher;
      if (custom != null) {
        await custom(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      // Best-effort external attribution link launch.
    }
  }

  Widget _buildPhotoImage({
    required BuildContext context,
    required GooglePlacePhoto photo,
    required String resolvedUrl,
    required BoxFit fit,
    required String semanticLabel,
    required OutdoorTokens tokens,
  }) {
    final customBuilder = widget.imageBuilder;
    if (customBuilder != null) {
      return customBuilder(context, photo, resolvedUrl);
    }
    if (resolvedUrl.isEmpty) {
      return _PhotoFallbackBox(tokens: tokens);
    }
    return Image.network(
      resolvedUrl,
      fit: fit,
      semanticLabel: semanticLabel,
      errorBuilder: (context, error, stackTrace) =>
          _PhotoFallbackBox(tokens: tokens),
    );
  }

  void _openLightbox({
    required BuildContext context,
    required GooglePlacePhoto photo,
    required String resolvedUrl,
    required Uri? placeMapsUri,
    required AppLocalizations l10n,
  }) {
    final authorUri = safeGoogleAttributionUri(photo.authorUri);
    final activeMapsUri =
        safeGoogleAttributionUri(photo.googleMapsUri) ?? placeMapsUri;
    final semanticLabel = photo.authorName.isNotEmpty
        ? '${l10n.googlePlacePhotosSemantics} — ${photo.authorName}'
        : l10n.googlePlacePhotosSemantics;

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final tokens = OutdoorTokens.of(dialogContext);
        final maxHeight = MediaQuery.sizeOf(dialogContext).height * 0.85;
        return Dialog(
          backgroundColor: tokens.surfaceCard,
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Google Maps',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.googlePlacePhotosCloseTooltip,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          fixedSize: const Size(48, 48),
                        ),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: Icon(
                          Icons.close_rounded,
                          color: tokens.inkPrimary,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: Container(
                    color: tokens.canvas,
                    constraints: const BoxConstraints(
                      minHeight: 160,
                      maxHeight: 360,
                    ),
                    child: InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 4.0,
                      child: Center(
                        child: _buildPhotoImage(
                          context: dialogContext,
                          photo: photo,
                          resolvedUrl: resolvedUrl,
                          fit: BoxFit.contain,
                          semanticLabel: semanticLabel,
                          tokens: tokens,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (photo.authorName.isNotEmpty)
                        authorUri != null
                            ? InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _launchUri(authorUri),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    photo.authorName,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.actionPrimary,
                                      decoration: TextDecoration.underline,
                                      decorationColor: tokens.actionPrimary,
                                    ),
                                  ),
                                ),
                              )
                            : Text(
                                photo.authorName,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                      if (activeMapsUri != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _launchUri(activeMapsUri),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              l10n.googlePlacePhotosOpenInMaps,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.actionPrimary,
                                decoration: TextDecoration.underline,
                                decorationColor: tokens.actionPrimary,
                              ),
                            ),
                          ),
                        ),
                    ],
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
    ref.listen<bool>(onlineStatusProvider, (previous, next) {
      if (next &&
          previous == false &&
          widget.initialPayload == null &&
          _payload == null &&
          !_loading) {
        unawaited(_maybeFetch());
      }
    });

    if (widget.trailId.trim().isEmpty || widget.googlePlaceId.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final isOnline = ref.watch(onlineStatusProvider);
    if (!isOnline && widget.initialPayload == null) {
      return const SizedBox.shrink();
    }

    final payload = _payload;
    if (payload == null || !payload.configured || payload.photos.isEmpty) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final baseUrl = ref.read(apiProvider).options.baseUrl;
    final placeMapsUri = payload.effectiveGoogleMapsUri;
    final rating = payload.effectiveRating;
    final ratingCount = payload.effectiveUserRatingCount;
    final formattedRating = rating != null
        ? formatDecimal(
            rating,
            maxDecimals: 1,
            fixedDecimals: true,
            locale: l10n.localeName,
          )
        : null;
    final ratingText = formattedRating != null
        ? (ratingCount != null
              ? '$formattedRating ($ratingCount)'
              : formattedRating)
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                l10n.googlePlacePhotosTitle,
                style: TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Text(
                  'Google Maps',
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (ratingText != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: tokens.actionPrimary,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      ratingText,
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              if (placeMapsUri != null)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _launchUri(placeMapsUri),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      l10n.googlePlacePhotosViewOnMaps,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.actionPrimary,
                        decoration: TextDecoration.underline,
                        decorationColor: tokens.actionPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < payload.photos.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Builder(
                    builder: (context) {
                      final photo = payload.photos[i];
                      final resolvedUrl = resolveGooglePhotoProxyUrl(
                        baseUrl,
                        photo.proxyUrl,
                      );
                      final authorUri = safeGoogleAttributionUri(
                        photo.authorUri,
                      );
                      final semanticLabel = photo.authorName.isNotEmpty
                          ? '${l10n.googlePlacePhotosSemantics} — ${photo.authorName}'
                          : l10n.googlePlacePhotosSemantics;
                      return SizedBox(
                        width: 156,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: semanticLabel,
                              child: InkWell(
                                key: ValueKey('google-place-photo-$i'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _openLightbox(
                                  context: context,
                                  photo: photo,
                                  resolvedUrl: resolvedUrl,
                                  placeMapsUri: placeMapsUri,
                                  l10n: l10n,
                                ),
                                child: Container(
                                  width: 156,
                                  height: 96,
                                  decoration: BoxDecoration(
                                    color: tokens.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: tokens.hairlineBorder,
                                      width: tokens.borderWidth,
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: _buildPhotoImage(
                                      context: context,
                                      photo: photo,
                                      resolvedUrl: resolvedUrl,
                                      fit: BoxFit.cover,
                                      semanticLabel: semanticLabel,
                                      tokens: tokens,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (photo.authorName.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              if (authorUri != null)
                                InkWell(
                                  borderRadius: BorderRadius.circular(4),
                                  onTap: () => _launchUri(authorUri),
                                  child: Text(
                                    photo.authorName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: tokens.actionPrimary,
                                      decoration: TextDecoration.underline,
                                      decorationColor: tokens.actionPrimary,
                                    ),
                                  ),
                                )
                              else
                                Text(
                                  photo.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoFallbackBox extends StatelessWidget {
  const _PhotoFallbackBox({required this.tokens});

  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: tokens.surfaceElevated,
      child: Center(
        child: Icon(
          Icons.photo_outlined,
          size: 24,
          color: tokens.inkSecondary,
        ),
      ),
    );
  }
}
