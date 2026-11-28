import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

/// Masks middle digits of an emergency phone number for compact display
/// (e.g. `"0722123418"` -> `"0722 *** 418"`).
String maskEmergencyPhone(String raw) {
  final compact = raw.replaceAll(RegExp(r'\s+'), '');
  if (compact.length <= 4) return compact;
  if (compact.length <= 7) {
    return '${compact.substring(0, 2)} *** ${compact.substring(compact.length - 2)}';
  }
  return '${compact.substring(0, 4)} *** ${compact.substring(compact.length - 3)}';
}

/// Block 3 on the Eu (`MeScreen`) tab: plain white list card with no leading
/// icons, hairline divider, and right chevrons for `"Grupul meu"` and
/// `"Contact de urgență"`.
class MeGroupEmergencyCard extends ConsumerWidget {
  const MeGroupEmergencyCard({super.key, this.emergencyContact});

  final EmergencyContact? emergencyContact;

  String _groupSubtitle(AppLocalizations l10n, GroupSessionModel? session) {
    if (session == null) return l10n.me_group_empty;
    final companions = session.members
        .where((m) => !m.isSelf && m.displayName.trim().isNotEmpty)
        .toList(growable: false);
    if (companions.isEmpty) {
      return l10n.me_group_solo(session.code);
    }
    final names = companions
        .take(2)
        .map((m) => m.displayName.trim())
        .join(', ');
    return l10n.me_group_active(names, companions.length);
  }

  String _emergencySubtitle(AppLocalizations l10n) {
    final contact = emergencyContact;
    if (contact == null || contact.name.trim().isEmpty) {
      return l10n.me_emergency_add;
    }
    final name = contact.name.trim();
    final phone = contact.phone.trim();
    if (phone.isEmpty) return name;
    return '$name · ${maskEmergencyPhone(phone)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final session = ref.watch(globalGroupSessionProvider);

    return Material(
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PlainListRow(
            key: const ValueKey('me-group-row'),
            title: l10n.me_group_row,
            subtitle: _groupSubtitle(l10n, session),
            onTap: () => unawaited(openGlobalGroupSheet(context, ref)),
          ),
          Divider(
            height: 1,
            indent: 16,
            endIndent: 16,
            color: tokens.hairlineBorder,
          ),
          _PlainListRow(
            key: const ValueKey('me-emergency-row'),
            title: l10n.me_emergency_row,
            subtitle: _emergencySubtitle(l10n),
            onTap: () => context.push(AccountRoutes.emergency),
          ),
        ],
      ),
    );
  }
}

class _PlainListRow extends StatelessWidget {
  const _PlainListRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final chevronColor = Theme.of(context).brightness == Brightness.dark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HiikoTokens.numbers.copyWith(
                        fontSize: 13.5,
                        color: tokens.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, size: 20, color: chevronColor),
            ],
          ),
        ),
      ),
    );
  }
}
