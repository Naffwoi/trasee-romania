import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'api_error.freezed.dart';
part 'api_error.g.dart';

@Freezed()
abstract class ApiError with _$ApiError {
  const factory ApiError({required String message, required dynamic detail}) =
      _ApiError;

  factory ApiError.fromJson(Map<String, dynamic> json) =>
      _$ApiErrorFromJson(json);
}

/// Unified backend/proxy error envelope `{code, message, details?, retryAfterSec?}`.
///
/// Supports both the Wave C unified envelope and legacy Go (`error`),
/// PocketBase (`data`), and SvelteKit (`detail`) shapes during the additive
/// transition window.
class ApiErrorEnvelope {
  const ApiErrorEnvelope({
    required this.code,
    required this.message,
    this.details,
    this.retryAfterSec,
    this.hasExplicitMessage = false,
  });

  final String code;
  final String message;
  final Map<String, dynamic>? details;
  final int? retryAfterSec;

  /// Whether the source JSON object carried an explicit non-empty `message`
  /// string (as opposed to a synthesized status fallback or non-JSON body).
  final bool hasExplicitMessage;

  /// Extracts a PocketBase/validation field error code from [details] across
  /// unified (`details[field]['code']`), PocketBase (`data[field]['code']`),
  /// and legacy SvelteKit (`detail['data'][field]['code']`) shapes.
  String? fieldErrorCode(String field) {
    final d = details;
    if (d == null) return null;
    final direct = d[field];
    if (direct is Map) {
      final code = _nonEmptyString(direct['code']);
      if (code != null) return code;
    }
    final nestedData = d['data'];
    if (nestedData is Map) {
      final entry = nestedData[field];
      if (entry is Map) {
        return _nonEmptyString(entry['code']);
      }
    }
    return null;
  }

  /// Extracts `details['missing']` as a trimmed list of consent document names.
  List<String> get missingConsents {
    final raw = details?['missing'];
    if (raw is! List) return const [];
    return List<String>.unmodifiable(
      raw
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty),
    );
  }

  factory ApiErrorEnvelope.fromJson(Object? json, {int? status}) {
    Map<String, dynamic>? map;
    if (json is Map<String, dynamic>) {
      map = json;
    } else if (json is Map) {
      map = json.map((k, v) => MapEntry(k.toString(), v));
    } else if (json is String && json.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(json);
        if (decoded is Map) {
          map = decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {
        map = null;
      }
    }

    if (map == null) {
      return ApiErrorEnvelope(
        code: _codeForStatus(status),
        message: json is String ? json.trim() : '',
      );
    }

    final rawCode = _nonEmptyString(map['code']) ??
        _nonEmptyString(map['error']) ??
        _codeForStatus(status ?? _asInt(map['status']));

    final explicitMessage = _nonEmptyString(map['message']);
    final rawMessage = explicitMessage ??
        _nonEmptyString(map['error']) ??
        rawCode;

    final details = _extractDetails(map['details']) ??
        _extractDetails(map['data']) ??
        _extractDetails(map['detail']);

    final retryAfterSec =
        _asInt(map['retryAfterSec']) ?? _asInt(map['retry_after']);

    return ApiErrorEnvelope(
      code: rawCode,
      message: rawMessage,
      details: details,
      retryAfterSec: retryAfterSec,
      hasExplicitMessage: explicitMessage != null,
    );
  }

  static ApiErrorEnvelope? fromDio(DioException e) {
    final res = e.response;
    if (res == null) return null;

    final parsed = ApiErrorEnvelope.fromJson(
      res.data,
      status: res.statusCode,
    );
    if (parsed.retryAfterSec == null) {
      final headerVal = res.headers.value('retry-after');
      final headerSecs = int.tryParse(headerVal?.trim() ?? '');
      if (headerSecs != null && headerSecs > 0) {
        return ApiErrorEnvelope(
          code: parsed.code,
          message: parsed.message,
          details: parsed.details,
          retryAfterSec: headerSecs,
          hasExplicitMessage: parsed.hasExplicitMessage,
        );
      }
    }
    return parsed;
  }

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static Map<String, dynamic>? _extractDetails(Object? value) {
    if (value is Map<String, dynamic>) {
      return value.isEmpty ? null : value;
    }
    if (value is Map) {
      if (value.isEmpty) return null;
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    if (value is List && value.isNotEmpty) {
      return <String, dynamic>{'issues': value};
    }
    return null;
  }

  static String _codeForStatus(int? status) {
    switch (status) {
      case 400:
        return 'bad_request';
      case 401:
        return 'unauthorized';
      case 403:
        return 'forbidden';
      case 404:
        return 'not_found';
      case 409:
        return 'conflict';
      case 429:
        return 'rate_limited';
      default:
        if (status != null && status >= 500) return 'internal_error';
        return 'unknown_error';
    }
  }
}
