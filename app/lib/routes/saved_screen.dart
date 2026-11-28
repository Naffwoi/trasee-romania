import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/base/hiiko_offline_state.dart';
import 'package:hiiko/components/list/list_card.dart';
import 'package:hiiko/components/saved/create_collection_dialog.dart';
import 'package:hiiko/components/saved/library_trail_list.dart';
import 'package:hiiko/components/saved/saved_guest_card.dart';
import 'package:hiiko/components/trail/nearby_trail_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/trail/route_location.dart';

/// Segment identifier for [SavedScreen], mirrored in `/saved?tab=<queryValue>`.
enum SavedTab {
  downloaded('downloaded'),
  favorites('favorites'),
  collections('collections'),
  mine('mine');

  const SavedTab(this.queryValue);
  final String queryValue;

  static SavedTab? fromQuery(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final tab in values) {
      if (tab.queryValue == raw) return tab;
    }
    return null;
  }
}

class SavedScreen extends ConsumerStatefulWidget {
  const SavedScreen({super.key, this.initialTab});

  final String? initialTab;

  @override
  ConsumerState<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends ConsumerState<SavedScreen> {
  late SavedTab _selectedTab;

  @override
  void initState() {
    super.initState();
    _selectedTab = _resolveInitialTab();
  }

  @override
  void didUpdateWidget(covariant SavedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != oldWidget.initialTab) {
      final parsed = SavedTab.fromQuery(widget.initialTab);
      if (parsed != null && parsed != _selectedTab) {
        _selectedTab = parsed;
      }
    }
  }

  SavedTab _resolveInitialTab() {
    final parsed = SavedTab.fromQuery(widget.initialTab);
    if (parsed != null) return parsed;
    return SavedTab.collections;
  }

