import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Displays honest, manual battery-saving suggestions for hikers running low
/// on power (`G8`).
///
/// Never mutates OS settings (brightness, radio, battery saver) automatically.
class LowBatteryScreen extends StatefulWidget {
  const LowBatteryScreen({
    super.key,
    this.onOpenOfflineMaps,
    this.onShareLocation,
  });

  final VoidCallback? onOpenOfflineMaps;
  final Future<void> Function()? onShareLocation;

  @override
  State<LowBatteryScreen> createState() => _LowBatteryScreenState();
}

class _LowBatteryScreenState extends State<LowBatteryScreen> {
  bool _sharingLocation = false;

  Future<void> _handleShareLocation() async {
    final callback = widget.onShareLocation;
    if (callback == null || _sharingLocation) return;
    setState(() => _sharingLocation = true);
    try {
      await callback();
    } finally {
      if (mounted) {
        setState(() => _sharingLocation = false);
      }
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final iconBadgeBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        leading: HiikoHeaderIconButton(
          key: const ValueKey('low-battery-back-btn'),
          icon: Icons.arrow_back_rounded,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        titleText: l10n.low_battery_title,
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                l10n.low_battery_subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkSecondary,
                  height: 1.4,
                ),
              ),
            ),
            _SuggestionCard(
              key: const ValueKey('low-battery-tip-brightness'),
              tokens: tokens,
              icon: Icons.brightness_low_rounded,
              iconColor: tokens.statusWarning,
              iconBackground: iconBadgeBg,
              title: l10n.low_battery_tip_brightness_title,
              body: l10n.low_battery_tip_brightness_body,
            ),
            const SizedBox(height: 12),
            _SuggestionCard(
              key: const ValueKey('low-battery-tip-maps'),
              tokens: tokens,
              icon: Icons.download_done_rounded,
              iconColor: tokens.actionPrimary,
              iconBackground: iconBadgeBg,
              title: l10n.low_battery_tip_map_title,
              body: l10n.low_battery_tip_map_body,
              action: widget.onOpenOfflineMaps == null
                  ? null
                  : SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('low-battery-offline-maps-btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.actionPrimary,
                          side: BorderSide(
                            color: tokens.actionPrimary,
                            width: tokens.isSunMode ? 1.5 : 1.2,
                          ),
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: widget.onOpenOfflineMaps,
                        icon: const Icon(Icons.map_outlined, size: 19),
                        label: Text(
                          l10n.low_battery_action_offline_maps,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            _SuggestionCard(
              key: const ValueKey('low-battery-tip-share'),
              tokens: tokens,
              icon: Icons.share_location_rounded,
              iconColor: tokens.actionPrimary,
              iconBackground: iconBadgeBg,
              title: l10n.low_battery_tip_share_title,
              body: l10n.low_battery_tip_share_body,
              action: widget.onShareLocation == null
                  ? null
                  : SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('low-battery-share-location-btn'),
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.actionPrimary,
                          foregroundColor: tokens.onActionPrimary,
                          minimumSize: const Size(48, 52),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: _sharingLocation
                            ? null
                            : _handleShareLocation,
                        icon: _sharingLocation
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  value: disableAnimations ? 0.7 : null,
                                  strokeWidth: 2,
                                  color: tokens.onActionPrimary,
                                ),
                              )
                            : const Icon(Icons.ios_share_rounded, size: 19),
                        label: Text(
                          l10n.low_battery_action_share_now,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    super.key,
    required this.tokens,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.body,
    this.action,
  });

  final OutdoorTokens tokens;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconBackground,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 22, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: tokens.inkSecondary,
                          height: 1.38,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (action != null) ...[
              const SizedBox(height: 14),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
