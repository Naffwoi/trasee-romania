import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/trail_highlight_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Community Trail Highlights & Tips section (`J3-2`) for `TrailPanel` and
/// highlight bottom sheets. Shows up to 3 highlights initially with expand,
/// GPS-verified & private-land badges, and an inline `>= 4`-word tip composer.
class TrailHighlightsSection extends StatefulWidget {
  const TrailHighlightsSection({
    super.key,
    required this.trailId,
    this.highlights,
    this.trailViewCountOverride,
    this.onAddTip,
    this.onUpvoteHighlight,
    this.onUpvoteTip,
    this.onOpenTrailView,
  });

  final String trailId;
  final List<TrailHighlight>? highlights;
  final int? trailViewCountOverride;
  final Future<TrailHighlightTip?> Function(
    TrailHighlight highlight,
    String tip,
    TrailSeasonFilter season,
  )?
  onAddTip;
  final FutureOr<void> Function(TrailHighlight highlight)? onUpvoteHighlight;
  final FutureOr<void> Function(
    TrailHighlight highlight,
    TrailHighlightTip tip,
  )?
  onUpvoteTip;
  final VoidCallback? onOpenTrailView;

  @override
  State<TrailHighlightsSection> createState() => _TrailHighlightsSectionState();
}

class _TrailHighlightsSectionState extends State<TrailHighlightsSection> {
  static const int _kInitialMaxHighlights = 3;

  bool _showAll = false;
  String? _activeTipHighlightId;
  TrailSeasonFilter _tipSeason = TrailSeasonFilter.all;
  final TextEditingController _tipController = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _submittingTip = false;
  final Map<String, List<TrailHighlightTip>> _localAddedTips = {};
  final Set<String> _upvotedHighlightIds = {};
  final Set<String> _upvotedTipIds = {};
  final Set<String> _inFlightHighlightVoteIds = {};
  final Set<String> _inFlightTipVoteIds = {};

  @override
  void dispose() {
    _tipController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final overrideHighlights = widget.highlights;
    if (overrideHighlights != null) {
      return _buildContent(
        context,
        ref: null,
        highlights: overrideHighlights,
        trailViewCount: widget.trailViewCountOverride ?? 0,
      );
    }

    final hasProviderScope =
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
        null;
    if (!hasProviderScope) {
      return _buildContent(
        context,
        ref: null,
        highlights: const [],
        trailViewCount: widget.trailViewCountOverride ?? 0,
      );
    }

    return Consumer(
      builder: (ctx, ref, _) {
        final asyncRes = ref.watch(trailHighlightsProvider(widget.trailId));
        final response = asyncRes.value;
        return _buildContent(
          ctx,
          ref: ref,
          highlights: response?.highlights ?? const [],
          trailViewCount:
              widget.trailViewCountOverride ?? response?.trailViewCount ?? 0,
        );
      },
    );
  }

