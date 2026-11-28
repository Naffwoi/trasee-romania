import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/planned_trip.dart';
import 'package:hiiko/services/planned_trips_repository.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

/// Collaborative planned trips screen with 1-tap live group activation (K4-2).
class PlannedTripsScreen extends ConsumerStatefulWidget {
  const PlannedTripsScreen({
    super.key,
    this.onShareInvite,
    this.nowProvider,
  });

  /// Optional test seam overriding `SharePlus.instance.share` for invite links.
  @visibleForTesting
  final Future<void> Function(String text, {String? subject})? onShareInvite;

  /// Optional clock override for deterministic upcoming/past sectioning.
  @visibleForTesting
  final DateTime Function()? nowProvider;

  @override
  ConsumerState<PlannedTripsScreen> createState() => _PlannedTripsScreenState();
}

class _PlannedTripsScreenState extends ConsumerState<PlannedTripsScreen> {
  final Set<String> _activatingTripIds = <String>{};
  final Set<String> _deletingTripIds = <String>{};

  Future<void> _refresh() async {
    try {
      await ref.read(plannedTripsProvider.notifier).refresh();
    } catch (_) {
      if (mounted) {
        ref.invalidate(plannedTripsProvider);
      }
    }
  }

  Future<void> _openCreateSheet() async {
    final now = (widget.nowProvider ?? DateTime.now)().toUtc();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => _CreateTripSheet(referenceNow: now),
    );
  }

  Future<void> _openJoinDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const _JoinTripDialog(),
    );
  }

  Future<void> _shareInvite(PlannedTrip trip, AppLocalizations l10n) async {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final dates = _formatTripDateRange(trip.startDate, trip.endDate, locale);
    final inviteCode = trip.inviteCode.trim();
    final text = <String>[
      trip.title,
      l10n.plannedTripDatesLabel(dates),
      if (inviteCode.isNotEmpty) l10n.group_code_share(inviteCode),
      if (inviteCode.isNotEmpty)
        'https://maps.skillfy.ro/trips?invite=${Uri.encodeQueryComponent(inviteCode)}',
    ].join('\n');

    final customShare = widget.onShareInvite;
    if (customShare != null) {
      await customShare(text, subject: trip.title);
      return;
    }

    await SharePlus.instance.share(
      ShareParams(text: text, subject: trip.title),
    );
  }

  Future<void> _activateLiveGroup(
    PlannedTrip trip,
    AppLocalizations l10n,
  ) async {
    if (_activatingTripIds.contains(trip.id)) return;
    setState(() => _activatingTripIds.add(trip.id));
    try {
      final result = await ref
          .read(plannedTripsProvider.notifier)
          .activateGroup(trip.id);
      if (!mounted) return;
      final tokens = OutdoorTokens.of(context);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: tokens.statusSafe,
          content: Text(
            l10n.plannedTripGroupActiveToast(result.liveGroupCode),
            style: TextStyle(color: tokens.onActionPrimary),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final tokens = OutdoorTokens.of(context);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: tokens.statusDanger,
          content: Text(
            e.toString(),
            style: TextStyle(color: tokens.onActionPrimary),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _activatingTripIds.remove(trip.id));
      }
    }
  }

  Future<void> _confirmAndDelete(
    PlannedTrip trip,
    AppLocalizations l10n,
  ) async {
    if (!trip.isOwner || _deletingTripIds.contains(trip.id)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final tokens = OutdoorTokens.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.delete),
          content: Text(trip.title),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: tokens.statusDanger,
                foregroundColor: tokens.onActionPrimary,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.delete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingTripIds.add(trip.id));
    try {
      await ref.read(plannedTripsProvider.notifier).deleteTrip(trip.id);
    } catch (e) {
      if (!mounted) return;
      final tokens = OutdoorTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: tokens.statusDanger,
          content: Text(
            e.toString(),
            style: TextStyle(color: tokens.onActionPrimary),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _deletingTripIds.remove(trip.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final tripsAsync = ref.watch(plannedTripsProvider);
    final trips = tripsAsync.value;
    final hasTrips = trips != null && trips.isNotEmpty;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        leading: HiikoHeaderIconButton(
          key: const ValueKey('planned-trips-back-button'),
          tooltip: l10n.trail_action_back,
          icon: Icons.arrow_back_rounded,
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            if (router != null && router.canPop()) {
              router.pop();
            } else if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              router?.go('/map');
            }
          },
        ),
        titleText: l10n.plannedTripTitle,
        actions: [
          HiikoHeaderIconButton(
            key: const ValueKey('planned-trips-join-action'),
            tooltip: l10n.group_join,
            onPressed: _openJoinDialog,
            icon: Icons.group_add_outlined,
          ),
        ],
      ),
      floatingActionButton: hasTrips
          ? FloatingActionButton.extended(
              key: const ValueKey('planned-trips-create-fab'),
              backgroundColor: tokens.actionPrimary,
              foregroundColor: tokens.onActionPrimary,
              onPressed: _openCreateSheet,
              icon: const Icon(Icons.add_rounded),
              label: Text(
                l10n.plannedTripCreateButton,
                style: const TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : null,
      body: _buildBody(context, l10n, tokens, tripsAsync),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppLocalizations l10n,
    OutdoorTokens tokens,
    AsyncValue<List<PlannedTrip>> tripsAsync,
  ) {
    final trips = tripsAsync.value;
    if (trips == null && tripsAsync.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (trips == null && tripsAsync.hasError) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            _ErrorCard(
              tokens: tokens,
              message: tripsAsync.error.toString(),
              retryLabel: l10n.sync_section_retry,
              onRetry: _refresh,
            ),
          ],
        ),
      );
    }

    final list = trips ?? const <PlannedTrip>[];
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
          children: [
            _EmptyTripsCard(
              tokens: tokens,
              l10n: l10n,
              onCreate: _openCreateSheet,
              onJoin: _openJoinDialog,
            ),
          ],
        ),
      );
    }

    final split = PlannedTripsRepository.splitUpcomingAndPast(
      list,
      now: widget.nowProvider?.call(),
    );

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          if (split.upcoming.isNotEmpty) ...[
            _SectionHeader(
              title: l10n.plannedTripUpcomingSection,
              tokens: tokens,
            ),
            const SizedBox(height: 8),
            for (final trip in split.upcoming) ...[
              _PlannedTripCard(
                key: ValueKey('planned-trip-card-${trip.id}'),
                trip: trip,
                tokens: tokens,
                l10n: l10n,
                isActivating: _activatingTripIds.contains(trip.id),
                isDeleting: _deletingTripIds.contains(trip.id),
                onShare: () => _shareInvite(trip, l10n),
                onActivateLiveGroup: () => _activateLiveGroup(trip, l10n),
                onDelete: trip.isOwner
                    ? () => _confirmAndDelete(trip, l10n)
                    : null,
              ),
              const SizedBox(height: 12),
            ],
          ],
          if (split.past.isNotEmpty) ...[
            if (split.upcoming.isNotEmpty) const SizedBox(height: 8),
            _SectionHeader(
              title: l10n.plannedTripPastSection,
              tokens: tokens,
            ),
            const SizedBox(height: 8),
            for (final trip in split.past) ...[
              _PlannedTripCard(
                key: ValueKey('planned-trip-card-${trip.id}'),
                trip: trip,
                tokens: tokens,
                l10n: l10n,
                isActivating: _activatingTripIds.contains(trip.id),
                isDeleting: _deletingTripIds.contains(trip.id),
                onShare: () => _shareInvite(trip, l10n),
                onActivateLiveGroup: () => _activateLiveGroup(trip, l10n),
                onDelete: trip.isOwner
                    ? () => _confirmAndDelete(trip, l10n)
                    : null,
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.tokens});

  final String title;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontFamily: HiikoTokens.fontFamily,
          color: tokens.inkSecondary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _EmptyTripsCard extends StatelessWidget {
  const _EmptyTripsCard({
    required this.tokens,
    required this.l10n,
    required this.onCreate,
    required this.onJoin,
  });

  final OutdoorTokens tokens;
  final AppLocalizations l10n;
  final VoidCallback onCreate;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.terrain_rounded,
            size: 40,
            color: tokens.actionPrimary,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.plannedTripEmptyState,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('planned-trips-empty-create-button'),
            style: FilledButton.styleFrom(
              backgroundColor: tokens.actionPrimary,
              foregroundColor: tokens.onActionPrimary,
            ),
            onPressed: onCreate,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add_rounded, size: 18),
                const SizedBox(width: 8),
                Flexible(child: Text(l10n.plannedTripCreateButton)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onJoin,
            child: Text(l10n.group_join_label),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({
    required this.tokens,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final OutdoorTokens tokens;
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.statusDanger,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: onRetry,
              child: Text(retryLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlannedTripCard extends StatelessWidget {
  const _PlannedTripCard({
    super.key,
    required this.trip,
    required this.tokens,
    required this.l10n,
    required this.isActivating,
    required this.isDeleting,
    required this.onShare,
    required this.onActivateLiveGroup,
    this.onDelete,
  });

  final PlannedTrip trip;
  final OutdoorTokens tokens;
  final AppLocalizations l10n;
  final bool isActivating;
  final bool isDeleting;
  final VoidCallback onShare;
  final VoidCallback onActivateLiveGroup;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final datesText = _formatTripDateRange(trip.startDate, trip.endDate, locale);
    final sportMode = _parseSportMode(trip.sportMode);
    final liveCode = trip.liveGroupCode?.trim() ?? '';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  trip.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onDelete != null)
                IconButton(
                  key: ValueKey('planned-trip-delete-${trip.id}'),
                  tooltip: l10n.delete,
                  visualDensity: VisualDensity.compact,
                  onPressed: isDeleting ? null : onDelete,
                  icon: isDeleting
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.statusDanger,
                          ),
                        )
                      : Icon(
                          Icons.delete_outline_rounded,
                          color: tokens.statusDanger,
                        ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: tokens.inkSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.plannedTripDatesLabel(datesText),
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 14,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (trip.massifId != null && trip.massifId!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              trip.massifId!.trim(),
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: tokens.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (trip.notes.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              trip.notes.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: tokens.inkSecondary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _InfoPill(
                icon: _sportIcon(sportMode),
                label: _sportLabel(l10n, sportMode),
                tokens: tokens,
              ),
              _InfoPill(
                icon: Icons.group_outlined,
                label: l10n.plannedTripCompanionsLabel(trip.companionsCount),
                tokens: tokens,
              ),
              if (liveCode.isNotEmpty)
                _InfoPill(
                  key: ValueKey('planned-trip-live-badge-${trip.id}'),
                  icon: Icons.sensors_rounded,
                  label: l10n.group_active_pill(liveCode),
                  tokens: tokens,
                  accentColor: tokens.statusSafe,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: ValueKey('planned-trip-share-${trip.id}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.inkPrimary,
                  side: BorderSide(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onPressed: onShare,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.share_outlined, size: 18),
                    const SizedBox(width: 6),
                    Flexible(child: Text(l10n.plannedTripInviteShareAction)),
                  ],
                ),
              ),
              FilledButton(
                key: ValueKey('planned-trip-activate-${trip.id}'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.actionPrimary,
                  foregroundColor: tokens.onActionPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onPressed: isActivating ? null : onActivateLiveGroup,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isActivating)
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.onActionPrimary,
                        ),
                      )
                    else
                      const Icon(Icons.groups_rounded, size: 18),
                    const SizedBox(width: 6),
                    Flexible(child: Text(l10n.plannedTripActivateLiveGroup)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    super.key,
    required this.icon,
    required this.label,
    required this.tokens,
    this.accentColor,
  });

  final IconData icon;
  final String label;
  final OutdoorTokens tokens;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final border = accentColor ?? tokens.hairlineBorder;
    final fg = accentColor ?? tokens.inkSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border, width: tokens.borderWidth),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: HiikoTokens.numbers.copyWith(
                fontSize: 12,
                color: accentColor ?? tokens.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateTripSheet extends ConsumerStatefulWidget {
  const _CreateTripSheet({required this.referenceNow});

  final DateTime referenceNow;

  @override
  ConsumerState<_CreateTripSheet> createState() => _CreateTripSheetState();
}

class _CreateTripSheetState extends ConsumerState<_CreateTripSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _massifController = TextEditingController();
  final _notesController = TextEditingController();

  late DateTime _startDate;
  late DateTime _endDate;
  ActivitySportMode _sportMode = ActivitySportMode.hiking;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final tomorrow = widget.referenceNow.add(const Duration(days: 1));
    _startDate = DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day, 8);
    _endDate = DateTime.utc(tomorrow.year, tomorrow.month, tomorrow.day, 18);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _massifController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate() async {
    final initial = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(widget.referenceNow.year - 1),
      lastDate: DateTime(widget.referenceNow.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startDate = DateTime.utc(picked.year, picked.month, picked.day, 8);
      if (_endDate.isBefore(_startDate)) {
        _endDate = DateTime.utc(picked.year, picked.month, picked.day, 18);
      }
    });
  }

  Future<void> _pickEndDate() async {
    final minDate = DateTime(_startDate.year, _startDate.month, _startDate.day);
    final initial = DateTime(_endDate.year, _endDate.month, _endDate.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(minDate) ? minDate : initial,
      firstDate: minDate,
      lastDate: DateTime(widget.referenceNow.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endDate = DateTime.utc(picked.year, picked.month, picked.day, 18);
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _errorText = null;
    });

    try {
      await ref
          .read(plannedTripsProvider.notifier)
          .createTrip(
            title: _titleController.text.trim(),
            massifId: _massifController.text.trim().isEmpty
                ? null
                : _massifController.text.trim(),
            startDate: _startDate,
            endDate: _endDate,
            sportMode: _sportMode.name,
            notes: _notesController.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.plannedTripCreateButton,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: tokens.inkPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const ValueKey('create-trip-title-input'),
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.postTourHighlightTitleLabel,
                  hintText: l10n.group_plan_trail_hint,
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.postTourHighlightTitleLabel;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const ValueKey('create-trip-start-date'),
                    onPressed: _submitting ? null : _pickStartDate,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.calendar_today_outlined, size: 16),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            dateFormatYMMMd(locale).format(_startDate),
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    key: const ValueKey('create-trip-end-date'),
                    onPressed: _submitting ? null : _pickEndDate,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.event_outlined, size: 16),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(dateFormatYMMMd(locale).format(_endDate)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                l10n.winterSportModeLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: tokens.inkSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final mode in ActivitySportMode.values)
                    ChoiceChip(
                      key: ValueKey('create-trip-sport-${mode.name}'),
                      avatar: Icon(_sportIcon(mode), size: 16),
                      label: Text(_sportLabel(l10n, mode)),
                      selected: _sportMode == mode,
                      onSelected: _submitting
                          ? null
                          : (_) => setState(() => _sportMode = mode),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('create-trip-massif-input'),
                controller: _massifController,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.group_plan_trail_label,
                  hintText: l10n.group_plan_trail_hint,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('create-trip-notes-input'),
                controller: _notesController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.report_note_label,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorText!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.statusDanger,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: Text(l10n.cancel),
                  ),
                  FilledButton(
                    key: const ValueKey('create-trip-submit-button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.actionPrimary,
                      foregroundColor: tokens.onActionPrimary,
                    ),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: tokens.onActionPrimary,
                            ),
                          )
                        : Text(l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JoinTripDialog extends ConsumerStatefulWidget {
  const _JoinTripDialog();

  @override
  ConsumerState<_JoinTripDialog> createState() => _JoinTripDialogState();
}

class _JoinTripDialogState extends ConsumerState<_JoinTripDialog> {
  final _codeController = TextEditingController();
  bool _submitting = false;
  String? _errorText;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final cleanCode = _codeController.text
        .replaceAll(RegExp(r'\s+'), '')
        .toUpperCase();
    if (cleanCode.isEmpty) {
      setState(() => _errorText = AppLocalizations.of(context)!.group_join_hint);
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      await ref
          .read(plannedTripsProvider.notifier)
          .joinTrip(inviteCode: cleanCode);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorText = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    return AlertDialog(
      title: Text(l10n.group_join_label),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('join-trip-code-input'),
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                hintText: l10n.group_join_hint,
                border: const OutlineInputBorder(),
                errorText: _errorText,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('join-trip-submit-button'),
          style: FilledButton.styleFrom(
            backgroundColor: tokens.actionPrimary,
            foregroundColor: tokens.onActionPrimary,
          ),
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.onActionPrimary,
                  ),
                )
              : Text(l10n.group_join),
        ),
      ],
    );
  }
}

