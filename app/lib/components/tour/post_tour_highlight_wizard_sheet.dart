import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/highlight_category_ui.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/tour/post_tour_highlight_scanner.dart';

class _ProposalDraft {
  _ProposalDraft({
    required this.proposal,
    required this.selected,
    required this.category,
    required String initialTitle,
  }) : titleController = TextEditingController(text: initialTitle),
       tipController = TextEditingController();

  final PostTourHighlightProposal proposal;
  bool selected;
  HighlightCategory category;
  final TextEditingController titleController;
  final TextEditingController tipController;

  void dispose() {
    titleController.dispose();
    tipController.dispose();
  }
}

/// Interactive post-tour highlight contribution sheet (`J3-3`): lets the
/// hiker review GPS-matched photo clusters, pick [HighlightCategory], write a
/// `>= 4`-word tip, and publish via [TrailHighlightsRepository] (online or
/// offline outbox queue) with EXIF metadata stripped via `stripTourPhotoBytes`.
class PostTourHighlightWizardSheet extends ConsumerStatefulWidget {
  const PostTourHighlightWizardSheet({
    super.key,
    required this.trailId,
    required this.proposals,
    this.repository,
    this.onPublished,
  });

  final String trailId;
  final List<PostTourHighlightProposal> proposals;
  final TrailHighlightsRepository? repository;
  final ValueChanged<int>? onPublished;

  /// Opens [PostTourHighlightWizardSheet] as a modal bottom sheet and returns
  /// the number of published highlights (or `null` if cancelled).
  static Future<int?> show(
    BuildContext context, {
    required String trailId,
    required List<PostTourHighlightProposal> proposals,
    TrailHighlightsRepository? repository,
  }) {
    return showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => PostTourHighlightWizardSheet(
        trailId: trailId,
        proposals: proposals,
        repository: repository,
      ),
    );
  }

  static IconData categoryIcon(HighlightCategory cat) => cat.icon;

  static String categoryLabel(HighlightCategory cat, {required bool isRo}) =>
      cat.fallbackLabel(isRo: isRo);

  @override
  ConsumerState<PostTourHighlightWizardSheet> createState() =>
      _PostTourHighlightWizardSheetState();
}

