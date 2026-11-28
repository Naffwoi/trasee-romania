import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/models/photo_credit.dart' show safeCreditUri;
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/app_config.dart';

class _HikerStartPhoto {
  const _HikerStartPhoto({
    required this.id,
    required this.authorName,
    required this.photoUrl,
    required this.thumbUrl,
    required this.created,
  });

  final String id;
  final String authorName;
  final String photoUrl;
  final String thumbUrl;
  final String created;

  static _HikerStartPhoto? tryFromJson(Map<String, dynamic> j) {
    final photoUrl = (j['photo_url'] as String?)?.trim() ?? '';
    final thumbUrl = (j['thumb_url'] as String?)?.trim() ?? '';
    if (photoUrl.isEmpty && thumbUrl.isEmpty) return null;
    final id = (j['id'] as String?)?.trim() ?? '';
    if (id.isEmpty) return null;
    return _HikerStartPhoto(
      id: id,
      authorName: (j['author_name'] as String?)?.trim() ?? '',
      photoUrl: photoUrl.isNotEmpty ? photoUrl : thumbUrl,
      thumbUrl: thumbUrl.isNotEmpty ? thumbUrl : photoUrl,
      created: (j['created'] as String?)?.trim() ?? '',
    );
  }
}

class _MapillaryStartItem {
  const _MapillaryStartItem({
    required this.imageId,
    required this.thumbUrl,
    required this.creator,
    required this.capturedAt,
    required this.attribution,
  });

  final String imageId;
  final String thumbUrl;
  final String creator;
  final String capturedAt;
  final String attribution;

  Uri? get mapillaryAppUri {
    final id = imageId.trim();
    if (id.isEmpty) return null;
    return Uri.parse(
      'https://www.mapillary.com/app/?pKey=${Uri.encodeComponent(id)}',
    );
  }
}

String _stripMlyPrefix(String raw) {
  final trimmed = raw.trim();
  if (trimmed.startsWith('mly-')) return trimmed.substring(4);
  return trimmed;
}

String _resolveStartPhotoUrl(String dioBaseUrl, String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty || trimmed.startsWith('//')) return '';
  final parsed = Uri.tryParse(trimmed);
  if (parsed == null) return '';
  if (parsed.hasScheme) {
    return safeCreditUri(trimmed) != null ? trimmed : '';
  }

  final trimmedBase = dioBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
  final effectiveBase = safeCreditUri(trimmedBase) != null
      ? trimmedBase
      : kDefaultServerUrl.replaceFirst(RegExp(r'/+$'), '');
  final parsedBase = Uri.tryParse(effectiveBase);
  if (parsedBase == null) return '';

  String resolved;
  if (trimmed.startsWith('/api/v1/')) {
    final originBase = effectiveBase.endsWith('/api/v1')
        ? effectiveBase.substring(0, effectiveBase.length - '/api/v1'.length)
        : effectiveBase;
    resolved = '$originBase$trimmed';
  } else if (trimmed.startsWith('/')) {
    resolved = parsedBase.resolve(trimmed).toString();
  } else {
    resolved = '$effectiveBase/$trimmed';
  }
  return safeCreditUri(resolved) != null ? resolved : '';
}

String _formatMonthYear(String raw, String localeStr) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  DateTime? dt = DateTime.tryParse(trimmed);
  if (dt == null) {
    final ym = RegExp(r'^(\d{4})-(\d{2})').firstMatch(trimmed);
    if (ym != null) {
      final year = int.tryParse(ym.group(1)!);
      final month = int.tryParse(ym.group(2)!);
      if (year != null && month != null && month >= 1 && month <= 12) {
        dt = DateTime.utc(year, month, 1);
      }
    }
  }
  if (dt == null) return trimmed;
  final local = dt.toLocal();
  try {
    return DateFormat.yMMM(localeStr).format(local);
  } catch (_) {
    return '${local.year}-${local.month.toString().padLeft(2, '0')}';
  }
}

