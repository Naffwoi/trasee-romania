import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/trail/trail_card.dart';
import 'package:hiiko/components/trail/trail_quick_filter_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/trail/filter.dart';
import 'package:hiiko/util/trail/route_location.dart';

/// Which slice of the on-device library [LibraryTrailList] displays.
enum LibrarySegment {
  /// Legacy full library view used by [LibraryScreen].
  all,

  /// Synced trails authored by other users that were downloaded to this device.
  downloaded,

  /// Trails authored by the signed-in user plus any local unsynced recordings
  /// (and guest hikes).
  mine,
}

/// Returns `true` when [trail] belongs in "Ale mele" rather than "Descărcate".
///
/// - Signed-out guests: only device-local captures (unsynced rows) are theirs;
///   a synced row a guest holds was downloaded and belongs in "Descărcate".
/// - Any unsynced local capture (`draft`/`pending`/`uploading`/`failed`, empty
///   server id, or `local-` sentinel id) belongs in "Ale mele".
/// - Any trail authored by the signed-in [actorId] belongs in "Ale mele".
/// - Synced trails authored by someone else belong in "Descărcate".
bool isMineLibraryTrail(Trail trail, {required String? actorId}) {
  final isGuest = actorId == null || actorId.isEmpty;
  if (isUnsyncedState(trail.syncState) ||
      trail.id.isEmpty ||
      isLocalId(trail.id)) {
    return true;
  }
  if (isGuest) return false;
  return trail.summaryAuthorActorId == actorId || trail.author == actorId;
}

/// Filters [library] according to [segment] and the current user's [actorId].
List<Trail> selectLibrarySegmentTrails(
  List<Trail> library, {
  required LibrarySegment segment,
  required String? actorId,
}) {
  return switch (segment) {
    LibrarySegment.all => library,
    LibrarySegment.downloaded =>
      library.where((t) => !isMineLibraryTrail(t, actorId: actorId)).toList(),
    LibrarySegment.mine =>
      library.where((t) => isMineLibraryTrail(t, actorId: actorId)).toList(),
  };
}

class LibraryTrailList extends ConsumerStatefulWidget {
  const LibraryTrailList({
    super.key,
    required this.segment,
    this.onTrailLongPress,
  });

  final LibrarySegment segment;

  /// Optional override for long-pressing a trail card (used by [LibraryScreen]).
  final void Function(Trail trail, GoRouter router)? onTrailLongPress;

  @override
  ConsumerState<LibraryTrailList> createState() => _LibraryTrailListState();
}

class _LibraryTrailListState extends ConsumerState<LibraryTrailList> {
  final _searchController = TextEditingController();
  String _query = '';
  bool _uploadingGuestTrails = false;

  Timer? _searchDebounce;

