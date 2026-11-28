import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory _resolveLibDir() {
  final fromApp = Directory('lib');
  if (fromApp.existsSync()) return fromApp;
  final fromRoot = Directory('app/lib');
  if (fromRoot.existsSync()) return fromRoot;
  throw StateError(
    'lib directory not found from ${Directory.current.path}',
  );
}

bool _shouldSkip(String relativePosixPath) {
  if (relativePosixPath.endsWith('.g.dart') ||
      relativePosixPath.endsWith('.freezed.dart')) {
    return true;
  }
  final segments = relativePosixPath.split('/');
  if (segments.contains('vendor')) {
    return true;
  }
  final fileName = segments.last;
  if (fileName.startsWith('app_localizations') && fileName.endsWith('.dart')) {
    return true;
  }
  return false;
}

/// Replaces comments and string literal contents with spaces while preserving
/// newlines so line numbers and brace matching remain exact.
String _stripCommentsAndStrings(String source) {
  final out = StringBuffer();
  final len = source.length;
  var i = 0;

  while (i < len) {
    final c = source[i];
    final next = i + 1 < len ? source[i + 1] : '';

    // Line comment
    if (c == '/' && next == '/') {
      out.write('  ');
      i += 2;
      while (i < len && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }

    // Block comment (supports nesting in Dart)
    if (c == '/' && next == '*') {
      out.write('  ');
      i += 2;
      var depth = 1;
      while (i < len && depth > 0) {
        if (source[i] == '/' && i + 1 < len && source[i + 1] == '*') {
          depth++;
          out.write('  ');
          i += 2;
        } else if (source[i] == '*' && i + 1 < len && source[i + 1] == '/') {
          depth--;
          out.write('  ');
          i += 2;
        } else {
          out.write(source[i] == '\n' ? '\n' : ' ');
          i++;
        }
      }
      continue;
    }

    // Raw string r'...' / r"..." / r'''...''' / r"""..."""
    final isRaw = c == 'r' && (next == '\'' || next == '"');
    if (isRaw || c == '\'' || c == '"') {
      final quoteChar = isRaw ? next : c;
      if (isRaw) {
        out.write(' ');
        i++;
      }
      final isTriple =
          i + 2 < len && source[i + 1] == quoteChar && source[i + 2] == quoteChar;
      if (isTriple) {
        out.write('   ');
        i += 3;
        while (i < len) {
          if (source[i] == quoteChar &&
              i + 2 < len &&
              source[i + 1] == quoteChar &&
              source[i + 2] == quoteChar) {
            out.write('   ');
            i += 3;
            break;
          }
          out.write(source[i] == '\n' ? '\n' : ' ');
          i++;
        }
      } else {
        out.write(' ');
        i++;
        while (i < len) {
          final ch = source[i];
          if (!isRaw && ch == r'\' && i + 1 < len) {
            out.write(' ');
            out.write(source[i + 1] == '\n' ? '\n' : ' ');
            i += 2;
            continue;
          }
          if (ch == quoteChar) {
            out.write(' ');
            i++;
            break;
          }
          out.write(ch == '\n' ? '\n' : ' ');
          i++;
        }
      }
      continue;
    }

    out.write(c);
    i++;
  }

  return out.toString();
}

int _findMatchingBrace(String source, int openBraceIndex) {
  var depth = 0;
  for (var i = openBraceIndex; i < source.length; i++) {
    final ch = source[i];
    if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _lineNumberAt(String source, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < source.length; i++) {
    if (source.codeUnitAt(i) == 10) line++;
  }
  return line;
}

class _MethodBody {
  final String name;
  final int bodyStart;
  final int bodyEnd;

  const _MethodBody({
    required this.name,
    required this.bodyStart,
    required this.bodyEnd,
  });
}

bool _isIdentChar(int codeUnit) =>
    (codeUnit >= 65 && codeUnit <= 90) || // A-Z
    (codeUnit >= 97 && codeUnit <= 122) || // a-z
    (codeUnit >= 48 && codeUnit <= 57) || // 0-9
    codeUnit == 95 || // _
    codeUnit == 36; // $

bool _isWhitespace(int codeUnit) =>
    codeUnit == 32 || codeUnit == 9 || codeUnit == 10 || codeUnit == 13;

/// Extracts top-level private methods declared directly inside a class body.
/// [classOpenBrace] and [classCloseBrace] are indices in [stripped].
Map<String, _MethodBody> _extractPrivateMethods(
  String stripped,
  int classOpenBrace,
  int classCloseBrace,
  String className,
) {
  final methods = <String, _MethodBody>{};
  var i = classOpenBrace + 1;

  while (i < classCloseBrace) {
    while (i < classCloseBrace && _isWhitespace(stripped.codeUnitAt(i))) {
      i++;
    }
    if (i >= classCloseBrace) break;

    final memberStart = i;
    var parenDepth = 0;
    var bracketDepth = 0;
    var sawPlainEquals = false;
    var arrowPos = -1;
    var openBracePos = -1;
    var semicolonPos = -1;

    while (i < classCloseBrace) {
      final ch = stripped[i];
      if (ch == '(') {
        parenDepth++;
      } else if (ch == ')') {
        if (parenDepth > 0) parenDepth--;
      } else if (ch == '[') {
        bracketDepth++;
      } else if (ch == ']') {
        if (bracketDepth > 0) bracketDepth--;
      } else if (parenDepth == 0 && bracketDepth == 0) {
        if (ch == '=') {
          final next = i + 1 < classCloseBrace ? stripped[i + 1] : '';
          if (next == '>') {
            if (!sawPlainEquals && arrowPos == -1) {
              arrowPos = i;
              // Fast-forward to terminating `;` at depth 0.
              i += 2;
              var arrowBraceDepth = 0;
              var arrowParenDepth = 0;
              var arrowBracketDepth = 0;
              while (i < classCloseBrace) {
                final ac = stripped[i];
                if (ac == '{') {
                  arrowBraceDepth++;
                } else if (ac == '}') {
                  if (arrowBraceDepth > 0) arrowBraceDepth--;
                } else if (ac == '(') {
                  arrowParenDepth++;
                } else if (ac == ')') {
                  if (arrowParenDepth > 0) arrowParenDepth--;
                } else if (ac == '[') {
                  arrowBracketDepth++;
                } else if (ac == ']') {
                  if (arrowBracketDepth > 0) arrowBracketDepth--;
                } else if (ac == ';' &&
                    arrowBraceDepth == 0 &&
                    arrowParenDepth == 0 &&
                    arrowBracketDepth == 0) {
                  semicolonPos = i;
                  break;
                }
                i++;
              }
              break;
            }
          } else {
            sawPlainEquals = true;
          }
        } else if (ch == '{') {
          if (!sawPlainEquals) {
            openBracePos = i;
          }
          final closeBrace = _findMatchingBrace(stripped, i);
          if (closeBrace == -1) {
            i = classCloseBrace;
          } else {
            i = closeBrace + 1;
            if (!sawPlainEquals) {
              break;
            }
            continue;
          }
          break;
        } else if (ch == ';') {
          semicolonPos = i;
          break;
        }
      }
      i++;
    }

    int? headerEnd;
    int? bodyStart;
    int? bodyEnd;

    if (openBracePos != -1) {
      headerEnd = openBracePos;
      bodyStart = openBracePos + 1;
      bodyEnd = i - 1;
    } else if (arrowPos != -1 && semicolonPos != -1) {
      headerEnd = arrowPos;
      bodyStart = arrowPos + 2;
      bodyEnd = semicolonPos;
      i = semicolonPos + 1;
    } else if (semicolonPos != -1) {
      i = semicolonPos + 1;
      continue;
    } else {
      break;
    }

    final header = stripped.substring(memberStart, headerEnd);
    final methodName = _parsePrivateMethodName(header, className);
    if (methodName != null) {
      methods[methodName] = _MethodBody(
        name: methodName,
        bodyStart: bodyStart,
        bodyEnd: bodyEnd,
      );
    }
  }

  return methods;
}

/// Parses a private method name from a class member header (before `{` or `=>`).
/// Returns null for constructors, getters, setters, or public methods.
String? _parsePrivateMethodName(String header, String className) {
  // Strip constructor initializer list if present at top level (`: ...`).
  var depth = 0;
  var headerLimit = header.length;
  for (var i = 0; i < header.length; i++) {
    final ch = header[i];
    if (ch == '(' || ch == '[' || ch == '<') {
      depth++;
    } else if (ch == ')' || ch == ']' || ch == '>') {
      if (depth > 0) depth--;
    } else if (ch == ':' && depth == 0) {
      headerLimit = i;
      break;
    }
  }

  var end = headerLimit;
  while (end > 0 && _isWhitespace(header.codeUnitAt(end - 1))) {
    end--;
  }

  // Strip trailing async / async* / sync* modifier.
  final trimmed = header.substring(0, end);
  final modifierMatch = RegExp(
    r'(?:^|\s)(?:async\s*\*?|sync\s*\*)$',
  ).firstMatch(trimmed);
  if (modifierMatch != null) {
    end = modifierMatch.start;
    while (end > 0 && _isWhitespace(header.codeUnitAt(end - 1))) {
      end--;
    }
  }

  if (end == 0 || header[end - 1] != ')') {
    return null;
  }

  // Walk backwards across parameter list `(...)`.
  var parenDepth = 0;
  var paramOpen = -1;
  for (var i = end - 1; i >= 0; i--) {
    final ch = header[i];
    if (ch == ')') {
      parenDepth++;
    } else if (ch == '(') {
      parenDepth--;
      if (parenDepth == 0) {
        paramOpen = i;
        break;
      }
    }
  }
  if (paramOpen <= 0) return null;

  var nameEnd = paramOpen;
  while (nameEnd > 0 && _isWhitespace(header.codeUnitAt(nameEnd - 1))) {
    nameEnd--;
  }

  // Skip optional generic type parameters `<...>`.
  if (nameEnd > 0 && header[nameEnd - 1] == '>') {
    var angleDepth = 0;
    var foundOpen = false;
    for (var i = nameEnd - 1; i >= 0; i--) {
      final ch = header[i];
      if (ch == '>') {
        angleDepth++;
      } else if (ch == '<') {
        angleDepth--;
        if (angleDepth == 0) {
          nameEnd = i;
          foundOpen = true;
          break;
        }
      }
    }
    if (!foundOpen) return null;
    while (nameEnd > 0 && _isWhitespace(header.codeUnitAt(nameEnd - 1))) {
      nameEnd--;
    }
  }

  var nameStart = nameEnd;
  while (nameStart > 0 && _isIdentChar(header.codeUnitAt(nameStart - 1))) {
    nameStart--;
  }
  if (nameStart == nameEnd) return null;

  final name = header.substring(nameStart, nameEnd);
  if (!name.startsWith('_') || name == className) return null;

  // Reject setters (`set _foo(...)`) and named constructors (`Class._foo(...)`).
  var beforeName = nameStart;
  while (beforeName > 0 && _isWhitespace(header.codeUnitAt(beforeName - 1))) {
    beforeName--;
  }
  if (beforeName > 0 && header[beforeName - 1] == '.') {
    return null;
  }
  var prevWordStart = beforeName;
  while (prevWordStart > 0 &&
      _isIdentChar(header.codeUnitAt(prevWordStart - 1))) {
    prevWordStart--;
  }
  final prevWord = header.substring(prevWordStart, beforeName);
  if (prevWord == 'set' || prevWord == 'get') {
    return null;
  }

  return name;
}

/// Finds calls to same-class private methods (`_foo(...)` or `this._foo(...)`)
/// inside [body].
Iterable<String> _findSameClassPrivateCalls(String body) sync* {
  final callRegex = RegExp(
    r'(_[A-Za-z0-9_$]*)\s*(?:<[A-Za-z0-9_$.,?\s]+>)?\s*\(',
  );
  for (final match in callRegex.allMatches(body)) {
    final start = match.start;
    if (start > 0 && _isIdentChar(body.codeUnitAt(start - 1))) {
      continue;
    }

    var before = start;
    while (before > 0 && _isWhitespace(body.codeUnitAt(before - 1))) {
      before--;
    }

    if (before > 0 && body[before - 1] == '.') {
      var dotBefore = before - 1;
      while (dotBefore > 0 && _isWhitespace(body.codeUnitAt(dotBefore - 1))) {
        dotBefore--;
      }
      var wordStart = dotBefore;
      while (wordStart > 0 && _isIdentChar(body.codeUnitAt(wordStart - 1))) {
        wordStart--;
      }
      final receiver = body.substring(wordStart, dotBefore);
      if (receiver != 'this') continue;
      if (wordStart > 0 && body[wordStart - 1] == '.') continue;
    }

    yield match.group(1)!;
  }
}

void main() {
  test('ConsumerState.dispose() never accesses ref.', () {
    final libDir = _resolveLibDir();
    final libRootPath = libDir.uri.toFilePath();

    final files = libDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    expect(files, isNotEmpty);

    final consumerClassRegex = RegExp(
      r'\bclass\s+(\w+)(?:\s*<[^>]*>)?\s+extends\s+ConsumerState\b',
    );
    final disposeHeaderRegex = RegExp(
      r'\bvoid\s+dispose\s*\(\s*\)\s*(?:async\s*)?\{',
    );
    final superDisposeRegex = RegExp(r'\bsuper\s*\.\s*dispose\s*\(\s*\)');
    final refAccessRegex = RegExp(r'\bref\s*\.');
    final refOpRegex = RegExp(
      r'\bref\s*\.\s*(?:read|watch|listen|invalidate|refresh)\b',
    );

    final violations = <String>[];

    for (final file in files) {
      final fullPath = file.uri.toFilePath();
      final relPath = fullPath.startsWith(libRootPath)
          ? fullPath.substring(libRootPath.length)
          : file.path.replaceAll('\\', '/');

      if (_shouldSkip(relPath)) continue;

      final rawSource = file.readAsStringSync();
      if (!rawSource.contains('ConsumerState')) continue;

      final stripped = _stripCommentsAndStrings(rawSource);
      final rawLines = rawSource.split('\n');

      for (final classMatch in consumerClassRegex.allMatches(stripped)) {
        final className = classMatch.group(1)!;
        final classOpenBrace = stripped.indexOf('{', classMatch.end);
        if (classOpenBrace == -1) continue;
        final classCloseBrace = _findMatchingBrace(stripped, classOpenBrace);
        if (classCloseBrace == -1) continue;

        final classBody = stripped.substring(classOpenBrace, classCloseBrace + 1);
        final privateMethods = _extractPrivateMethods(
          stripped,
          classOpenBrace,
          classCloseBrace,
          className,
        );

        for (final disposeMatch in disposeHeaderRegex.allMatches(classBody)) {
          final methodOpenBrace =
              classOpenBrace + disposeMatch.end - 1;
          final methodCloseBrace = _findMatchingBrace(stripped, methodOpenBrace);
          if (methodCloseBrace == -1) continue;

          var searchEnd = methodCloseBrace;
          final methodSlice = stripped.substring(
            methodOpenBrace + 1,
            methodCloseBrace,
          );
          final superMatch = superDisposeRegex.firstMatch(methodSlice);
          if (superMatch != null) {
            searchEnd = methodOpenBrace + 1 + superMatch.start;
          }

          final bodyToCheck = stripped.substring(methodOpenBrace + 1, searchEnd);
          for (final refMatch in refAccessRegex.allMatches(bodyToCheck)) {
            final absOffset = methodOpenBrace + 1 + refMatch.start;
            final lineNum = _lineNumberAt(stripped, absOffset);
            final lineText =
                lineNum - 1 < rawLines.length ? rawLines[lineNum - 1].trim() : '';
            violations.add('lib/$relPath:$lineNum: $lineText');
          }

          // Transitively inspect same-class private methods called from dispose().
          final visited = <String>{};
          final queue = <({String name, List<String> chain})>[];
          for (final called in _findSameClassPrivateCalls(methodSlice)) {
            if (privateMethods.containsKey(called) && visited.add(called)) {
              queue.add((name: called, chain: ['dispose()', '$called()']));
            }
          }

          while (queue.isNotEmpty) {
            final current = queue.removeAt(0);
            final method = privateMethods[current.name]!;
            final helperBody = stripped.substring(
              method.bodyStart,
              method.bodyEnd,
            );

            for (final refMatch in refOpRegex.allMatches(helperBody)) {
              final absOffset = method.bodyStart + refMatch.start;
              final lineNum = _lineNumberAt(stripped, absOffset);
              final lineText = lineNum - 1 < rawLines.length
                  ? rawLines[lineNum - 1].trim()
                  : '';
              violations.add(
                'lib/$relPath:$lineNum: $lineText '
                '(via ${current.chain.join(' -> ')})',
              );
            }

            for (final called in _findSameClassPrivateCalls(helperBody)) {
              if (privateMethods.containsKey(called) && visited.add(called)) {
                queue.add((
                  name: called,
                  chain: [...current.chain, '$called()'],
                ));
              }
            }
          }
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'Riverpod 3 forbids reading/invalidating `ref` inside `ConsumerState.dispose()` '
          '(directly or via private helper methods). '
          'Cache dependencies or ProviderContainer in initState/didChangeDependencies instead.\n'
          'Violations:\n${violations.join('\n')}',
    );
  });
}
