import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/components/map/selected_trail_map_card.dart'
    show SaveTrailSheetCallback;
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/components/trail/photo_collage.dart' show PhotoSource;
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/trail_share_link.dart';

typedef ShareUrlResolver =
    Future<String?> Function(
      Trail trail, {
      required Dio api,
      required String? myActorId,
    });

class TrailHero extends ConsumerStatefulWidget {
  const TrailHero({
    super.key,
    required this.trail,
    required this.webPhotos,
    this.photoCredits = const [],
    this.urlLauncher,
    this.shareUrlResolver,
    this.onShareText,
    this.onSaveTap,
  });

  final Trail trail;
  final List<String> webPhotos;
  final List<PhotoCredit> photoCredits;
  final Future<bool> Function(Uri)? urlLauncher;
  final ShareUrlResolver? shareUrlResolver;
  final Future<void> Function(String text)? onShareText;
  final SaveTrailSheetCallback? onSaveTap;

  @override
  ConsumerState<TrailHero> createState() => _TrailHeroState();
}

class _TrailHeroState extends ConsumerState<TrailHero> {
  bool? _resolvedCanShare;
  String? _prefetchedUrl;
  bool _sharing = false;
  late final PageController _pageController;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _probeShareEligibility();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TrailHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trail.id != widget.trail.id ||
        oldWidget.trail.public != widget.trail.public ||
        oldWidget.trail.author != widget.trail.author) {
      _resolvedCanShare = null;
      _prefetchedUrl = null;
      _probeShareEligibility();
    }
    final newCount = _allGallerySources().length;
    if (oldWidget.trail.id != widget.trail.id) {
      _currentIndex = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    } else if (newCount == 0) {
      _currentIndex = 0;
    } else if (_currentIndex >= newCount) {
      _currentIndex = newCount - 1;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
    }
  }

  bool _syncEligible(String? myActorId) {
    final t = widget.trail;
    if (isUnsyncedState(t.syncState) || t.id.isEmpty) return false;
    if (t.public) return true;
    return myActorId != null && myActorId.isNotEmpty && t.author == myActorId;
  }

  Future<void> _probeShareEligibility() async {
    final myActorId = ref.read(authProvider).value?.actorId;
    final eligible = _syncEligible(myActorId);
    if (!eligible && widget.shareUrlResolver == null) {
      if (mounted) setState(() => _resolvedCanShare = false);
      return;
    }
    // Do not eagerly POST /trail-link-share on mount for private trails before
    // the owner confirms sharing; only pre-resolve public trails or custom test
    // resolvers.
    if (widget.trail.public || widget.shareUrlResolver != null) {
      try {
        final api = ref.read(apiProvider);
        final resolver = widget.shareUrlResolver ?? trailShareUrl;
        final url = await resolver(
          widget.trail,
          api: api,
          myActorId: myActorId,
        );
        if (!mounted) return;
        setState(() {
          _prefetchedUrl = url;
          _resolvedCanShare = url != null && url.isNotEmpty;
        });
      } on UnimplementedError {
        if (mounted) setState(() => _resolvedCanShare = eligible);
      } catch (_) {
        if (mounted) setState(() => _resolvedCanShare = eligible);
      }
    }
  }

  Future<void> _handleShare(BuildContext context) async {
    if (_sharing) return;
    final l10n = AppLocalizations.of(context)!;
    final unit = ref.read(unitProvider);
    final myActorId = ref.read(authProvider).value?.actorId;

    if (!widget.trail.public) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(l10n.share_private_confirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.trail_action_share),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() => _sharing = true);
    try {
      String? url = _prefetchedUrl;
      if (url == null) {
        final api = ref.read(apiProvider);
        final resolver = widget.shareUrlResolver ?? trailShareUrl;
        try {
          url = await resolver(
            widget.trail,
            api: api,
            myActorId: myActorId,
          );
        } on UnimplementedError {
          url = null;
        }
      }
      if (url == null || url.isEmpty) {
        if (mounted) setState(() => _resolvedCanShare = false);
        return;
      }

      final km = formatDistance(widget.trail.distance, unit: unit);
      final climb = formatElevation(widget.trail.elevationGain, unit: unit);
      final text = '${widget.trail.name} · $km · ↑ $climb\n$url';
      if (widget.onShareText != null) {
        await widget.onShareText!(text);
      } else {
        await SharePlus.instance.share(ShareParams(text: text));
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  List<PhotoCredit> get _effectiveCredits => widget.photoCredits.isNotEmpty
      ? widget.photoCredits
      : widget.trail.photoCredits;

  PhotoCredit? _resolveCurrentCredit(List<PhotoSource> sources) {
    if (sources.isEmpty) return null;
    final safeIndex = _currentIndex.clamp(0, sources.length - 1);
    return sources[safeIndex].credit;
  }

  List<PhotoSource> _allGallerySources() {
    final credits = _effectiveCredits;
    final seenUrls = <String>{...widget.webPhotos};
    return [
      for (final u in widget.webPhotos)
        PhotoSource.network(u, credit: creditForPhotoUrl(u, credits)),
      for (final c in credits)
        if (c.hotlinkRequired &&
            safeCreditUri(c.imageUrl) != null &&
            seenUrls.add(c.imageUrl))
          PhotoSource.network(c.imageUrl, credit: c),
      for (final p in widget.trail.localPhotos) PhotoSource.local(p),
    ];
  }

  String _illustrativeLabel(AppLocalizations l10n) {
    final rawLocation = widget.trail.location?.trim() ?? '';
    final cleanMassif = rawLocation
        .replaceFirst(RegExp(r'^Mun[țţt]ii\s+', caseSensitive: false), '')
        .trim();
    if (cleanMassif.isNotEmpty) {
      return l10n.photo_credit_illustrative(cleanMassif);
    }
    return l10n.photo_credit_illustrative_generic;
  }

  void _openGallery(BuildContext context, List<PhotoSource> sources) {
    if (sources.isEmpty) return;
    final safeIndex = _currentIndex.clamp(0, sources.length - 1);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoGalleryScreen(
          photos: sources,
          initialIndex: safeIndex,
          title: widget.trail.name,
          urlLauncher: widget.urlLauncher,
        ),
      ),
    );
  }

  Widget _buildBackground(BuildContext context, List<PhotoSource> sources) {
    if (sources.isEmpty) {
      return const TrailPhotoPlaceholder();
    }
    if (sources.length == 1) {
      return GestureDetector(
        onTap: () => _openGallery(context, sources),
        child: sources.first.buildImage(fit: BoxFit.cover),
      );
    }
    return PageView.builder(
      key: const ValueKey('trail-hero-page-view'),
      controller: _pageController,
      itemCount: sources.length,
      onPageChanged: (index) {
        if (_currentIndex != index) {
          setState(() => _currentIndex = index);
        }
      },
      itemBuilder: (context, index) => GestureDetector(
        onTap: () => _openGallery(context, sources),
        child: sources[index].buildImage(fit: BoxFit.cover),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final myActorId = ref.watch(authProvider).value?.actorId;
    final topInset = MediaQuery.paddingOf(context).top;
    final isSyncedServerTrail =
        !isUnsyncedState(widget.trail.syncState) && widget.trail.id.isNotEmpty;
    final canShare = _resolvedCanShare ?? _syncEligible(myActorId);
    final sources = _allGallerySources();
    final photoCount = sources.length;
    final activeIndex = photoCount > 0 ? _currentIndex.clamp(0, photoCount - 1) : 0;
    final credit = _resolveCurrentCredit(sources);
    final isIllustrative = credit?.isIllustrative == true;

    return SizedBox(
      height: 300,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildBackground(context, sources),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x59000000),
                    Colors.transparent,
                    Color(0x47000000),
                  ],
                  stops: [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          Positioned(
            top: topInset + 8,
            left: 14,
            right: 14,
            child: Row(
              children: [
                _HeroCircleButton(
                  buttonKey: const ValueKey('trail-hero-back-btn'),
                  tooltip: l10n.trail_action_back,
                  icon: Icons.arrow_back_rounded,
                  onPressed: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                ),
                const Spacer(),
                if (canShare) ...[
                  _HeroCircleButton(
                    buttonKey: const ValueKey('trail-hero-share-btn'),
                    tooltip: l10n.trail_action_share,
                    icon: Icons.ios_share_rounded,
                    onPressed: _sharing ? null : () => _handleShare(context),
                  ),
                  if (isSyncedServerTrail) const SizedBox(width: 10),
                ],
                if (isSyncedServerTrail)
                  _HeroCircleButton(
                    buttonKey: const ValueKey('trail-hero-save-btn'),
                    tooltip: l10n.trail_action_save,
                    icon: Icons.bookmark_border_rounded,
                    onPressed: () {
                      final saveCb = widget.onSaveTap ?? showSaveTrailSheet;
                      saveCb(
                        context,
                        ref,
                        trailId: widget.trail.id,
                        trailName: widget.trail.name,
                      );
                    },
                  ),
              ],
            ),
          ),
          if (isIllustrative)
            Positioned(
              top: topInset + 58,
              left: 14,
              right: 14,
              child: Align(
                alignment: Alignment.centerLeft,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('trail-hero-illustrative-pill'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: HiikoTokens.ink.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.landscape_outlined,
                          size: 13,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _illustrativeLabel(l10n),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (photoCount > 0)
            Positioned(
              right: 14,
              bottom: 34,
              child: GestureDetector(
                onTap: () => _openGallery(context, sources),
                child: Container(
                  key: const ValueKey('trail-hero-photos-badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    l10n.trail_hero_photo_counter(activeIndex + 1, photoCount),
                    style: HiikoTokens.numbers.copyWith(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroCircleButton extends StatelessWidget {
  const _HeroCircleButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 42,
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.94),
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.75),
          foregroundColor: HiikoTokens.ink,
          fixedSize: const Size(42, 42),
          minimumSize: const Size(42, 42),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: const CircleBorder(),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 20, color: HiikoTokens.ink),
      ),
    );
  }
}
