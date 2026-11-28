import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/pending_launch_location_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/onboarding/onboarding_account_pace_steps.dart';
import 'package:hiiko/routes/onboarding/onboarding_consent_welcome_steps.dart';
import 'package:hiiko/routes/onboarding/onboarding_palette.dart';
import 'package:hiiko/routes/onboarding/onboarding_permissions_steps.dart';
import 'package:hiiko/routes/onboarding/onboarding_setup_steps.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

export 'package:hiiko/routes/onboarding/onboarding_palette.dart'
    show OnboardingStep, resolveNearestOnboardingMassif, shouldShowOnboarding;

class OnboardingFlowScreen extends ConsumerStatefulWidget {
  const OnboardingFlowScreen({
    super.key,
    this.initialStep = OnboardingStep.consent,
    this.onRequestPermissions,
    this.onRequestNotifications,
  });

  final OnboardingStep initialStep;
  final Future<void> Function()? onRequestPermissions;
  final Future<void> Function()? onRequestNotifications;

  @override
  ConsumerState<OnboardingFlowScreen> createState() =>
      _OnboardingFlowScreenState();
}

class _OnboardingFlowScreenState extends ConsumerState<OnboardingFlowScreen> {
  late OnboardingStep _step;
  FitnessPaceLevel _selectedPace = FitnessPaceLevel.moderate;
  bool _preferTrain = false;
  bool _permissionBusy = false;
  String _selectedMassifId = 'bucegi';
  String? _emergencyName;
  String? _emergencyPhone;

  static const _sequence = [
    OnboardingStep.consent,
    OnboardingStep.welcome,
    OnboardingStep.account,
    OnboardingStep.pace,
    OnboardingStep.location,
    OnboardingStep.notifications,
    OnboardingStep.emergency,
    OnboardingStep.offline,
    OnboardingStep.done,
  ];

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep;
  }

  void _next() {
    final idx = _sequence.indexOf(_step);
    if (idx < 0 || idx >= _sequence.length - 1) {
      _finish();
      return;
    }
    setState(() => _step = _sequence[idx + 1]);
  }

  void _back() {
    final idx = _sequence.indexOf(_step);
    if (idx > 0) {
      setState(() => _step = _sequence[idx - 1]);
    } else if (context.canPop()) {
      context.pop();
    }
  }

  void _finish() {
    ref.read(welcomeSeenProvider.notifier).markSeen();
    final destination = consumePostAuthLocation(
      takeLaunchLocation: ref.read(pendingLaunchLocationProvider.notifier).take,
      pendingTrailImport: ref.read(pendingTrailImportProvider),
    );
    context.go(destination);
  }

  Future<void> _requestLocation() async {
    setState(() => _permissionBusy = true);
    try {
      if (widget.onRequestPermissions != null) {
        await widget.onRequestPermissions!();
      } else {
        await Geolocator.requestPermission();
      }
    } catch (_) {
      // Best-effort: user can enable location later in Settings.
    } finally {
      if (mounted) {
        setState(() => _permissionBusy = false);
        _next();
      }
    }
  }

  Future<void> _requestNotifications() async {
    setState(() => _permissionBusy = true);
    try {
      // Notification permission is requested only after this pre-prompt.
      if (widget.onRequestNotifications != null) {
        await widget.onRequestNotifications!();
      } else {
        await ensureLocalNotificationsInitialized(
          FlutterLocalNotificationsPlugin(),
        );
      }
    } catch (_) {
      // Best-effort: user can enable notifications later in Settings.
    } finally {
      if (mounted) {
        setState(() => _permissionBusy = false);
        _next();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = OnboardingPalette.of(context);
    final l10n = AppLocalizations.of(context)!;
    final showTopBar = _step != OnboardingStep.welcome;
    final showTopSkip =
        _step != OnboardingStep.notifications &&
        _step != OnboardingStep.account &&
        _step != OnboardingStep.location &&
        _step != OnboardingStep.done;

    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: Column(
          children: [
            if (showTopBar && _step != OnboardingStep.consent)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _step != OnboardingStep.consent
                        ? IconButton(
                            onPressed: _back,
                            icon: Icon(Icons.arrow_back_ios_new, color: p.ink),
                          )
                        : const SizedBox(width: 48),
                    if (showTopSkip)
                      TextButton(
                        onPressed: _finish,
                        child: Text(
                          l10n.onboarding_account_later,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 48),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: switch (_step) {
                OnboardingStep.consent => OnboardingConsentStep(
                  palette: p,
                  onAccept: _next,
                  onDecline: _finish,
                ),
                OnboardingStep.welcome => OnboardingWelcomeStep(
                  palette: p,
                  onStart: _next,
                  onHaveAccount: () {
                    ref.read(welcomeSeenProvider.notifier).markSeen();
                    context.push(AccountRoutes.login);
                  },
                ),
                OnboardingStep.account => OnboardingAccountStep(
                  palette: p,
                  onEmail: () => context.push(AccountRoutes.register),
                  onLater: _next,
                ),
                OnboardingStep.pace => OnboardingPaceStep(
                  palette: p,
                  selectedPace: _selectedPace,
                  preferTrain: _preferTrain,
                  onSelectPace: (pace) => setState(() => _selectedPace = pace),
                  onToggleTrain: (v) => setState(() => _preferTrain = v),
                  onContinue: _next,
                ),
                OnboardingStep.location => OnboardingLocationStep(
                  palette: p,
                  busy: _permissionBusy,
                  onAllow: _requestLocation,
                  onLater: _next,
                ),
                OnboardingStep.notifications => OnboardingNotificationsStep(
                  palette: p,
                  busy: _permissionBusy,
                  onAllow: _requestNotifications,
                  onLater: _next,
                ),
                OnboardingStep.emergency => OnboardingEmergencyStep(
                  palette: p,
                  contactName: _emergencyName,
                  contactPhone: _emergencyPhone,
                  onPickContact: () => context.push('/settings/emergency'),
                  onContinue: _next,
                ),
                OnboardingStep.offline => OnboardingOfflineStep(
                  palette: p,
                  massifs: kDefaultRomanianMassifs,
                  selectedId: _selectedMassifId,
                  onSelect: (id) => setState(() => _selectedMassifId = id),
                  onDownload: _next,
                ),
                OnboardingStep.done => OnboardingDoneStep(
                  palette: p,
                  onFinish: _finish,
                ),
              },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
