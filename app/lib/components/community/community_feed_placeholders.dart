import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

/// Guest prompt card shown on the Friends tab when signed out.
class CommunityFriendsGuestCard extends ConsumerWidget {
  const CommunityFriendsGuestCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final signupDisabled = ref.watch(
      authMethodsProvider.select((m) => m.asData?.value.signupDisabled ?? false),
    );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SoftCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.community_friends_guest,
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              HiikoButton(
                primary: true,
                onPressed: () => context.push('${AccountRoutes.login}?gate=1'),
                child: Text(l10n.welcome_sign_in),
              ),
              if (!signupDisabled) ...[
                const SizedBox(height: 12),
                HiikoButton(
                  secondary: true,
                  onPressed: () =>
                      context.push('${AccountRoutes.register}?gate=1'),
                  child: Text(l10n.welcome_create_account),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Subtle hint displayed when Nearby community falls back to the map viewport.
class CommunityMapFallbackHint extends StatelessWidget {
  const CommunityMapFallbackHint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mutedColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    return Row(
      children: [
        Icon(Icons.map_outlined, size: 16, color: mutedColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: mutedColor,
            ),
          ),
        ),
      ],
    );
  }
}
