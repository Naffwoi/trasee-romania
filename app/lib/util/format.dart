import 'package:intl/intl.dart';
import 'package:hiiko/models/trail_summary.dart';

/// Memoized [DateFormat]s keyed by locale. Constructing a `DateFormat`
/// resolves the locale's full pattern data — doing that inside every list
/// item's `build()` (per card, per rebuild, during scroll) was pure waste;
/// the set of live locales is one, or two around a locale switch.
final Map<String, DateFormat> _yMMMMdCache = {};
final Map<String, DateFormat> _yMMMdCache = {};

DateFormat dateFormatYMMMMd(String locale) =>
    _yMMMMdCache.putIfAbsent(locale, () => DateFormat.yMMMMd(locale));

DateFormat dateFormatYMMMd(String locale) =>
    _yMMMdCache.putIfAbsent(locale, () => DateFormat.yMMMd(locale));

/// Drops epoch/Go zero dates (`0001-01-01` / `<= 1971`) so unrecorded import
/// timestamps never render as `"1 ian. 1"`.
DateTime? sanitizeTrailDate(DateTime? dt) =>
    (dt == null || dt.toUtc().year <= 1971) ? null : dt;

/// The single app-side display rule: show `movingDuration` when it is
/// present and positive, otherwise fall back to `duration`. A zero moving
/// time is not treated as a value (matches
/// `web/src/lib/util/format_util.ts`'s `trailDisplayDuration`, so the two
/// platforms never disagree about which value is shown).
///
/// [TrailSummary] rather than [Trail] so this compiles against every call
/// site: `trail_card.dart`/`trail_list_item.dart` hold a `TrailSummary`
/// (which may be a search-result summary with no moving-time concept, hence
/// `TrailSummary.movingDuration` defaulting to null), while `trail_panel.dart`
/// holds a `Trail` (a `TrailSummary` subtype). Nothing may write
/// `movingDuration` from a GPX recompute — it is a session-only field.
double? trailDisplayDuration(TrailSummary trail) {
  final movingDuration = trail.movingDuration;
  if (movingDuration != null && movingDuration > 0) {
    return movingDuration;
  }
  return trail.duration;
}

/// Groups integer digits using a plain space every three digits (`1 420`).
String formatGroupedInt(int value) {
  final neg = value < 0;
  final digits = value.abs().toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  return neg ? '-$grouped' : grouped;
}

String _resolveLocaleTag(String? locale) {
  final raw = (locale ?? 'ro').trim().toLowerCase();
  if (raw.isEmpty) return 'ro';
  return raw;
}

bool _usesCommaDecimal(String localeTag) {
  return !localeTag.startsWith('en');
}

/// Formats a signed or unsigned decimal number with up to [maxDecimals]
/// digits, trimming trailing zeros unless [fixedDecimals] is true.
String formatDecimal(
  num value, {
  int maxDecimals = 1,
  bool fixedDecimals = false,
  String? locale,
}) {
  if (!value.isFinite) return '-';
  final localeTag = _resolveLocaleTag(locale);
  final useComma = _usesCommaDecimal(localeTag);
  final factor = _pow10(maxDecimals);
  final scaled = (value * factor).round();
  final neg = scaled < 0;
  final absScaled = scaled.abs();
  final whole = absScaled ~/ factor;
  var frac = absScaled % factor;

  final wholeStr = formatGroupedInt(whole);
  final sign = neg && (whole > 0 || frac > 0) ? '-' : '';
  if (maxDecimals <= 0 || (!fixedDecimals && frac == 0)) {
    return '$sign$wholeStr';
  }
  var fracStr = frac.toString().padLeft(maxDecimals, '0');
  if (!fixedDecimals) {
    fracStr = fracStr.replaceFirst(RegExp(r'0+$'), '');
  }
  final sep = useComma ? ',' : '.';
  return '$sign$wholeStr$sep$fracStr';
}

int _pow10(int exp) {
  var result = 1;
  for (var i = 0; i < exp; i++) {
    result *= 10;
  }
  return result;
}

