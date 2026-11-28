import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/trail_start_photo_service.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Injectable camera-capture callback returning raw image bytes, or `null` when
/// cancelled.
typedef CaptureStartPhotoFn = Future<Uint8List?> Function();

/// User choice when closing [TrailStartPhotoPromptSheet].
enum TrailStartPhotoPromptAction { skipped, submitted }

/// Result returned when [showTrailStartPhotoPromptSheet] pops.
class TrailStartPhotoPromptOutcome {
  const TrailStartPhotoPromptOutcome.skipped()
    : action = TrailStartPhotoPromptAction.skipped,
      photoBytes = null;

  const TrailStartPhotoPromptOutcome.submitted(Uint8List this.photoBytes)
    : action = TrailStartPhotoPromptAction.submitted;

  final TrailStartPhotoPromptAction action;
  final Uint8List? photoBytes;
}

Future<Uint8List?> _defaultCapturePhoto() async {
  final picked = await ImagePicker().pickImage(source: ImageSource.camera);
  if (picked == null) return null;
  final bytes = await picked.readAsBytes();
  try {
    await File(picked.path).delete();
  } catch (_) {}
  return bytes.isEmpty ? null : bytes;
}

/// Presents the non-blocking M5 trailhead start-photo prompt modal sheet.
Future<TrailStartPhotoPromptOutcome?> showTrailStartPhotoPromptSheet(
  BuildContext context, {
  CaptureStartPhotoFn? capturePhoto,
  Future<void> Function()? onSkip,
  Future<StartPhotoSubmitResult?> Function(Uint8List rawBytes)? onSubmit,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<TrailStartPhotoPromptOutcome>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => TrailStartPhotoPromptSheet(
      capturePhoto: capturePhoto,
      onSkip: onSkip,
      onSubmit: onSubmit,
    ),
  );
}

/// Checks `MPL-6` trailhead photo eligibility and, if eligible, shows the
/// one-time non-blocking prompt sheet before navigation launches.
///
/// Both skipping (`Nu acum` / dismiss) and submitting immediately record the
/// trail as asked-before so the hiker is never prompted twice for the same
/// trail. Photo EXIF stripping and upload/offline queueing run asynchronously
/// after the sheet pops so navigation starts immediately.
Future<void> maybePromptForTrailStartPhoto({
  required BuildContext context,
  required WidgetRef ref,
  required Trail trail,
  required Position? seedFix,
  CaptureStartPhotoFn? capturePhoto,
}) async {
  if (seedFix == null || !context.mounted) return;

  var isAuthenticated = false;
  try {
    isAuthenticated = ref.read(authProvider).value != null;
  } catch (_) {
    isAuthenticated = false;
  }
  if (!isAuthenticated) return;

  var isOnline = true;
  try {
    isOnline = ref.read(onlineStatusProvider);
  } catch (_) {
    isOnline = true;
  }

  final askedStore = ref.read(trailStartPhotoAskedStoreProvider);
  final api = ref.read(apiProvider);

  final eligible = await checkStartPhotoPromptEligibility(
    trail: trail,
    isAuthenticated: isAuthenticated,
    userLat: seedFix.latitude,
    userLon: seedFix.longitude,
    askedStore: askedStore,
    api: api,
    isOnline: isOnline,
  );
  if (!eligible || !context.mounted) return;

  final l10n =
      AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('ro'));
  final outbox = ref.read(liveOutboxProvider.notifier);
  final stripBytes = ref.read(trailStartPhotoStripperProvider);
  final toastNotifier = ref.read(toastProvider.notifier);

  final outcome = await showTrailStartPhotoPromptSheet(
    context,
    capturePhoto: capturePhoto,
  );

  await askedStore.markAsked(trail.id);

  if (outcome != null &&
      outcome.action == TrailStartPhotoPromptAction.submitted &&
      outcome.photoBytes != null) {
    unawaited(
      submitOrQueueTrailStartPhoto(
        trailId: trail.id,
        rawBytes: outcome.photoBytes!,
        api: api,
        outbox: outbox,
        isOnline: isOnline,
        stripBytes: stripBytes,
      ).then((result) {
        try {
          if (result == StartPhotoSubmitResult.uploaded) {
            toastNotifier.add(
              ToastMessage(
                type: ToastType.success,
                icon: FontAwesomeIcons.camera,
                text: l10n.start_photo_uploaded_thanks,
              ),
            );
          } else if (result == StartPhotoSubmitResult.queuedOffline) {
            toastNotifier.add(
              ToastMessage(
                type: ToastType.info,
                icon: FontAwesomeIcons.cloudArrowUp,
                text: l10n.start_photo_queued_offline,
              ),
            );
          }
        } catch (_) {
          // Best-effort if provider container was disposed.
        }
      }).catchError((_) {}),
    );
  }
}

