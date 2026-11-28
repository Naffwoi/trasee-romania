final RegExp _isoDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Resolves a stored satellite pass date setting to a concrete `YYYY-MM-DD`
/// date in UTC.
///
/// If [setting] already matches `YYYY-MM-DD`, it is returned unchanged.
/// Otherwise (e.g. `'default'`, empty, or malformed), returns yesterday in UTC.
String resolveSatelliteDate(String setting, [DateTime? now]) {
  if (_isoDatePattern.hasMatch(setting)) {
    return setting;
  }
  final yesterday = (now ?? DateTime.now()).toUtc().subtract(
    const Duration(days: 1),
  );
  final y = yesterday.year.toString().padLeft(4, '0');
  final m = yesterday.month.toString().padLeft(2, '0');
  final d = yesterday.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
