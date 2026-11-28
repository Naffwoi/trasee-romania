import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/welcome/oauth_provider_buttons.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/onboarding/onboarding_palette.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// A03 Account: OAuth provider buttons + email + "Mai târziu".
class OnboardingAccountStep extends StatelessWidget {
  const OnboardingAccountStep({
    super.key,
    required this.palette,
    required this.onEmail,
    required this.onLater,
  });

  final OnboardingPalette palette;
  final VoidCallback onEmail;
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
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: SvgPicture.asset(
              'assets/brand/hiiko_wordmark.svg',
              width: 112,
              colorFilter: ColorFilter.mode(p.primary, BlendMode.srcIn),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.onboarding_account_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.onboarding_account_subtitle,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 24),
          const OAuthProviderButtons(showDivider: false, pill: true),
          const SizedBox(height: 12),
          HiikoButton(
            secondary: true,
            large: true,
            pill: true,
            onPressed: onEmail,
            child: Text(
              l10n.onboarding_account_email,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
            ),
          ),
          const Spacer(),
          Text(
            l10n.onboarding_consent_guest_note,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 13,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onLater,
            child: Text(
              l10n.onboarding_account_later,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: p.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A05 Pace: 3-segment progress bar + pace cards + train toggle.
class OnboardingPaceStep extends StatelessWidget {
  const OnboardingPaceStep({
    super.key,
    required this.palette,
    required this.selectedPace,
    required this.preferTrain,
    required this.onSelectPace,
    required this.onToggleTrain,
    required this.onContinue,
  });

  final OnboardingPalette palette;
  final FitnessPaceLevel selectedPace;
  final bool preferTrain;
  final ValueChanged<FitnessPaceLevel> onSelectPace;
  final ValueChanged<bool> onToggleTrain;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepProgressBar(currentSegment: 1, totalSegments: 3, palette: p),
          const SizedBox(height: 24),
          Text(
            l10n.onboarding_pace_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboarding_pace_subtitle,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          _PaceCard(
            title: l10n.onboarding_pace_relaxed,
            subtitle: l10n.onboarding_pace_relaxed_desc,
            icon: Icons.landscape_outlined,
            selected: selectedPace == FitnessPaceLevel.relaxed,
            palette: p,
            onTap: () => onSelectPace(FitnessPaceLevel.relaxed),
          ),
          const SizedBox(height: 10),
          _PaceCard(
            title: l10n.onboarding_pace_moderate,
            subtitle: l10n.onboarding_pace_moderate_desc,
            icon: Icons.terrain_outlined,
            selected: selectedPace == FitnessPaceLevel.moderate,
            palette: p,
            onTap: () => onSelectPace(FitnessPaceLevel.moderate),
          ),
          const SizedBox(height: 10),
          _PaceCard(
            title: l10n.onboarding_pace_fast,
            subtitle: l10n.onboarding_pace_fast_desc,
            icon: Icons.filter_hdr_outlined,
            selected: selectedPace == FitnessPaceLevel.fast,
            palette: p,
            onTap: () => onSelectPace(FitnessPaceLevel.fast),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                Icon(Icons.train_outlined, color: p.primary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.onboarding_pace_train_toggle,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                ),
                Switch(
                  value: preferTrain,
                  activeTrackColor: p.primary,
                  thumbColor: WidgetStateProperty.all(Colors.white),
                  onChanged: onToggleTrain,
                ),
              ],
            ),
          ),
          const Spacer(),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            onPressed: onContinue,
            child: Text(
              l10n.onboarding_continue,
              style: const TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaceCard extends StatelessWidget {
  const _PaceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final OnboardingPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? palette.surfaceSubtle : palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? palette.primary : palette.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: palette.primary, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 13,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
