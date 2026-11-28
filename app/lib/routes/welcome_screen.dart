import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/welcome/topography_background.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/pending_launch_location_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenWidth < 360 ? 20.0 : 28.0;

    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryText = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final cardSurface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final cardBorder = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final primaryColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    void continueAsGuest() {
      ref.read(welcomeSeenProvider.notifier).markSeen();
      final destination = consumePostAuthLocation(
        takeLaunchLocation: ref
            .read(pendingLaunchLocationProvider.notifier)
            .take,
        pendingTrailImport: ref.read(pendingTrailImportProvider),
      );
      context.go(destination);
    }

    void goToSignIn() {
      ref.read(welcomeSeenProvider.notifier).markSeen();
      context.push(AccountRoutes.login);
    }

    void goToCreateAccount() {
      ref.read(welcomeSeenProvider.notifier).markSeen();
      context.push(AccountRoutes.register);
    }

    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: TopographyBackground()),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: horizontalPad,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - 40).clamp(
                        0.0,
                        double.infinity,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 24, bottom: 24),
                          child: Column(
                            children: [
                              SvgPicture.asset(
                                'assets/svgs/logo_text_${theme.brightness.name}.svg',
                                semanticsLabel: kServerDisplayName,
                                height: 76,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                kServerDisplayName,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  color: inkColor,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                l10n.welcome_tagline,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  color: secondaryText,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              HiikoButton(
                                primary: true,
                                large: true,
                                onPressed: continueAsGuest,
                                child: Flexible(
                                  child: Text(
                                    l10n.welcome_continue_guest,
                                    textAlign: TextAlign.center,
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              HiikoButton(
                                secondary: true,
                                onPressed: goToSignIn,
                                child: Flexible(
                                  child: Text(
                                    l10n.welcome_sign_in,
                                    textAlign: TextAlign.center,
                                    softWrap: true,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontWeight: FontWeight.w700,
                                      color: inkColor,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                onPressed: goToCreateAccount,
                                child: Text(
                                  l10n.welcome_create_account,
                                  textAlign: TextAlign.center,
                                  softWrap: true,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: primaryColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
