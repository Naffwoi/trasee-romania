import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/components/settings/settings_offline_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/account_api.dart';

/// Native names for supported profile languages (same convention as
/// `settings_language_screen.dart`).
const Map<String, String> _profileLanguages = {
  'ro': 'Română',
  'en': 'English',
};

const List<String> _experienceLevels = [
  'beginner',
  'intermediate',
  'advanced',
];

/// Displays and edits the user's account profile fields (`display_name`,
/// `phone`, `city`, `language`, `experience_level`) via `/api/v1/account`.
class AccountProfileScreen extends ConsumerStatefulWidget {
  const AccountProfileScreen({super.key});

  @override
  ConsumerState<AccountProfileScreen> createState() =>
      _AccountProfileScreenState();
}

class _AccountProfileScreenState extends ConsumerState<AccountProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _cityController = TextEditingController();

  String? _language;
  String? _experienceLevel;
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _displayNameController.dispose();
    _phoneController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  void _hydrateFromProfile(AccountProfile? profile) {
    if (_initialized || profile == null) return;
    _initialized = true;
    _displayNameController.text = profile.displayName;
    _phoneController.text = profile.phone;
    _cityController.text = profile.city;
    _language = _profileLanguages.containsKey(profile.language)
        ? profile.language
        : null;
    _experienceLevel = _experienceLevels.contains(profile.experienceLevel)
        ? profile.experienceLevel
        : null;
  }

  String _experienceLabel(AppLocalizations l10n, String level) {
    switch (level) {
      case 'beginner':
        return l10n.experience_beginner;
      case 'intermediate':
        return l10n.experience_intermediate;
      case 'advanced':
        return l10n.experience_advanced;
      default:
        return level;
    }
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_saving) return;
    if (!guardOnline(ref, l10n)) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(accountProfileProvider.notifier)
          .updateProfile(
            displayName: _displayNameController.text.trim(),
            phone: _phoneController.text.trim(),
            city: _cityController.text.trim(),
            language: _language,
            experienceLevel: _experienceLevel,
          );
      if (!mounted) return;
      context.pop();
    } catch (_) {
      if (!mounted) return;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.error_saving_settings,
            ),
          );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final profileAsync = ref.watch(accountProfileProvider);
    final online = ref.watch(onlineStatusProvider);

    profileAsync.whenData(_hydrateFromProfile);

    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      appBar: HiikoPageHeader(
        backgroundColor: theme.colorScheme.surfaceContainerLow,
        onBack: () => context.pop(),
        titleText: l10n.profile_title,
      ),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.something_went_wrong,
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(accountProfileProvider),
                  child: Text(l10n.offline_try_again),
                ),
              ],
            ),
          ),
        ),
        data: (_) => Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              const SettingsOfflineBanner(),
              SoftCard(
                child: Column(
                  children: [
                    TextFormField(
                      controller: _displayNameController,
                      enabled: online && !_saving,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.register_display_name,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _phoneController,
                      enabled: online && !_saving,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.profile_phone,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _cityController,
                      enabled: online && !_saving,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.profile_city,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _language,
                      decoration: InputDecoration(
                        labelText: l10n.profile_language,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final entry in _profileLanguages.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (online && !_saving)
                          ? (value) => setState(() => _language = value)
                          : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _experienceLevel,
                      decoration: InputDecoration(
                        labelText: l10n.profile_experience,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final level in _experienceLevels)
                          DropdownMenuItem(
                            value: level,
                            child: Text(_experienceLabel(l10n, level)),
                          ),
                      ],
                      onChanged: (online && !_saving)
                          ? (value) => setState(() => _experienceLevel = value)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: (!online || _saving) ? null : () => _save(l10n),
                  child: _saving
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: theme.colorScheme.onPrimary,
                          ),
                        )
                      : Text(l10n.save),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
