import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/util/app_config.dart';

/// Base exception for typed failures returned by `/api/v1/account/*` and
/// `/api/v1/legal/*` endpoints.
class AccountApiException implements Exception {
  const AccountApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'AccountApiException($statusCode): $message';
}

/// Thrown when an account endpoint returns HTTP 401.
class UnauthenticatedException extends AccountApiException {
  const UnauthenticatedException([super.message = 'Authentication required'])
    : super(statusCode: 401);
}

/// Thrown when `PUT /account/emergency` is rejected with HTTP 409
/// `{"error": "consent_required"}` because `medical_notes` was supplied
/// without an active `emergency_data` consent.
class ConsentRequiredException extends AccountApiException {
  const ConsentRequiredException([
    super.message = 'Explicit emergency_data consent is required',
  ]) : super(statusCode: 409);
}

/// Thrown when `POST /account/delete` is rejected with HTTP 403
/// `{"error": "reauth_required"}` because an OAuth-only account needs a recent
/// sign-in before deletion.
class ReauthRequiredException extends AccountApiException {
  const ReauthRequiredException([
    super.message = 'Recent sign-in required before deleting account',
  ]) : super(statusCode: 403);
}

/// Thrown when `POST /account/delete` is rejected with HTTP 400
/// `{"error": "invalid_password"}` because the supplied password is wrong.
class InvalidPasswordException extends AccountApiException {
  const InvalidPasswordException([super.message = 'Invalid password'])
    : super(statusCode: 400);
}

/// Parses the comma-separated document names from an `X-Consent-Required`
/// response header (matched case-insensitively via Dio's [Headers]).
List<String> parseConsentRequiredHeader(Headers headers) {
  final values = headers['x-consent-required'];
  if (values == null || values.isEmpty) return const [];
  return values
      .expand((value) => value.split(','))
      .map((entry) => entry.trim())
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
}

@immutable
class AccountProfile {
  const AccountProfile({
    required this.id,
    required this.email,
    required this.verified,
    required this.displayName,
    required this.phone,
    required this.city,
    required this.language,
    required this.experienceLevel,
    this.avatarUrl,
    this.created,
    this.missingConsents = const [],
  });

  final String id;
  final String email;
  final bool verified;
  final String displayName;
  final String phone;
  final String city;
  final String language;
  final String experienceLevel;
  final String? avatarUrl;
  final DateTime? created;
  final List<String> missingConsents;