  Future<void> _submitTip(
    TrailHighlight highlight,
    WidgetRef? ref,
  ) async {
    if (!(_formKey.currentState?.validate() ?? false) || _submittingTip) {
      return;
    }
    final text = _tipController.text.trim();
    setState(() => _submittingTip = true);
    try {
      TrailHighlightTip? created;
      if (widget.onAddTip != null) {
        created = await widget.onAddTip!(highlight, text, _tipSeason);
      } else if (ref != null) {
        final repo = ref.read(trailHighlightsRepositoryProvider);
        created = await repo.addTip(
          highlightId: highlight.id,
          trailId: widget.trailId,
          tip: text,
          seasonTag: _tipSeason,
        );
        ref.invalidate(trailHighlightsProvider(widget.trailId));
      }
      if (!mounted) return;
      setState(() {
        if (created != null) {
          _localAddedTips
              .putIfAbsent(highlight.id, () => <TrailHighlightTip>[])
              .insert(0, created);
        }
        _tipController.clear();
        _activeTipHighlightId = null;
      });
    } catch (_) {
      if (mounted) {
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.something_went_wrong)),
        );
      }
    } finally {
      if (mounted) setState(() => _submittingTip = false);
    }
  }

  Future<void> _handleUpvoteHighlight(
    TrailHighlight highlight,
    WidgetRef? ref,
  ) async {
    if (_upvotedHighlightIds.contains(highlight.id) ||
        _inFlightHighlightVoteIds.contains(highlight.id)) {
      return;
    }
    _inFlightHighlightVoteIds.add(highlight.id);
    setState(() => _upvotedHighlightIds.add(highlight.id));
    try {
      if (widget.onUpvoteHighlight != null) {
        await widget.onUpvoteHighlight!(highlight);
      } else if (ref != null) {
        await ref
            .read(trailHighlightsRepositoryProvider)
            .vote(
              targetType: 'highlight',
              targetId: highlight.id,
              vote: 'up',
              trailId: widget.trailId,
            );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _upvotedHighlightIds.remove(highlight.id));
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.something_went_wrong)),
        );
      }
    } finally {
      _inFlightHighlightVoteIds.remove(highlight.id);
    }
  }

  Future<void> _handleUpvoteTip(
    TrailHighlight highlight,
    TrailHighlightTip tip,
    WidgetRef? ref,
  ) async {
    if (_upvotedTipIds.contains(tip.id) ||
        _inFlightTipVoteIds.contains(tip.id)) {
      return;
    }
    _inFlightTipVoteIds.add(tip.id);
    setState(() => _upvotedTipIds.add(tip.id));
    try {
      if (widget.onUpvoteTip != null) {
        await widget.onUpvoteTip!(highlight, tip);
      } else if (ref != null) {
        await ref
            .read(trailHighlightsRepositoryProvider)
            .vote(
              targetType: 'tip',
              targetId: tip.id,
              vote: 'up',
              trailId: widget.trailId,
            );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _upvotedTipIds.remove(tip.id));
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(l10n.something_went_wrong)),
        );
      }
    } finally {
      _inFlightTipVoteIds.remove(tip.id);
    }
  }

  Widget _buildContent(
    BuildContext context, {
    required WidgetRef? ref,
    required List<TrailHighlight> highlights,
    required int trailViewCount,
  }) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);

    final visible = _showAll
        ? highlights
        : highlights.take(_kInitialMaxHighlights).toList(growable: false);

    return Container(
      key: const ValueKey('trail-highlights-section'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.explore_outlined,
                size: 18,
                color: tokens.actionPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.trailHighlightsTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (widget.onOpenTrailView != null && trailViewCount > 0)
                TextButton.icon(
                  key: const ValueKey('trail-highlights-open-trailview'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: widget.onOpenTrailView,
                  icon: Icon(
                    Icons.photo_camera_outlined,
                    size: 15,
                    color: tokens.statusSafe,
                  ),
                  label: Text(
                    'Trail View ($trailViewCount)',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: tokens.statusSafe,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (highlights.isEmpty)
            Text(
              l10n.trailHighlightsEmpty,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
              ),
            )
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              TrailHighlightCard(
                highlight: visible[i],
                l10n: l10n,
                tokens: tokens,
                isComposing: _activeTipHighlightId == visible[i].id,
                tipSeason: _tipSeason,
                submittingTip: _submittingTip,
                formKey: _formKey,
                tipController: _tipController,
                extraTips: _localAddedTips[visible[i].id] ?? const [],
                upvoted: _upvotedHighlightIds.contains(visible[i].id),
                upvotedTipIds: _upvotedTipIds,
                onToggleCompose: () {
                  setState(() {
                    if (_activeTipHighlightId == visible[i].id) {
                      _activeTipHighlightId = null;
                    } else {
                      _activeTipHighlightId = visible[i].id;
                      _tipController.clear();
                    }
                  });
                },
                onTipSeasonChanged: (s) => setState(() => _tipSeason = s),
                onSubmitTip: () => _submitTip(visible[i], ref),
                onUpvoteHighlight: () =>
                    _handleUpvoteHighlight(visible[i], ref),
                onUpvoteTip: (tip) => _handleUpvoteTip(visible[i], tip, ref),
              ),
            ],
            if (highlights.length > _kInitialMaxHighlights) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('trail-highlights-toggle-all'),
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(
                  _showAll
                      ? l10n.show_less
                      : '${l10n.trail_read_more} (${highlights.length})',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: tokens.actionPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
