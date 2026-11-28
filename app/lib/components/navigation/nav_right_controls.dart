import 'dart:math' show pi;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/map/heading_math.dart' show shortestAngleDelta;
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';

/// Right-hand vertical control stack on `NavigationScreen`:
/// - D01 / D04 (`sosOnly`): round `SOS` only.
/// - D2 (`!isRecording`): round `SOS` + round `Grup` (icon only).
/// - D11 (`isRecording`): round `Straturi`, round `Localizare`, round `SOS`.
class NavRightControlsColumn extends ConsumerWidget {
  const NavRightControlsColumn({
    super.key,
    required this.showCompass,
    required this.showRecenter,
    required this.followEnabled,
    required this.compassBearingListenable,
    required this.myActiveSosListenable,
    required this.onCompassPressed,
    required this.onRecenterPressed,
    required this.onSosPressed,
    this.terrain3dButton,
    this.show3d = true,
    this.showLayers = false,
    this.onLayersPressed,
    this.groupSessionListenable,
    this.onGroupPressed,
  });

  final bool showCompass;
  final bool showRecenter;
  final bool followEnabled;
  final ValueListenable<double> compassBearingListenable;
  final ValueListenable<SosAlertModel?> myActiveSosListenable;
  final VoidCallback onCompassPressed;
  final VoidCallback onRecenterPressed;
  final VoidCallback onSosPressed;
  final Widget? terrain3dButton;
  final bool show3d;
  final bool showLayers;
  final VoidCallback? onLayersPressed;
  final ValueListenable<GroupSessionModel?>? groupSessionListenable;
  final VoidCallback? onGroupPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = OutdoorTokens.of(context);
    final localizations = AppLocalizations.of(context)!;
    final is3d = ref.watch(map3dProvider);
    final surfaceBg = tokens.surfaceCard.withValues(
      alpha: tokens.isSunMode ? 1.0 : 0.96,
    );
    final borderSide = BorderSide(
      color: tokens.hairlineBorder,
      width: tokens.borderWidth,
    );
    final buttonStyle = IconButton.styleFrom(
      backgroundColor: surfaceBg,
      disabledBackgroundColor: surfaceBg,
      side: borderSide,
      minimumSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
      fixedSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: EdgeInsets.zero,
    );

