import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Displays active or failed background massif pack downloads inside Eu
/// (`MeScreen`) so a hiker who leaves `SettingsOfflineRegionsScreen` can track,
/// cancel, or retry their offline download (S0-9).
class OfflineDownloadProgressBanner extends ConsumerWidget {
  const OfflineDownloadProgressBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(massifPackDownloadsProvider);
    final visible = downloads.values
        .where(
          (entry) =>
              entry.status == MassifDownloadStatus.downloading ||
              entry.status == MassifDownloadStatus.failed,
        )
        .toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final controller = ref.read(massifPackDownloadsProvider.notifier);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _MassifDownloadBannerCard(
              entry: visible[i],
              l10n: l10n,
              theme: theme,
              tokens: tokens,
              onCancel: () => controller.cancelDownload(visible[i].massif.id),
              onRetry: () =>
                  unawaited(controller.retryDownload(visible[i].massif.id)),
              onDismiss: () => controller.dismiss(visible[i].massif.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _MassifDownloadBannerCard extends StatelessWidget {
  const _MassifDownloadBannerCard({
    required this.entry,
    required this.l10n,
    required this.theme,
    required this.tokens,
    required this.onCancel,
    required this.onRetry,
    required this.onDismiss,
  });

  final MassifDownloadTaskState entry;
  final AppLocalizations l10n;
  final ThemeData theme;
  final OutdoorTokens tokens;
  final VoidCallback onCancel;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isFailed = entry.status == MassifDownloadStatus.failed;
    final percent = (entry.progress.fraction * 100).round().clamp(0, 100);

    return SoftCard(
      key: ValueKey('me-offline-download-banner-${entry.massif.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                isFailed
                    ? Icons.error_outline
                    : Icons.download_for_offline_outlined,
                size: 20,
                color: isFailed
                    ? theme.colorScheme.error
                    : tokens.actionPrimary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      isFailed
                          ? l10n.massifDownloadBannerFailed(entry.massif.name)
                          : l10n.massifDownloadBannerDownloading(
                              entry.massif.name,
                              percent,
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isFailed
                          ? (entry.errorMessage ?? l10n.regions_download_failed)
                          : l10n.massifDownloadBannerBackgroundHint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!isFailed)
                IconButton(
                  key: ValueKey('me-offline-download-cancel-${entry.massif.id}'),
                  tooltip: l10n.cancel,
                  onPressed: onCancel,
                  icon: const Icon(Icons.close, size: 18),
                )
              else ...[
                TextButton(
                  key: ValueKey('me-offline-download-retry-${entry.massif.id}'),
                  onPressed: onRetry,
                  child: Text(l10n.regions_retry),
                ),
                IconButton(
                  key: ValueKey(
                    'me-offline-download-dismiss-${entry.massif.id}',
                  ),
                  tooltip: l10n.cancel,
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ],
          ),
          if (!isFailed) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: entry.progress.fraction > 0
                    ? entry.progress.fraction
                    : null,
                color: tokens.actionPrimary,
                minHeight: 5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