  void _selectTab(SavedTab tab) {
    if (_selectedTab == tab) return;
    setState(() => _selectedTab = tab);

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final currentPath = router.routerDelegate.currentConfiguration.uri.path;
      if (currentPath == '/saved') {
        router.replace('/saved?tab=${tab.queryValue}');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final selectedBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final selectedFg = primary;

    return Material(
      color: canvas,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop()) ...[
                    Material(
                      color: surface,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.of(context).pop(),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(Icons.arrow_back_ios_new_rounded,
                              size: 18, color: ink),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      l10n.tab_saved,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: SegmentedButton<SavedTab>(
                key: const ValueKey('saved-segment-control'),
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.padded,
                  minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                  ),
                  side: WidgetStatePropertyAll(BorderSide(color: border)),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return selectedBg;
                    }
                    return surface;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return selectedFg;
                    }
                    return isDark
                        ? HiikoTokens.darkTextSecondary
                        : HiikoTokens.textSecondary;
                  }),
                  textStyle: WidgetStateProperty.resolveWith((states) {
                    return TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 12.5,
                      fontWeight: states.contains(WidgetState.selected)
                          ? FontWeight.w700
                          : FontWeight.w500,
                    );
                  }),
                ),
                segments: [
                  ButtonSegment<SavedTab>(
                    value: SavedTab.downloaded,
                    label: Text(
                      l10n.saved_downloaded,
                      key: const ValueKey('saved-tab-downloaded'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<SavedTab>(
                    value: SavedTab.favorites,
                    label: Text(
                      l10n.saved_favorites,
                      key: const ValueKey('saved-tab-favorites'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<SavedTab>(
                    value: SavedTab.collections,
                    label: Text(
                      l10n.saved_collections,
                      key: const ValueKey('saved-tab-collections'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<SavedTab>(
                    value: SavedTab.mine,
                    label: Text(
                      l10n.saved_mine,
                      key: const ValueKey('saved-tab-mine'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {_selectedTab},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    _selectTab(selection.first);
                  }
                },
              ),
            ),
            Expanded(
              child: switch (_selectedTab) {
                SavedTab.downloaded => const LibraryTrailList(
                  key: ValueKey('saved-segment-downloaded'),
                  segment: LibrarySegment.downloaded,
                ),
                SavedTab.favorites => const _FavoritesTab(),
                SavedTab.collections => const _CollectionsTab(),
                SavedTab.mine => const LibraryTrailList(
                  key: ValueKey('saved-segment-mine'),
                  segment: LibrarySegment.mine,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab();

  void _openTrail(BuildContext context, TrailSummary trail) {
    final location = trail is Trail
        ? trailDetailLocation(trail)
        : (trail.id.isNotEmpty ? '/trail/${trail.id}' : null);
    if (location != null) {
      context.push(location);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    if (user == null) {
      return const SavedGuestCard(icon: Icons.favorite_outline);
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final favoritesAsync = ref.watch(favoriteTrailsProvider);
    final wifiAutoDownload = ref.watch(wifiAutoDownloadSavedProvider);

    ref.listen<bool>(wifiAutoDownloadSavedProvider, (prev, next) {
      if (prev != true && next == true) {
        unawaited(ref.read(wifiSavedAutoSyncRunnerProvider)(ref));
      }
    });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Material(
            color: surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: border),
            ),
            child: SwitchListTile(
              key: const ValueKey('wifi-auto-download-saved-toggle'),
              dense: true,
              visualDensity: VisualDensity.compact,
              activeThumbColor: primary,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              secondary: Icon(Icons.wifi_rounded, size: 18, color: primary),
              title: Text(
                l10n.wifiAutoDownloadSavedToggle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              value: wifiAutoDownload,
              onChanged: (enabled) async {
                await ref
                    .read(wifiAutoDownloadSavedProvider.notifier)
                    .setEnabled(enabled);
              },
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: primary,
            onRefresh: () async {
              ref.invalidate(favoriteTrailsProvider);
              await ref.read(favoriteTrailsProvider.future);
            },
            child: favoritesAsync.when(
              loading: () => Center(
                child: CircularProgressIndicator(color: primary),
              ),
              error: (err, st) => HiikoError(err: err, stack: st),
              data: (trails) {
                if (trails.isEmpty) {
                  return LibraryEmptyState.icon(
                    icon: FontAwesomeIcons.heart,
                    title: l10n.saved_favorites,
                    body: l10n.saved_empty_favorites,
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    MediaQuery.paddingOf(context).bottom + 24,
                  ),
                  itemCount: trails.length,
                  itemBuilder: (context, index) {
                    final t = trails[index];
                    return NearbyTrailRow(
                      key: ValueKey('favorite-trail-${t.id}'),
                      trail: t,
                      showDistance: false,
                      onTap: () => _openTrail(context, t),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CollectionsTab extends ConsumerStatefulWidget {
  const _CollectionsTab();

  @override
  ConsumerState<_CollectionsTab> createState() => _CollectionsTabState();
}

class _CollectionsTabState extends ConsumerState<_CollectionsTab> {
  bool _creating = false;

  Future<void> _onCreateCollection(String actorId) async {
    if (_creating) return;
    final input = await showCreateCollectionDialog(context);
    if (input == null || !mounted) return;

    setState(() => _creating = true);
    try {
      await ref
          .read(listApiProvider)
          .create(
            name: input.name,
            author: actorId,
            public: input.public,
            trails: const [],
          );
      if (!mounted) return;
      ref.invalidate(myCollectionsProvider);
      ref.invalidate(ownedListsProvider);
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.something_went_wrong)));
      }
    } finally {
      if (mounted) {
        setState(() => _creating = false);
      }
    }
  }

  Future<void> _retryOnline() async {
    final online = await ref.read(onlineStatusProvider.notifier).refresh();
    if (!online) return;
    ref.invalidate(myCollectionsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).value;
    if (user == null) {
      return const SavedGuestCard(icon: Icons.collections_bookmark_outlined);
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final iconBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final chevronColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final isOnline = ref.watch(onlineStatusProvider);

    if (!isOnline) {
      return HiikoOfflineState(
        title: l10n.offline_title,
        body: l10n.offline_list_body,
        retryLabel: l10n.offline_try_again,
        onRetry: _retryOnline,
      );
    }

    final collectionsAsync = ref.watch(myCollectionsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Material(
            color: surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: border),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: const ValueKey('collections-new-btn'),
              minTileHeight: 52,
              leading: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: iconBg,
                ),
                alignment: Alignment.center,
                child: _creating
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: primary,
                        ),
                      )
                    : Icon(Icons.add, size: 19, color: primary),
              ),
              title: Text(
                l10n.collection_new,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
              trailing: Icon(
                Icons.chevron_right,
                size: 20,
                color: chevronColor,
              ),
              onTap: _creating ? null : () => _onCreateCollection(user.actorId),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: primary,
            onRefresh: () async {
              ref.invalidate(myCollectionsProvider);
              await ref.read(myCollectionsProvider.future);
            },
            child: collectionsAsync.when(
              loading: () => Center(
                child: CircularProgressIndicator(color: primary),
              ),
              error: (err, st) => HiikoError(err: err, stack: st),
              data: (lists) {
                if (lists.isEmpty) {
                  return LibraryEmptyState.icon(
                    icon: FontAwesomeIcons.layerGroup,
                    title: l10n.saved_collections,
                    body: l10n.saved_empty_collections,
                  );
                }

                return ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    MediaQuery.paddingOf(context).bottom + 24,
                  ),
                  itemCount: lists.length,
                  itemBuilder: (context, index) {
                    final item = lists[index];
                    return ListCard(
                      key: ValueKey(item.id),
                      list: item,
                      mini: false,
                      onListSelect: () => context.push('/list/${item.id}'),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
