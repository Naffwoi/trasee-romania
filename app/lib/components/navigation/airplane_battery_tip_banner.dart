import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Non-intrusive battery-saving tip banner (`I3-3`) triggered once per active
/// navigation session after `>= 5` continuous minutes without cellular/data
/// connectivity. Dismissible with `X` and never re-shown in the same session.
class AirplaneBatteryTipBanner extends StatefulWidget {
  const AirplaneBatteryTipBanner({
    super.key,
    required this.isOnline,
    this.isNavigating = true,
    this.minOfflineDuration = const Duration(minutes: 5),
    this.onDismissed,
  });

  final bool isOnline;
  final bool isNavigating;
  final Duration minOfflineDuration;
  final VoidCallback? onDismissed;

  @override
  State<AirplaneBatteryTipBanner> createState() =>
      _AirplaneBatteryTipBannerState();
}

class _AirplaneBatteryTipBannerState extends State<AirplaneBatteryTipBanner> {
  Timer? _offlineTimer;
  bool _visible = false;
  bool _dismissedThisSession = false;

  @override
  void initState() {
    super.initState();
    _syncConnectivityWindow();
  }

  @override
  void didUpdateWidget(covariant AirplaneBatteryTipBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isOnline != widget.isOnline ||
        oldWidget.isNavigating != widget.isNavigating ||
        oldWidget.minOfflineDuration != widget.minOfflineDuration) {
      _syncConnectivityWindow();
    }
  }

  @override
  void dispose() {
    _offlineTimer?.cancel();
    _offlineTimer = null;
    super.dispose();
  }

  void _syncConnectivityWindow() {
    if (_dismissedThisSession) {
      _cancelTimer();
      return;
    }

    if (!widget.isNavigating || widget.isOnline) {
      _cancelTimer();
      if (_visible) {
        setState(() => _visible = false);
      }
      return;
    }

    // Offline while actively navigating: start continuous countdown if not
    // already counting or visible.
    if (!_visible && _offlineTimer == null) {
      _offlineTimer = Timer(widget.minOfflineDuration, () {
        _offlineTimer = null;
        if (!mounted ||
            _dismissedThisSession ||
            widget.isOnline ||
            !widget.isNavigating) {
          return;
        }
        setState(() => _visible = true);
      });
    }
  }

  void _cancelTimer() {
    _offlineTimer?.cancel();
    _offlineTimer = null;
  }

  void _handleDismiss() {
    _cancelTimer();
    setState(() {
      _visible = false;
      _dismissedThisSession = true;
    });
    widget.onDismissed?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible || _dismissedThisSession) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    return Container(
      key: const ValueKey('airplane-battery-tip-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.statusInfo,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.airplanemode_active_rounded,
              size: 20,
              color: tokens.statusInfo,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.airplaneTipBannerTitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.airplaneTipBannerBody,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('airplane-tip-dismiss-btn'),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            onPressed: _handleDismiss,
            icon: Icon(Icons.close, size: 18, color: tokens.inkSecondary),
          ),
        ],
      ),
    );
  }
}
