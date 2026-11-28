import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class SettingsClimbsScreen extends ConsumerStatefulWidget {
  const SettingsClimbsScreen({super.key, this.prefsStore});

  final SmartOutdoorPrefsStore? prefsStore;

  @override
  ConsumerState<SettingsClimbsScreen> createState() =>
      _SettingsClimbsScreenState();
}

class _SettingsClimbsScreenState extends ConsumerState<SettingsClimbsScreen> {
  SmartOutdoorPrefs _injectedOutdoorPrefs = const SmartOutdoorPrefs();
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

  Future<void> _setMode(ClimbsAutoSwitchMode mode) async {
    final injected = widget.prefsStore;
    if (injected == null) {
      await ref
          .read(smartOutdoorPrefsProvider.notifier)
          .update((p) => p.copyWith(climbsAutoSwitchMode: mode));
      return;
    }
    final myEpoch = ++_injectedMutationEpoch;
    setState(
      () => _injectedOutdoorPrefs = _injectedOutdoorPrefs.copyWith(
        climbsAutoSwitchMode: mode,
      ),
    );
    final persisted = await injected.update(
      (p) => p.copyWith(climbsAutoSwitchMode: mode),
    );
    if (mounted && _injectedMutationEpoch == myEpoch) {
      setState(() => _injectedOutdoorPrefs = persisted);
    }
  }

  void _handleBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final outdoorPrefs = widget.prefsStore == null
        ? ref.watch(smartOutdoorPrefsProvider)
        : _injectedOutdoorPrefs;
    final colorScheme = Theme.of(context).colorScheme;
    final activeColor = Theme.of(context).brightness == Brightness.dark
        ? colorScheme.onSurface
        : colorScheme.primary;

    return Scaffold(
      appBar: HiikoPageHeader(
        onBack: () => _handleBack(context),
        titleText: l10n.navClimbsTitle,
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              l10n.navClimbsAutoSwitchLabel,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          RadioGroup<ClimbsAutoSwitchMode>(
            key: const ValueKey('nav-climbs-auto-switch-group'),
            groupValue: outdoorPrefs.climbsAutoSwitchMode,
            onChanged: (value) {
              if (value != null) {
                unawaited(_setMode(value));
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<ClimbsAutoSwitchMode>(
                  key: const ValueKey('nav-climbs-mode-off'),
                  title: Text(l10n.navClimbsAutoSwitchOff),
                  value: ClimbsAutoSwitchMode.off,
                  activeColor: activeColor,
                ),
                RadioListTile<ClimbsAutoSwitchMode>(
                  key: const ValueKey('nav-climbs-mode-climbsOnly'),
                  title: Text(l10n.navClimbsAutoSwitchClimbs),
                  value: ClimbsAutoSwitchMode.climbsOnly,
                  activeColor: activeColor,
                ),
                RadioListTile<ClimbsAutoSwitchMode>(
                  key: const ValueKey('nav-climbs-mode-both'),
                  title: Text(l10n.navClimbsAutoSwitchBoth),
                  value: ClimbsAutoSwitchMode.both,
                  activeColor: activeColor,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
