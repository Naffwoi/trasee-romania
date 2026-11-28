import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/theme.dart';

export 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show SunModeNotifier, smartOutdoorPrefsStoreProvider, sunModeProvider;

class SettingsAppearanceScreen extends ConsumerWidget {
  const SettingsAppearanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final currentMode = ref.watch(themeModeProvider);
    final sunMode = ref.watch(sunModeProvider);
    final baseTheme = Theme.of(context);
    final effectiveTheme = sunMode
        ? AppTheme.applySunMode(baseTheme)
        : baseTheme;
    final colorScheme = effectiveTheme.colorScheme;
    final activeColor = effectiveTheme.brightness == Brightness.dark
        ? colorScheme.onSurface
        : colorScheme.primary;

    return Theme(
      data: effectiveTheme,
      child: Scaffold(
        appBar: HiikoPageHeader(
          onBack: () => context.pop(),
          titleText: l10n.appearance,
        ),
        body: RadioGroup<ThemeMode>(
          groupValue: currentMode,
          onChanged: (value) {
            if (value != null) {
              ref.read(localSettingsProvider.notifier).setThemeMode(value);
            }
          },
          child: ListView(
            children: [
              RadioListTile<ThemeMode>(
                title: Text(l10n.theme_light),
                value: ThemeMode.light,
                activeColor: activeColor,
              ),
              RadioListTile<ThemeMode>(
                title: Text(l10n.theme_dark),
                value: ThemeMode.dark,
                activeColor: activeColor,
              ),
              RadioListTile<ThemeMode>(
                title: Text(l10n.theme_system),
                value: ThemeMode.system,
                activeColor: activeColor,
              ),
              const Divider(),
              SwitchListTile(
                key: const ValueKey('sun-mode-toggle'),
                secondary: const Icon(Icons.wb_sunny_outlined),
                title: Text(l10n.sunModeToggleLabel),
                value: sunMode,
                onChanged: (enabled) {
                  ref.read(sunModeProvider.notifier).setEnabled(enabled);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
