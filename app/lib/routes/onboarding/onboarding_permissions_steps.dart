import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/onboarding/onboarding_palette.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// A06 Location: explains why location is needed before requesting permission.
class OnboardingLocationStep extends StatelessWidget {
  const OnboardingLocationStep({
    super.key,
    required this.palette,
    required this.busy,
    required this.onAllow,
    required this.onLater,
  });

  final OnboardingPalette palette;
  final bool busy;
  final VoidCallback onAllow;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepProgressBar(currentSegment: 2, totalSegments: 3, palette: p),
          const SizedBox(height: 24),
          Container(
            height: 160,
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: p.border),
            ),
            child: Center(
              child: StepIconBadge(
                icon: Icons.my_location_rounded,
                palette: p,
                size: 72,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.onboarding_location_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 26,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 16),
          HighlightRow(
            icon: Icons.check_circle_outline,
            text: l10n.onboarding_welcome_bullet_2,
            palette: p,
          ),
          const Spacer(),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            loading: busy,
            onPressed: onAllow,
            child: Text(
              l10n.onboarding_location_allow,
              style: const TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy ? null : onLater,
            child: Text(
              l10n.onboarding_location_later,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A11 Notifications: pre-prompt explanation before calling requestPermission.
class OnboardingNotificationsStep extends StatelessWidget {
  const OnboardingNotificationsStep({
    super.key,
    required this.palette,
    required this.busy,
    required this.onAllow,
    required this.onLater,
  });

  final OnboardingPalette palette;
  final bool busy;
  final VoidCallback onAllow;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: StepIconBadge(
              icon: Icons.notifications_active_outlined,
              palette: p,
              size: 64,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.onboarding_notifications_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.onboarding_notifications_subtitle,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
          const Spacer(),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            loading: busy,
            onPressed: onAllow,
            child: Text(
              l10n.onboarding_notifications_allow,
              style: const TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy ? null : onLater,
            child: Text(
              l10n.onboarding_notifications_later,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
