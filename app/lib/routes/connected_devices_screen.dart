import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/health/health_sync_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/timeago_ro.dart';

void _ensureTimeagoLocales() => registerHiikoRoTimeago();

/// Lists active device sessions for the signed-in account and lets the user
/// revoke individual devices or all other devices (`GET/DELETE /account/devices*`).
class ConnectedDevicesScreen extends ConsumerStatefulWidget {
  const ConnectedDevicesScreen({super.key});

  static const String routePath = '/settings/account/devices';

  @override
  ConsumerState<ConnectedDevicesScreen> createState() =>
      _ConnectedDevicesScreenState();
}

class _ConnectedDevicesScreenState
    extends ConsumerState<ConnectedDevicesScreen> {
  bool _busy = false;

  IconData _platformIcon(String platform) {
    switch (platform.toLowerCase()) {
      case 'ios':
        return Icons.phone_iphone;
      case 'android':
        return Icons.phone_android;
      case 'web':
        return Icons.language;
      default:
        return Icons.devices_outlined;
    }
  }

  String _formatWhen(BuildContext context, ConnectedDevice device) {
    _ensureTimeagoLocales();
    final dt = device.lastUsedAt ?? device.created;
    if (dt == null) return '—';
    final lang = Localizations.localeOf(context).languageCode.toLowerCase();
    final locale = lang == 'ro' ? 'ro' : 'en';
    return timeago.format(dt, locale: locale);
  }

  Future<void> _revokeSingle(
    AppLocalizations l10n,
    ConnectedDevice device,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(connectedDevicesProvider.notifier).revokeDevice(device.id);
    } catch (_) {
      if (!mounted) return;
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: l10n.something_went_wrong,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAndRevokeOthers(AppLocalizations l10n) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.connected_devices_revoke_others),
        content: Text(l10n.connected_devices_revoke_others_confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('confirm-revoke-others-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.connected_devices_revoke),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(connectedDevicesProvider.notifier).revokeOthers();
    } catch (_) {
      if (!mounted) return;
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: l10n.something_went_wrong,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final devicesAsync = ref.watch(connectedDevicesProvider);

    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      appBar: HiikoPageHeader(
        backgroundColor: theme.colorScheme.surfaceContainerLow,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          }
        },
        titleText: l10n.connected_devices_title,
      ),
      body: devicesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.something_went_wrong, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => ref.invalidate(connectedDevicesProvider),
                  child: Text(l10n.offline_try_again),
                ),
              ],
            ),
          ),
        ),
        data: (devices) {
          if (devices.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    l10n.connected_devices_empty,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const _HealthAndCaloriePrefsSection(),
              ],
            );
          }

          final hasOtherDevices = devices.any((d) => !d.current);

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              SoftCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < devices.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 66),
                      ListTile(
                        key: ValueKey('connected-device-${devices[i].id}'),
                        leading: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: theme.colorScheme.primary.withValues(
                              alpha: 0.12,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _platformIcon(devices[i].platform),
                            size: 18,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        title: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              devices[i].name.isEmpty
                                  ? devices[i].platform
                                  : devices[i].name,
                            ),
                            if (devices[i].current)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  l10n.connected_devices_this,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          l10n.connected_devices_last_used(
                            _formatWhen(context, devices[i]),
                          ),
                        ),
                        trailing: devices[i].current
                            ? null
                            : IconButton(
                                key: ValueKey('revoke-device-${devices[i].id}'),
                                tooltip: l10n.connected_devices_revoke,
                                icon: Icon(
                                  Icons.logout,
                                  color: theme.colorScheme.error,
                                ),
                                onPressed: _busy
                                    ? null
                                    : () => _revokeSingle(l10n, devices[i]),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasOtherDevices) ...[
                const SizedBox(height: 20),
                SoftCard(
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      key: const ValueKey('revoke-other-devices-btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                        side: BorderSide(color: theme.colorScheme.error),
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _confirmAndRevokeOthers(l10n),
                      child: Text(l10n.connected_devices_revoke_others),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              const _HealthAndCaloriePrefsSection(),
            ],
          );
        },
      ),
    );
  }
}

