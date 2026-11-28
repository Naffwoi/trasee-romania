import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_gate.dart';

/// Optimistic "Bravo! · n" like pill for trail posts (`DD-4.9`).
///
/// Uses the exact `/trail-like` (`PUT /trail-like`, `POST /trail-like/delete`)
/// API and routes guests through `accountGateProvider(..., AccountReason.like)`.
class BravoPill extends ConsumerStatefulWidget {
  const BravoPill({
    super.key,
    required this.post,
    this.onChanged,
  });

  final CommunityPost post;
  final void Function(bool liked, int count)? onChanged;

  @override
  ConsumerState<BravoPill> createState() => _BravoPillState();
}

class _BravoPillState extends ConsumerState<BravoPill> {
  late bool _liked;
  late int _count;
  bool _inFlight = false;

  @override
  void initState() {
    super.initState();
    _liked = widget.post.likedByMe;
    _count = widget.post.likeCount;
  }

  @override
  void didUpdateWidget(covariant BravoPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_inFlight &&
        (oldWidget.post.id != widget.post.id ||
            oldWidget.post.likedByMe != widget.post.likedByMe ||
            oldWidget.post.likeCount != widget.post.likeCount)) {
      _liked = widget.post.likedByMe;
      _count = widget.post.likeCount;
    }
  }

  Future<void> _refetchLikeState(String trailId, String actorId) async {
    try {
      final response = await ref.read(apiProvider).get<dynamic>(
        '/trail/$trailId',
        queryParameters: const {'expand': 'trail_like_via_trail'},
      );
      final data = response.data;
      if (data is! Map || !mounted) return;
      final expand = data['expand'];
      final likes = expand is Map ? expand['trail_like_via_trail'] : null;
      final liked =
          likes is List &&
          likes.any((l) => l is Map && l['actor'] == actorId);
      final count = (data['like_count'] as num?)?.toInt();
      setState(() {
        _liked = liked;
        if (count != null) _count = count;
      });
      widget.onChanged?.call(_liked, _count);
    } catch (_) {
      // Keep the rendered value when the refetch fails.
    }
  }

  Future<void> _onTap() async {
    final trailId = widget.post.trailId;
    if (_inFlight || trailId == null || trailId.isEmpty) return;

    final l10n = AppLocalizations.of(context)!;
    var actorId = ref.read(authProvider).value?.actorId;
    final needsGate =
        actorId == null || ref.read(pendingConsentsProvider).isNotEmpty;

    if (needsGate) {
      final allowed = await ref.read(accountGateProvider)(
        context,
        ref,
        AccountReason.like,
      );
      if (!allowed || !mounted) return;
      actorId = ref.read(authProvider).value?.actorId;
      if (actorId == null || actorId.isEmpty) return;
      // The post was rendered for a guest: re-read the real like state for
      // the account that just signed in before toggling.
      await _refetchLikeState(trailId, actorId);
      if (!mounted) return;
    }

    final prevLiked = _liked;
    final prevCount = _count;
    final nextLiked = !prevLiked;
    final nextCount = nextLiked
        ? prevCount + 1
        : (prevCount > 0 ? prevCount - 1 : 0);

    setState(() {
      _inFlight = true;
      _liked = nextLiked;
      _count = nextCount;
    });

    try {
      final api = ref.read(apiProvider);
      if (nextLiked) {
        await api.put<dynamic>(
          '/trail-like',
          data: {'actor': actorId, 'trail': trailId},
        );
      } else {
        await api.post<dynamic>(
          '/trail-like/delete',
          data: {'actor': actorId, 'trail': trailId},
        );
      }
      widget.onChanged?.call(nextLiked, nextCount);
    } catch (_) {
      if (mounted) {
        setState(() {
          _liked = prevLiked;
          _count = prevCount;
        });
      }
      ref.read(toastProvider.notifier).add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: l10n.something_went_wrong,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _inFlight = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = _liked
        ? (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.dangerBg)
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final fg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final border = _liked
        ? HiikoTokens.record.withValues(alpha: isDark ? 0.7 : 0.45)
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _inFlight ? null : _onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _liked ? Icons.favorite : Icons.favorite_border,
                size: 16,
                color: _liked ? HiikoTokens.record : fg,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.community_bravo(_count),
                style: HiikoTokens.numbers.merge(
                  Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: _liked ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
