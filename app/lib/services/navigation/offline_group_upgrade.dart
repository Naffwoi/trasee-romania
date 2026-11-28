import 'package:dio/dio.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/trail_live_service.dart';

/// Upgrades a group that was created offline over Bluetooth to a server group
/// that keeps its 8-character [code].
///
/// The first member to get signal creates it with `preferredCode`. Every later
/// member gets `409 {"error":"code_taken"}`; they must join the group that now
/// exists instead of silently staying Bluetooth-only. Any other failure
/// propagates so the caller can log it.
Future<GroupSessionModel> upgradeOfflineGroup(
  TrailLiveService service, {
  required String code,
  required String displayName,
  String? trailId,
}) async {
  try {
    return await service.createGroup(
      trailId: trailId,
      displayName: displayName,
      preferredCode: code,
    );
  } on DioException catch (e) {
    if (!_isCodeTaken(e)) rethrow;
    return service.joinGroup(code: code, displayName: displayName);
  }
}

bool _isCodeTaken(DioException e) {
  if (e.response?.statusCode != 409) return false;
  final data = e.response?.data;
  if (data is Map) return data['error'] == 'code_taken';
  // A 409 without a readable body can only be a taken code on this endpoint.
  return true;
}