String formatDistance(
  double? meters, {
  String unit = 'metric',
  int? fractionDigits,
  String? locale,
  bool asciiDot = false,
}) {
  if (meters == null || !meters.isFinite) {
    return '-';
  }

  final localeTag = _resolveLocaleTag(locale);
  if (unit == 'metric') {
    if (meters >= 1000) {
      final km = meters / 1000;
      if (fractionDigits != null) {
        if (asciiDot) {
          return '${km.toStringAsFixed(fractionDigits)} km';
        }
        return '${formatDecimal(km, maxDecimals: fractionDigits, fixedDecimals: true, locale: localeTag)} km';
      }
      if (km >= 100) {
        return '${formatGroupedInt(km.round())} km';
      }
      return '${formatDecimal(km, maxDecimals: 1, locale: localeTag)} km';
    }
    return '${formatGroupedInt(meters.round())} m';
  }

  const double milesConversion = 0.000621371;
  final miles = meters * milesConversion;
  final digits = fractionDigits ?? 1;
  final formatted = formatDecimal(
    miles,
    maxDecimals: digits,
    fixedDecimals: fractionDigits != null,
    locale: locale ?? 'en',
  );
  return '$formatted mi';
}

/// Formats geographic coordinates as invariant dot-decimal degrees with
/// [decimals] fixed fractional digits (e.g. `45.41800, 25.53100`), matching
/// international GPS/Salvamont conventions regardless of UI locale.
String formatCoordinates(
  double lat,
  double lon, {
  int decimals = 5,
  String separator = ', ',
}) {
  if (!lat.isFinite || !lon.isFinite) return '-';
  return '${lat.toStringAsFixed(decimals)}$separator${lon.toStringAsFixed(decimals)}';
}

String formatDistanceKm(
  double? meters, {
  String locale = 'ro',
  String unit = 'metric',
}) => formatDistance(meters, unit: unit, locale: locale);

String formatElevation(double? meters, {String unit = 'metric'}) {
  if (meters == null || !meters.isFinite) {
    return '-';
  }

  if (unit == 'metric') {
    return '${formatGroupedInt(meters.round())} m';
  }
  final feet = meters * 3.28084;
  return '${formatGroupedInt(feet.round())} ft';
}

/// Formats a trail or activity duration from [seconds] as `"2 h 38"`, `"4 h"`,
/// or `"45 min"`.
String formatDurationSeconds(num? seconds) {
  if (seconds == null || !seconds.isFinite) return '-';
  if (seconds <= 0) return '0 min';
  final totalMin = (seconds / 60).round();
  final clampedMin = totalMin < 1 ? 1 : totalMin;
  final h = clampedMin ~/ 60;
  final m = clampedMin % 60;
  if (h > 0 && m > 0) return '$h h ${m.toString().padLeft(2, '0')}';
  if (h > 0) return '$h h';
  return '$m min';
}

/// Formats a [Duration] using [formatDurationSeconds] (`"2 h 38"`, `"4 h"`,
/// `"45 min"`).
String formatDuration(Duration? d) {
  if (d == null) return '-';
  return formatDurationSeconds(d.inSeconds);
}

/// Formats an elapsed [Duration] as a stopwatch string.
///
/// Hours are shown only when > 0 ("H:MM:SS"); otherwise "MM:SS". Minutes and
/// seconds are always zero-padded to two digits (CONTEXT format spec).
String formatElapsed(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? "$h:$mm:$ss" : "$mm:$ss";
}

/// Formats an elapsed [Duration] for active navigation (`0:00` under 1 hour,
/// `H:MM:SS` once hours >= 1). Clamps negative durations to `0:00`.
String formatNavElapsed(Duration d) {
  final clamped = d.isNegative ? Duration.zero : d;
  final h = clamped.inHours;
  final m = clamped.inMinutes.remainder(60);
  final s = clamped.inSeconds.remainder(60);
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) {
    final mm = m.toString().padLeft(2, '0');
    return '$h:$mm:$ss';
  }
  return '$m:$ss';
}

/// Formats [dt] as a zero-padded 24-hour clock string (`"HH:MM"`).
String formatClock(DateTime dt) =>
    '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

/// Formats [dt] as `"HH:MM"` rounded to the nearest minute so pills and cards
/// agree.
String formatClockRounded(DateTime dt) {
  final rounded = dt.second >= 30
      ? dt.add(Duration(seconds: 60 - dt.second))
      : dt;
  return formatClock(rounded);
}

const int _kb = 1024;
const int _mb = _kb * 1024;
const int _gb = _mb * 1024;

/// Formats [bytes] as a human-readable string using 1024-based unit steps.
///
/// Human-readable byte formatting for the region tile repository's disk
/// usage displays.
///
/// Convention per `24-UI-SPEC.md`: one decimal place, unit steps at
/// KB/MB/GB (e.g. "45 MB", "2.4 GB"); a bare `'$bytes B'` below 1 KB (no
/// decimal -- a byte count is already an exact integer).
String formatBytes(int bytes) {
  if (bytes >= _gb) return '${(bytes / _gb).toStringAsFixed(1)} GB';
  if (bytes >= _mb) return '${(bytes / _mb).toStringAsFixed(1)} MB';
  if (bytes >= _kb) return '${(bytes / _kb).toStringAsFixed(1)} KB';
  return '$bytes B';
}

