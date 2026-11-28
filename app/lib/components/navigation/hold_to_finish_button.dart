import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Ergonomic 1.5s hold-to-finish button (`DI-9`, `I2-3`) preventing accidental
/// GPX recording termination with gloved or wet hands, while preserving single-tap
/// confirmation when `MediaQuery.accessibleNavigation` or [accessibilityTapMode]
/// is enabled.
class HoldToFinishButton extends StatefulWidget {
  const HoldToFinishButton({
    super.key,
    required this.onCompleted,
    this.saving = false,
    this.size = 56.0,
    this.holdDuration = const Duration(milliseconds: 1500),
    this.accessibilityTapMode = false,
  });

  final VoidCallback? onCompleted;
  final bool saving;
  final double size;
  final Duration holdDuration;
  final bool accessibilityTapMode;

  @override
  State<HoldToFinishButton> createState() => _HoldToFinishButtonState();
}

class _HoldToFinishButtonState extends State<HoldToFinishButton>
    with TickerProviderStateMixin {
  late final AnimationController _holdController;
  late final AnimationController _hintController;
  final OverlayPortalController _hintPortalController =
      OverlayPortalController();
  final LayerLink _layerLink = LayerLink();

  int? _activePointer;
  bool _completedThisPress = false;

  @override
  void initState() {
    super.initState();
    _holdController = AnimationController(
      vsync: this,
      duration: widget.holdDuration,
    )..addStatusListener(_onHoldStatusChanged);

    _hintController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..addStatusListener(_onHintStatusChanged);
  }

  @override
  void didUpdateWidget(covariant HoldToFinishButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.holdDuration != widget.holdDuration) {
      _holdController.duration = widget.holdDuration;
    }
    if (widget.saving && _holdController.isAnimating) {
      _holdController.stop();
      _holdController.value = 0.0;
    }
  }

  @override
  void dispose() {
    if (_hintPortalController.isShowing) {
      _hintPortalController.hide();
    }
    _holdController.dispose();
    _hintController.dispose();
    super.dispose();
  }

  void _onHoldStatusChanged(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_completedThisPress || widget.saving || widget.onCompleted == null) {
      return;
    }
    _completedThisPress = true;
    unawaited(HapticFeedback.heavyImpact());
    widget.onCompleted?.call();
  }

  void _onHintStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      if (mounted && _hintPortalController.isShowing) {
        _hintPortalController.hide();
      }
    }
  }

  void _showShortTapHint() {
    if (!mounted) return;
    if (!_hintPortalController.isShowing) {
      _hintPortalController.show();
    }
    _hintController.forward(from: 0.0);
  }

  void _hideShortTapHint() {
    _hintController.stop();
    if (_hintPortalController.isShowing) {
      _hintPortalController.hide();
    }
  }

  void _handlePointerDown(PointerDownEvent event, {required bool accessible}) {
    if (widget.saving || widget.onCompleted == null) return;
    if (_activePointer != null) return;

    _activePointer = event.pointer;
    _completedThisPress = false;
    _hideShortTapHint();

    if (!accessible) {
      unawaited(HapticFeedback.selectionClick());
      _holdController.forward(from: 0.0);
    }
  }

  void _handlePointerUp(PointerUpEvent event, {required bool accessible}) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;

    if (widget.saving || widget.onCompleted == null) return;

    if (accessible) {
      unawaited(HapticFeedback.mediumImpact());
      widget.onCompleted?.call();
      return;
    }

    if (_completedThisPress) {
      _holdController.value = 0.0;
      return;
    }

    final heldFraction = _holdController.value;
    _holdController.stop();
    _holdController.value = 0.0;

    // Short tap (< ~350ms out of 1500ms) surfaces the hold hint pill.
    if (heldFraction < 0.24) {
      unawaited(HapticFeedback.lightImpact());
      _showShortTapHint();
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _holdController.stop();
    _holdController.value = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final accessible =
        widget.accessibilityTapMode || MediaQuery.accessibleNavigationOf(context);
    final isDisabled = widget.saving || widget.onCompleted == null;

    return CompositedTransformTarget(
      link: _layerLink,
      child: OverlayPortal(
        controller: _hintPortalController,
        overlayChildBuilder: (overlayContext) {
          final overlayTokens = OutdoorTokens.of(overlayContext);
          return Positioned(
            child: CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              targetAnchor: Alignment.topCenter,
              followerAnchor: Alignment.bottomCenter,
              offset: const Offset(0, -8),
              child: IgnorePointer(
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    key: const ValueKey('rec-stop-hold-hint'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: overlayTokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: overlayTokens.hairlineBorder,
                        width: overlayTokens.borderWidth,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Text(
                      l10n.hudHoldToFinishHint,
                      style: Theme.of(overlayContext).textTheme.labelMedium
                          ?.copyWith(
                            color: overlayTokens.inkPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: Semantics(
          container: true,
          button: true,
          enabled: !isDisabled,
          label: l10n.stop_recording,
          hint: accessible
              ? l10n.hudHoldToFinishAccessibilityHint
              : l10n.hudHoldToFinishHint,
          onTap: !isDisabled && accessible ? widget.onCompleted : null,
          onLongPress: !isDisabled ? widget.onCompleted : null,
          child: Tooltip(
            message: accessible
                ? l10n.hudHoldToFinishAccessibilityHint
                : l10n.hudHoldToFinishHint,
            triggerMode: TooltipTriggerMode.manual,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _handlePointerDown(e, accessible: accessible),
              onPointerUp: (e) => _handlePointerUp(e, accessible: accessible),
              onPointerCancel: _handlePointerCancel,
              child: SizedBox(
                width: widget.size,
                height: widget.size,
                child: AnimatedBuilder(
                  animation: _holdController,
                  builder: (context, _) {
                    return DecoratedBox(
                      decoration: ShapeDecoration(
                        color: isDisabled
                            ? tokens.statusDanger.withValues(alpha: 0.55)
                            : tokens.statusDanger,
                        shape: CircleBorder(
                          side: tokens.isSunMode
                              ? BorderSide(
                                  color: tokens.inkPrimary,
                                  width: tokens.borderWidth,
                                )
                              : BorderSide.none,
                        ),
                        shadows: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (widget.saving)
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.2,
                              ),
                            )
                          else ...[
                            IgnorePointer(
                              child: SizedBox.expand(
                                child: Padding(
                                  padding: const EdgeInsets.all(2.5),
                                  child: CircularProgressIndicator(
                                    value: _holdController.value,
                                    strokeWidth: 3.5,
                                    color: Colors.white,
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.22,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const FaIcon(
                              FontAwesomeIcons.stop,
                              size: 18,
                              color: Colors.white,
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