String _formatTripDateRange(DateTime start, DateTime end, String locale) {
  final s = start.toUtc();
  final e = end.toUtc();
  final fmt = dateFormatYMMMd(locale);
  final sameDay = s.year == e.year && s.month == e.month && s.day == e.day;
  if (sameDay) {
    return fmt.format(s);
  }
  return '${fmt.format(s)} – ${fmt.format(e)}';
}

ActivitySportMode _parseSportMode(String raw) {
  final normalized = raw.trim().toLowerCase().replaceAll('_', '');
  for (final mode in ActivitySportMode.values) {
    if (mode.name.toLowerCase() == normalized) {
      return mode;
    }
  }
  return ActivitySportMode.hiking;
}

String _sportLabel(AppLocalizations l10n, ActivitySportMode mode) =>
    switch (mode) {
      ActivitySportMode.hiking => l10n.winterSportHiking,
      ActivitySportMode.skiTouring => l10n.winterSportSkiTouring,
      ActivitySportMode.alpineSki => l10n.winterSportAlpineSki,
      ActivitySportMode.snowboard => l10n.winterSportSnowboard,
      ActivitySportMode.snowshoe => l10n.winterSportSnowshoe,
    };

IconData _sportIcon(ActivitySportMode mode) => switch (mode) {
  ActivitySportMode.hiking => Icons.hiking_rounded,
  ActivitySportMode.skiTouring => Icons.terrain_rounded,
  ActivitySportMode.alpineSki => Icons.downhill_skiing_rounded,
  ActivitySportMode.snowboard => Icons.snowboarding_rounded,
  ActivitySportMode.snowshoe => Icons.snowshoeing_rounded,
};
