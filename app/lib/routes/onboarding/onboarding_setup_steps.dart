import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/routes/onboarding/onboarding_palette.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// A07 Emergency: inline emergency contact picker.
class OnboardingEmergencyStep extends StatelessWidget {
  const OnboardingEmergencyStep({
    super.key,
    required this.palette,
    required this.contactName,
    required this.contactPhone,
    required this.onPickContact,
    required this.onContinue,
  });

  final OnboardingPalette palette;
  final String? contactName;
  final String? contactPhone;
  final VoidCallback onPickContact;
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
          StepProgressBar(currentSegment: 3, totalSegments: 3, palette: p),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: StepIconBadge(
              icon: Icons.health_and_safety_outlined,
              palette: p,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            l10n.onboarding_emergency_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 26,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            l10n.onboarding_emergency_subtitle,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              height: 1.45,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          if (contactName != null && contactName!.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.primary),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: p.primary,
                    foregroundColor: p.onPrimary,
                    child: Text(contactName![0].toUpperCase()),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contactName!,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        if (contactPhone != null)
                          Text(
                            contactPhone!,
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 13,
                              color: p.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          HiikoButton(
            secondary: true,
            large: true,
            pill: true,
            onPressed: onPickContact,
            child: Text(
              l10n.onboarding_emergency_pick,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: p.ink,
              ),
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

/// A08 First Map: radio list of massifs.
class OnboardingOfflineStep extends StatelessWidget {
  const OnboardingOfflineStep({
    super.key,
    required this.palette,
    required this.massifs,
    required this.selectedId,
    required this.onSelect,
    required this.onDownload,
  });

  final OnboardingPalette palette;
  final List<Massif> massifs;
  final String selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;
    final shown = massifs.take(4).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.onboarding_offline_title,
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
          for (final massif in shown) ...[
            InkWell(
              onTap: () => onSelect(massif.id),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: massif.id == selectedId ? p.surfaceSubtle : p.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: massif.id == selectedId ? p.primary : p.border,
                    width: massif.id == selectedId ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.terrain_outlined, color: p.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        massif.name,
                        style: TextStyle(
                          fontFamily: HiikoTokens.fontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                    ),
                    Icon(
                      massif.id == selectedId
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: massif.id == selectedId ? p.primary : p.textMuted,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
          Text(
            l10n.onboarding_offline_wifi_note,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 13,
              color: p.textSecondary,
            ),
          ),
          const Spacer(),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            onPressed: onDownload,
            child: Text(
              l10n.download,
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

/// A09 Done: summary card + "Mergi la hartă".
class OnboardingDoneStep extends StatelessWidget {
  const OnboardingDoneStep({
    super.key,
    required this.palette,
    required this.onFinish,
  });

  final OnboardingPalette palette;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = palette;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          Center(
            child: StepIconBadge(
              icon: Icons.check_rounded,
              palette: p,
              size: 80,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.onboarding_done_title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.onboarding_done_subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              color: p.textSecondary,
            ),
          ),
          const Spacer(),
          HiikoButton(
            primary: true,
            large: true,
            pill: true,
            onPressed: onFinish,
            child: Text(
              l10n.onboarding_done_cta,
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
