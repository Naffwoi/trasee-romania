import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_error.dart';
import 'package:hiiko/components/base/hiiko_searchbar.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/models/region_tree_node.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/massif_offline_pack_service.dart';
import 'package:hiiko/services/offline_auto_update_coordinator.dart';
import 'package:hiiko/services/tile_repository_manager.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/region/disk_usage.dart';
import 'package:hiiko/util/region/tile_status.dart';
import 'package:hiiko/util/region/tree.dart';

/// Reference visual capacity (2 GB) for the offline storage summary bar.
const int _kStorageReferenceBudgetBytes = 2 * 1024 * 1024 * 1024;

/// One flattened, visible tree row: a node plus its indentation depth. Emitted
/// by `flattenVisible` and consumed by the region ListView.
typedef _RegionRow = ({RegionTreeNode node, int depth});

/// The "Offline Maps/Regions" Settings screen — a hierarchical,
/// name-searchable region list backed by `regionListNotifierProvider`,
/// with a live disk-usage storage summary bar, massif packs, and
/// correctly-disabled `building`/`error` catalog rows. Each ready region
/// renders as two independent list tiles — Vector and Elevation data (DEM) —
/// each with its own download/cancel/delete action; see `_buildActiveRow`.
class SettingsOfflineRegionsScreen extends ConsumerStatefulWidget {
  const SettingsOfflineRegionsScreen({super.key});

  @override
  ConsumerState<SettingsOfflineRegionsScreen> createState() =>
      _SettingsOfflineRegionsScreenState();
}

