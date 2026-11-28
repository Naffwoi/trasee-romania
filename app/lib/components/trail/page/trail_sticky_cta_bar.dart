import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Sticky bottom call-to-action bar on Trail Detail (`C0`, `C01`, `I2-2`, `RD3-4`),
/// exposing quick Offline Download state (`Offline maps` / `Progress` / `Saved`)
/// alongside the primary `Start navigation` button and optional middle/trailing
/// actions.
class TrailStickyCtaBar extends StatelessWidget {
  const TrailStickyCtaBar({
    super.key,
    required this.availableOffline,
    required this.isDownloading,
    required this.onStartNavigation,
    this.onDownloadOffline,
    this.downloadProgress,
    this.showDownload = true,
    this.compactDownload = false,
    this.showDownloadIcon = true,
    this.includeSavedCheckBadge = false,
    this.isLaunching = false,
    this.downloadLabel,
    this.startLabel,
    this.startIcon = Icons.navigation,
    this.buttonHeight = 52,
    this.borderRadius = 12,
    this.downloadTooltip,
    this.startTooltip,
    this.downloadOuterKey,
    this.startOuterKey,
    this.leadingAction,
    this.middleAction,
    this.trailingActions = const <Widget>[],
  });

  final bool availableOffline;
  final bool isDownloading;
  final double? downloadProgress;
  final VoidCallback? onDownloadOffline;
  final VoidCallback? onStartNavigation;
  final bool showDownload;
  final bool compactDownload;
  final bool showDownloadIcon;
  final bool includeSavedCheckBadge;
  final bool isLaunching;
  final String? downloadLabel;
  final String? startLabel;
  final IconData? startIcon;
  final double buttonHeight;
  final double borderRadius;
  final String? downloadTooltip;
  final String? startTooltip;
  final Key? downloadOuterKey;
  final Key? startOuterKey;
  final Widget? leadingAction;
  final Widget? middleAction;
  final List<Widget> trailingActions;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final resolvedDownloadLabel = availableOffline
        ? l10n.trailStickyDownloaded
        : (downloadLabel ?? l10n.trailStickyDownload);
    final resolvedDownloadTooltip = downloadTooltip ?? resolvedDownloadLabel;
    final resolvedStartLabel = startLabel ?? l10n.trailStickyStartNav;
    final resolvedStartTooltip = startTooltip ?? resolvedStartLabel;

    final Widget downloadIcon = isDownloading
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              value: downloadProgress,
              strokeWidth: 2.2,
              color: tokens.inkPrimary,
            ),
          )
        : availableOffline
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.offline_pin,
                size: 20,
                color: tokens.statusSafe,
              ),
              if (includeSavedCheckBadge) ...[
                const SizedBox(width: 2),
                Icon(
                  Icons.check_rounded,
                  size: 14,
                  color: tokens.statusSafe,
                ),
              ],
            ],
          )
        : Icon(
            Icons.download_outlined,
            size: 20,
            color: tokens.inkPrimary,
          );

    Widget buildDownloadButton() {
      final canTapDownload =
          !isDownloading && !availableOffline && onDownloadOffline != null;
      final showIcon = compactDownload || showDownloadIcon || isDownloading || availableOffline;
      final button = OutlinedButton(
        key: const ValueKey('trail-sticky-download-btn'),
        onPressed: canTapDownload ? onDownloadOffline : null,
        style: OutlinedButton.styleFrom(
          minimumSize: Size(buttonHeight, buttonHeight),
          fixedSize: compactDownload ? Size(buttonHeight, buttonHeight) : Size.fromHeight(buttonHeight),
          padding: compactDownload
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          backgroundColor: availableOffline
              ? tokens.statusSafe.withValues(alpha: tokens.isSunMode ? 0.12 : 0.10)
              : tokens.surfaceCard,
          disabledBackgroundColor: availableOffline
              ? tokens.statusSafe.withValues(alpha: tokens.isSunMode ? 0.12 : 0.10)
              : tokens.surfaceCard,
          side: BorderSide(
            color: availableOffline ? tokens.statusSafe : tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(borderRadius),
          ),
        ),
        child: compactDownload
            ? downloadIcon
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showIcon) ...[
                    downloadIcon,
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      isDownloading && downloadProgress != null
                          ? '${(downloadProgress! * 100).round()}%'
                          : resolvedDownloadLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tabularMetricStyle(
                        (theme.textTheme.labelLarge ?? const TextStyle()).copyWith(
                          color: availableOffline
                              ? tokens.statusSafe
                              : tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      );

      final withTooltip = Tooltip(
        message: resolvedDownloadTooltip,
        child: button,
      );
      if (downloadOuterKey != null) {
        return KeyedSubtree(key: downloadOuterKey, child: withTooltip);
      }
      return withTooltip;
    }

    Widget buildStartButton() {
      final button = FilledButton(
        key: const ValueKey('trail-sticky-start-btn'),
        onPressed: isLaunching ? null : onStartNavigation,
        style: FilledButton.styleFrom(
          backgroundColor: tokens.actionPrimary,
          foregroundColor: tokens.onActionPrimary,
          disabledBackgroundColor: tokens.actionPrimary.withValues(alpha: 0.6),
          disabledForegroundColor: tokens.onActionPrimary,
          minimumSize: Size(0, buttonHeight),
          fixedSize: Size.fromHeight(buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(borderRadius),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLaunching)
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: tokens.onActionPrimary,
                ),
              )
            else if (startIcon != null) ...[
              Icon(startIcon, size: 20, color: tokens.onActionPrimary),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                resolvedStartLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (theme.textTheme.labelLarge ?? const TextStyle())
                    .copyWith(
                      color: tokens.onActionPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ],
        ),
      );

      final withTooltip = Tooltip(
        message: resolvedStartTooltip,
        child: button,
      );
      if (startOuterKey != null) {
        return KeyedSubtree(key: startOuterKey, child: withTooltip);
      }
      return withTooltip;
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? tokens.surfaceElevated : HiikoTokens.surface,
        border: Border(
          top: BorderSide(
            color: tokens.hairlineBorder,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal:
                (trailingActions.isEmpty &&
                    middleAction == null &&
                    leadingAction == null)
                ? 16
                : 12,
            vertical: 10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leadingAction != null) ...[
                leadingAction!,
                const SizedBox(width: 8),
              ],
              if (showDownload) ...[
                if (compactDownload)
                  buildDownloadButton()
                else
                  Expanded(
                    flex: leadingAction != null ? 1 : 5,
                    child: buildDownloadButton(),
                  ),
                SizedBox(
                  width:
                      (trailingActions.isEmpty &&
                          middleAction == null &&
                          leadingAction == null)
                      ? 12
                      : 8,
                ),
              ],
              if (middleAction != null) ...[
                middleAction!,
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: (!compactDownload && showDownload && middleAction == null)
                    ? (leadingAction != null ? 1 : 6)
                    : 1,
                child: buildStartButton(),
              ),
              for (final action in trailingActions) ...[
                const SizedBox(width: 8),
                action,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
