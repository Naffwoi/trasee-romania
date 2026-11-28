import 'package:hiiko/i18n/app_localizations.dart';

enum TrailMarkingShape { band, cross, triangle, dot }

enum TrailMarkingColor { red, yellow, blue, green, black, orange, white }

class TrailMarking {
  final TrailMarkingShape shape;
  final TrailMarkingColor color;

  const TrailMarking({required this.shape, required this.color});

  @override
  bool operator ==(Object other) =>
      other is TrailMarking && other.shape == shape && other.color == color;

  @override
  int get hashCode => Object.hash(shape, color);
}

const Map<String, TrailMarkingShape> _kShapeTokens = {
  'banda': TrailMarkingShape.band,
  'band': TrailMarkingShape.band,
  'stripe': TrailMarkingShape.band,
  'cruce': TrailMarkingShape.cross,
  'crucea': TrailMarkingShape.cross,
  'cross': TrailMarkingShape.cross,
  'triunghi': TrailMarkingShape.triangle,
  'triunghiul': TrailMarkingShape.triangle,
  'triangle': TrailMarkingShape.triangle,
  'punct': TrailMarkingShape.dot,
  'punctul': TrailMarkingShape.dot,
  'dot': TrailMarkingShape.dot,
};

const Map<String, TrailMarkingColor> _kColorTokens = {
  'rosu': TrailMarkingColor.red,
  'rosie': TrailMarkingColor.red,
  'rosii': TrailMarkingColor.red,
  'red': TrailMarkingColor.red,
  'galben': TrailMarkingColor.yellow,
  'galbena': TrailMarkingColor.yellow,
  'galbene': TrailMarkingColor.yellow,
  'yellow': TrailMarkingColor.yellow,
  'albastru': TrailMarkingColor.blue,
  'albastra': TrailMarkingColor.blue,
  'albastre': TrailMarkingColor.blue,
  'blue': TrailMarkingColor.blue,
  'verde': TrailMarkingColor.green,
  'verzi': TrailMarkingColor.green,
  'green': TrailMarkingColor.green,
  'negru': TrailMarkingColor.black,
  'neagra': TrailMarkingColor.black,
  'negre': TrailMarkingColor.black,
  'black': TrailMarkingColor.black,
  'portocaliu': TrailMarkingColor.orange,
  'portocalie': TrailMarkingColor.orange,
  'portocalii': TrailMarkingColor.orange,
  'orange': TrailMarkingColor.orange,
  'alb': TrailMarkingColor.white,
  'alba': TrailMarkingColor.white,
  'albe': TrailMarkingColor.white,
  'white': TrailMarkingColor.white,
};

final RegExp _kWordPattern = RegExp(r'[a-z]+');

String _foldRomanianAscii(String input) {
  final buf = StringBuffer();
  for (final rune in input.toLowerCase().runes) {
    switch (rune) {
      case 0x0103: // ă
      case 0x00E2: // â
        buf.write('a');
      case 0x00EE: // î
        buf.write('i');
      case 0x0219: // ș
      case 0x015F: // ş
        buf.write('s');
      case 0x021B: // ț
      case 0x0163: // ţ
        buf.write('t');
      default:
        buf.writeCharCode(rune);
    }
  }
  return buf.toString();
}

TrailMarking? trailMarkingFromTags(List<String> tags) {
  for (final rawTag in tags) {
    final normalized = _foldRomanianAscii(rawTag);
    if (normalized.isEmpty) continue;

    TrailMarkingShape? shape;
    TrailMarkingColor? foregroundColor;
    var sawWhite = false;

    for (final match in _kWordPattern.allMatches(normalized)) {
      final token = match.group(0)!;
      shape ??= _kShapeTokens[token];
      final color = _kColorTokens[token];
      if (color != null) {
        if (color == TrailMarkingColor.white) {
          sawWhite = true;
        } else {
          foregroundColor ??= color;
        }
      }
    }

    final resolvedColor =
        foregroundColor ?? (sawWhite ? TrailMarkingColor.white : null);
    if (shape != null && resolvedColor != null) {
      return TrailMarking(shape: shape, color: resolvedColor);
    }
  }
  return null;
}

String markingLabel(AppLocalizations l10n, TrailMarking m) =>
    l10n.marking_label(m.shape.name, m.color.name);

String markingFollow(AppLocalizations l10n, TrailMarking m) =>
    l10n.marking_follow(m.shape.name, m.color.name);
