import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart' show SosReason;
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';

String _formatStaleLocationNote(AppLocalizations l10n, Duration? age) {
  if (age == null) return l10n.sos_location_stale_unknown;
  final minutes = math.max(1, age.inMinutes);
  return l10n.sos_location_stale_minutes(minutes);
}

/// Composes the outgoing `SosSendRequest.message` (D2):
/// includes [medicalNotes] prefixed with [medicalPrefix] ONLY when
/// [hasMedicalConsent] is `true` and [medicalNotes] is non-empty; omits it
/// completely when GDPR art. 9 consent is absent.
String buildSosPayloadMessage({
  required String userMessage,
  String? staleNote,
  String? medicalNotes,
  required bool hasMedicalConsent,
  required String medicalPrefix,
}) {
  final parts = <String>[];
  final trimmedStale = staleNote?.trim() ?? '';
  if (trimmedStale.isNotEmpty) {
    parts.add(trimmedStale);
  }
  final trimmedUser = userMessage.trim();
  if (trimmedUser.isNotEmpty) {
    parts.add(trimmedUser);
  }
  final trimmedMedical = medicalNotes?.trim() ?? '';
  if (hasMedicalConsent && trimmedMedical.isNotEmpty) {
    final trimmedPrefix = medicalPrefix.trim();
    parts.add(
      trimmedPrefix.isNotEmpty
          ? '$trimmedPrefix: $trimmedMedical'
          : trimmedMedical,
    );
  }
  return parts.join(' · ');
}

/// Resolves GDPR art. 9 (`emergency_data`) consent for attaching stored
/// `medicalNotes` to an outgoing SOS alert (D2).
///
/// - Signed-in users (`isSignedIn == true`): MUST have an explicit
///   `emergency_data` consent record in [consents]; if absent or still loading,
///   returns `false` and medical notes are omitted.
/// - Guests (`isSignedIn == false`): `EmergencyContactScreen` gates saving
///   `medicalNotes` locally behind the explicit GDPR art. 9 consent checkbox
///   (clearing `medicalNotes` to `''` whenever unchecked), so a non-empty local
///   `medicalNotes` on a guest contact reflects explicit guest consent.
bool hasEmergencyMedicalConsent({
  required bool isSignedIn,
  required List<ConsentRecord>? consents,
  required EmergencyContact? contact,
}) {
  final notes = contact?.medicalNotes.trim() ?? '';
  if (notes.isEmpty) return false;
  if (isSignedIn) {
    return consents?.any((c) => c.document == 'emergency_data') ?? false;
  }
  return true;
}