class _SettingsOfflineRegionsScreenState
    extends ConsumerState<SettingsOfflineRegionsScreen> {
  String _searchQuery = '';

  List<RegionEntity>? _diskUsageRegions;
  Future<int>? _diskUsageFuture;

  /// Set only for the genuine fresh-install edge case: zero cached regions
  /// AND the initial catalog fetch failed. Every other failure (a non-empty
  /// cached snapshot) surfaces a toast instead — see `_refreshCatalog`.
  Object? _freshInstallError;
  StackTrace? _freshInstallStackTrace;

  /// Tree shape, built once per genuine hierarchy fetch inside
  /// `_refreshCatalog` — NEVER rebuilt inside `build()`.
  List<RegionTreeNode>? _treeRoots;

  /// True while the initial `_refreshCatalog` round-trip is in flight.
  bool _hierarchyLoadInFlight = true;

  /// Expand state, keyed by group node id.
  Set<String> _expandedIds = {};
  bool _expandedSeeded = false;

  bool _profileExpanded = false;
  bool _batchUpdating = false;

  @override
  void initState() {
    super.initState();

    if (!ref.read(onlineStatusProvider)) {
      _hierarchyLoadInFlight = false;
      return;
    }

    _refreshCatalog();
  }

  void _updateOutdoorPrefs(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) {
    unawaited(ref.read(smartOutdoorPrefsProvider.notifier).update(transform));
  }

  Future<void> _onUpdateAllOutdated(List<RegionEntity> outdated) async {
    if (_batchUpdating || outdated.isEmpty) return;
    setState(() => _batchUpdating = true);
    try {
      final statusNotifier = ref.read(tileRepositoryStatusProvider.notifier);
      TileRepositoryManager? manager;
      try {
        manager = ref.read(tileRepositoryManagerProvider);
      } catch (_) {}
      if (manager != null) {
        await manager.updateAllOutdatedRegions(
          regions: outdated,
          downloadVector: (path) => statusNotifier.downloadVector(path),
        );
      } else {
        for (final region in outdated) {
          await statusNotifier.downloadVector(region.path);
        }
      }
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.error,
                icon: FontAwesomeIcons.circleExclamation,
                text: l10n.error_saving_settings,
              ),
            );
      }
    } finally {
      if (mounted) {
        setState(() => _batchUpdating = false);
      }
    }
  }

  Future<void> _refreshCatalog() async {
    try {
      final hierarchyRows = await ref
          .read(regionRepositoryProvider)
          .refreshCatalogAndFetchHierarchy();
      if (!mounted) return;
      ref.invalidate(regionListNotifierProvider);
      setState(() {
        _treeRoots = buildRegionTree(hierarchyRows);
        _expandedSeeded = false;
        _hierarchyLoadInFlight = false;
      });
    } catch (e, st) {
      if (!mounted) return;
      final cached = ref.read(regionListNotifierProvider);
      if (cached.isNotEmpty) {
        final l10n = AppLocalizations.of(context)!;
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.error,
                icon: FontAwesomeIcons.circleExclamation,
                text: l10n.error_saving_settings,
              ),
            );
        setState(() => _hierarchyLoadInFlight = false);
        return;
      }
      setState(() {
        _freshInstallError = e;
        _freshInstallStackTrace = st;
        _hierarchyLoadInFlight = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final regions = ref.watch(regionListNotifierProvider);

    if (!identical(_diskUsageRegions, regions)) {
      _diskUsageRegions = regions;
      _diskUsageFuture = totalRegionDiskUsageBytes(regions);
    }

    final byPath = {for (final r in regions) r.path: r};

    if (_treeRoots != null && !_expandedSeeded) {
      _expandedIds = computeDefaultExpanded(_treeRoots!, (leaf) {
        final entity = byPath[leaf.path];
        if (entity == null) return false;
        final vectorStatus = entity.status;
        final hasVectorDownloadOrInProgress =
            vectorStatus == RegionStatus.downloaded ||
            vectorStatus == RegionStatus.downloading ||
            vectorStatus == RegionStatus.updateAvailable;
        final demStatus = entity.demPackage.target?.status;
        final hasDemDownloadOrInProgress =
            demStatus == PackageStatus.downloaded ||
            demStatus == PackageStatus.downloading;
        return hasVectorDownloadOrInProgress || hasDemDownloadOrInProgress;
      });
      _expandedSeeded = true;
    }

    final trimmedQuery = _searchQuery.trim();
    final filterMatches = trimmedQuery.isEmpty || _treeRoots == null
        ? null
        : computeFilterMatches(_treeRoots!, trimmedQuery);
    final visibleRows = _treeRoots == null
        ? const <_RegionRow>[]
        : flattenVisible(_treeRoots!, _expandedIds, filterMatches);

    final showFullScreenError = regions.isEmpty && _freshInstallError != null;
    final outdoorPrefs = ref.watch(smartOutdoorPrefsProvider);

    return Scaffold(
      backgroundColor: canvas,
      appBar: HiikoPageHeader(
        backgroundColor: canvas,
        backTooltip: l10n.trail_action_back,
        onBack: () => context.pop(),
        title: HiikoSearchBar(
          hintText: l10n.regions_search_hint,
          onChanged: (value) => setState(() => _searchQuery = value),
        ),
      ),
      body: showFullScreenError
          ? _buildFreshInstallError()
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                        child: _buildDiskUsageSummary(l10n, regions),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: _buildOfflineProfileCard(l10n, outdoorPrefs),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: _buildOfflineAutoUpdateCard(l10n, outdoorPrefs),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: _MassifPacksSection(
                          regions: regions,
                          parentSearchQuery: trimmedQuery,
                          profile: OfflineDownloadProfile.fromPrefs(
                            outdoorPrefs,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ..._buildRegionSlivers(
                  l10n,
                  visibleRows,
                  byPath,
                  hasSearchQuery: trimmedQuery.isNotEmpty,
                ),
              ],
            ),
    );
  }

  void _retryCatalogFetch() {
    setState(() {
      _freshInstallError = null;
      _freshInstallStackTrace = null;
      _hierarchyLoadInFlight = true;
    });
    _refreshCatalog();
  }

  Widget _buildFreshInstallError() {
    final l10n = AppLocalizations.of(context)!;
    final err = _freshInstallError!;
    final isGuest401 =
        isUnauthorizedError(err) && ref.read(authProvider).value == null;

    if (isGuest401) {
      return HiikoError(
        err: err,
        stack: _freshInstallStackTrace,
        title: l10n.settings_offline_regions_title,
        message: l10n.error_offline_maps_auth_required,
        primaryActionLabel: l10n.welcome_sign_in,
        onPrimaryAction: () async {
          await context.push(AccountRoutes.login);
          if (!mounted) return;
          _retryCatalogFetch();
        },
        onRetry: _retryCatalogFetch,
      );
    }

    return HiikoError(
      err: err,
      stack: _freshInstallStackTrace,
      message: l10n.error_offline_maps_load_failed,
      onRetry: _retryCatalogFetch,
    );
  }

  List<Widget> _buildRegionSlivers(
    AppLocalizations l10n,
    List<_RegionRow> visibleRows,
    Map<String, RegionEntity> byPath, {
    required bool hasSearchQuery,
  }) {
    if (_treeRoots == null) {
      if (_hierarchyLoadInFlight) {
        return [SliverToBoxAdapter(child: _buildSkeleton())];
      }
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _buildEmptyState(
            title: l10n.regions_offline_unavailable_title,
            body: l10n.regions_offline_unavailable_body,
            icon: FontAwesomeIcons.linkSlash,
          ),
        ),
      ];
    }

    if (visibleRows.isEmpty) {
      if (hasSearchQuery) {
        return [
          SliverFillRemaining(
            hasScrollBody: false,
            child: _buildEmptyState(
              title: l10n.regions_empty_search_title,
              body: l10n.regions_empty_search_body,
            ),
          ),
        ];
      }
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _buildEmptyState(
            title: l10n.regions_empty_catalog_title,
            body: l10n.regions_empty_catalog_body,
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.only(bottom: 16),
        sliver: SliverList.builder(
          itemCount: visibleRows.length,
          itemBuilder: (context, index) =>
              _buildTreeRow(visibleRows[index], byPath),
        ),
      ),
    ];
  }

  Widget _buildTreeRow(_RegionRow row, Map<String, RegionEntity> byPath) {
    if (row.node.kind != RegionNodeKind.leaf) {
      return KeyedSubtree(
        key: ValueKey(row.node.id),
        child: _buildGroupRow(row.node, row.depth),
      );
    }

    final entity = byPath[row.node.path];
    if (entity == null) {
      return SizedBox.shrink(key: ValueKey(row.node.id));
    }
    return Padding(
      key: ValueKey(row.node.id),
      padding: EdgeInsets.only(left: _indentFor(row.depth), bottom: 16),
      child: _buildRegionRow(entity),
    );
  }

  double _indentFor(int depth) => 16.0 + (depth.clamp(0, 4) * 16.0);

  Widget _buildGroupRow(RegionTreeNode node, int depth) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final mutedColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final isExpanded = _expandedIds.contains(node.id);

    return Semantics(
      button: true,
      label: isExpanded
          ? l10n.regions_group_collapse_label(node.name)
          : l10n.regions_group_expand_label(node.name),
      child: InkWell(
        onTap: () {
          setState(() {
            final next = {..._expandedIds};
            if (isExpanded) {
              next.remove(node.id);
            } else {
              next.add(node.id);
            }
            _expandedIds = next;
          });
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: EdgeInsets.only(left: _indentFor(depth), right: 16),
            child: Row(
              children: [
                FaIcon(
                  isExpanded
                      ? FontAwesomeIcons.angleDown
                      : FontAwesomeIcons.angleRight,
                  size: 16,
                  color: mutedColor,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  int _reportedBytesForRegions(List<RegionEntity> regions) {
    var total = 0;
    for (final region in regions) {
      final vector = region.vectorPackage.target;
      if (vector != null &&
          (vector.status == PackageStatus.downloaded ||
              vector.status == PackageStatus.downloading)) {
        total += vector.sizeBytesOnDisk ?? region.vectorSize ?? 0;
      }
      final dem = region.demPackage.target;
      if (dem != null &&
          (dem.status == PackageStatus.downloaded ||
              dem.status == PackageStatus.downloading)) {
        total += dem.sizeBytesOnDisk ?? region.demSize ?? 0;
      }
    }
    return total;
  }

  DateTime? _latestDownloadedAtUtc(Iterable<RegionEntity> regions) {
    DateTime? latest;
    for (final region in regions) {
      for (final pkg in [region.vectorPackage.target, region.demPackage.target]) {
        final dt = pkg?.downloadedAtUtc;
        if (pkg?.status == PackageStatus.downloaded && dt != null) {
          if (latest == null || dt.isAfter(latest)) {
            latest = dt;
          }
        }
      }
    }
    return latest;
  }

  String _formatDateLabel(BuildContext context, DateTime utc) {
    final local = utc.toLocal();
    final locale = Localizations.localeOf(context).toLanguageTag();
    try {
      return dateFormatYMMMd(locale).format(local);
    } catch (_) {
      final mm = local.month.toString().padLeft(2, '0');
      final dd = local.day.toString().padLeft(2, '0');
      return '${local.year}-$mm-$dd';
    }
  }

  /// Disk-usage summary card + RD7-4 storage summary bar (`offline-storage-bar`).
  Widget _buildDiskUsageSummary(
    AppLocalizations l10n,
    List<RegionEntity> regions,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final trackBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final safeColor = isDark ? HiikoTokens.darkSafe : HiikoTokens.safe;

    final outdated = findOutdatedRegions(regions);
    final outdatedBytes = estimateOutdatedRegionsBytes(outdated);
    final mbValue = outdatedBytes / (1024 * 1024);
    final sizeMbLabel = mbValue >= 1.0
        ? mbValue.ceil().toString()
        : formatDecimal(mbValue, maxDecimals: 1, fixedDecimals: true, locale: Localizations.maybeLocaleOf(context)?.languageCode);
    final latestUpdatedUtc = _latestDownloadedAtUtc(regions);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(18),
        color: surface,
      ),
      padding: const EdgeInsets.all(16),
      child: FutureBuilder<int>(
        future: _diskUsageFuture,
        builder: (context, snapshot) {
          final fallbackBytes = _reportedBytesForRegions(regions);
          final totalBytes = snapshot.hasError
              ? fallbackBytes
              : (snapshot.data ?? fallbackBytes);
          final count = regions.where(_hasAnyDiskUsage).length;
          final hasDownloaded = count > 0 || totalBytes > 0;
          final progressRatio = hasDownloaded && totalBytes > 0
              ? (totalBytes / _kStorageReferenceBudgetBytes).clamp(0.04, 1.0)
              : 0.0;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                key: const ValueKey('offline-storage-bar'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.sd_storage_outlined,
                        size: 18,
                        color: primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hasDownloaded
                              ? l10n.offline_storage_summary(
                                  formatBytes(totalBytes),
                                )
                              : l10n.offline_storage_empty,
                          style: HiikoTokens.numbers.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: progressRatio,
                      minHeight: 8,
                      color: primary,
                      backgroundColor: trackBg,
                    ),
                  ),
                  if (latestUpdatedUtc != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.offline_last_updated(
                        _formatDateLabel(context, latestUpdatedUtc),
                      ),
                      key: const ValueKey('offline-storage-last-updated'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                l10n.regions_disk_usage_summary(formatBytes(totalBytes), count),
                style: HiikoTokens.numbers.copyWith(
                  fontSize: 12.5,
                  color: textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              if (outdated.isNotEmpty)
                FilledButton.tonalIcon(
                  key: const ValueKey('offline-delta-update-all-button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: trackBg,
                    foregroundColor: primary,
                    minimumSize: const Size(48, 48),
                    textStyle: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: _batchUpdating
                      ? null
                      : () => _onUpdateAllOutdated(outdated),
                  icon: _batchUpdating
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: primary,
                          ),
                        )
                      : Icon(
                          Icons.system_update_alt,
                          size: 16,
                          color: primary,
                        ),
                  label: Text(
                    l10n.offlineDeltaUpdateAllButton(
                      outdated.length,
                      sizeMbLabel,
                    ),
                  ),
                )
              else
                Row(
                  key: const ValueKey('offline-delta-up-to-date-badge'),
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      size: 16,
                      color: safeColor,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        l10n.offlineDeltaUpToDateBadge,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: safeColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildOfflineProfileCard(
    AppLocalizations l10n,
    SmartOutdoorPrefs outdoorPrefs,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    return Material(
      key: const ValueKey('offline-profile-card'),
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            key: const ValueKey('offline-profile-card-toggle'),
            onTap: () => setState(() => _profileExpanded = !_profileExpanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.tune, size: 18, color: primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.offlineProfileTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      _profileExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20,
                      color: textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_profileExpanded) ...[
            Divider(height: 1, color: border),
            SwitchListTile.adaptive(
              key: const ValueKey('offline-profile-include-dem'),
              dense: true,
              visualDensity: VisualDensity.compact,
              activeThumbColor: primary,
              title: Text(
                l10n.offlineProfileIncludeDem,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: ink,
                ),
              ),
              value: outdoorPrefs.offlineIncludeDem,
              onChanged: (v) =>
                  _updateOutdoorPrefs((p) => p.copyWith(offlineIncludeDem: v)),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('offline-profile-include-photos'),
              dense: true,
              visualDensity: VisualDensity.compact,
              activeThumbColor: primary,
              title: Text(
                l10n.offlineProfileIncludePhotos,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: ink,
                ),
              ),
              value: outdoorPrefs.offlineIncludePhotos,
              onChanged: (v) => _updateOutdoorPrefs(
                (p) => p.copyWith(offlineIncludePhotos: v),
              ),
            ),
            SwitchListTile.adaptive(
              key: const ValueKey('offline-profile-include-highlights'),
              dense: true,
              visualDensity: VisualDensity.compact,
              activeThumbColor: primary,
              title: Text(
                l10n.offlineProfileIncludeHighlights,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: ink,
                ),
              ),
              value: outdoorPrefs.offlineIncludeHighlights,
              onChanged: (v) => _updateOutdoorPrefs(
                (p) => p.copyWith(offlineIncludeHighlights: v),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOfflineAutoUpdateCard(
    AppLocalizations l10n,
    SmartOutdoorPrefs outdoorPrefs,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final options = <(OfflineAutoUpdatePolicy, String)>[
      (OfflineAutoUpdatePolicy.wifiOnly, l10n.offlineAutoUpdateWifiOnly),
      (
        OfflineAutoUpdatePolicy.wifiAndCellular,
        l10n.offlineAutoUpdateWifiAndCellular,
      ),
      (OfflineAutoUpdatePolicy.manual, l10n.offlineAutoUpdateManual),
    ];

    return Material(
      key: const ValueKey('offline-auto-update-card'),
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.sync_outlined, size: 18, color: primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.offlineAutoUpdateTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (policy, label) in options)
                  _buildAutoUpdatePolicyChip(
                    isDark: isDark,
                    theme: theme,
                    policy: policy,
                    label: label,
                    selected: outdoorPrefs.offlineAutoUpdatePolicy == policy,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.offlineAutoUpdateFooter,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Builder(
              builder: (context) {
                final lastResult = ref.watch(
                  lastOfflineAutoUpdateResultProvider,
                );
                final resultCheckedAtMs =
                    lastResult != null && lastResult.executed
                    ? lastResult.checkedAtMs
                    : null;
                final prefCheckedAtMs = outdoorPrefs.offlineLastAutoUpdateAtMs;
                final effectiveLastCheckedAtMs =
                    (resultCheckedAtMs != null &&
                        (prefCheckedAtMs == null ||
                            resultCheckedAtMs > prefCheckedAtMs))
                    ? resultCheckedAtMs
                    : prefCheckedAtMs;
                return Text(
                  _formatAutoUpdateLastChecked(
                    context,
                    l10n,
                    effectiveLastCheckedAtMs,
                  ),
                  key: const ValueKey('offline-auto-update-last-checked'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: textSecondary,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAutoUpdatePolicyChip({
    required bool isDark,
    required ThemeData theme,
    required OfflineAutoUpdatePolicy policy,
    required String label,
    required bool selected,
  }) {
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final onPrimary = isDark ? HiikoTokens.darkOnPrimary : Colors.white;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;

    return ChoiceChip(
      key: ValueKey('offline-auto-update-policy-${policy.name}'),
      label: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontFamily: HiikoTokens.fontFamily,
          color: selected ? onPrimary : ink,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      selectedColor: primary,
      backgroundColor: canvas,
      side: BorderSide(color: selected ? primary : border),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) {
        unawaited(
          ref
              .read(smartOutdoorPrefsProvider.notifier)
              .setOfflineAutoUpdatePolicy(policy),
        );
      },
    );
  }

  String _formatAutoUpdateLastChecked(
    BuildContext context,
    AppLocalizations l10n,
    int? lastCheckedAtMs,
  ) {
    if (lastCheckedAtMs == null || lastCheckedAtMs <= 0) {
      return l10n.offlineAutoUpdateLastChecked(l10n.offlineAutoUpdateNever);
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(lastCheckedAtMs).toLocal();
    final locale = Localizations.localeOf(context).toLanguageTag();
    String formatted;
    try {
      formatted =
          '${dateFormatYMMMd(locale).format(dt)} ${DateFormat.Hm(locale).format(dt)}';
    } catch (_) {
      final mm = dt.month.toString().padLeft(2, '0');
      final dd = dt.day.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      formatted = '${dt.year}-$mm-$dd $hh:$min';
    }
    return l10n.offlineAutoUpdateLastChecked(formatted);
  }

  bool _hasAnyDiskUsage(RegionEntity region) {
    bool packageOccupiesDisk(PackageStatus? status) =>
        status == PackageStatus.downloaded ||
        status == PackageStatus.downloading;
    return packageOccupiesDisk(region.vectorPackage.target?.status) ||
        packageOccupiesDisk(region.demPackage.target?.status);
  }

  Widget _buildEmptyState({
    required String title,
    required String body,
    FaIconData? icon,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final muted = isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              FaIcon(icon, size: 32, color: muted),
              const SizedBox(height: 16),
            ],
            Text(
              title,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkeleton() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;

    return Skeletonizer(
      enabled: true,
      child: ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: 4,
        itemBuilder: (context, groupIndex) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(left: _indentFor(0), right: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      const FaIcon(FontAwesomeIcons.angleDown, size: 16),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Region group placeholder',
                          style: Theme.of(context).textTheme.bodyLarge!
                              .copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (var i = 0; i < 2; i++)
                Padding(
                  padding: EdgeInsets.only(
                    left: _indentFor(1),
                    right: 16,
                    bottom: 16,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: surface,
                      border: Border.all(color: border),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Text(
                            'Region name placeholder',
                            style: Theme.of(context).textTheme.bodyLarge!
                                .copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                        ),
                        const ListTile(
                          dense: true,
                          minTileHeight: 12,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16),
                          title: Text('Vector'),
                          subtitle: Text('00.0 MB'),
                          trailing: FaIcon(FontAwesomeIcons.download, size: 16),
                        ),
                        const ListTile(
                          dense: true,
                          minTileHeight: 12,
                          contentPadding: EdgeInsets.symmetric(horizontal: 16),
                          title: Text('Elevation data'),
                          subtitle: Text('00.0 MB'),
                          trailing: FaIcon(FontAwesomeIcons.download, size: 16),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildRegionRow(RegionEntity region) {
    if (region.catalogStatus == CatalogStatus.building) {
      return _buildDisabledRow(
        region,
        caption: AppLocalizations.of(context)!.regions_not_yet_available,
      );
    }
    if (region.catalogStatus == CatalogStatus.error) {
      return _buildDisabledRow(
        region,
        caption: AppLocalizations.of(context)!.regions_build_failed,
      );
    }
    return _buildActiveRow(region);
  }

  Widget _buildDisabledRow(RegionEntity region, {required String caption}) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    return Opacity(
      opacity: 0.6,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    region.name,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    caption,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveRow(RegionEntity region) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final accentColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final downloadState = ref.watch(tileRepositoryStatusProvider)[region.path];
    final vectorStatus = resolveVectorTileStatus(
      region.status,
      downloadState?.vectorProgress,
    );
    final regionUpdatedUtc = _latestDownloadedAtUtc([region]);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Material(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          region.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge!.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        if (regionUpdatedUtc != null)
                          Text(
                            l10n.offline_last_updated(
                              _formatDateLabel(context, regionUpdatedUtc),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.map,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.transparent,
                    ),
                    icon: FaIcon(
                      FontAwesomeIcons.mapLocationDot,
                      size: 18,
                      color: accentColor,
                    ),
                    onPressed: () => context.push(
                      '/settings/region/map?path=${Uri.encodeComponent(region.path)}',
                    ),
                  ),
                ],
              ),
            ),
            _buildVectorTile(
              region,
              vectorStatus,
              downloadState?.vectorProgress,
              l10n,
              accentColor,
            ),
            if (region.demUrl != null)
              _buildDemTile(
                region,
                downloadState?.demProgress,
                l10n,
                accentColor,
                vectorAvailable:
                    vectorStatus == RegionStatus.downloaded ||
                    vectorStatus == RegionStatus.updateAvailable,
              ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _buildVectorTile(
    RegionEntity region,
    RegionStatus status,
    double? liveProgress,
    AppLocalizations l10n,
    Color accentColor,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;
    final warningColor = isDark
        ? HiikoTokens.darkWarning
        : HiikoTokens.warning;

    final isDownloading = status == RegionStatus.downloading;
    final isDone =
        status == RegionStatus.downloaded ||
        status == RegionStatus.updateAvailable;
    final isError = status == RegionStatus.error;
    final onDiskBytes = region.vectorPackage.target?.sizeBytesOnDisk;

    final String subtitleText;
    final Color? subtitleColor;
    if (isError) {
      subtitleText = l10n.regions_download_failed;
      subtitleColor = dangerColor;
    } else if (status == RegionStatus.updateAvailable) {
      subtitleText = l10n.regions_update_available;
      subtitleColor = warningColor;
    } else {
      subtitleText = formatBytes(
        (status == RegionStatus.downloaded ? onDiskBytes : null) ??
            region.vectorSize ??
            0,
      );
      subtitleColor = null;
    }

    return ListTile(
      dense: true,
      minTileHeight: 48,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: _tileLeadingIcon(done: isDone, error: isError),
      title: Text(
        l10n.regions_vector_tile_title,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
      ),
      subtitle: _tileSubtitle(
        downloading: isDownloading,
        progress: liveProgress,
        text: subtitleText,
        textColor: subtitleColor,
        accentColor: accentColor,
      ),
      trailing: _buildVectorTrailing(region, status, l10n, accentColor),
    );
  }

  Widget _buildVectorTrailing(
    RegionEntity region,
    RegionStatus status,
    AppLocalizations l10n,
    Color accentColor,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;

    switch (status) {
      case RegionStatus.notDownloaded:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.download, size: 16),
          color: accentColor,
          tooltip: l10n.download,
          onPressed: () => _onDownloadVector(region),
        );
      case RegionStatus.downloading:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.xmark, size: 16),
          tooltip: l10n.cancel,
          onPressed: () => _onCancelVector(region),
        );
      case RegionStatus.downloaded:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.trash, size: 16),
          color: dangerColor,
          tooltip: l10n.delete,
          onPressed: () => _onDeleteRegion(region),
        );
      case RegionStatus.updateAvailable:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.arrowsRotate, size: 16),
              color: accentColor,
              tooltip: l10n.regions_update_action,
              onPressed: () => _onDownloadVector(region),
            ),
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.trash, size: 16),
              color: dangerColor,
              tooltip: l10n.delete,
              onPressed: () => _onDeleteRegion(region),
            ),
          ],
        );
      case RegionStatus.error:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.arrowsRotate, size: 16),
              color: accentColor,
              tooltip: l10n.regions_retry,
              onPressed: () => _onDownloadVector(region),
            ),
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.trash, size: 16),
              color: dangerColor,
              tooltip: l10n.delete,
              onPressed: () => _onDeleteRegion(region),
            ),
          ],
        );
    }
  }

  Widget _buildDemTile(
    RegionEntity region,
    double? liveProgress,
    AppLocalizations l10n,
    Color accentColor, {
    required bool vectorAvailable,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;

    final persisted =
        region.demPackage.target?.status ?? PackageStatus.notDownloaded;
    final status = resolveDemTileStatus(persisted, liveProgress);
    final isDownloading = status == PackageStatus.downloading;
    final isDone = status == PackageStatus.downloaded;
    final isError = status == PackageStatus.error;
    final isLocked = !vectorAvailable && !isDownloading && !isDone;
    final onDiskBytes = region.demPackage.target?.sizeBytesOnDisk;

    final String subtitleText;
    final Color? subtitleColor;
    if (isLocked) {
      subtitleText = l10n.regions_dem_locked_subtitle;
      subtitleColor = null;
    } else if (isError) {
      subtitleText = l10n.regions_download_failed;
      subtitleColor = dangerColor;
    } else {
      subtitleText = formatBytes(
        (isDone ? onDiskBytes : null) ?? region.demSize ?? 0,
      );
      subtitleColor = null;
    }

    return ListTile(
      dense: true,
      minTileHeight: 48,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: _tileLeadingIcon(done: isDone, error: isError),
      title: Text(
        l10n.regions_dem_tile_title,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
      ),
      subtitle: _tileSubtitle(
        downloading: isDownloading,
        progress: liveProgress,
        text: subtitleText,
        textColor: subtitleColor,
        accentColor: accentColor,
      ),
      trailing: isLocked
          ? IconButton(
              icon: const FaIcon(FontAwesomeIcons.download, size: 16),
              tooltip: l10n.regions_dem_locked_subtitle,
              onPressed: null,
            )
          : _buildDemTrailing(region, status, l10n, accentColor),
    );
  }

  Widget _buildDemTrailing(
    RegionEntity region,
    PackageStatus status,
    AppLocalizations l10n,
    Color accentColor,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;

    switch (status) {
      case PackageStatus.notDownloaded:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.download, size: 16),
          color: accentColor,
          tooltip: l10n.download,
          onPressed: () => _onDownloadDem(region),
        );
      case PackageStatus.downloading:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.xmark, size: 16),
          tooltip: l10n.cancel,
          onPressed: () => _onCancelDem(region),
        );
      case PackageStatus.downloaded:
        return IconButton(
          icon: const FaIcon(FontAwesomeIcons.trash, size: 16),
          color: dangerColor,
          tooltip: l10n.delete,
          onPressed: () => _onDeleteDemPackage(region),
        );
      case PackageStatus.error:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.arrowsRotate, size: 16),
              color: accentColor,
              tooltip: l10n.regions_retry,
              onPressed: () => _onDownloadDem(region),
            ),
            IconButton(
              icon: const FaIcon(FontAwesomeIcons.trash, size: 16),
              color: dangerColor,
              tooltip: l10n.delete,
              onPressed: () => _onDeleteDemPackage(region),
            ),
          ],
        );
    }
  }

  Widget? _tileLeadingIcon({required bool done, required bool error}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (error) {
      return FaIcon(
        FontAwesomeIcons.circleExclamation,
        color: isDark ? HiikoTokens.darkSos : HiikoTokens.sos,
      );
    }
    if (done) {
      return FaIcon(
        FontAwesomeIcons.circleCheck,
        color: isDark ? HiikoTokens.darkSafe : HiikoTokens.safe,
      );
    }
    return null;
  }

  Widget _tileSubtitle({
    required bool downloading,
    required double? progress,
    required String text,
    required Color? textColor,
    required Color accentColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final trackBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    if (downloading) {
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            color: accentColor,
            backgroundColor: trackBg,
          ),
        ),
      );
    }
    final mutedColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    return Text(
      text,
      style: HiikoTokens.numbers.copyWith(
        fontSize: 12.5,
        color: textColor ?? mutedColor,
      ),
    );
  }

  Future<void> _save(Future<void> Function() op) async {
    try {
      await op();
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.error_saving_settings,
            ),
          );
    }
  }

  void _onDownloadVector(RegionEntity region) {
    _save(
      () => ref
          .read(tileRepositoryStatusProvider.notifier)
          .downloadVector(region.path),
    );
  }

  void _onCancelVector(RegionEntity region) {
    ref.read(tileRepositoryStatusProvider.notifier).cancelVector(region.path);
  }

  void _onDownloadDem(RegionEntity region) {
    _save(
      () => ref
          .read(tileRepositoryStatusProvider.notifier)
          .downloadDem(region.path),
    );
  }

  void _onCancelDem(RegionEntity region) {
    ref.read(tileRepositoryStatusProvider.notifier).cancelDem(region.path);
  }

  void _onDeleteDemPackage(RegionEntity region) {
    _save(
      () => ref
          .read(tileRepositoryStatusProvider.notifier)
          .deleteDemPackage(region.path),
    );
  }

  Future<void> _onDeleteRegion(RegionEntity region) async {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.regions_delete_confirm_title(region.name)),
        content: Text(l10n.regions_delete_confirm_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              l10n.regions_delete_confirm_action,
              style: TextStyle(color: dangerColor),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    await _save(
      () => ref.read(tileRepositoryStatusProvider.notifier).delete(region.path),
    );
  }
}