    final Widget? effective3dButton = !show3d
        ? null
        : (terrain3dButton ??
              Semantics(
                container: true,
                button: true,
                toggled: is3d,
                label: localizations.map_3d_a11y,
                excludeSemantics: true,
                child: SizedBox(
                  width: kNavControlButtonSize,
                  height: kNavControlButtonSize,
                  child: Material(
                    key: const ValueKey('nav-3d-btn'),
                    color: is3d ? HiikoTokens.forest : surfaceBg,
                    shape: CircleBorder(
                      side: is3d
                          ? const BorderSide(color: HiikoTokens.forest)
                          : borderSide,
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => ref.read(map3dProvider.notifier).toggle(),
                      child: Center(
                        child: Text(
                          localizations.map_3d,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: is3d ? Colors.white : tokens.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ));

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (effective3dButton != null) ...[
          effective3dButton,
          const SizedBox(height: kNavControlButtonGap),
        ],
        if (showLayers && onLayersPressed != null) ...[
          Material(
            color: Colors.transparent,
            elevation: 2,
            shape: const CircleBorder(),
            shadowColor: Colors.black.withValues(alpha: 0.14),
            child: IconButton(
              key: const ValueKey('nav-layers-btn'),
              tooltip: localizations.nav_map_layers,
              onPressed: onLayersPressed,
              icon: Icon(
                Icons.layers_outlined,
                size: 20,
                color: tokens.inkPrimary,
              ),
              style: buttonStyle,
            ),
          ),
          const SizedBox(height: kNavControlButtonGap),
        ],
        if (showRecenter) ...[
          ValueListenableBuilder<double>(
            valueListenable: compassBearingListenable,
            builder: (context, bearing, _) {
              final isRotated =
                  showCompass && shortestAngleDelta(0.0, bearing).abs() >= 1.0;
              if (isRotated) {
                return NavCompassButton(
                  key: const ValueKey('nav-recenter-btn'),
                  bearingListenable: compassBearingListenable,
                  onPressed: followEnabled
                      ? onCompassPressed
                      : onRecenterPressed,
                );
              }
              return Material(
                color: Colors.transparent,
                elevation: 2,
                shape: const CircleBorder(),
                shadowColor: Colors.black.withValues(alpha: 0.14),
                child: IconButton(
                  key: const ValueKey('nav-recenter-btn'),
                  tooltip: localizations.my_location_a11y,
                  onPressed: followEnabled ? null : onRecenterPressed,
                  icon: Icon(
                    Icons.near_me_outlined,
                    size: 20,
                    color: followEnabled
                        ? tokens.inkPrimary.withValues(alpha: 0.42)
                        : tokens.inkPrimary,
                  ),
                  style: buttonStyle,
                ),
              );
            },
          ),
          const SizedBox(height: kNavControlButtonGap),
        ],
        ValueListenableBuilder<SosAlertModel?>(
          valueListenable: myActiveSosListenable,
          builder: (context, mine, _) {
            final isActive = mine != null;
            return Tooltip(
              message: localizations.sos_tooltip,
              child: FilledButton(
                key: const ValueKey('nav-sos-btn'),
                onPressed: onSosPressed,
                style: FilledButton.styleFrom(
                  backgroundColor: HiikoTokens.sos,
                  foregroundColor: Colors.white,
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
                  shape: CircleBorder(
                    side: BorderSide(
                      color: isActive ? Colors.white : HiikoTokens.sos,
                      width: isActive ? 2 : 1,
                    ),
                  ),
                  elevation: 2,
                ),
                child: const Text(
                  'SOS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            );
          },
        ),
        if (onGroupPressed != null) ...[
          const SizedBox(height: kNavControlButtonGap),
          _NavRoundGroupButton(
            groupSessionListenable: groupSessionListenable,
            buttonStyle: buttonStyle,
            onPressed: onGroupPressed!,
          ),
        ],
      ],
    );
  }
}

class _NavRoundGroupButton extends StatelessWidget {
  const _NavRoundGroupButton({
    required this.groupSessionListenable,
    required this.buttonStyle,
    required this.onPressed,
  });

  final ValueListenable<GroupSessionModel?>? groupSessionListenable;
  final ButtonStyle buttonStyle;
  final VoidCallback onPressed;

  static final ValueNotifier<GroupSessionModel?> _emptyGroup =
      ValueNotifier<GroupSessionModel?>(null);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    return ValueListenableBuilder<GroupSessionModel?>(
      valueListenable: groupSessionListenable ?? _emptyGroup,
      builder: (context, group, _) {
        final count = group?.members.length ?? 0;
        final isLive = group != null;
        return Semantics(
          key: const ValueKey('nav-group-btn'),
          container: true,
          button: true,
          label: l10n.nav_group_semantics(count),
          excludeSemantics: true,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: Colors.transparent,
                elevation: 2,
                shape: const CircleBorder(),
                shadowColor: Colors.black.withValues(alpha: 0.14),
                child: IconButton(
                  tooltip: l10n.nav_menu_group,
                  onPressed: onPressed,
                  style: buttonStyle,
                  icon: Icon(
                    Icons.group_outlined,
                    size: 20,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (isLive)
                Positioned(
                  key: const ValueKey('nav-group-live-dot'),
                  right: 2,
                  top: 2,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: tokens.statusSafe,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tokens.surfaceCard,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Standalone compass toggle reading [bearingListenable] so it can live in the
/// screen's outer `Stack` above `NavStatsSheet`.
class NavCompassButton extends StatelessWidget {
  const NavCompassButton({
    super.key,
    required this.bearingListenable,
    required this.onPressed,
  });

  final ValueListenable<double> bearingListenable;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: bearingListenable,
      builder: (context, bearing, _) {
        return IconButton(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: tokens.surfaceCard.withValues(alpha: 0.94),
            side: BorderSide(
              color: tokens.hairlineBorder,
              width: tokens.borderWidth,
            ),
            minimumSize: const Size(
              kNavControlButtonSize,
              kNavControlButtonSize,
            ),
            fixedSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
          ),
          icon: Transform.rotate(
            angle: -bearing * pi / 180,
            child: CustomPaint(
              size: const Size.square(24),
              painter: _NavCompassNeedlePainter(
                southColor: tokens.inkSecondary,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavCompassNeedlePainter extends CustomPainter {
  const _NavCompassNeedlePainter({required this.southColor});

  final Color southColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    const halfWidth = 4.5;
    const tipOffset = 10.5;

    final northPath = Path()
      ..moveTo(cx - halfWidth, cy)
      ..lineTo(cx, cy - tipOffset)
      ..lineTo(cx + halfWidth, cy)
      ..close();
    canvas.drawPath(northPath, Paint()..color = HiikoTokens.sos);

    final southPath = Path()
      ..moveTo(cx - halfWidth, cy)
      ..lineTo(cx, cy + tipOffset)
      ..lineTo(cx + halfWidth, cy)
      ..close();
    canvas.drawPath(southPath, Paint()..color = southColor);
  }

  @override
  bool shouldRepaint(covariant _NavCompassNeedlePainter oldDelegate) =>
      southColor != oldDelegate.southColor;
}
