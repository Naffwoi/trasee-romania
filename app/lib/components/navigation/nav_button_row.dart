import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/navigation/hold_to_finish_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Coordinates toggling the navigation bottom sheet between its stats snap and
/// elevation-profile snap without clamping mid-animation.
///
/// Uses a monotonically increasing generation token and awaits `animateTo`
/// completion (no arbitrary `Future.delayed`) so a rapid double-tap can never
/// lower `sheetAtElevationSize` after a newer expand toggle has started (N15).
class NavSheetElevationToggleController extends ChangeNotifier {
  NavSheetElevationToggleController({required bool initialShowingElevation})
    : _showingElevation = initialShowingElevation,
      _sheetAtElevationSize = initialShowingElevation;

  bool _showingElevation;
  bool _sheetAtElevationSize;
  int _toggleGeneration = 0;
  bool _disposed = false;

  bool get showingElevation => _showingElevation;
  bool get sheetAtElevationSize => _sheetAtElevationSize;

  void toggle({
    required DraggableScrollableController sheetController,
    required double elevationSheetSize,
    required double statsSnapSize,
  }) {
    final generation = ++_toggleGeneration;
    if (!_showingElevation) {
      // Stats → elevation: raise ceiling first, then expand + switch.
      _sheetAtElevationSize = true;
      _showingElevation = true;
      notifyListeners();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed &&
            generation == _toggleGeneration &&
            _showingElevation &&
            sheetController.isAttached) {
          unawaited(
            sheetController.animateTo(
              elevationSheetSize,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOut,
            ),
          );
        }
      });
    } else {
      // Elevation → stats: switch content + shrink simultaneously; lower the
      // ceiling only when THIS shrink animation finishes and no newer toggle
      // superseded it.
      _showingElevation = false;
      notifyListeners();
      if (sheetController.isAttached) {
        unawaited(
          sheetController
              .animateTo(
                statsSnapSize,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
              )
              .whenComplete(() {
                if (!_disposed &&
                    generation == _toggleGeneration &&
                    !_showingElevation) {
                  _sheetAtElevationSize = false;
                  notifyListeners();
                }
              }),
        );
      } else {
        _sheetAtElevationSize = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Bottom action row overlaid on the navigation/recording bottom sheet
/// (DD-3.14):
/// - Navigation: `X` (`nav-exit-btn`) · `Raportează` (round 52 px,
///   `nav-waze-report-btn`) · `Grup` pill (`nav-group-btn`).
/// - Recording: keeps `rec-stop-btn` alongside `Raportează` & `Grup` pill.
class NavButtonRow extends StatelessWidget {
  const NavButtonRow({
    super.key,
    required this.isRecording,
    required this.savingTrack,
    this.groupSessionListenable,
    required this.onConfirmExit,
    this.onReportPressed,
    this.onGroupPressed,
  });

  static final ValueNotifier<GroupSessionModel?> _emptyGroup =
      ValueNotifier<GroupSessionModel?>(null);

  final bool isRecording;
  final bool savingTrack;
  final ValueListenable<GroupSessionModel?>? groupSessionListenable;
  final VoidCallback onConfirmExit;
  final VoidCallback? onReportPressed;
  final VoidCallback? onGroupPressed;

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final outlineSide = BorderSide(
      color: tokens.hairlineBorder,
      width: tokens.borderWidth,
    );

    final Widget leadingButton = isRecording
        ? HoldToFinishButton(
            key: const ValueKey('rec-stop-btn'),
            size: 52,
            saving: savingTrack,
            onCompleted: savingTrack ? null : onConfirmExit,
          )
        : SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              key: const ValueKey('nav-exit-btn'),
              tooltip: localizations.exit_navigation,
              style: IconButton.styleFrom(
                backgroundColor: tokens.surfaceCard,
                side: outlineSide,
                minimumSize: const Size(44, 44),
                fixedSize: const Size(44, 44),
                padding: EdgeInsets.zero,
              ),
              onPressed: onConfirmExit,
              icon: FaIcon(
                FontAwesomeIcons.xmark,
                color: tokens.inkPrimary,
                size: 18,
              ),
            ),
          );

    final Widget reportButton = Semantics(
      key: const ValueKey('nav-waze-report-btn'),
      container: true,
      button: true,
      label: localizations.nav_report_semantics,
      excludeSemantics: true,
      child: SizedBox(
        width: 52,
        height: 52,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: tokens.actionPrimary,
            foregroundColor: tokens.onActionPrimary,
            minimumSize: const Size(52, 52),
            fixedSize: const Size(52, 52),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
            elevation: tokens.isSunMode ? 1 : 2,
          ),
          onPressed: onReportPressed,
          child: Icon(
            Icons.add_location_alt_outlined,
            color: tokens.onActionPrimary,
            size: 22,
          ),
        ),
      ),
    );

    final Widget groupPill = ValueListenableBuilder<GroupSessionModel?>(
      valueListenable: groupSessionListenable ?? _emptyGroup,
      builder: (context, group, _) {
        final isLive = group != null;
        final count = group?.members.length ?? 0;
        return Semantics(
          key: const ValueKey('nav-group-btn'),
          container: true,
          button: true,
          label: localizations.nav_group_semantics(count),
          excludeSemantics: true,
          child: SizedBox(
            height: 44,
            child: Material(
              color: tokens.surfaceCard,
              shape: StadiumBorder(side: outlineSide),
              elevation: tokens.isSunMode ? 0 : 1,
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onGroupPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isLive) ...[
                        Container(
                          key: const ValueKey('nav-group-live-dot'),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: tokens.statusSafe,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                      ] else ...[
                        Icon(
                          Icons.group_outlined,
                          size: 18,
                          color: tokens.inkPrimary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        isLive && count > 0
                            ? '${localizations.nav_group_short} · $count'
                            : localizations.nav_group_short,
                        style: tabularMetricStyle(
                          (theme.textTheme.labelLarge ?? const TextStyle())
                              .copyWith(
                                fontWeight: FontWeight.w800,
                                color: tokens.inkPrimary,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [leadingButton, reportButton, groupPill],
      ),
    );
  }
}