class TrailheadStreetPreviewStrip extends ConsumerStatefulWidget {
  final String? trailId;
  final double? lat;
  final double? lon;
  final ValueChanged<bool>? onPhotosAvailableChanged;
  final Future<bool> Function(Uri)? urlLauncher;

  const TrailheadStreetPreviewStrip({
    super.key,
    this.trailId,
    this.lat,
    this.lon,
    this.onPhotosAvailableChanged,
    this.urlLauncher,
  });

  @override
  ConsumerState<TrailheadStreetPreviewStrip> createState() =>
      _TrailheadStreetPreviewStripState();
}

class _TrailheadStreetPreviewStripState
    extends ConsumerState<TrailheadStreetPreviewStrip> {
  List<_HikerStartPhoto> _hikerPhotos = const [];
  _MapillaryStartItem? _mapillaryItem;
  List<TrailheadStreetPhoto> _fallbackPhotos = const [];
  final Set<String> _reportingIds = <String>{};
  int _loadGeneration = 0;
  bool? _lastNotifiedAvailable;

  bool get _hasStartPhotos =>
      _hikerPhotos.isNotEmpty || _mapillaryItem != null;

  bool get _hasAnyPhotos => _hasStartPhotos || _fallbackPhotos.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (!ref.read(onlineStatusProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifyAvailability(false);
      });
    } else {
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(covariant TrailheadStreetPreviewStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trailId != widget.trailId ||
        oldWidget.lat != widget.lat ||
        oldWidget.lon != widget.lon) {
      _loadGeneration++;
      _hikerPhotos = const [];
      _mapillaryItem = null;
      _fallbackPhotos = const [];
      if (ref.read(onlineStatusProvider)) {
        unawaited(_load());
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notifyAvailability(false);
        });
      }
    }
  }

  void _notifyAvailability(bool available) {
    if (_lastNotifiedAvailable == available) return;
    _lastNotifiedAvailable = available;
    widget.onPhotosAvailableChanged?.call(available);
  }

  _MapillaryStartItem? _parseMapillary(Map<String, dynamic> data) {
    final rawPhoto = data['mapillary_photo'];
    final rawStart = data['mapillary_start'];
    final photoMap = rawPhoto is Map
        ? Map<String, dynamic>.from(rawPhoto)
        : null;
    final startMap = rawStart is Map
        ? Map<String, dynamic>.from(rawStart)
        : null;

    if (photoMap == null && startMap == null) return null;

    final startImageId = (startMap?['image_id'] as String?)?.trim() ?? '';
    final photoRawId =
        (photoMap?['image_id'] as String?)?.trim() ??
        (photoMap?['id'] as String?)?.trim() ??
        '';
    final imageId = startImageId.isNotEmpty
        ? startImageId
        : _stripMlyPrefix(photoRawId);

    final thumbUrl =
        (photoMap?['thumbUrl'] as String?)?.trim() ??
        (photoMap?['thumb_url'] as String?)?.trim() ??
        (photoMap?['fullUrl'] as String?)?.trim() ??
        (startMap?['thumbUrl'] as String?)?.trim() ??
        (startMap?['thumb_url'] as String?)?.trim() ??
        '';

    if (imageId.isEmpty && thumbUrl.isEmpty) return null;

    final creator =
        (photoMap?['creator'] as String?)?.trim().isNotEmpty == true
        ? (photoMap!['creator'] as String).trim()
        : (startMap?['creator_username'] as String?)?.trim() ?? '';
    final capturedAt =
        (photoMap?['capturedAt'] as String?)?.trim().isNotEmpty == true
        ? (photoMap!['capturedAt'] as String).trim()
        : _parseCapturedAtField(startMap?['captured_at']);
    final attribution =
        (photoMap?['attribution'] as String?)?.trim().isNotEmpty == true
        ? (photoMap!['attribution'] as String).trim()
        : '© Mapillary contributors (CC BY-SA 4.0)';

    return _MapillaryStartItem(
      imageId: imageId,
      thumbUrl: safeCreditUri(thumbUrl) != null ? thumbUrl : '',
      creator: creator,
      capturedAt: capturedAt,
      attribution: attribution,
    );
  }

  String _parseCapturedAtField(Object? raw) {
    if (raw is String) return raw.trim();
    if (raw is num && raw > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        raw.toInt(),
        isUtc: true,
      ).toIso8601String();
    }
    return '';
  }

  Future<void> _load() async {
    if (!ref.read(onlineStatusProvider)) {
      _notifyAvailability(false);
      return;
    }

    final gen = ++_loadGeneration;
    final Dio api;
    try {
      api = ref.read(apiProvider);
    } catch (_) {
      if (mounted && gen == _loadGeneration) {
        _notifyAvailability(false);
      }
      return;
    }
    final trailId = widget.trailId?.trim() ?? '';

    if (trailId.isNotEmpty) {
      try {
        final res = await api.get<Map<String, dynamic>>(
          '/trails/${Uri.encodeComponent(trailId)}/start-photos',
        );
        if (!mounted || gen != _loadGeneration) return;
        final data = res.data;
        if (data is Map<String, dynamic>) {
          final rawList = data['photos'];
          final hikers = <_HikerStartPhoto>[];
          if (rawList is List) {
            for (final item in rawList) {
              if (item is Map) {
                final parsed = _HikerStartPhoto.tryFromJson(
                  Map<String, dynamic>.from(item),
                );
                if (parsed != null) hikers.add(parsed);
              }
            }
          }
          final mapillary = _parseMapillary(data);
          if (hikers.isNotEmpty || mapillary != null) {
            setState(() {
              _hikerPhotos = hikers;
              _mapillaryItem = mapillary;
              _fallbackPhotos = const [];
            });
            _notifyAvailability(true);
            return;
          }
        }
      } catch (_) {
        if (!mounted || gen != _loadGeneration) return;
      }
    }

    final lat = widget.lat;
    final lon = widget.lon;
    if (lat == null || lon == null || (lat == 0 && lon == 0)) {
      if (mounted && gen == _loadGeneration) {
        _notifyAvailability(false);
      }
      return;
    }

    try {
      final res = await api.get<Map<String, dynamic>>(
        '/live/street-preview',
        queryParameters: <String, dynamic>{
          'lat': lat.toStringAsFixed(6),
          'lon': lon.toStringAsFixed(6),
          if (trailId.isNotEmpty) 'trail_id': trailId,
        },
      );
      if (!mounted || gen != _loadGeneration) return;
      final list = (res.data?['photos'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TrailheadStreetPhoto.fromJson)
          .toList();
      setState(() {
        _hikerPhotos = const [];
        _mapillaryItem = null;
        _fallbackPhotos = list;
      });
      _notifyAvailability(list.isNotEmpty);
    } catch (_) {
      if (mounted && gen == _loadGeneration) {
        _notifyAvailability(false);
      }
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
      // Best-effort external launch.
    }
  }

  Future<void> _confirmAndReport(
    _HikerStartPhoto photo,
    AppLocalizations l10n,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(
          l10n.start_photo_report_confirm,
          style: const TextStyle(fontFamily: HiikoTokens.fontFamily),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('start-photo-report-confirm-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.start_photo_report_action),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _reportingIds.add(photo.id));
    try {
      final res = await ref
          .read(apiProvider)
          .post<Map<String, dynamic>>(
            '/trail-start-photos/${Uri.encodeComponent(photo.id)}/report',
            data: const <String, dynamic>{'reason': ''},
          );
      if (!mounted) return;
      final data = res.data ?? const <String, dynamic>{};
      final alreadyReported = data['already_reported'] == true;
      final hidden = data['hidden'] == true || data['status'] == 'hidden';

      if (hidden) {
        setState(() {
          _hikerPhotos = _hikerPhotos
              .where((item) => item.id != photo.id)
              .toList(growable: false);
        });
        _notifyAvailability(_hasAnyPhotos);
      }

      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              alreadyReported
                  ? l10n.start_photo_report_already
                  : l10n.start_photo_report_sent,
            ),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.something_went_wrong)));
    } finally {
      if (mounted) {
        setState(() => _reportingIds.remove(photo.id));
      }
    }
  }

  void _openHikerLightbox({
    required BuildContext context,
    required String fullUrl,
    required String caption,
    required AppLocalizations l10n,
  }) {
    if (fullUrl.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final tokens = OutdoorTokens.of(dialogContext);
        final closeTooltip = MaterialLocalizations.of(
          dialogContext,
        ).closeButtonTooltip;
        final maxHeight = MediaQuery.sizeOf(dialogContext).height * 0.82;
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
            constraints: BoxConstraints(maxWidth: 540, maxHeight: maxHeight),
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
                          l10n.start_photo_section_title,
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
                        tooltip: closeTooltip,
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
                          size: 22,
                          color: tokens.inkPrimary,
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
                        child: Image.network(
                          fullUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.broken_image_outlined,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (caption.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    child: Text(
                      caption,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12.5,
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

  String _hikerCaption(
    _HikerStartPhoto photo,
    AppLocalizations l10n,
    String localeStr,
  ) {
    final monthYear = _formatMonthYear(photo.created, localeStr);
    final raw = photo.authorName.isNotEmpty
        ? l10n.start_photo_hiker_credit(photo.authorName, monthYear)
        : l10n.start_photo_hiker_credit_anon(monthYear);
    return monthYear.isEmpty
        ? raw.replaceFirst(RegExp(r'\s*·\s*$'), '')
        : raw;
  }

  String _mapillaryCaption(
    _MapillaryStartItem item,
    AppLocalizations l10n,
    String localeStr,
  ) {
    final monthYear = _formatMonthYear(item.capturedAt, localeStr);
    final raw = item.creator.isNotEmpty
        ? l10n.start_photo_mapillary_credit(item.creator, monthYear)
        : l10n.start_photo_mapillary_credit_short(monthYear);
    return monthYear.isEmpty
        ? raw.replaceFirst(RegExp(r'\s*·\s*$'), '')
        : raw;
  }

  String _formatFallbackCredits() {
    final seen = <String>{};
    final parts = <String>[];
    for (final p in _fallbackPhotos) {
      final attr = p.attribution.trim();
      final creator = p.creator.trim();
      final label = switch ((attr.isNotEmpty, creator.isNotEmpty)) {
        (true, true) => '$attr ($creator)',
        (true, false) => attr,
        (false, true) => creator,
        (false, false) => p.provider.trim(),
      };
      if (label.isNotEmpty && seen.add(label)) {
        parts.add(label);
      }
    }
    return parts.join(' · ');
  }

  Widget _buildStartPhotosStrip(
    BuildContext context,
    AppLocalizations l10n,
    OutdoorTokens tokens,
    String localeStr,
  ) {
    final dioBaseUrl = ref.read(apiProvider).options.baseUrl;
    final mapillary = _mapillaryItem;
    final cards = <Widget>[];

    for (var i = 0; i < _hikerPhotos.length; i++) {
      final photo = _hikerPhotos[i];
      final resolvedThumb = _resolveStartPhotoUrl(dioBaseUrl, photo.thumbUrl);
      final resolvedFull = _resolveStartPhotoUrl(dioBaseUrl, photo.photoUrl);
      final caption = _hikerCaption(photo, l10n, localeStr);
      final isReporting = _reportingIds.contains(photo.id);

      cards.add(
        SizedBox(
          key: ValueKey('start-photo-hiker-$i'),
          width: 212,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openHikerLightbox(
                  context: context,
                  fullUrl: resolvedFull.isNotEmpty
                      ? resolvedFull
                      : resolvedThumb,
                  caption: caption,
                  l10n: l10n,
                ),
                child: Container(
                  width: 212,
                  height: 112,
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
                    child: resolvedThumb.isNotEmpty
                        ? Image.network(
                            resolvedThumb,
                            width: 212,
                            height: 112,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          )
                        : Center(
                            child: Icon(
                              Icons.photo_outlined,
                              color: tokens.inkSecondary,
                            ),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ),
                  IconButton(
                    key: ValueKey('start-photo-report-${photo.id}'),
                    tooltip: l10n.start_photo_report_action,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      fixedSize: const Size(48, 48),
                    ),
                    onPressed: isReporting
                        ? null
                        : () => _confirmAndReport(photo, l10n),
                    icon: Icon(
                      Icons.flag_outlined,
                      size: 18,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (mapillary != null) {
      final mapillaryUri = mapillary.mapillaryAppUri;
      final caption = _mapillaryCaption(mapillary, l10n, localeStr);
      cards.add(
        SizedBox(
          key: const ValueKey('start-photo-mapillary-card'),
          width: 212,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: mapillaryUri != null ? () => _launchUri(mapillaryUri) : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 212,
                  height: 112,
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
                    child: mapillary.thumbUrl.isNotEmpty
                        ? Image.network(
                            mapillary.thumbUrl,
                            width: 212,
                            height: 112,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                Icons.broken_image_outlined,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          )
                        : Center(
                            child: Icon(
                              Icons.streetview_rounded,
                              size: 28,
                              color: tokens.actionPrimary,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkSecondary,
                  ),
                ),
                if (mapillaryUri != null) ...[
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          l10n.start_photo_open_mapillary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.actionPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.open_in_new_rounded,
                        size: 13,
                        color: tokens.actionPrimary,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.start_photo_section_title,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                cards[i],
              ],
            ],
          ),
        ),
        if (mapillary != null && mapillary.attribution.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              mapillary.attribution,
              key: const ValueKey('street-preview-attribution'),
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 11,
                color: tokens.inkSecondary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFallbackStrip(BuildContext context, OutdoorTokens tokens) {
    final theme = Theme.of(context);
    final credits = _formatFallbackCredits();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _fallbackPhotos.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final p = _fallbackPhotos[i];
              final isMapillary = p.provider.trim().toLowerCase() == 'mapillary';
              final mapillaryId = isMapillary ? _stripMlyPrefix(p.id) : '';
              final mapillaryUri = mapillaryId.isNotEmpty
                  ? Uri.parse(
                      'https://www.mapillary.com/app/?pKey=${Uri.encodeComponent(mapillaryId)}',
                    )
                  : null;
              final tile = ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  children: [
                    Image.network(
                      p.thumbUrl,
                      width: 144,
                      height: 96,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 144,
                        height: 96,
                        color: theme.colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.broken_image_outlined),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: HiikoTokens.ink.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${p.distanceM.round()} m · ${p.capturedAt.isNotEmpty ? p.capturedAt : p.provider}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              color: Colors.white,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              if (mapillaryUri == null) return tile;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _launchUri(mapillaryUri),
                child: tile,
              );
            },
          ),
        ),
        if (credits.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              credits,
              key: const ValueKey('street-preview-attribution'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 11,
                color: tokens.inkSecondary,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(onlineStatusProvider, (previous, next) {
      if (!next) {
        _notifyAvailability(false);
      } else if (previous == false) {
        if (_hasAnyPhotos) {
          _notifyAvailability(true);
        } else {
          unawaited(_load());
        }
      }
    });

    final isOnline = ref.watch(onlineStatusProvider);
    if (!isOnline) {
      return const SizedBox.shrink();
    }

    if (!_hasAnyPhotos) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final localeStr =
        Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';

    if (_hasStartPhotos) {
      return _buildStartPhotosStrip(context, l10n, tokens, localeStr);
    }
    return _buildFallbackStrip(context, tokens);
  }
}
