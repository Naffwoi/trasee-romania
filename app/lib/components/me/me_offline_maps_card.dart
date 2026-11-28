import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// One massif pack entry rendered inside [MeOfflineMapsCard].
@immutable
class MeOfflinePackRow {
  const MeOfflinePackRow({
    required this.id,
    required this.name,
    this.isDownloading = false,
    this.progressPercent = 0,
  });

  final String id;
  final String name;
  final bool isDownloading;
  final int progressPercent;
}

/// Block 1 on the Eu (`MeScreen`) tab: white rounded card showing downloaded and
/// active offline massif packs (up to 3 rows) plus the full-width sage/mint
/// pill button `"Adaugă un masiv"` linking to `/settings/regions`.
class MeOfflineMapsCard extends StatelessWidget {
  const MeOfflineMapsCard({
    super.key,
    required this.packs,
    required this.totalBytes,
  });

  final List<MeOfflinePackRow> packs;
  final int totalBytes;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pillBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final visiblePacks = packs.take(3).toList(growable: false);
    final sizeLabel = totalBytes > 0 ? formatBytes(totalBytes) : null;

    return Material(
      key: const ValueKey('me-offline-maps-card'),
      color: tokens.surfaceCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.me_offline_maps_row,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
                if (sizeLabel != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    sizeLabel,
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (visiblePacks.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  l10n.offline_storage_empty,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 14,
                    color: tokens.inkSecondary,
                  ),
                ),
              )
            else ...[
              for (var i = 0; i < visiblePacks.length; i++) ...[
                _PackRow(pack: visiblePacks[i], l10n: l10n, tokens: tokens),
                SizedBox(height: i == visiblePacks.length - 1 ? 14 : 10),
              ],
            ],
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const ValueKey('me-offline-add-massif-btn'),
                onPressed: () => context.push('/settings/regions'),
                style: FilledButton.styleFrom(
                  backgroundColor: pillBg,
                  foregroundColor: tokens.actionPrimary,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: tokens.isSunMode
                        ? BorderSide(
                            color: tokens.hairlineBorder,
                            width: tokens.borderWidth,
                          )
                        : BorderSide.none,
                  ),
                  textStyle: const TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(
                  l10n.me_offline_add_massif,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PackRow extends StatelessWidget {
  const _PackRow({
    required this.pack,
    required this.l10n,
    required this.tokens,
  });

  final MeOfflinePackRow pack;
  final AppLocalizations l10n;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            pack.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: tokens.inkPrimary,
            ),
          ),
        ),
        const SizedBox(width: 12),
        if (pack.isDownloading)
          Text(
            l10n.me_offline_pack_downloading(pack.progressPercent),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: HiikoTokens.numbers.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: tokens.inkSecondary,
            ),
          )
        else
          Text(
            l10n.me_offline_pack_ready,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: tokens.actionPrimary,
            ),
          ),
      ],
    );
  }
}