// ---------------------------------------------------------------------------
// Rich text → plain text
//
// Port of `formatHTMLAsText`/`formatHTMLAsTextPreview` from
// `web/src/lib/util/format_util.ts`, kept string-for-string identical (the web
// tests in `format_util.test.ts` are mirrored in `test/util/format_test.dart`)
// so a description previewed on both platforms cuts at the same character.
//
// Deliberately not `package:html`: a parser would normalise whitespace and
// repair torn markup differently, and the two platforms would then disagree
// about what the first N characters of a description are.
// ---------------------------------------------------------------------------

const _blockTags =
    'address|article|aside|blockquote|div|figure|footer|h[1-6]|header|li|main|'
    'nav|ol|p|pre|section|table|td|th|tr|ul';

final _scriptStyleRegex = RegExp(
  r'<(script|style)\b[^>]*>[\s\S]*?</\1\s*>',
  caseSensitive: false,
);
final _brRegex = RegExp(r'<br\s*/?>', caseSensitive: false);
final _blockTagRegex = RegExp(
  '</?(?:$_blockTags)(?:\\s[^>]*)?/?>',
  caseSensitive: false,
);
// Attribute values may contain ">", so match quoted runs explicitly
final _tagRegex = RegExp('<(?:[^>"\']|"[^"]*"|\'[^\']*\')*>');
final _entityRegex = RegExp(r'&(#\d+|#[xX][0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);');

final _crlfRegex = RegExp(r'\r\n?');
final _trailingSpaceRegex = RegExp(r'[ \t]+\n');
final _leadingSpaceRegex = RegExp(r'\n[ \t]+');
final _blankLinesRegex = RegExp(r'\n{3,}');
final _runOfSpacesRegex = RegExp(r'[ \t]{2,}');

const _namedEntities = <String, String>{
  'amp': '&',
  'apos': "'",
  'gt': '>',
  'lt': '<',
  'nbsp': ' ',
  'quot': '"',
};

/// Single pass, so a decoded "&amp;lt;" stays as the literal text "&lt;".
String _decodeEntities(String text) {
  return text.replaceAllMapped(_entityRegex, (match) {
    final entity = match[0]!;
    final body = match[1]!;
    if (body.startsWith('#')) {
      final isHex = body[1] == 'x' || body[1] == 'X';
      final codePoint = isHex
          ? int.tryParse(body.substring(2), radix: 16)
          : int.tryParse(body.substring(1));
      if (codePoint == null ||
          codePoint < 0 ||
          codePoint > 0x10ffff ||
          (codePoint >= 0xd800 && codePoint <= 0xdfff)) {
        return entity;
      }
      return String.fromCharCode(codePoint);
    }
    return _namedEntities[body.toLowerCase()] ?? entity;
  });
}

/// Converts rich text to plain text.
String formatHtmlAsText(String? html) {
  if (html == null || html.isEmpty) {
    return '';
  }

  return _decodeEntities(
        html
            .replaceAll(_scriptStyleRegex, '')
            .replaceAll(_brRegex, '\n')
            .replaceAll(_blockTagRegex, '\n')
            .replaceAll(_tagRegex, ''),
      )
      .replaceAll(_crlfRegex, '\n')
      .replaceAll(_trailingSpaceRegex, '\n')
      .replaceAll(_leadingSpaceRegex, '\n')
      .replaceAll(_blankLinesRegex, '\n\n')
      .replaceAll(_runOfSpacesRegex, '  ')
      .trim();
}

/// Plain-text preview of rich text, truncated to [maxLength] characters.
///
/// Truncating the HTML itself would tear tags in half (web #1128 — the same
/// bug the profile bio had). Counts code points via [String.runes] so the
/// cutoff never splits an astral character such as an emoji.
({String text, bool truncated}) formatHtmlAsTextPreview(
  String? html,
  int maxLength,
) {
  final text = formatHtmlAsText(html);
  final characters = text.runes.toList();

  if (characters.length <= maxLength) {
    return (text: text, truncated: false);
  }

  return (
    text: String.fromCharCodes(characters.take(maxLength)),
    truncated: true,
  );
}

/// The username in a profile handle: `@alice` or `@alice@example.com` gives
/// `alice`.
String usernameFromHandle(String handle) =>
    handle.replaceFirst('@', '').split('@').first;