  factory AccountProfile.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created'];
    final missingRaw = json['missing_consents'];
    final missingConsents = missingRaw is List
        ? List<String>.unmodifiable(
            missingRaw
                .whereType<String>()
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty),
          )
        : const <String>[];
    return AccountProfile(
      id: json['id'] as String? ?? '',
      email: json['email'] as String? ?? '',
      verified: json['verified'] as bool? ?? false,
      displayName: json['display_name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      city: json['city'] as String? ?? '',
      language: json['language'] as String? ?? '',
      experienceLevel: json['experience_level'] as String? ?? '',
      avatarUrl: json['avatar_url'] as String?,
      created: createdRaw is String && createdRaw.isNotEmpty
          ? DateTime.tryParse(createdRaw)
          : null,
      missingConsents: missingConsents,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccountProfile &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          email == other.email &&
          verified == other.verified &&
          displayName == other.displayName &&
          phone == other.phone &&
          city == other.city &&
          language == other.language &&
          experienceLevel == other.experienceLevel &&
          avatarUrl == other.avatarUrl &&
          created == other.created &&
          listEquals(missingConsents, other.missingConsents);

  @override
  int get hashCode => Object.hash(
    id,
    email,
    verified,
    displayName,
    phone,
    city,
    language,
    experienceLevel,
    avatarUrl,
    created,
    Object.hashAll(missingConsents),
  );
}

@immutable
class EmergencyContact {
  const EmergencyContact({
    required this.name,
    required this.phone,
    required this.relation,
    this.medicalNotes = '',
  });

  final String name;
  final String phone;
  final String relation;
  final String medicalNotes;

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        name: json['name'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        relation: json['relation'] as String? ?? '',
        medicalNotes: json['medical_notes'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
    'relation': relation,
    'medical_notes': medicalNotes,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EmergencyContact &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          phone == other.phone &&
          relation == other.relation &&
          medicalNotes == other.medicalNotes;

  @override
  int get hashCode => Object.hash(name, phone, relation, medicalNotes);
}

@immutable
class ConsentRecord {
  const ConsentRecord({
    required this.document,
    required this.version,
    required this.acceptedAt,
  });

  final String document;
  final String version;
  final DateTime acceptedAt;

  factory ConsentRecord.fromJson(Map<String, dynamic> json) {
    final acceptedRaw = json['accepted_at'];
    return ConsentRecord(
      document: json['document'] as String? ?? '',
      version: json['version'] as String? ?? '',
      acceptedAt: acceptedRaw is String && acceptedRaw.isNotEmpty
          ? DateTime.tryParse(acceptedRaw) ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
          : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConsentRecord &&
          runtimeType == other.runtimeType &&
          document == other.document &&
          version == other.version &&
          acceptedAt == other.acceptedAt;

  @override
  int get hashCode => Object.hash(document, version, acceptedAt);
}

@immutable
class LegalDocument {
  const LegalDocument({
    required this.document,
    required this.version,
    required this.title,
    required this.bodyMd,
  });

  final String document;
  final String version;
  final String title;
  final String bodyMd;

  bool get isDraft => version.endsWith('-draft');

  factory LegalDocument.fromJson(Map<String, dynamic> json) => LegalDocument(
    document: json['document'] as String? ?? '',
    version: json['version'] as String? ?? '',
    title: json['title'] as String? ?? '',
    bodyMd: json['body_md'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LegalDocument &&
          runtimeType == other.runtimeType &&
          document == other.document &&
          version == other.version &&
          title == other.title &&
          bodyMd == other.bodyMd;

  @override
  int get hashCode => Object.hash(document, version, title, bodyMd);
}

@immutable
class MintedDeviceSession {
  const MintedDeviceSession({
    required this.id,
    required this.token,
    this.created,
  });

  final String id;
  final String token;
  final DateTime? created;

  factory MintedDeviceSession.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created'];
    return MintedDeviceSession(
      id: (json['id'] as String? ?? '').trim(),
      token: (json['token'] as String? ?? '').trim(),
      created: createdRaw is String && createdRaw.isNotEmpty
          ? DateTime.tryParse(createdRaw)
          : null,
    );
  }
}

@immutable
class ConnectedDevice {
  const ConnectedDevice({
    required this.id,
    required this.name,
    required this.platform,
    this.created,
    this.lastUsedAt,
    this.current = false,
  });

  final String id;
  final String name;
  final String platform;
  final DateTime? created;
  final DateTime? lastUsedAt;
  final bool current;

  factory ConnectedDevice.fromJson(Map<String, dynamic> json) {
    final createdRaw = json['created'];
    final lastUsedRaw = json['last_used_at'];
    return ConnectedDevice(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      platform: (json['platform'] as String? ?? '').trim(),
      created: createdRaw is String && createdRaw.isNotEmpty
          ? DateTime.tryParse(createdRaw)
          : null,
      lastUsedAt: lastUsedRaw is String && lastUsedRaw.isNotEmpty
          ? DateTime.tryParse(lastUsedRaw)
          : null,
      current: json['current'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ConnectedDevice &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          platform == other.platform &&
          created == other.created &&
          lastUsedAt == other.lastUsedAt &&
          current == other.current;

  @override
  int get hashCode =>
      Object.hash(id, name, platform, created, lastUsedAt, current);
}

/// Dio-based client for the `/api/v1/account/*` and `/api/v1/legal/*` contract.
class AccountApi {
  AccountApi({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: '$kDefaultServerUrl/api/v1',
              connectTimeout: const Duration(seconds: 8),
            ),
          );

  final Dio _dio;

  Future<AccountProfile> getProfile() async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/account');
      return AccountProfile.fromJson(_requireMap(response.data));
    });
  }

  Future<AccountProfile> updateProfile({
    String? displayName,
    String? phone,
    String? city,
    String? language,
    String? experienceLevel,
  }) async {
    final payload = <String, dynamic>{
      if (displayName != null) 'display_name': displayName,
      if (phone != null) 'phone': phone,
      if (city != null) 'city': city,
      if (language != null) 'language': language,
      if (experienceLevel != null) 'experience_level': experienceLevel,
    };
    return _guard(() async {
      final response = await _dio.patch<Map<String, dynamic>>(
        '/account',
        data: payload,
      );
      return AccountProfile.fromJson(_requireMap(response.data));
    });
  }

  Future<EmergencyContact?> getEmergencyContact() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/account/emergency',
      );
      return EmergencyContact.fromJson(_requireMap(response.data));
    } on DioException catch (err) {
      if (err.response?.statusCode == 404) {
        return null;
      }
      _rethrowMapped(err);
    }
  }

  Future<EmergencyContact> saveEmergencyContact(
    EmergencyContact contact,
  ) async {
    return _guard(() async {
      final response = await _dio.put<Map<String, dynamic>>(
        '/account/emergency',
        data: contact.toJson(),
      );
      return EmergencyContact.fromJson(_requireMap(response.data));
    });
  }

  Future<List<ConsentRecord>> getConsents() async {
    return _guard(() async {
      final response = await _dio.get<dynamic>('/account/consents');
      final data = response.data;
      if (data is List) {
        return data
            .whereType<Map>()
            .map(
              (item) => ConsentRecord.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      }
      return const [];
    });
  }

  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/account/consents',
        data: {'document': document, 'version': version},
      );
      return ConsentRecord.fromJson(_requireMap(response.data));
    });
  }

  Future<Uint8List> exportData() async {
    return _guard(() async {
      final response = await _dio.get<List<int>>(
        '/account/export',
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = response.data;
      if (bytes == null) return Uint8List(0);
      return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    });
  }

  Future<void> deleteAccount(String password) async {
    return _guard(() async {
      await _dio.post<dynamic>('/account/delete', data: {'password': password});
    });
  }

  Future<LegalDocument> getLegalDocument(String doc) async {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>('/legal/$doc');
      return LegalDocument.fromJson(_requireMap(response.data));
    });
  }

  Future<MintedDeviceSession> createDeviceSession({
    required String name,
    required String platform,
  }) async {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/auth/device-session',
        data: {'name': name, 'platform': platform},
      );
      return MintedDeviceSession.fromJson(_requireMap(response.data));
    });
  }

  Future<List<ConnectedDevice>> listDevices() async {
    return _guard(() async {
      final response = await _dio.get<dynamic>('/account/devices');
      final data = response.data;
      if (data is List) {
        return data
            .whereType<Map>()
            .map(
              (item) =>
                  ConnectedDevice.fromJson(Map<String, dynamic>.from(item)),
            )
            .toList(growable: false);
      }
      return const [];
    });
  }

  Future<void> revokeDevice(String id) async {
    return _guard(() async {
      await _dio.delete<dynamic>('/account/devices/$id');
    });
  }

  Future<void> revokeCurrentDevice() async {
    return _guard(() async {
      await _dio.delete<dynamic>('/account/devices/current');
    });
  }

  Future<void> revokeOtherDevices() async {
    return _guard(() async {
      await _dio.post<dynamic>('/account/devices/revoke-others');
    });
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on DioException catch (err) {
      _rethrowMapped(err);
    }
  }

  Never _rethrowMapped(DioException err) {
    final statusCode = err.response?.statusCode;
    final code = ApiErrorEnvelope.fromDio(err)?.code;
    if (statusCode == 400 && code == 'invalid_password') {
      throw const InvalidPasswordException();
    }
    if (statusCode == 401) {
      throw const UnauthenticatedException();
    }
    if (statusCode == 403 && code == 'reauth_required') {
      throw const ReauthRequiredException();
    }
    if (statusCode == 409 && code == 'consent_required') {
      throw const ConsentRequiredException();
    }
    throw err;
  }

  Map<String, dynamic> _requireMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const AccountApiException('Unexpected response payload');
  }
}
