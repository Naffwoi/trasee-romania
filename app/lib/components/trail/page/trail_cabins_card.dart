import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';

class TrailCabinsCard extends StatelessWidget {
  const TrailCabinsCard({
    super.key,
    required this.cabins,
    this.onCall,
  });

  final List<TrailCabin> cabins;
  final Future<bool> Function(String phone)? onCall;

  static String formatCabinMinutes(int minutes) {
    final safeMin = minutes < 1 ? 1 : minutes;
    final h = safeMin ~/ 60;
    final m = safeMin % 60;
    if (h > 0 && m > 0) return '$h h $m min';
    if (h > 0) return '$h h';
    return '$m min';
  }

  @override
  Widget build(BuildContext context) {
    if (cabins.isEmpty) return const SizedBox.shrink();

    final visible = cabins.take(3).toList(growable: false);
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dialer = onCall ?? dialPhone;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.trail_cabins_title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) const Divider(height: 16),
            _CabinRow(
              cabin: visible[i],
              l10n: l10n,
              onCall: dialer,
            ),
          ],
        ],
      ),
    );
  }
}

class _CabinRow extends StatelessWidget {
  const _CabinRow({
    required this.cabin,
    required this.l10n,
    required this.onCall,
  });

  final TrailCabin cabin;
  final AppLocalizations l10n;
  final Future<bool> Function(String phone) onCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final etaLabel = l10n.trail_cabin_eta(
      TrailCabinsCard.formatCabinMinutes(cabin.hoursFromStartMinutes),
    );
    final phone = cabin.phone?.trim();
    final hasPhone = phone != null && phone.isNotEmpty;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      cabin.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (cabin.openNow != null) ...[
                    const SizedBox(width: 8),
                    _StatusChip(
                      isOpen: cabin.openNow!,
                      label: cabin.openNow!
                          ? l10n.trail_cabin_open
                          : l10n.trail_cabin_closed,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                etaLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                ),
              ),
            ],
          ),
        ),
        if (hasPhone)
          IconButton(
            tooltip: l10n.trail_cabin_call,
            onPressed: () => onCall(phone),
            style: IconButton.styleFrom(
              backgroundColor: theme.colorScheme.surface,
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
              fixedSize: const Size(38, 38),
              minimumSize: const Size(38, 38),
            ),
            icon: Icon(
              Icons.phone_outlined,
              size: 18,
              color: theme.colorScheme.onSurface,
            ),
          ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.isOpen, required this.label});

  final bool isOpen;
  final String label;

  @override
  Widget build(BuildContext context) {
    final bg = isOpen ? const Color(0xFFE5F4EC) : const Color(0xFFFDECEA);
    final fg = isOpen ? const Color(0xFF0B6B4F) : const Color(0xFF8F1D14);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