/// SOS entry point for screens without a navigation session (map, trail page):
/// opens [SosSendScreen] with a 5-second accidental-trigger countdown and live
/// position, then sends through the shared pipeline. The alert and any failure
/// show up through [mySosProvider].
Future<void> startSosFromScreen(
  BuildContext context,
  WidgetRef ref, {
  String? trailId,
  String? trailName,
  ml.Geographic? seedPosition,
  double seedAccuracy = 0,
  double? seedEle,
  DateTime? seedAt,
  bool isStationary = false,
}) async {
  final controller = ref.read(mySosProvider.notifier);
  // An alert is already running (its banner with the cancel button is on
  // screen): do not open the send dialog and start a second incident. After a
  // failed send the screen stays available so the person can try again.
  final mine = ref.read(mySosProvider);
  if (mine.active != null && !mine.failed) return;
  final auth = ref.read(authProvider).value;
  final prefName = auth?.preferredUsername.trim() ?? '';
  final initialName = prefName.isNotEmpty
      ? prefName
      : (auth?.username.trim() ?? '');
  final offlineSince = ref.read(offlineSinceProvider);
  final resolvedLocale = resolveAppLocale(
    ref.read(localeProvider),
    currentDeviceLocale(),
  );
  final langCode = resolvedLocale.languageCode;
  final isRo = isRomanianLocale(resolvedLocale);
  final l10n = lookupAppLocalizations(resolvedLocale);
  final salvamontDs = ref.read(salvamontDatasetProvider).value;
  final clock = ref.read(sosClockProvider);

  // Trigger async hydration of emergency contact + GDPR art. 9 consents early
  // without blocking the SOS UI on network.
  ref.read(emergencyContactProvider);
  ref.read(consentsProvider);

  final session = SosLocationSession(
    ref.read(foregroundPositionStreamProvider.notifier),
    seed: seedPosition == null
        ? null
        : LocationMarkerPosition(
            latitude: seedPosition.lat,
            longitude: seedPosition.lon,
            accuracy: seedAccuracy,
          ),
    seedAt: seedAt,
    clock: clock,
  );
  BleMeshEngine? engine;
  var scanRetained = false;
  try {
    await session.seedFromLastKnown();
    if (!context.mounted) return;

    final openChoice = session.pickFreshest();
    final openFix = openChoice?.fix;
    final openHasCoords =
        openFix != null && !(openFix.lat == 0.0 && openFix.lon == 0.0);
    final openEle = openFix?.ele ?? seedEle;
    final salvamontRes = (!openHasCoords || salvamontDs == null)
        ? null
        : resolveNearestSalvamont(
            salvamontDs,
            openFix.lat,
            openFix.lon,
            userEle: openEle,
            localeCode: langCode,
          );

    try {
      final resolvedEngine = ref.read(bleMeshEngineProvider);
      resolvedEngine.retainFeature(BleRadioFeature.sosScreenScan);
      engine = resolvedEngine;
      scanRetained = true;
    } catch (_) {
      engine = null;
    }

    final openAccuracy = (openFix?.accuracy ?? 0) > 0
        ? openFix!.accuracy
        : null;
    final openLocationAgeSec =
        openHasCoords ? openChoice?.age?.inSeconds : null;
    final staleDialogText = (openChoice != null && openChoice.isStale)
        ? _formatStaleLocationNote(l10n, openChoice.age)
        : null;

    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => SosSendScreen(
          initialName: initialName,
          trailName: trailName,
          isRo: isRo,
          salvamontResolution: salvamontRes,
          userLat: openHasCoords ? openFix.lat : null,
          userLon: openHasCoords ? openFix.lon : null,
          userEle: openHasCoords ? openEle : null,
          userAccuracy: openAccuracy,
          locationAgeSec: openLocationAgeSec,
          isApproximateLocation: openChoice?.isApproximate ?? false,
          approximateText: staleDialogText,
          livePositionListenable: session.liveStream,
          nearbyPeerCount: engine?.nearbyPeerCount,
          offlineSince: offlineSince,
          onGoToSignal: null,
          onSend: () async {
            // Freshest position at the moment of sending, not at screen open.
            final sendChoice = session.pickFreshest();
            final sendFix = sendChoice?.fix;
            final sendHasCoords =
                sendFix != null && !(sendFix.lat == 0.0 && sendFix.lon == 0.0);
            final stalePayloadNote =
                (sendChoice != null && sendChoice.isStale)
                ? _formatStaleLocationNote(l10n, sendChoice.age)
                : null;
            final contact = ref.read(emergencyContactProvider).value;
            final consents = ref.read(consentsProvider).value;
            final hasConsent = hasEmergencyMedicalConsent(
              isSignedIn: auth != null,
              consents: consents,
              contact: contact,
            );
            final payloadMessage = buildSosPayloadMessage(
              userMessage: '',
              staleNote: stalePayloadNote,
              medicalNotes: contact?.medicalNotes,
              hasMedicalConsent: hasConsent,
              medicalPrefix: l10n.sos_medical_notes_prefix,
            );
            final locationAgeSec =
                (sendHasCoords && sendChoice?.age != null)
                ? sendChoice!.age!.inSeconds
                : null;

            await controller.send(
              SosSendRequest(
                reason: SosReason.other,
                message: payloadMessage,
                requesterName: initialName,
                lat: sendHasCoords ? sendFix.lat : null,
                lon: sendHasCoords ? sendFix.lon : null,
                ele: sendHasCoords ? (sendFix.ele ?? seedEle ?? 0.0) : 0.0,
                trailId: (trailId != null && trailId.isNotEmpty)
                    ? trailId
                    : null,
                isStationary: isStationary,
                locationAgeSec: locationAgeSec,
              ),
            );
          },
          onCancelActive: controller.cancel,
        ),
      ),
    );
  } finally {
    session.dispose();
    if (scanRetained && engine != null) {
      await engine.releaseFeature(BleRadioFeature.sosScreenScan);
    }
  }
}
