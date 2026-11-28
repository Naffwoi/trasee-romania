DateTime? liveParseOptionalDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}

String? liveParseOptionalString(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

/// Resolves relative backend file paths (e.g. `/api/v1/files/...`) against
/// [serverBaseUrl] origin so Flutter's `Image.network` receives a full URL.
String? resolveLivePhotoUrl(String? rawUrl, {String? serverBaseUrl}) {
  final raw = rawUrl?.trim();
  if (raw == null || raw.isEmpty) return null;
  if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
  final base = serverBaseUrl?.trim();
  if (base == null || base.isEmpty) return null;
  final baseUri = Uri.tryParse(base);
  if (baseUri == null ||
      !baseUri.hasScheme ||
      baseUri.host.isEmpty ||
      baseUri.host.contains('unknown-server.local')) {
    return null;
  }
  return baseUri.resolve(raw).toString();
}

double liveParseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final val = raw.toDouble();
    return val.isFinite ? val : fallback;
  }
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return fallback;
}

double? liveParseOptionalDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final val = raw.toDouble();
    return val.isFinite ? val : null;
  }
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final parsed = double.tryParse(text);
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

int liveParseInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : fallback;
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? liveParseOptionalInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : null;
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }
  return null;
}

bool liveParseBool(Object? raw, [bool fallback = false]) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}
