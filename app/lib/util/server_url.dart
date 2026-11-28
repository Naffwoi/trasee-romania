/// URL handling for the backend server address (`trasee.skillfy.ro`).
library;

/// Normalises a server address into something usable as an API base URL, or
/// null when it cannot be made into one.
///
/// - A missing scheme is filled in with `https://` (e.g. `trasee.skillfy.ro`
///   becomes `https://trasee.skillfy.ro`), since Dio's `baseUrl` setter throws
///   on a hostless value.
/// - Trailing slashes are stripped so `"$serverUrl/api/v1"` never doubles up.
/// - A port and a path prefix are preserved: both are part of the address of a
///   self-hosted instance.
///
/// Returns null for empty input and for anything that still has no host after
/// normalisation, so callers can reject it before it reaches the api client.
String? normalizeServerUrl(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return null;

  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(value)) {
    value = 'https://$value';
  }

  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }

  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty) return null;
  return value;
}