/// Non-blocking bottom sheet asking the hiker for a single trailhead start
/// photo (`MPL-6`, board M5).
class TrailStartPhotoPromptSheet extends StatefulWidget {
  const TrailStartPhotoPromptSheet({
    super.key,
    this.capturePhoto,
    this.onSkip,
    this.onSubmit,
  });

  /// Camera capture seam; defaults to `ImagePicker().pickImage(source: ImageSource.camera)`.
  final CaptureStartPhotoFn? capturePhoto;

  /// Optional callback invoked when the hiker taps `"Nu acum"` or closes the
  /// sheet (e.g. to persist asked-before state).
  final Future<void> Function()? onSkip;

  /// Optional async submit handler invoked fire-and-forget when the hiker taps
  /// `"Trimite și pornește"`, displaying a feedback `SnackBar` for
  /// [StartPhotoSubmitResult.uploaded] or [StartPhotoSubmitResult.queuedOffline].
  final Future<StartPhotoSubmitResult?> Function(Uint8List rawBytes)? onSubmit;

  @override
  State<TrailStartPhotoPromptSheet> createState() =>
      _TrailStartPhotoPromptSheetState();
}

class _TrailStartPhotoPromptSheetState
    extends State<TrailStartPhotoPromptSheet> {
  Uint8List? _capturedBytes;
  bool _capturing = false;

  Future<void> _handleCapture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      final capture = widget.capturePhoto ?? _defaultCapturePhoto;
      final bytes = await capture();
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        setState(() => _capturedBytes = bytes);
      }
    } catch (_) {
      // Camera unavailable or cancelled — remain non-blocking.
    } finally {
      if (mounted) {
        setState(() => _capturing = false);
      }
    }
  }

  void _handleSkip() {
    if (widget.onSkip != null) {
      unawaited(widget.onSkip!().catchError((_) {}));
    }
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop(const TrailStartPhotoPromptOutcome.skipped());
    }
  }

  void _handleSubmit() {
    final bytes = _capturedBytes;
    if (bytes == null || bytes.isEmpty) return;

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final messenger = ScaffoldMessenger.maybeOf(context);
    final submitFn = widget.onSubmit;

    if (submitFn != null) {
      unawaited(
        submitFn(bytes).then((result) {
          if (messenger == null || result == null) return;
          final String? message = switch (result) {
            StartPhotoSubmitResult.uploaded => l10n.start_photo_uploaded_thanks,
            StartPhotoSubmitResult.queuedOffline =>
              l10n.start_photo_queued_offline,
            StartPhotoSubmitResult.skippedOrFull ||
            StartPhotoSubmitResult.failed => null,
          };
          if (message != null) {
            try {
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(message),
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 3),
                  ),
                );
            } catch (_) {}
          }
        }).catchError((_) {}),
      );
    }

    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop(TrailStartPhotoPromptOutcome.submitted(bytes));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasPhoto = _capturedBytes != null;

    final handleColor = isDark
        ? HiikoTokens.darkBorder
        : HiikoTokens.borderStrong;
    final badgeBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final noteBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  margin: const EdgeInsets.only(right: 12, top: 2),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.photo_camera_outlined,
                    size: 20,
                    color: tokens.actionPrimary,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      l10n.start_photo_prompt_title,
                      softWrap: true,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: tokens.inkPrimary,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _handleSkip,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: tokens.inkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!hasPhoto) ...[
              Text(
                l10n.start_photo_prompt_body,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: tokens.inkSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  key: const ValueKey('start-photo-preview'),
                  decoration: BoxDecoration(
                    color: noteBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: Image.memory(
                        _capturedBytes!,
                        fit: BoxFit.cover,
                        semanticLabel: l10n.start_photo_section_title,
                        errorBuilder: (_, _, _) => Center(
                          child: Icon(
                            Icons.photo_outlined,
                            size: 36,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: noteBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.verified_user_outlined,
                      size: 16,
                      color: tokens.actionPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.start_photo_exif_note,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: tokens.inkSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!hasPhoto) ...[
              FilledButton(
                key: const ValueKey('start-photo-take-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.actionPrimary,
                  foregroundColor: tokens.onActionPrimary,
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _capturing ? null : _handleCapture,
                child: _capturing
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.onActionPrimary,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.photo_camera_outlined, size: 18),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              l10n.start_photo_prompt_take,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('start-photo-skip-btn'),
                style: TextButton.styleFrom(
                  foregroundColor: tokens.inkSecondary,
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _handleSkip,
                child: Text(
                  l10n.start_photo_prompt_skip,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ] else ...[
              FilledButton(
                key: const ValueKey('start-photo-send-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.actionPrimary,
                  foregroundColor: tokens.onActionPrimary,
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _handleSubmit,
                child: Text(
                  l10n.start_photo_prompt_send_start,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey('start-photo-retake-btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.inkPrimary,
                  side: BorderSide(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                  minimumSize: const Size(double.infinity, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _capturing ? null : _handleCapture,
                child: Text(
                  l10n.start_photo_prompt_retake,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
