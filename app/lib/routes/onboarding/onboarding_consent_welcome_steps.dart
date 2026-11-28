import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/onboarding/onboarding_palette.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// A10 Consent: explicit terms & privacy acceptance before A02 Welcome.
class OnboardingConsentStep extends StatefulWidget {
  const OnboardingConsentStep({
    super.key,
    required this.palette,
    required this.onAccept,
    required this.onDecline,
  });

  final OnboardingPalette palette;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<OnboardingConsentStep> createState() => _OnboardingConsentStepState();
}

class _OnboardingConsentStepState extends State<OnboardingConsentStep> {
  bool _termsAccepted = false;
  bool _privacyAccepted = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = widget.palette;
    final canContinue = _termsAccepted && _privacyAccepted;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: p.primary,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.terrain_rounded,
                size: 30,
                color: p.onPrimary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            l10n.onboarding_consent_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Două lucruri, pe scurt. Le găsești și în Setări.',
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 18),
          _ConsentInfoCard(
            icon: Icons.description_outlined,
            title: 'Termeni',
            body:
                'Folosești hărțile pe propria răspundere. Pe munte decizia e a ta.',
            readAllLabel: l10n.onboarding_consent_read_all,
            palette: p,
            onReadAll: () => context.push('/legal/terms'),
          ),
          const SizedBox(height: 12),
          _ConsentInfoCard(
            icon: Icons.verified_user_outlined,
            title: 'Confidențialitate',
            body:
                'Locația ta rămâne pe telefon. O trimitem doar când pornești o tură live sau un SOS.',
            readAllLabel: l10n.onboarding_consent_read_all,
            palette: p,
            onReadAll: () => context.push('/legal/privacy'),
          ),
          const SizedBox(height: 16),
          _ConsentCheckRow(
            label: 'Sunt de acord cu termenii.',
            checked: _termsAccepted,
            palette: p,
            onChanged: (v) => setState(() => _termsAccepted = v ?? false),
          ),
          const SizedBox(height: 8),
          _ConsentCheckRow(
            label: 'Sunt de acord cu confidențialitatea.',
            checked: _privacyAccepted,
            palette: p,
            onChanged: (v) => setState(() => _privacyAccepted = v ?? false),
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
          const SizedBox(height: 14),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            disabled: !canContinue,
            onPressed: canContinue ? widget.onAccept : null,
            child: Flexible(
              child: Text(
                l10n.onboarding_consent_accept,
                textAlign: TextAlign.center,
                softWrap: true,
                style: const TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: widget.onDecline,
            child: Text(
              l10n.onboarding_consent_decline,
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

class _ConsentInfoCard extends StatelessWidget {
  const _ConsentInfoCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.readAllLabel,
    required this.palette,
    required this.onReadAll,
  });

  final IconData icon;
  final String title;
  final String body;
  final String readAllLabel;
  final OnboardingPalette palette;
  final VoidCallback onReadAll;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: palette.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: palette.primary),
          ),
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
                const SizedBox(height: 4),
                Text(
                  body,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 13.5,
                    height: 1.35,
                    color: palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: onReadAll,
                  child: Text(
                    readAllLabel,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: palette.primary,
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

class _ConsentCheckRow extends StatelessWidget {
  const _ConsentCheckRow({
    required this.label,
    required this.checked,
    required this.palette,
    required this.onChanged,
  });

  final String label;
  final bool checked;
  final OnboardingPalette palette;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!checked),
      borderRadius: BorderRadius.circular(8),
      child: Row(
        children: [
          Checkbox(
            value: checked,
            activeColor: palette.primary,
            visualDensity: VisualDensity.compact,
            onChanged: onChanged,
          ),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: palette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A02 Welcome: hero + 3 value bullets + primary CTA + "Am deja cont".
class OnboardingWelcomeStep extends StatelessWidget {
  const OnboardingWelcomeStep({
    super.key,
    required this.palette,
    required this.onStart,
    required this.onHaveAccount,
  });

  final OnboardingPalette palette;
  final VoidCallback onStart;
  final VoidCallback onHaveAccount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 5,
          child: Container(
            color: p.primary,
            alignment: Alignment.center,
            child: Icon(
              Icons.terrain_rounded,
              size: 88,
              color: p.onPrimary.withValues(alpha: 0.9),
            ),
          ),
        ),
        Expanded(
          flex: 6,
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            decoration: BoxDecoration(
              color: p.background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.onboarding_welcome_title,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 28,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 20),
                HighlightRow(
                  icon: Icons.map_outlined,
                  text: l10n.onboarding_welcome_bullet_1,
                  palette: p,
                ),
                const SizedBox(height: 12),
                HighlightRow(
                  icon: Icons.sos_rounded,
                  text: l10n.onboarding_welcome_bullet_2,
                  palette: p,
                ),
                const SizedBox(height: 12),
                HighlightRow(
                  icon: Icons.train_outlined,
                  text: l10n.onboarding_welcome_bullet_3,
                  palette: p,
                ),
                const Spacer(),
                HiikoButton(
                  primary: true,
                  large: true,
                  pill: true,
                  onPressed: onStart,
                  child: Flexible(
                    child: Text(
                      l10n.onboarding_welcome_start,
                      textAlign: TextAlign.center,
                      softWrap: true,
                      style: const TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onHaveAccount,
                  child: Text(
                    l10n.onboarding_welcome_have_account,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: p.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
