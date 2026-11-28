import 'package:url_launcher/url_launcher.dart';

/// Romania's national Salvamont dispatch phone number (`0725 826 668`).
const String kSalvamontNationalPhone = '+40725826668';

/// Human-readable display format for Romania's national Salvamont dispatch.
const String kSalvamontNationalDisplay = '0725 826 668';

/// Emergency number `112`.
const String kEmergency112Phone = '112';

/// Launches the platform dialer for [number], safely ignoring failures on
/// devices/simulators without phone capability.
Future<bool> dialPhone(
  String number, {
  Future<bool> Function(Uri uri)? launcher,
}) async {
  final trimmed = number.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri(scheme: 'tel', path: trimmed);
  try {
    return await (launcher ?? launchUrl)(uri);
  } catch (_) {
    // Ignore on simulators/devices without dialer capability.
    return false;
  }
}