String _normalizeMassifSearch(String input) =>
    stripRomanianDiacritics(input, asciiOnly: false).trim().toLowerCase();

/// Top "Massif Packs" section (`I3-4`) allowing 1-tap offline download across
/// the 32 Romanian Carpathian massifs with quick search, MB estimate, and
/// ready-offline badge.
class _MassifPacksSection extends ConsumerStatefulWidget {
  const _MassifPacksSection({
    required this.regions,
    required this.parentSearchQuery,
    this.profile = const OfflineDownloadProfile(),
  });

  final List<RegionEntity> regions;
  final String parentSearchQuery;
  final OfflineDownloadProfile profile;

  @override
  ConsumerState<_MassifPacksSection> createState() =>
      _MassifPacksSectionState();
}

class _MassifPacksSectionState extends ConsumerState<_MassifPacksSection> {
  String _massifQuery = '';
  final MassifPackEstimateCache _estimateCache = MassifPackEstimateCache();

  List<Trail> _safeTrails() {
    try {
      return ref.watch(trailLibraryProvider);
    } catch (_) {
      return const <Trail>[];
    }
  }

  Set<String> _safeDownloadedIds() {
    try {
      return ref.watch(downloadedTrailIdsProvider);
    } catch (_) {
      return const <String>{};
    }
  }