class _PostTourHighlightWizardSheetState
    extends ConsumerState<PostTourHighlightWizardSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final List<_ProposalDraft> _drafts;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _drafts = [
      for (final proposal in widget.proposals)
        _ProposalDraft(
          proposal: proposal,
          selected: true,
          category: proposal.category,
          initialTitle: '',
        ),
    ];
  }

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    super.dispose();
  }

  bool get _hasSelected => _drafts.any((d) => d.selected);

  Future<void> _publishSelected({required bool isRo}) async {
    if (_submitting || !_hasSelected) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final TrailHighlightsRepository repo =
        widget.repository ?? ref.read(trailHighlightsRepositoryProvider);
    var publishedCount = 0;

    try {
      for (final draft in _drafts) {
        if (!draft.selected) continue;
        final proposal = draft.proposal;
        final rawTitle = draft.titleController.text.trim();
        final resolvedTitle = rawTitle.isNotEmpty
            ? rawTitle
            : PostTourHighlightWizardSheet.categoryLabel(
                draft.category,
                isRo: isRo,
              );
        final tipText = draft.tipController.text.trim();

        final created = await repo.addHighlight(
          trailId: widget.trailId,
          category: draft.category,
          title: resolvedTitle,
          lat: proposal.lat,
          lon: proposal.lon,
          ele: proposal.ele,
          alongTrackStartM: proposal.alongTrackM,
          alongTrackEndM: proposal.alongTrackM,
          tip: tipText,
          seasonTag: TrailSeasonFilter.fromMonth(proposal.capturedMonth),
        );

        for (final photo in proposal.photos) {
          final strippedBytes = await photo.prepareStrippedBytes();
          await repo.uploadTrailViewPhoto(
            trailId: widget.trailId,
            highlightId: created.id,
            photoBytes: strippedBytes,
            fileName: photo.fileName,
            caption: resolvedTitle,
            lat: photo.lat,
            lon: photo.lon,
            ele: photo.ele,
            alongTrackM: photo.alongTrackM,
            capturedMonth: photo.capturedMonth,
          );
        }
        publishedCount++;
      }

      if (widget.repository == null && isLiveSummaryTrailId(widget.trailId)) {
        ref.invalidate(trailHighlightsProvider(widget.trailId));
        for (final season in TrailSeasonFilter.values) {
          ref.invalidate(
            trailViewPhotosProvider((trailId: widget.trailId, season: season)),
          );
        }
      }

      if (!mounted) return;
      setState(() => _submitting = false);
      widget.onPublished?.call(publishedCount);
      await Navigator.of(context).maybePop(publishedCount);
    } catch (_) {
      if (!mounted) return;
      final l10n =
          AppLocalizations.of(context) ??
          lookupAppLocalizations(const Locale('ro'));
      setState(() {
        _submitting = false;
        _errorMessage = l10n.something_went_wrong;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isRo = l10n.localeName.toLowerCase().startsWith('ro');
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final totalPhotos = widget.proposals.fold<int>(
      0,
      (sum, p) => sum + p.photos.length,
    );

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.inkSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.postTourHighlightsTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.postTourHighlightsSubtitle(totalPhotos),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _submitting
                        ? null
                        : () => unawaited(Navigator.of(context).maybePop()),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _drafts.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _buildProposalCard(
                  context,
                  index: i,
                  draft: _drafts[i],
                  l10n: l10n,
                  tokens: tokens,
                  isRo: isRo,
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.statusDanger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: const ValueKey('post-tour-publish-btn'),
                  onPressed: (!_hasSelected || _submitting)
                      ? null
                      : () => unawaited(_publishSelected(isRo: isRo)),
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _submitting
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.onActionPrimary,
                          ),
                        )
                      : const Icon(Icons.publish_outlined, size: 18),
                  label: Text(
                    l10n.postTourHighlightsPublishButton,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProposalCard(
    BuildContext context, {
    required int index,
    required _ProposalDraft draft,
    required AppLocalizations l10n,
    required OutdoorTokens tokens,
    required bool isRo,
  }) {
    final theme = Theme.of(context);
    final proposal = draft.proposal;
    final kmStr = formatDecimal(
      proposal.alongTrackM / 1000.0,
      maxDecimals: 1,
      fixedDecimals: true,
      locale: Localizations.maybeLocaleOf(context)?.languageCode,
    );
    final eleStr = proposal.ele > 0
        ? ' · ${formatElevation(proposal.ele)}'
        : '';
    final defaultTitle = PostTourHighlightWizardSheet.categoryLabel(
      draft.category,
      isRo: isRo,
    );

    return Container(
      key: ValueKey('post-tour-proposal-${proposal.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: draft.selected ? tokens.actionPrimary : tokens.hairlineBorder,
          width: draft.selected ? 1.5 : tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(
                key: ValueKey('post-tour-proposal-check-$index'),
                value: draft.selected,
                onChanged: _submitting
                    ? null
                    : (v) => setState(() => draft.selected = v ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$defaultTitle · km $kmStr$eleStr',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_outlined,
                          size: 13,
                          color: tokens.statusSafe,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            l10n.trailHighlightGpsVerifiedLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: tokens.statusSafe,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: proposal.photos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, photoIdx) {
                final photo = proposal.photos[photoIdx];
                return _PhotoPreviewThumb(photo: photo, tokens: tokens);
              },
            ),
          ),
          if (draft.selected) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final cat in HighlightCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('post-tour-cat-$index-${cat.wireValue}'),
                        visualDensity: VisualDensity.compact,
                        avatar: Icon(
                          PostTourHighlightWizardSheet.categoryIcon(cat),
                          size: 15,
                          color: draft.category == cat
                              ? tokens.onActionPrimary
                              : tokens.inkSecondary,
                        ),
                        label: Text(
                          PostTourHighlightWizardSheet.categoryLabel(
                            cat,
                            isRo: isRo,
                          ),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: draft.category == cat
                                ? tokens.onActionPrimary
                                : tokens.inkPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: draft.category == cat,
                        selectedColor: tokens.actionPrimary,
                        onSelected: _submitting
                            ? null
                            : (_) => setState(() => draft.category = cat),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('post-tour-title-input-$index'),
              controller: draft.titleController,
              enabled: !_submitting,
              maxLength: 80,
              maxLines: 1,
              decoration: InputDecoration(
                labelText: l10n.postTourHighlightTitleLabel,
                hintText: defaultTitle,
                counterText: '',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('post-tour-tip-input-$index'),
              controller: draft.tipController,
              enabled: !_submitting,
              maxLength: kMaxHighlightTipRunes,
              maxLines: 2,
              decoration: InputDecoration(
                hintText: l10n.trailHighlightTipHint,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              validator: (val) {
                if (!draft.selected) return null;
                if (!isValidHighlightTip(val ?? '')) {
                  return l10n.trailHighlightTipTooShort;
                }
                return null;
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _PhotoPreviewThumb extends StatelessWidget {
  const _PhotoPreviewThumb({required this.photo, required this.tokens});

  final PostTourPhotoCandidate photo;
  final OutdoorTokens tokens;

  @override
  Widget build(BuildContext context) {
    final path = photo.path;
    final hasPath = path != null && path.isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 56,
        height: 56,
        child: hasPath
            ? Image.file(
                File(path),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _fallback(),
              )
            : _fallback(),
      ),
    );
  }

  Widget _fallback() {
    return ColoredBox(
      color: tokens.surfaceElevated,
      child: Center(
        child: Icon(
          Icons.photo_camera_outlined,
          size: 20,
          color: tokens.inkSecondary,
        ),
      ),
    );
  }
}
