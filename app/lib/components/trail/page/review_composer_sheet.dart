import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/trail/comment_card.dart'
    show VerifiedBadgePill;
import 'package:hiiko/components/trail/page/review_fields.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/store/current_account.dart';

/// Whether the signed-in user has a GPS- or ascent-verified completion for
/// [trailId] (from server summit logs or local ObjectBox capture).
final reviewHasVerifiedCompletionProvider = Provider.autoDispose
    .family<bool, String>((ref, trailId) {
      final actorId = ref.watch(authProvider.select((a) => a.value?.actorId));
      if (actorId == null || actorId.isEmpty) return false;

      final logs = ref.watch(summitLogListProvider(trailId)).value;
      if (logs != null) {
        final hasServerVerified = logs.any(
          (l) => l.author == actorId && (l.gpsVerified || l.ascentVerified),
        );
        if (hasServerVerified) return true;
      }

      try {
        final store = ref.read(objectBoxProvider);
        final accountId = currentAccountId(store);
        if (accountId == null) return false;
        final query = store
            .box<TrailEntity>()
            .query(
              TrailEntity_.id.equals(trailId) &
                  TrailEntity_.owner.equals(accountId),
            )
            .build();
        final entity = query.findFirst();
        query.close();
        if (entity != null &&
            entity.completed &&
            entity.gpxData != null &&
            entity.gpxData!.trim().isNotEmpty) {
          return true;
        }
      } catch (_) {
        // Headless test without ObjectBox store.
      }
      return false;
    });

class ReviewComposerSheet extends ConsumerStatefulWidget {
  final Trail trail;
  final bool? hasVerifiedCompletion;

  const ReviewComposerSheet({
    super.key,
    required this.trail,
    this.hasVerifiedCompletion,
  });

  @override
  ConsumerState<ReviewComposerSheet> createState() =>
      _ReviewComposerSheetState();
}

class _ReviewComposerSheetState extends ConsumerState<ReviewComposerSheet> {
  int? _rating;
  Set<TrailCondition> _conditions = {};
  final TextEditingController _tipController = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _tipController.addListener(_onTipChanged);
  }

  void _onTipChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tipController.removeListener(_onTipChanged);
    _tipController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_submitting &&
      (_rating != null ||
          _conditions.isNotEmpty ||
          _tipController.text.trim().isNotEmpty);

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() => _submitting = true);
    try {
      final outcome = await ref
          .read(tourPublishProvider.notifier)
          .publishReview(
            trailId: widget.trail.id,
            rating: _rating,
            conditions: _conditions,
            text: _tipController.text.trim(),
          );
      if (!mounted) return;
      if (outcome == PublishOutcome.sent || outcome == PublishOutcome.queued) {
        Navigator.of(context).pop(outcome);
      } else {
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        ref.read(toastProvider.notifier).add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.circleExclamation,
            text: l10n.something_went_wrong,
          ),
        );
        setState(() => _submitting = false);
      }
    } catch (_) {
      if (!mounted) return;
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('ro'));
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: l10n.something_went_wrong,
        ),
      );
      setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final bool hasVerified =
        widget.hasVerifiedCompletion ??
        (ref.watch(reviewHasVerifiedCompletionProvider(widget.trail.id)) ??
            false);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.reviews_write,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if (hasVerified) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: VerifiedBadgePill(
                key: const ValueKey('review-composer-verified-badge'),
                label: l10n.verifiedCompletionBadge,
              ),
            ),
          ],
          const SizedBox(height: 16),
          ReviewFields(
            rating: _rating,
            conditions: _conditions,
            onRating: (value) => setState(() => _rating = value),
            onConditions: (value) => setState(() => _conditions = value),
            tipController: _tipController,
          ),
          const SizedBox(height: 16),
          HiikoButton(
            primary: true,
            loading: _submitting,
            disabled: !_canSubmit,
            onPressed: _canSubmit ? _submit : null,
            child: Text(l10n.review_composer_publish),
          ),
        ],
      ),
    );
  }
}
