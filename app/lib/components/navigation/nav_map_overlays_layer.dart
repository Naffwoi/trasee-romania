import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hiiko/components/navigation/nav_right_controls.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/map/heading_math.dart' show shortestAngleDelta;
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';

class NavRightControlsOverlay extends StatelessWidget {
  const NavRightControlsOverlay({
    super.key,
    required this.listenable,
    required this.sheetController,
    required this.sheetMinSize,
    required this.screenHeight,
    required this.topInset,
    required this.bannerHeightListenable,
    required this.compassBearingListenable,
    required this.voiceCoachEnabledListenable,
    required this.myActiveSosListenable,
    required this.followEnabled,
    required this.localizations,
    required this.onToggleVoiceCoach,
    required this.onCompassPressed,
    required this.onRecenterPressed,
    required this.onSosPressed,
    this.isRecording = false,
    this.showReadyCard = false,
    this.isPaused = false,
    this.bottomInset = 0.0,
    this.groupSessionListenable,
    this.onGroupPressed,
    this.onLayersPressed,
  });

  final Listenable listenable;
  final DraggableScrollableController sheetController;
  final double sheetMinSize;
  final double screenHeight;
  final double topInset;
  final ValueListenable<double> bannerHeightListenable;
  final ValueListenable<double> compassBearingListenable;
  final ValueListenable<bool> voiceCoachEnabledListenable;
  final ValueListenable<SosAlertModel?> myActiveSosListenable;
  final bool followEnabled;
  final AppLocalizations localizations;
  final Future<void> Function() onToggleVoiceCoach;
  final VoidCallback onCompassPressed;
  final VoidCallback onRecenterPressed;
  final VoidCallback onSosPressed;
  final bool isRecording;
  final bool showReadyCard;
  final bool isPaused;
  final double bottomInset;
  final ValueListenable<GroupSessionModel?>? groupSessionListenable;
  final VoidCallback? onGroupPressed;
  final VoidCallback? onLayersPressed;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final double sheetTop;
        if (showReadyCard) {
          sheetTop = screenHeight - (330.0 + bottomInset);
        } else if (isPaused) {
          sheetTop = screenHeight - (270.0 + bottomInset);
        } else {
          final sheetFraction = sheetController.isAttached
              ? sheetController.size
              : sheetMinSize;
          sheetTop = screenHeight * (1.0 - sheetFraction);
        }

        final isSosOnly = showReadyCard || isPaused;
        final bool showLayers = !isSosOnly && isRecording;
        final bool showRecenter = !isSosOnly && isRecording;
        final isRotated =
            shortestAngleDelta(0.0, compassBearingListenable.value).abs() >= 1.0;
        final bool showCompass = showRecenter && isRotated;
        final VoidCallback? groupCb =
            (!isSosOnly && !isRecording) ? onGroupPressed : null;

        final int buttonCount =
            1 + // SOS
            (showLayers ? 1 : 0) +
            (showRecenter ? 1 : 0) +
            (groupCb != null ? 1 : 0);

        final bannerBottom = topInset + 8.0 + bannerHeightListenable.value;
        final minTop = bannerBottom + kNavBannerClearance;
        final idealBottom = sheetTop - kNavSheetClearance;
        final desiredTop = idealBottom - navControlsColumnHeight(buttonCount);
        final top = desiredTop < minTop ? minTop : desiredTop;

        return Positioned(
          right: 12,
          top: top,
          child: NavRightControlsColumn(
            show3d: false,
            showLayers: showLayers,
            onLayersPressed: onLayersPressed,
            showCompass: showCompass,
            showRecenter: showRecenter,
            followEnabled: followEnabled,
            compassBearingListenable: compassBearingListenable,
            myActiveSosListenable: myActiveSosListenable,
            onCompassPressed: onCompassPressed,
            onRecenterPressed: onRecenterPressed,
            onSosPressed: onSosPressed,
            groupSessionListenable: groupSessionListenable,
            onGroupPressed: groupCb,
          ),
        );
      },
    );
  }
}

/// Optional round `+ pin` button positioned on the left above the D11
/// recording sheet.
class NavRecordingPinButton extends StatelessWidget {
  const NavRecordingPinButton({
    super.key,
    required this.bottomOffset,
    required this.onPressed,
  });

  final double bottomOffset;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    return Positioned(
      left: 12,
      bottom: bottomOffset,
      child: Material(
        color: Colors.transparent,
        elevation: 2,
        shape: const CircleBorder(),
        shadowColor: Colors.black.withValues(alpha: 0.14),
        child: IconButton(
          key: const ValueKey('nav-waze-report-btn'),
          tooltip: l10n.nav_report_semantics,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: tokens.surfaceCard.withValues(
              alpha: tokens.isSunMode ? 1.0 : 0.96,
            ),
            side: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
            minimumSize: const Size(
              kNavControlButtonSize,
              kNavControlButtonSize,
            ),
            fixedSize: const Size(
              kNavControlButtonSize,
              kNavControlButtonSize,
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
          ),
          icon: Icon(
            Icons.add_location_alt_outlined,
            size: 20,
            color: tokens.inkPrimary,
          ),
        ),
      ),
    );
  }
}

class NavSafeStartBanner extends StatelessWidget {
  const NavSafeStartBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: CrashLoopGuard.instance.safeStartListenable,
      builder: (context, safe, _) => !safe
          ? const SizedBox.shrink()
          : SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Material(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        AppLocalizations.of(context)!.nav_safe_start_banner,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
