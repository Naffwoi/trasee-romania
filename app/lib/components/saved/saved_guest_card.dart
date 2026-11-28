import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_gate.dart';

/// Card shown to guests on the Favorites and Collections segments of
/// `SavedScreen`. Tapping its CTA invokes [accountGateProvider] with
/// [AccountReason.collections].
class SavedGuestCard extends ConsumerWidget {
  const SavedGuestCard({super.key, this.icon = Icons.bookmarks_outlined});

  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final onPrimary = isDark ? HiikoTokens.darkOnPrimary : Colors.white;
    final iconBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Material(
          key: const ValueKey('saved-guest-signin-card'),
          color: surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: iconBg,
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 30, color: primary),
                ),
                const SizedBox(height: 14),
                Text(
                  l10n.account_needed_collections,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('saved-guest-signin-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: onPrimary,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    textStyle: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () {
                    ref.read(accountGateProvider)(
                      context,
                      ref,
                      AccountReason.collections,
                    );
                  },
                  child: Text(l10n.welcome_sign_in),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
