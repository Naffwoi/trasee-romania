import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/settings/settings_offline_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/services/navigation/offline_voice_coach.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class SettingsNotificationsScreen extends ConsumerStatefulWidget {
  const SettingsNotificationsScreen({
    super.key,
    this.prefsStore,
    this.voiceCoach,
  });

  final SmartOutdoorPrefsStore? prefsStore;
  final OfflineVoiceCoach? voiceCoach;

  @override
  ConsumerState<SettingsNotificationsScreen> createState() =>
      _SettingsNotificationsScreenState();
}

class _SettingsNotificationsScreenState
    extends ConsumerState<SettingsNotificationsScreen> {
  late final OfflineVoiceCoach _voiceCoach =
      widget.voiceCoach ?? OfflineVoiceCoach();
  SmartOutdoorPrefs _injectedOutdoorPrefs = const SmartOutdoorPrefs();
  bool _testingVoice = false;
  int _injectedMutationEpoch = 0;

  @override
  void initState() {
    super.initState();
    if (widget.prefsStore != null) {
      unawaited(_loadInjectedOutdoorPrefs());
    }
  }

  Future<void> _loadInjectedOutdoorPrefs() async {
    final store = widget.prefsStore;
    if (store == null) return;
    final epochAtStart = _injectedMutationEpoch;
    final loaded = await store.load();
    if (!mounted || _injectedMutationEpoch != epochAtStart) return;
    setState(() => _injectedOutdoorPrefs = loaded);
  }

  Future<void> _updateOutdoorPrefs(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final injected = widget.prefsStore;
    if (injected == null) {
      await ref.read(smartOutdoorPrefsProvider.notifier).update(transform);
      return;
    }
    final myEpoch = ++_injectedMutationEpoch;
    setState(() => _injectedOutdoorPrefs = transform(_injectedOutdoorPrefs));
    final persisted = await injected.update(transform);
    if (mounted && _injectedMutationEpoch == myEpoch) {
      setState(() => _injectedOutdoorPrefs = persisted);
    }
  }

  Future<void> _testVoice(AppLocalizations l10n) async {
    if (_testingVoice) return;
    setState(() => _testingVoice = true);
    try {
      await _voiceCoach.init(localeCode: l10n.localeName);
      if (!mounted) return;
      final isRo = l10n.localeName.toLowerCase().startsWith('ro');
      if (_voiceCoach.missingPreferredVoice && isRo) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Instalează vocea română în setările telefonului'),
          ),
        );
      }
      final sample = isRo
          ? 'Traseu verificat. Urmează Bandă Roșie.'
          : 'Route verified. Follow Red Stripe.';
      await _voiceCoach.speak(sample, localeCode: l10n.localeName);
    } finally {
      if (mounted) setState(() => _testingVoice = false);
    }
  }

  @override
  void dispose() {
    unawaited(_voiceCoach.dispose());
    super.dispose();
  }

  /// Persists [updated] to the server. `saveToServer` has no internal error
  /// handling, so the DioException is caught here and surfaced as a toast. On
  /// success the watched provider updates the selection optimistically.
  Future<void> _save(
    WidgetRef ref,
    AppLocalizations l10n,
    Settings updated,
  ) async {
    if (!guardOnline(ref, l10n)) return;
    try {
      await ref.read(settingsProvider.notifier).saveToServer(updated);
    } catch (_) {
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.error_saving_settings,
            ),
          );
    }
  }

  /// Builds a section header with the canonical 16/16/16/8 padding and the
  /// single explicit type override on this screen (titleSmall + onSurfaceVariant).
  Widget _sectionHeader(BuildContext context, String label) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
    );
  }

  /// Builds the updated notifications map touching only [key]'s changed field,
  /// then persists. When [settings] is null we cannot build a payload,
  /// so surface the same generic error toast the Privacy screen uses.
  void _onToggle(
    WidgetRef ref,
    AppLocalizations l10n,
    Settings? settings,
    String key, {
    required bool isWeb,
    required bool value,
  }) {
    if (settings == null) {
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.error_saving_settings,
            ),
          );
      return;
    }
    final existing =
        settings.notifications?[key] ??
        const NotificationPreference(web: true, email: true);
    final pref = isWeb
        ? existing.copyWith(web: value)
        : existing.copyWith(email: value);
    final updated = Map<String, NotificationPreference>.from(
      settings.notifications ?? {},
    )..[key] = pref;
    _save(ref, l10n, settings.copyWith(notifications: updated));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsProvider);
    final outdoorPrefs = widget.prefsStore == null
        ? ref.watch(smartOutdoorPrefsProvider)
        : _injectedOutdoorPrefs;
    final colorScheme = Theme.of(context).colorScheme;
    final activeColor = Theme.of(context).brightness == Brightness.dark
        ? colorScheme.onSurface
        : colorScheme.primary;

    // Order: snake_case @JsonValue keys paired with their human-readable
    // settings_notification_* description. The enum's camelCase identifier is
    // never used as a key — it would never match the server's snake_case keys.
    final types = <({String key, String label})>[
      (key: 'trail_comment', label: l10n.settings_notification_trail_comment),
      (key: 'new_follower', label: l10n.settings_notification_new_follower),
      (key: 'trail_share', label: l10n.settings_notification_trail_share),
      (key: 'trail_like', label: l10n.settings_notification_trail_like),
      (key: 'list_share', label: l10n.settings_notification_list_share),
      (
        key: 'summit_log_create',
        label: l10n.settings_notification_summit_log_create,
      ),
      (key: 'trail_mention', label: l10n.settings_notification_trail_mention),
      (
        key: 'comment_mention',
        label: l10n.settings_notification_comment_mention,
      ),
      (
        key: 'summit_log_mention',
        label: l10n.settings_notification_summit_log_mention,
      ),
    ];

    final children = <Widget>[
      const SettingsOfflineBanner(),
      _sectionHeader(context, l10n.voiceCoachToggleLabel),
      ListTile(
        title: Text(l10n.voiceCoachToggleLabel),
        trailing: Switch(
          key: const ValueKey('voice-coach-toggle'),
          value: outdoorPrefs.voiceCoachEnabled,
          activeThumbColor: activeColor,
          onChanged: (value) => unawaited(
            _updateOutdoorPrefs((p) => p.copyWith(voiceCoachEnabled: value)),
          ),
        ),
        onTap: () => unawaited(
          _updateOutdoorPrefs(
            (p) => p.copyWith(voiceCoachEnabled: !p.voiceCoachEnabled),
          ),
        ),
      ),
      ListTile(
        title: Text(l10n.voiceCoachMarkingsToggle),
        trailing: Switch(
          key: const ValueKey('voice-coach-markings-toggle'),
          value: outdoorPrefs.voiceAnnounceMarkings,
          activeThumbColor: activeColor,
          onChanged: (value) => unawaited(
            _updateOutdoorPrefs(
              (p) => p.copyWith(voiceAnnounceMarkings: value),
            ),
          ),
        ),
        onTap: () => unawaited(
          _updateOutdoorPrefs(
            (p) => p.copyWith(voiceAnnounceMarkings: !p.voiceAnnounceMarkings),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('voice-coach-test-btn'),
            onPressed: _testingVoice ? null : () => unawaited(_testVoice(l10n)),
            icon: const Icon(Icons.volume_up),
            label: Text(l10n.voiceCoachTestButton),
          ),
        ),
      ),
      const Divider(height: 1),
      _sectionHeader(context, l10n.navScreenTimeoutTitle),
      RadioGroup<ScreenTimeoutMode>(
        key: const ValueKey('nav-screen-timeout-group'),
        groupValue: outdoorPrefs.screenTimeoutMode,
        onChanged: (value) {
          if (value != null) {
            unawaited(
              _updateOutdoorPrefs(
                (p) => p.copyWith(screenTimeoutMode: value),
              ),
            );
          }
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<ScreenTimeoutMode>(
              key: const ValueKey('nav-screen-timeout-keepOn'),
              title: Text(l10n.navScreenTimeoutKeepOn),
              value: ScreenTimeoutMode.keepOn,
              activeColor: activeColor,
            ),
            RadioListTile<ScreenTimeoutMode>(
              key: const ValueKey('nav-screen-timeout-systemDefault'),
              title: Text(l10n.navScreenTimeoutSystem),
              value: ScreenTimeoutMode.systemDefault,
              activeColor: activeColor,
            ),
            RadioListTile<ScreenTimeoutMode>(
              key: const ValueKey('nav-screen-timeout-wakeForTurns'),
              title: Text(l10n.navScreenTimeoutWakeForTurns),
              value: ScreenTimeoutMode.wakeForTurns,
              activeColor: activeColor,
            ),
          ],
        ),
      ),
    ];
    for (final type in types) {
      children.add(_sectionHeader(context, type.label));
      children.add(
        SwitchListTile(
          title: Text(l10n.web),
          value: settings?.notifications?[type.key]?.web ?? true,
          activeThumbColor: activeColor,
          onChanged: (value) => _onToggle(
            ref,
            l10n,
            settings,
            type.key,
            isWeb: true,
            value: value,
          ),
        ),
      );
      children.add(
        SwitchListTile(
          title: Text(l10n.email),
          value: settings?.notifications?[type.key]?.email ?? true,
          activeThumbColor: activeColor,
          onChanged: (value) => _onToggle(
            ref,
            l10n,
            settings,
            type.key,
            isWeb: false,
            value: value,
          ),
        ),
      );
    }

    return Scaffold(
      appBar: HiikoPageHeader(
        onBack: () => context.pop(),
        titleText: l10n.notifications,
      ),
      body: ListView(children: children),
    );
  }
}
