/// Live, ToS-compliant Google Places API (New) photo DTOs and URL helpers.
///
/// Google Places photos are fetched live and rendered ephemerally via
/// `Image.network` — never persisted to local storage or disk caches.
library;

String _parseTrimmedString(Object? raw) {
  if (raw == null) return '';
  return raw.toString().trim();
}

int _parseInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : fallback;
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _parseOptionalPositiveInt(Object? raw) {
  final value = _parseInt(raw, -1);
  return value > 0 ? value : null;
}

double? _parseOptionalPositiveDouble(Object? raw) {
  double? parsed;
  if (raw is num) {
    parsed = raw.toDouble();
  } else if (raw is String) {
    parsed = double.tryParse(raw.trim());
  }
  if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
  return parsed;
}

bool _parseBool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}

/// Parses [raw] and returns a [Uri] ONLY when its scheme is `http` or `https`
/// and it has a non-empty host. Rejects `javascript:`, `data:`, empty, and
/// malformed URIs.
Uri? safeGoogleAttributionUri(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  final scheme = uri.scheme.toLowerCase();
  if ((scheme != 'http' && scheme != 'https') || uri.host.isEmpty) {
    return null;
  }
  return uri;
}

/// Resolves a Google Places photo [proxyUrl] against [baseUrl] (typically
/// `dio.options.baseUrl`, e.g. `https://trasee.skillfy.ro/api/v1`).
///
/// - Already-absolute `http`/`https` URLs are returned as-is.
/// - Root-relative `/api/v1/...` paths strip any trailing `/api/v1` from
///   [baseUrl] so `/api/v1` is never doubled.
/// - Root-relative `/trails/...` paths join cleanly onto [baseUrl].
/// - Non-HTTP(S) schemes (e.g. `javascript:`, `data:`) and protocol-relative
///   `//...` URLs return `''`.
String resolveGooglePhotoProxyUrl(String baseUrl, String proxyUrl) {
  final trimmedProxy = proxyUrl.trim();
  if (trimmedProxy.isEmpty || trimmedProxy.startsWith('//')) return '';

  final parsedProxy = Uri.tryParse(trimmedProxy);
  if (parsedProxy == null) return '';

  if (parsedProxy.hasScheme) {
    final scheme = parsedProxy.scheme.toLowerCase();
    if ((scheme == 'http' || scheme == 'https') &&
        parsedProxy.host.isNotEmpty) {
      return trimmedProxy;
    }
    return '';
  }

  final trimmedBase = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
  final parsedBase = Uri.tryParse(trimmedBase);
  if (parsedBase == null) return '';
  final baseScheme = parsedBase.scheme.toLowerCase();
  if ((baseScheme != 'http' && baseScheme != 'https') ||
      parsedBase.host.isEmpty) {
    return '';
  }

  String resolved;
  if (trimmedProxy.startsWith('/api/v1/')) {
    final originBase = trimmedBase.endsWith('/api/v1')
        ? trimmedBase.substring(0, trimmedBase.length - '/api/v1'.length)
        : trimmedBase;
    resolved = '$originBase$trimmedProxy';
  } else if (trimmedProxy.startsWith('/trails/')) {
    resolved = '$trimmedBase$trimmedProxy';
  } else if (trimmedProxy.startsWith('/')) {
    resolved = parsedBase.resolve(trimmedProxy).toString();
  } else {
    resolved = '$trimmedBase/$trimmedProxy';
  }

  return safeGoogleAttributionUri(resolved) != null ? resolved : '';
}

class GooglePlacePhoto {
  const GooglePlacePhoto({
    required this.name,
    this.widthPx = 0,
    this.heightPx = 0,
    this.authorName = '',
    this.authorUri = '',
    this.googleMapsUri = '',
    this.rating,
    this.userRatingCount,
    required this.proxyUrl,
  });

  final String name;
  final int widthPx;
  final int heightPx;
  final String authorName;
  final String authorUri;
  final String googleMapsUri;
  final double? rating;
  final int? userRatingCount;
  final String proxyUrl;

  factory GooglePlacePhoto.fromJson(Map<String, dynamic> json) {
    return GooglePlacePhoto(
      name: _parseTrimmedString(json['name']),
      widthPx: _parseInt(json['widthPx']),
      heightPx: _parseInt(json['heightPx']),
      authorName: _parseTrimmedString(json['authorName']),
      authorUri: _parseTrimmedString(json['authorUri']),
      googleMapsUri: _parseTrimmedString(json['googleMapsUri']),
      rating: _parseOptionalPositiveDouble(json['rating']),
      userRatingCount: _parseOptionalPositiveInt(json['userRatingCount']),
      proxyUrl: _parseTrimmedString(json['proxyUrl']),
    );
  }
}

class GooglePlacePhotosPayload {
  const GooglePlacePhotosPayload({
    this.configured = false,
    this.placeId = '',
    this.displayName = '',
    this.googleMapsUri = '',
    this.rating,
    this.userRatingCount,
    this.photos = const <GooglePlacePhoto>[],
  });

  final bool configured;
  final String placeId;
  final String displayName;
  final String googleMapsUri;
  final double? rating;
  final int? userRatingCount;
  final List<GooglePlacePhoto> photos;

  double? get effectiveRating {
    final top = rating;
    if (top != null && top.isFinite && top > 0) return top;
    for (final p in photos) {
      final pr = p.rating;
      if (pr != null && pr.isFinite && pr > 0) return pr;
    }
    return null;
  }

  int? get effectiveUserRatingCount {
    final top = userRatingCount;
    if (top != null && top > 0) return top;
    for (final p in photos) {
      final pc = p.userRatingCount;
      if (pc != null && pc > 0) return pc;
    }
    return null;
  }

  Uri? get effectiveGoogleMapsUri {
    final top = safeGoogleAttributionUri(googleMapsUri);
    if (top != null) return top;
    for (final p in photos) {
      final uri = safeGoogleAttributionUri(p.googleMapsUri);
      if (uri != null) return uri;
    }
    return null;
  }

  factory GooglePlacePhotosPayload.fromJson(Map<String, dynamic> json) {
    final rawPhotos = json['photos'];
    final parsedPhotos = <GooglePlacePhoto>[];
    if (rawPhotos is List) {
      for (final item in rawPhotos) {
        if (item is Map) {
          final photo = GooglePlacePhoto.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (photo.proxyUrl.isNotEmpty) {
            parsedPhotos.add(photo);
          }
        }
      }
    }

    return GooglePlacePhotosPayload(
      configured: _parseBool(json['configured'], fallback: false),
      placeId: _parseTrimmedString(json['placeId']),
      displayName: _parseTrimmedString(json['displayName']),
      googleMapsUri: _parseTrimmedString(json['googleMapsUri']),
      rating: _parseOptionalPositiveDouble(json['rating']),
      userRatingCount: _parseOptionalPositiveInt(json['userRatingCount']),
      photos: List<GooglePlacePhoto>.unmodifiable(parsedPhotos),
    );
  }
}
