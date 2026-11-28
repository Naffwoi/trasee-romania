import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/format.dart';

/// Top header row of the Eu (`MeScreen`) tab: 56 px circular forest avatar,
/// 22 px bold display name + stats subtitle (or guest sign-in text link), and
/// a round 42 px white settings button.
class MeHeader extends StatelessWidget {
  const MeHeader({
    super.key,
    required this.user,
    this.actor,
    required this.hikeCount,
    required this.totalDistanceM,
    required this.peakCount,
    this.unit = 'metric',
  });

  final UserEntity? user;
  final Actor? actor;
  final int hikeCount;
  final double totalDistanceM;
  final int peakCount;
  final String unit;

  String _formatTotalDistance(String locale) {
    if (totalDistanceM <= 0 || !totalDistanceM.isFinite) {
      return unit == 'metric' ? '0 km' : '0 mi';
    }
    if (unit == 'metric' && totalDistanceM < 1000) {
      return formatDistance(totalDistanceM, unit: unit, locale: locale);
    }
    return formatDistance(
      totalDistanceM,
      unit: unit,
      fractionDigits: 0,
      locale: locale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final isGuest = user == null;

    final String displayName;
    if (isGuest) {
      displayName = l10n.me_guest_title;
    } else if (actor?.username.trim().isNotEmpty == true) {
      displayName = actor!.username.trim();
    } else if (user!.username.trim().isNotEmpty) {
      displayName = user!.username.trim();
    } else {
      displayName = user!.preferredUsername.trim();
    }

    final handle = actor?.preferredUsername ?? user?.preferredUsername ?? '';
    final seed = displayName.isNotEmpty ? displayName : handle;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (isGuest)
          CircleAvatar(
            radius: 28,
            backgroundColor: tokens.actionPrimary,
            child: Icon(
              Icons.person_outline,
              color: tokens.onActionPrimary,
              size: 26,
            ),
          )
        else
          ActorAvatar(
            actorId: user!.actorId,
            imageUrl: actor?.icon,
            nameSeed: seed,
            radius: 28,
          ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: tokens.inkPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 3),
              if (isGuest)
                InkWell(
                  key: const ValueKey('me-header-signin-link'),
                  onTap: () => context.push('${AccountRoutes.login}?gate=1'),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      l10n.welcome_sign_in,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: tokens.actionPrimary,
                      ),
                    ),
                  ),
                )
              else
                Text(
                  l10n.me_stats_summary(
                    hikeCount,
                    _formatTotalDistance(locale),
                    peakCount,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: tokens.inkSecondary,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          container: true,
          label: 'settings',
          child: IconButton(
            key: const ValueKey('me-header-settings-btn'),
            tooltip: l10n.settings,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            onPressed: () => context.push('/settings'),
            icon: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                shape: BoxShape.circle,
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.settings_outlined,
                size: 20,
                color: tokens.inkPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
