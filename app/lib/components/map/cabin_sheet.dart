import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/format.dart';

/// Real POI data for a mountain cabin or refuge (Wave RD8-3 B9).
///
/// Only non-null, real fields are rendered by [CabinSheet]; no placeholder or
/// synthetic values are ever invented.
@immutable
class CabinPoiData {
  const CabinPoiData({
    required this.name,
    required this.lat,
    required this.lon,
    this.elevationM,
    this.phone,
    this.openHours,
    this.capacity,
    this.distanceMeters,
  });

  final String name;
  final double lat;
  final double lon;
  final num? elevationM;
  final String? phone;
  final String? openHours;
  final int? capacity;
  final double? distanceMeters;
}

/// Presents [CabinSheet] inside a Hiiko-styled modal bottom sheet.
Future<void> showCabinSheet(
  BuildContext context, {
  required CabinPoiData data,
  String unit = 'metric',
  FutureOr<void> Function(String phone)? onCall,
  VoidCallback? onNavigate,
  FutureOr<void> Function(String coords)? onCopyCoords,
  VoidCallback? onClose,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (sheetCtx) => SingleChildScrollView(
      child: CabinSheet(
        data: data,
        unit: unit,
        onCall: onCall,
        onNavigate: onNavigate,
        onCopyCoords: onCopyCoords,
        onClose: onClose ?? () => Navigator.of(sheetCtx).maybePop(),
      ),
    ),
  );
}

/// Mountain cabin / refuge detail sheet (Wave RD8-3 B9).
///
/// Strictly renders ONLY real non-null fields from [data]. The call button is
/// omitted whenever `data.phone` is null or blank.
class CabinSheet extends StatelessWidget {
  const CabinSheet({
    super.key,
    required this.data,
    this.unit = 'metric',
    this.onCall,
    this.onNavigate,
    this.onCopyCoords,
    this.onClose,
  });

  final CabinPoiData data;
  final String unit;
  final FutureOr<void> Function(String phone)? onCall;
  final VoidCallback? onNavigate;
  final FutureOr<void> Function(String coords)? onCopyCoords;
  final VoidCallback? onClose;

  String _formattedCoords() =>
      '${data.lat.toStringAsFixed(5)}, ${data.lon.toStringAsFixed(5)}';

  Future<void> _handleCall(String trimmedPhone) async {
    if (onCall != null) {
      await onCall!(trimmedPhone);
      return;
    }
    await dialPhone(trimmedPhone);
  }

  void _handleNavigate(BuildContext context) {
    if (onNavigate != null) {
      onNavigate!();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      Navigator.of(context).maybePop();
      router.push(
        '/route-planner',
        extra: <String, dynamic>{'lat': data.lat, 'lon': data.lon},
      );
    }
  }

  Future<void> _handleCopyCoords(BuildContext context) async {
    final coords = _formattedCoords();
    if (onCopyCoords != null) {
      await onCopyCoords!(coords);
      return;
    }
    await Clipboard.setData(ClipboardData(text: coords));
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(coords)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final trimmedPhone = data.phone?.trim();
    final hasPhone = trimmedPhone != null && trimmedPhone.isNotEmpty;
    final trimmedHours = data.openHours?.trim();
    final hasHours = trimmedHours != null && trimmedHours.isNotEmpty;
    final hasElevation =
        data.elevationM != null && data.elevationM!.isFinite;
    final hasDistance =
        data.distanceMeters != null &&
        data.distanceMeters!.isFinite &&
        data.distanceMeters! >= 0;
    final hasCapacity = data.capacity != null && data.capacity! > 0;

    final pillBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final pillFg = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    return Container(
      key: const ValueKey('cabin-sheet'),
      color: tokens.surfaceCard,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: tokens.hairlineBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.cabin_rounded, size: 22, color: pillFg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    data.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: const ValueKey('cabin-sheet-close-btn'),
                tooltip: l10n.close,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onClose ?? () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
              ),
            ],
          ),
          if (hasElevation || hasDistance) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (hasElevation)
                  _MetaChip(
                    key: const ValueKey('cabin-sheet-elevation'),
                    icon: Icons.terrain_outlined,
                    label: l10n.cabin_sheet_elevation(
                      data.elevationM!.round(),
                    ),
                    tokens: tokens,
                  ),
                if (hasDistance)
                  _MetaChip(
                    key: const ValueKey('cabin-sheet-distance'),
                    icon: Icons.near_me_outlined,
                    label: l10n.cabin_sheet_distance(
                      formatDistance(
                        data.distanceMeters,
                        unit: unit,
                        fractionDigits: 1,
                        locale: Localizations.maybeLocaleOf(
                          context,
                        )?.languageCode,
                      ),
                    ),
                    tokens: tokens,
                  ),
              ],
            ),
          ],
          if (hasHours || hasCapacity || hasPhone) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasHours)
                    _DetailRow(
                      key: const ValueKey('cabin-sheet-hours'),
                      icon: Icons.schedule_rounded,
                      text: trimmedHours,
                      tokens: tokens,
                    ),
                  if (hasHours && (hasCapacity || hasPhone))
                    const SizedBox(height: 8),
                  if (hasCapacity)
                    _DetailRow(
                      key: const ValueKey('cabin-sheet-capacity'),
                      icon: Icons.bed_outlined,
                      text: '${data.capacity!}',
                      tokens: tokens,
                      tabular: true,
                    ),
                  if (hasCapacity && hasPhone) const SizedBox(height: 8),
                  if (hasPhone)
                    _DetailRow(
                      key: const ValueKey('cabin-sheet-phone-row'),
                      icon: Icons.phone_outlined,
                      text: trimmedPhone,
                      tokens: tokens,
                      tabular: true,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (hasPhone) ...[
            FilledButton(
              key: const ValueKey('cabin-sheet-call-btn'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => _handleCall(trimmedPhone),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.call_rounded, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      l10n.cabin_sheet_phone,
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
          ],
          FilledButton(
            key: const ValueKey('cabin-sheet-navigate-btn'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              backgroundColor: hasPhone ? pillBg : tokens.actionPrimary,
              foregroundColor: hasPhone ? pillFg : tokens.onActionPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => _handleNavigate(context),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.navigation_outlined, size: 18),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.cabin_sheet_navigate,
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
          OutlinedButton(
            key: const ValueKey('cabin-sheet-copy-coords-btn'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: tokens.inkPrimary,
              side: BorderSide(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => _handleCopyCoords(context),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.copy_rounded, size: 17),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.cabin_sheet_copy_coords,
                    style: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    super.key,
    required this.icon,
    required this.label,
    required this.tokens,
  });

  final IconData icon;
  final String label;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: tokens.inkSecondary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: HiikoTokens.numbers.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    super.key,
    required this.icon,
    required this.text,
    required this.tokens,
    this.tabular = false,
  });

  final IconData icon;
  final String text;
  final OutdoorTokens tokens;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontFamily: HiikoTokens.fontFamily,
      color: tokens.inkPrimary,
      fontWeight: FontWeight.w500,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: tokens.inkSecondary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: tabular ? tabularMetricStyle(baseStyle) : baseStyle,
          ),
        ),
      ],
    );
  }
}
