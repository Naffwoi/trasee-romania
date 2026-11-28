import 'package:hiiko/components/map/map_ui_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_html/flutter_html.dart' as html;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:skeletonizer/skeletonizer.dart';
import 'package:hiiko/components/async_loader.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/trail_collection_map.dart';
import 'package:hiiko/components/base/hiiko_attribution.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/map/trail_layer.dart'
    show TrailLayer, trailPolylineLayers;
import 'package:hiiko/components/trail/stat_chip.dart';
import 'package:hiiko/components/trail/trail_list_item.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/trail/list_provider.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/image_cache.dart';
import 'package:hiiko/util/map/reliable_fit_bounds.dart';
import 'package:collection/collection.dart';
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/components/category/category_icon.dart';
import 'package:hiiko/util/geo/polyline.dart';

class ListDetailScreen extends ConsumerStatefulWidget {
  final String id;
  const ListDetailScreen({super.key, required this.id});

  @override
  ConsumerState<ListDetailScreen> createState() => _ListDetailScreenState();
}

class _ListDetailScreenState extends ConsumerState<ListDetailScreen> {
  late final ScrollController _scrollController = ScrollController();
  double _appBarOpacity = 0.0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      const maxScrollDistance = 128.0;
      final newOpacity = (_scrollController.offset / maxScrollDistance).clamp(
        0.0,
        1.0,
      );
      if (newOpacity != _appBarOpacity) {
        setState(() => _appBarOpacity = newOpacity);
      }
    }
  }

  bool _isAuthor(HiikoList? list) {
    if (list == null) return false;
    final actorId = ref.watch(authProvider.select((a) => a.value?.actorId));
    return actorId != null &&
        actorId.isNotEmpty &&
        list.summaryAuthorActorId == actorId;
  }

  void _invalidateListProviders(String listId) {
    ref.invalidate(listProvider(listId));
    ref.invalidate(myCollectionsProvider);
    ref.invalidate(ownedListsProvider);
  }

  /// Runs a collection mutation; on failure shows a toast (never fails
  /// silently) and only refreshes providers while still mounted.
  Future<bool> _guarded(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.something_went_wrong)));
      }
      return false;
    }
    return mounted;
  }

  Future<void> _renameCollection(HiikoList list) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => _RenameCollectionDialog(initialName: list.name),
    );
    if (newName == null || newName.isEmpty || newName == list.name) return;
    if (!mounted) return;
    final ok = await _guarded(
      () => ref.read(listApiProvider).rename(list.id, name: newName),
    );
    if (ok) _invalidateListProviders(list.id);
  }

  Future<void> _togglePublic(HiikoList list) async {
    final ok = await _guarded(
      () => ref.read(listApiProvider).setPublic(list.id, public: !list.public),
    );
    if (ok) _invalidateListProviders(list.id);
  }

  Future<void> _deleteCollection(HiikoList list) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.collection_delete),
        content: Text(l10n.collection_delete_confirm(list.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.delete,
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final ok = await _guarded(() => ref.read(listApiProvider).delete(list.id));
    if (!ok) return;
    ref.invalidate(myCollectionsProvider);
    ref.invalidate(ownedListsProvider);
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _removeTrail(HiikoList list, Trail trail) async {
    final ok = await _guarded(
      () => ref.read(listApiProvider).removeTrail(list.id, trail.id),
    );
    if (ok) _invalidateListProviders(list.id);
  }

  @override
  Widget build(BuildContext context) {
    final listAsync = ref.watch(listProvider(widget.id));
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    if (listAsync.hasError) {
      return Scaffold(
        body: HiikoError(err: listAsync.error!, stack: listAsync.stackTrace),
      );
    }

    final loadedList = listAsync.isLoading ? null : listAsync.value;
    final isAuthor = _isAuthor(loadedList);

    // Only the body goes through AsyncLoader, as on the trail detail screen:
    // the app bar renders for real so the back button stays live during the
    // fetch instead of being boned into a filled circle.
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: HiikoPageHeader(
        backgroundColor: theme.scaffoldBackgroundColor.withValues(
          alpha: _appBarOpacity,
        ),
        showBorder: _appBarOpacity > 0.2,
        onBack: () => context.pop(),
        actions: [
          if (isAuthor && loadedList != null)
            PopupMenuButton<_ListDetailMenuAction>(
              key: const ValueKey('list-detail-menu-btn'),
              icon: const Icon(Icons.more_vert),
              onSelected: (action) {
                switch (action) {
                  case _ListDetailMenuAction.rename:
                    _renameCollection(loadedList);
                  case _ListDetailMenuAction.togglePublic:
                    _togglePublic(loadedList);
                  case _ListDetailMenuAction.delete:
                    _deleteCollection(loadedList);
                }
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  value: _ListDetailMenuAction.rename,
                  child: Text(l10n.collection_rename),
                ),
                PopupMenuItem(
                  value: _ListDetailMenuAction.togglePublic,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        loadedList.public
                            ? Icons.check_box
                            : Icons.check_box_outline_blank,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(l10n.collection_public)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _ListDetailMenuAction.delete,
                  child: Text(
                    l10n.collection_delete,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              ],
            ),
        ],
      ),
      // Slivers, so the trail rows are built lazily: each row fires one live
      // summary request, and a long list must only fetch what is on screen.
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: AsyncLoader<HiikoList>(
              asyncValue: listAsync,
              mockData: HiikoList.mock(),
              builder: (list) => _ListHeader(list: list),
            ),
          ),
          if (!listAsync.hasError)
            _trailRows(listAsync, isAuthor: isAuthor && loadedList != null),
        ],
      ),
    );
  }

  Widget _trailRows(
    AsyncValue<HiikoList> listAsync, {
    required bool isAuthor,
  }) {
    final loading = listAsync.isLoading;
    final list = listAsync.value ?? HiikoList.mock();
    final trails = list.expand?.trails ?? const <Trail>[];
    final l10n = AppLocalizations.of(context)!;

    return Skeletonizer.sliver(
      enabled: loading,
      child: SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        sliver: SliverList.builder(
          itemCount: trails.length,
          itemBuilder: (context, i) {
            final t = trails[i];
            final item = TrailListItem(
              key: ValueKey('list-trail-${t.id}-$i'),
              trail: t,
              onTrailSelect: () => context.push('/trail/${t.id}'),
            );
            if (!isAuthor || loading) return item;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: item),
                IconButton(
                  key: ValueKey('list-remove-trail-${t.id}'),
                  tooltip: l10n.collection_remove_trail,
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () => _removeTrail(list, t),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _ListDetailMenuAction { rename, togglePublic, delete }

class _RenameCollectionDialog extends StatefulWidget {
  const _RenameCollectionDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameCollectionDialog> createState() =>
      _RenameCollectionDialogState();
}

class _RenameCollectionDialogState extends State<_RenameCollectionDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _controller.text.trim();
    if (trimmed.isNotEmpty) {
      Navigator.of(context).pop(trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(l10n.collection_rename),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(hintText: l10n.collection_name_hint),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

class _ListHeader extends ConsumerWidget {
  final HiikoList list;
  const _ListHeader({required this.list});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tolerates a null. `Auth.logout()` drops this provider to a value-less
    // AsyncLoading, and a rejected session can now trigger that with this
    // widget mounted (see `Auth._validateInBackground`) rather than only
    // during the splash, where nothing was built yet. `requireValue!` throws
    // in that window; degrading is a frame or two of wrong pixels before the
    // router redirect lands.
    final user = ref.watch(authProvider).value;
    final unit = ref.watch(unitProvider);
    final theme = Theme.of(context);
    final l18n = AppLocalizations.of(context)!;
    // True only while `AsyncLoader` skeletonizes this header over
    // `HiikoList.mock()`.
    final isSkeleton = Skeletonizer.maybeOf(context)?.enabled ?? false;

    final avatarUrl = list.getFileUrl(
      user?.serverUrl ?? kDefaultServerUrl,
      list.avatar,
      thumb: '1200x0',
    );
    final author = list.expand?.author;
    final trails = list.expand?.trails ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (avatarUrl == null) const SizedBox(height: kToolbarHeight + 16),
        if (avatarUrl != null)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Image(
              image: hiikoImageProvider(avatarUrl),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),

        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    list.name,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (list.public) FaIcon(FontAwesomeIcons.globe, size: 18),
                ],
              ),

              if (author != null) ...[
                const SizedBox(height: 4),
                InkWell(
                  onTap: () => context.push(
                    '/profile/@${author.preferredUsername}@${author.domain}',
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(4.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ActorAvatar.fromActor(actor: author, radius: 16),
                        const SizedBox(width: 6),
                        Text(
                          "@${author.preferredUsername}@${author.domain}",
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 8),

              Text(
                '${list.trailCount} ${l18n.trail(list.trailCount)}',
                style: TextStyle(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  fontSize: 13,
                ),
              ),

              const SizedBox(height: 12),

              Wrap(
                spacing: 10,
                runSpacing: 10,
                children:
                    [
                          StatChip(
                            icon: FontAwesomeIcons.ruler,
                            label: formatDistance(list.distance, unit: unit),
                          ),
                          if (list.duration != null && list.duration! > 0)
                            StatChip(
                              icon: FontAwesomeIcons.clock,
                              label: formatDurationSeconds(list.duration),
                            ),
                          StatChip(
                            icon: FontAwesomeIcons.arrowTrendUp,
                            label: formatElevation(
                              list.elevationGain,
                              unit: unit,
                            ),
                          ),
                          StatChip(
                            icon: FontAwesomeIcons.arrowTrendDown,
                            label: formatElevation(
                              list.elevationLoss,
                              unit: unit,
                            ),
                          ),
                        ]
                        // One clean pill per chip rather than a pill with two
                        // bones inside it, as in `TrailPanel`. Inert when the
                        // skeleton is off.
                        .map(
                          (chip) => Skeleton.unite(
                            borderRadius: BorderRadius.circular(32),
                            child: chip,
                          ),
                        )
                        .toList(),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        const Divider(height: 1, thickness: 1),

        Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, trails.isEmpty ? 20 : 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (list.description?.isNotEmpty == true) ...[
                Text(
                  l18n.description,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                // Replaced while loading: Skeletonizer merges Html's rich
                // text into one notched blob, as in `TrailPanel`. The size is
                // passed only while skeletonizing, since `Skeleton.replace`
                // wraps its child in the SizedBox either way.
                Skeleton.replace(
                  width: isSkeleton ? double.infinity : null,
                  height: isSkeleton ? 60 : null,
                  child: html.Html(data: list.description),
                ),
              ],
              Text(
                l18n.map,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              if (trails.isNotEmpty) ...[
                // The mock trails have no geometry, and mounting a map for
                // them would fetch tiles for nothing. A block of the same
                // geometry holds the space instead.
                if (isSkeleton)
                  Skeleton.leaf(
                    child: Container(
                      height: 200,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(16),
                        ),
                      ),
                    ),
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      height: 200,
                      child: Material(
                        child: Stack(
                          children: [
                            _ListMap(list: list, trails: trails),
                            Align(
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: IconButton(
                                  style: IconButton.styleFrom(
                                    backgroundColor: Theme.of(
                                      context,
                                    ).canvasColor,
                                  ),
                                  icon: FaIcon(
                                    FontAwesomeIcons
                                        .upRightAndDownLeftFromCenter,
                                    size: 18,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                  ),
                                  onPressed: () =>
                                      context.push('/list/${list.id}/map'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(
                  l18n.trail(2),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ListMap extends ConsumerStatefulWidget {
  final HiikoList list;
  final List<Trail> trails;
  const _ListMap({required this.list, required this.trails});

  @override
  ConsumerState<_ListMap> createState() => _ListMapState();
}

class _ListMapState extends ConsumerState<_ListMap> {
  static const _trailLayer = TrailLayer();

  ml.MapController? _controller;

  @override
  Widget build(BuildContext context) {
    final allCategories = ref.watch(categoryProvider).value ?? [];
    final allSubcategories = ref.watch(subcategoryProvider);

    final polylines = widget.trails
        .where((t) => t.polyline != null && t.polyline!.isNotEmpty)
        .map(
          (t) => ml.Feature<ml.LineString>(
            geometry: ml.LineString.from(PolylineUtil.decode(t.polyline!)),
          ),
        )
        .toList();

    final lines = widget.trails
        .where((t) => t.polyline != null && t.polyline!.isNotEmpty)
        .map((t) => PolylineUtil.decode(t.polyline!))
        .toList();

    final markers = widget.trails
        .where((t) => t.lat != null && t.lon != null)
        .map((t) {
          final Category? category = t.categoryId != null
              ? allCategories.firstWhereOrNull((c) => c.id == t.categoryId)
              : null;
          final subcategory = t.subcategoryId != null
              ? allSubcategories.firstWhereOrNull(
                  (s) => s.id == t.subcategoryId,
                )
              : null;
          return ml.Marker(
            point: ml.Geographic(lat: t.lat!, lon: t.lon!),
            size: const Size(36, 36),
            // Non-interactive: no GestureDetector wrapper — matches the
            // plain, non-tappable MarkerLayer.
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context).primaryColor,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: trailCategoryIcon(
                  category,
                  subcategory: subcategory,
                  color: Colors.white,
                ),
              ),
            ),
          );
        })
        .toList();

    final combinedBounds = _combinedBounds(widget.trails);

    return TrailCollectionMap(
      disabled: true,
      embedded: true,
      onMapCreated: (controller) => _controller = controller,
      onStyleLoaded: (style) {
        final controller = _controller;
        if (combinedBounds != null && controller != null) {
          // fitBoundsReliably: the first fit after style load silently no-ops on iOS.
          fitBoundsReliably(
            controller,
            bounds: combinedBounds,
            padding: const EdgeInsets.all(40),
            // Duration.zero crashes the Android native binding
            // (animateCamera receives a null duration).
            nativeDuration: const Duration(milliseconds: 1),
          ).ignore();
        }
        _trailLayer.addArrows(style, lines).ignore();
      },
      onMapEvent: (event) {
        if (event is ml.MapEventClick) {
          context.push('/list/${widget.list.id}/map');
        }
      },
      layers: polylines.isNotEmpty ? trailPolylineLayers(polylines) : null,
      children: [
        if (markers.isNotEmpty) ml.WidgetLayer(markers: markers),
        const HiikoMapScalebar(alignment: Alignment.topLeft),
        const HiikoAttribution(
          alignment: Alignment.topLeft,
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 44),
        ),
      ],
    );
  }

  ml.LngLatBounds? _combinedBounds(List<Trail> trails) {
    final withBounds = trails.where(
      (t) => t.minLat != 0 || t.maxLat != 0 || t.minLon != 0 || t.maxLon != 0,
    );
    if (withBounds.isEmpty) return null;

    double minLat = double.infinity;
    double maxLat = double.negativeInfinity;
    double minLon = double.infinity;
    double maxLon = double.negativeInfinity;

    for (final t in withBounds) {
      if (t.minLat < minLat) minLat = t.minLat;
      if (t.maxLat > maxLat) maxLat = t.maxLat;
      if (t.minLon < minLon) minLon = t.minLon;
      if (t.maxLon > maxLon) maxLon = t.maxLon;
    }

    return ml.LngLatBounds(
      longitudeEast: maxLon,
      longitudeWest: minLon,
      latitudeNorth: maxLat,
      latitudeSouth: minLat,
    );
  }
}