  Future<void> _downloadMassif(
    Massif massif,
    List<Trail> trails,
    Set<String> downloadedIds,
  ) async {
    final controller = ref.read(massifPackDownloadsProvider.notifier);
    final current = ref.read(massifPackDownloadsProvider)[massif.id];
    if (current != null && current.isActive) {
      controller.cancelDownload(massif.id);
      return;
    }

    await controller.startDownload(
      massif: massif,
      trails: trails,
      regions: widget.regions,
      downloadedIds: downloadedIds,
      profile: widget.profile,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final safeColor = isDark ? HiikoTokens.darkSafe : HiikoTokens.safe;
    final isRo = Localizations.maybeLocaleOf(context)?.languageCode == 'ro';

    ref.listen<Map<String, MassifDownloadTaskState>>(
      massifPackDownloadsProvider,
      (prev, next) {
        if (!mounted) return;
        for (final entry in next.entries) {
          final prevStatus = prev?[entry.key]?.status;
          final task = entry.value;
          if (task.status == MassifDownloadStatus.failed &&
              prevStatus != MassifDownloadStatus.failed &&
              task.isInsufficientDiskSpace &&
              task.errorMessage != null) {
            ScaffoldMessenger.maybeOf(context)
              ?..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(task.errorMessage!)));
          }
        }
      },
    );
    final activeDownloads = ref.watch(massifPackDownloadsProvider);