  void _onQueryChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = value);
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<Trail> _filtered(
    List<Trail> trails,
    TrailFilter? filter,
    Set<String> downloadedIds,
  ) {
    final q = _query.trim().toLowerCase();
    List<Trail> result = q.isEmpty
        ? trails
        : trails.where((t) {
            return t.name.toLowerCase().contains(q) ||
                t.description.toLowerCase().contains(q);
          }).toList();

    if (filter != null) {
      result = applyTrailFilter(result, filter, downloadedIds: downloadedIds);
    }

    return result;
  }

  Future<void> _uploadGuestTrails() async {
    if (_uploadingGuestTrails) return;
    setState(() => _uploadingGuestTrails = true);
    try {
      await uploadAllGuestTrailsForCurrentUser(ref);
    } finally {
      if (mounted) {
        setState(() => _uploadingGuestTrails = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textMuted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final tonalBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;

    final allLibrary = ref.watch(trailLibraryProvider);
    final actorId = ref.watch(authProvider.select((a) => a.value?.actorId));
    final trailLibrary = selectLibrarySegmentTrails(
      allLibrary,
      segment: widget.segment,
      actorId: actorId,
    );

    // "Ture fără cont" + upload button ONLY in Ale mele (and legacy LibraryScreen).
    final showGuestSection =
        widget.segment == LibrarySegment.mine ||
        widget.segment == LibrarySegment.all;
    final guestTrails = showGuestSection
        ? ref.watch(signedInGuestTrailsProvider)
        : const <Trail>[];
    final foreignGuestIds = showGuestSection
        ? ref.watch(foreignGuestLocalIdsProvider)
        : const <String>{};
    final hasUploadableGuest = guestTrails.any(
      (t) => t.localId == null || !foreignGuestIds.contains(t.localId),
    );

    final router = ref.watch(routerProvider);
    final filterAsync = ref.watch(trailFilterProvider('library'));
    final downloadedIds = ref.watch(downloadedTrailIdsProvider);
    final visible = _filtered(trailLibrary, filterAsync.value, downloadedIds);
    final l10n = AppLocalizations.of(context)!;

    // Guest trails ("Ture fără cont") intentionally bypass library search and
    // filter predicates so signed-in users never lose sight of unuploaded
    // guest hikes behind an active filter.
    final hasAnyVisible = visible.isNotEmpty || guestTrails.isNotEmpty;
    final hasAnyStored = trailLibrary.isNotEmpty || guestTrails.isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
          child: TextField(
            controller: _searchController,
            onChanged: _onQueryChanged,
            cursorColor: primary,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              color: ink,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: surface,
              hintText: l10n.search_library,
              hintStyle: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                color: textMuted,
              ),
              prefixIcon: Icon(Icons.search, color: textMuted),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: l10n.clear_all,
                      icon: Icon(Icons.clear, color: textMuted),
                      onPressed: () {
                        _searchDebounce?.cancel();
                        _searchController.clear();
                        setState(() => _query = '');
                      },
                    )
                  : null,
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: border),
                borderRadius: BorderRadius.circular(56),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(56),
                borderSide: BorderSide(color: primary, width: 1.5),
              ),
              isDense: true,
            ),
          ),
        ),
        const TrailQuickFilterBar(
          filterId: 'library',
          showOfflineChip: false,
        ),
        Expanded(
          child: !hasAnyVisible
              ? !hasAnyStored
                    ? _emptyStateForSegment(l10n)
                    : LibraryEmptyState.artwork(
                        asset: 'search',
                        title: l10n.no_trails_found,
                        body: l10n.library_empty_search_body,
                      )
              : CustomScrollView(
                  slivers: [
                    if (guestTrails.isNotEmpty) ...[
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          16.0,
                          8.0,
                          16.0,
                          4.0,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  l10n.guest_trails_section_title,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: ink,
                                  ),
                                ),
                              ),
                              if (hasUploadableGuest)
                                FilledButton.tonal(
                                  key: const ValueKey(
                                    'library-upload-guest-trails-btn',
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: tonalBg,
                                    foregroundColor: primary,
                                    minimumSize: const Size(48, 48),
                                    textStyle: const TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onPressed: _uploadingGuestTrails
                                      ? null
                                      : _uploadGuestTrails,
                                  child: Text(l10n.guest_upload_yes),
                                ),
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        sliver: SliverList.builder(
                          itemCount: guestTrails.length,
                          itemBuilder: (context, index) {
                            final trail = guestTrails[index];
                            final location = trailDetailLocation(trail);
                            return TrailCard(
                              key: ValueKey(
                                'guest-${trail.localId ?? trail.id}',
                              ),
                              trail: trail,
                              onTrailSelect: location == null
                                  ? null
                                  : () => router.push(location),
                            );
                          },
                        ),
                      ),
                      if (visible.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 16.0),
                          sliver: SliverToBoxAdapter(
                            child: Divider(height: 24, color: border),
                          ),
                        ),
                    ],
                    if (visible.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16.0),
                        sliver: SliverList.builder(
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final trail = visible[index];
                            final location = trailDetailLocation(trail);
                            return TrailCard(
                              key: ValueKey(trail.localId ?? trail.id),
                              trail: trail,
                              onTrailSelect: location == null
                                  ? null
                                  : () => router.push(location),
                              onLongPress: () {
                                final custom = widget.onTrailLongPress;
                                if (custom != null) {
                                  custom(trail, router);
                                } else {
                                  _showContextMenu(context, trail, router);
                                }
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _emptyStateForSegment(AppLocalizations l10n) {
    return switch (widget.segment) {
      LibrarySegment.downloaded => LibraryEmptyState.icon(
        icon: FontAwesomeIcons.cloudArrowDown,
        title: l10n.saved_downloaded,
        body: l10n.saved_empty_downloaded,
      ),
      LibrarySegment.mine => LibraryEmptyState.icon(
        icon: FontAwesomeIcons.personHiking,
        title: l10n.saved_mine,
        body: l10n.saved_empty_mine,
      ),
      LibrarySegment.all => LibraryEmptyState.icon(
        icon: FontAwesomeIcons.cloudArrowDown,
        title: l10n.library_empty_title,
        body: l10n.library_empty_body,
      ),
    };
  }

  void _showContextMenu(BuildContext context, Trail trail, GoRouter router) {
    final l10n = AppLocalizations.of(context)!;
    final location = trailDetailLocation(trail);
    final isOwnLiveCapture = ref.read(ownLiveCaptureProvider(trail.localId));

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const FaIcon(
                FontAwesomeIcons.arrowUpRightFromSquare,
                size: 18,
              ),
              title: Text(l10n.open),
              enabled: location != null,
              onTap: location == null
                  ? null
                  : () {
                      Navigator.of(ctx).pop();
                      router.push(location);
                    },
            ),
            if (!isOwnLiveCapture)
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.circleMinus, size: 18),
                title: Text(l10n.remove),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _confirmRemoveDownload(context, trail);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemoveDownload(BuildContext context, Trail trail) async {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor = isDark ? HiikoTokens.darkSos : HiikoTokens.sos;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trail.name),
        content: Text(l10n.remove_download_confirm_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.remove, style: TextStyle(color: dangerColor)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    await ref.read(trailLibraryProvider.notifier).deleteTrail(trail.id);
  }
}

/// Placeholder shown where the trail list would be.
class LibraryEmptyState extends StatelessWidget {
  final String? asset;
  final FaIconData? icon;
  final String title;
  final String body;

  const LibraryEmptyState.artwork({
    super.key,
    required String this.asset,
    required this.title,
    required this.body,
  }) : icon = null;

  const LibraryEmptyState.icon({
    super.key,
    required FaIconData this.icon,
    required this.title,
    required this.body,
  }) : asset = null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final iconBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(
              0,
              constraints.maxHeight - MediaQuery.paddingOf(context).bottom,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (asset != null)
                  SvgPicture.asset(
                    "assets/svgs/empty_state_${asset}_${theme.brightness.name}.svg",
                    semanticsLabel: title,
                    height: 120,
                  )
                else
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: iconBg,
                    ),
                    alignment: Alignment.center,
                    child: FaIcon(icon, size: 36, color: primary),
                  ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium!.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium!.copyWith(
                    fontFamily: HiikoTokens.fontFamily,
                    color: textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