class _HealthAndCaloriePrefsSection extends ConsumerStatefulWidget {
  const _HealthAndCaloriePrefsSection();

  @override
  ConsumerState<_HealthAndCaloriePrefsSection> createState() =>
      _HealthAndCaloriePrefsSectionState();
}

class _HealthAndCaloriePrefsSectionState
    extends ConsumerState<_HealthAndCaloriePrefsSection> {
  final TextEditingController _bodyWeightCtrl = TextEditingController(
    text: '75',
  );
  final TextEditingController _packWeightCtrl = TextEditingController(
    text: '6',
  );
  bool _userEdited = false;

  @override
  void initState() {
    super.initState();
    _syncControllersFromPrefs(ref.read(smartOutdoorPrefsProvider));
    ref.listenManual<SmartOutdoorPrefs>(smartOutdoorPrefsProvider, (_, next) {
      if (!_userEdited) {
        _syncControllersFromPrefs(next);
      }
    });
  }

  @override
  void dispose() {
    _bodyWeightCtrl.dispose();
    _packWeightCtrl.dispose();
    super.dispose();
  }

  void _syncControllersFromPrefs(SmartOutdoorPrefs prefs) {
    final nextBody = (prefs.userWeightKg ?? 75.0).toStringAsFixed(0);
    final nextPack = (prefs.packWeightKg ?? 6.0).toStringAsFixed(0);
    if (_bodyWeightCtrl.text != nextBody) {
      _bodyWeightCtrl.text = nextBody;
    }
    if (_packWeightCtrl.text != nextPack) {
      _packWeightCtrl.text = nextPack;
    }
  }

  Future<void> _saveWeights() async {
    _userEdited = true;
    final bodyKg = double.tryParse(_bodyWeightCtrl.text.trim());
    final packKg = double.tryParse(_packWeightCtrl.text.trim());
    await ref.read(smartOutdoorPrefsProvider.notifier).update(
      (current) => current.copyWith(
        userWeightKg: bodyKg != null && bodyKg >= 30 && bodyKg <= 220
            ? bodyKg
            : current.userWeightKg,
        packWeightKg: packKg != null && packKg >= 0 && packKg <= 80
            ? packKg
            : current.packWeightKg,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isRo = Localizations.maybeLocaleOf(context)?.languageCode == 'ro';
    final healthService = ref.watch(healthSyncServiceProvider);
    final availability = healthService.availability;

    final statusLabel = switch (availability) {
      HealthSyncAvailability.connected =>
        isRo ? 'Conectat' : 'Connected',
      HealthSyncAvailability.disconnected =>
        isRo ? 'Deconectat' : 'Not connected',
      HealthSyncAvailability.unavailableByBuildGate =>
        isRo
            ? 'Disponibil după configurare Health Connect'
            : 'Available after Health Connect setup',
    };

    return SoftCard(
      key: const ValueKey('health-and-calorie-prefs-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.favorite_border_rounded,
                size: 19,
                color: tokens.actionPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.healthSyncConnectTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (availability !=
                  HealthSyncAvailability.unavailableByBuildGate)
                TextButton(
                  key: const ValueKey('health-sync-connect-btn'),
                  onPressed: () async {
                    await healthService.requestAuthorization();
                    if (mounted) setState(() {});
                  },
                  child: Text(statusLabel),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            statusLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: tokens.inkSecondary,
            ),
          ),
          const Divider(height: 24),
          Text(
            l10n.caloriesEstimatedLabel,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('prefs-user-weight-kg-field'),
                  controller: _bodyWeightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: isRo ? 'Greutate corp (kg)' : 'Body weight (kg)',
                  ),
                  onChanged: (_) => _saveWeights(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const ValueKey('prefs-pack-weight-kg-field'),
                  controller: _packWeightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: isRo
                        ? 'Greutate rucsac (kg)'
                        : 'Pack weight (kg)',
                  ),
                  onChanged: (_) => _saveWeights(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