    final massifs =
        ref.watch(massifCatalogProvider).value ?? kDefaultRomanianMassifs;
    final effectiveQuery = _normalizeMassifSearch(
      _massifQuery.isNotEmpty ? _massifQuery : widget.parentSearchQuery,
    );
    final filteredMassifs = effectiveQuery.isEmpty
        ? massifs
        : massifs
              .where(
                (m) => _normalizeMassifSearch(m.name).contains(effectiveQuery),
              )
              .toList(growable: false);

    final trails = _safeTrails();
    final downloadedIds = _safeDownloadedIds();

    Widget buildSearchField() => SizedBox(
      height: 36,
      child: TextField(
        key: const ValueKey('massif-pack-search-field'),
        onChanged: (v) => setState(() => _massifQuery = v),
        style: theme.textTheme.bodySmall?.copyWith(
          fontFamily: HiikoTokens.fontFamily,
          color: ink,
        ),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: canvas,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          prefixIcon: Icon(Icons.search, size: 16, color: textSecondary),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 28,
            minHeight: 28,
          ),
          hintText: isRo ? 'Caută masiv…' : 'Filter massif…',
          hintStyle: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            color: textSecondary,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: primary),
          ),
        ),
      ),
    );

    return Container(
      key: const ValueKey('massif-packs-section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final titleRow = Row(
                children: [
                  Icon(Icons.landscape_outlined, size: 18, color: primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isRo ? 'Pachete pe Masive (32)' : 'Massif Packs (32)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              );

              if (constraints.maxWidth < 310) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleRow,
                    const SizedBox(height: 8),
                    buildSearchField(),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: titleRow),
                  const SizedBox(width: 8),
                  SizedBox(width: 156, child: buildSearchField()),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          if (filteredMassifs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                l10n.regions_empty_search_title,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: textSecondary,
                ),
              ),
            )
          else
            SizedBox(
              height: 104,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filteredMassifs.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final massif = filteredMassifs[index];
                  final evaluated = _estimateCache.evaluate(
                    massif: massif,
                    trails: trails,
                    regions: widget.regions,
                    downloadedTrailIds: downloadedIds,
                    profile: widget.profile,
                    catalog: massifs,
                  );
                  final estimate = evaluated.estimate;
                  final isReady = evaluated.isReady;
                  final taskState = activeDownloads[massif.id];
                  final active = taskState?.progress;
                  final isDownloading = taskState?.isActive ?? false;

                  return Container(
                    key: ValueKey('massif-pack-card-${massif.id}'),
                    width: 214,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isReady ? safeColor : border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                massif.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  color: ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (estimate.trailCount > 0) ...[
                              const SizedBox(width: 6),
                              Text(
                                '${estimate.trailCount}',
                                style: HiikoTokens.numbers.copyWith(
                                  fontSize: 12,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (isReady)
                          Row(
                            children: [
                              Icon(
                                Icons.offline_pin,
                                size: 15,
                                color: safeColor,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  l10n.massifPackReadyBadge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontFamily: HiikoTokens.fontFamily,
                                    color: safeColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              key: ValueKey(
                                'massif-pack-download-${massif.id}',
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 36),
                                tapTargetSize: MaterialTapTargetSize.padded,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(color: primary),
                              ),
                              onPressed: () => _downloadMassif(
                                massif,
                                trails,
                                downloadedIds,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (isDownloading)
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        value: active?.fraction,
                                        strokeWidth: 2,
                                        color: primary,
                                      ),
                                    )
                                  else
                                    Icon(
                                      Icons.download_for_offline_outlined,
                                      size: 15,
                                      color: primary,
                                    ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      l10n.massifPackDownloadButton(
                                        estimate.totalEstimatedMb,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: HiikoTokens.numbers.copyWith(
                                        fontSize: 12,
                                        color: primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
