import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/actions/open_external_directions.dart';
import 'package:hiiko/components/trail/trail_dropdown_actions.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_share.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/profile/profile_trails_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_deletion_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_save_provider.dart';
import 'package:hiiko/provider/trail/trail_search_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/trail/route_location.dart';

enum TrailAction {
  open,
  directions,
  group,
  download,
  update,
  removeDownload,
  edit,
  delete,
}

class TrailDropdown extends ConsumerStatefulWidget {
  final Trail trail;
  final bool availableOffline;
  final VoidCallback? onGroupTap;

  const TrailDropdown({
    super.key,
    required this.trail,
    this.availableOffline = false,
    this.onGroupTap,
  });

  @override
  ConsumerState<TrailDropdown> createState() => _TrailDropdownState();
}

class _TrailDropdownState extends ConsumerState<TrailDropdown> {
  @override
  Widget build(BuildContext context) {
    final trail = widget.trail;
    final l18n = AppLocalizations.of(context)!;

    // Destructive-action AVAILABILITY derives from
    // library membership (`widget.availableOffline`) and authorship, never
    // from a cached-provenance flag on the model -- that flag drifts with
    // network conditions (see `_allowDelete`). Destructive-action SCOPING,
    // one layer down, derives from the identity the action actually
    // destroys: for local capture state that is `owner`/account, resolved
    // by `ownLiveCaptureProvider` against the ROW, never by `syncState` read
    // off the shared cache row (`TrailNotifier._readCached` is scoped only
    // by `savedByUserIds`, so this model can carry another account's
    // `localId` and `syncState`).
    //
    // Unsynced-ness and downloaded-ness are NOT mutually exclusive. A row
    // can be both a live capture and a library member indefinitely: the
    // drain parks a repeatedly-failing upload in `failed` state with no
    // scheduled retry, so the overlap window is unbounded, not a brief
    // race.
    //
    // The watch below is unconditional: `ownLiveCaptureProvider` accepts a
    // null/absent local id and returns `false` for it, so every build reads
    // it, not just unsynced ones.
    final isOwnLiveCapture = ref.watch(ownLiveCaptureProvider(trail.localId));

    // The download family (Download / Update / Remove
    // download) is shown to any library member EXCEPT the account whose own
    // live capture this row is -- for your own not-yet-uploaded capture
    // there is nothing meaningful to download or un-download, and unlike
    // Edit, waiting for connectivity never makes it available. This is what
    // avoids hiding the safe action (Remove download) from a legitimate
    // library member in the overlap state while still offering the
    // destructive one (Delete).
    //
    // `trailHasServerId(trail.id)` preserves the original, still-valid
    // reason for hiding the family: offering it for a row with a blank id
    // (a local-sentinel id is blanked) would fetch from the server with an
    // empty trail id. Without this term, a null `currentAccountId` making
    // `isOwnLiveCapture` resolve to `false` could surface a Download item
    // pointing at nothing, and the `PopupMenuDivider` would otherwise render
    // with no items behind it.
    //
    // The term guards the WHOLE family, not just the not-offline
    // branch. `Update` (the `availableOffline` branch below) calls the same
    // `downloadingTrailIdsProvider.notifier.download(trail)` the Download
    // item does, so an empty `trail.id` reaching it is the same "fetch with
    // an empty trail id" this term exists to prevent. Today no library
    // member can have a blank id -- the overlap only begins after
    // `writeServerTrailId` has run -- but that premise lives in
    // another file and nothing asserted it, so the guard was asymmetric
    // with its own stated rationale.
    //
    // Accepted consequence (not worked around): a hiker who downloaded
    // their OWN trail while its upload was still in flight does not see
    // *Remove download* for it, because `isOwnLiveCapture` is true for them.
    // That follows directly from account scoping and costs nothing -- the
    // store keeps that row on removal anyway, and the trail remains in
    // their own-trails list.
    final showDownloadFamily = !isOwnLiveCapture && trailHasServerId(trail.id);

    final isDownloading = ref
        .watch(downloadingTrailIdsProvider)
        .contains(trail.id);
    // This is the single re-entry guard shared by all three download-
    // family actions (Download / Update / Remove download) -- which of the
    // three renders is decided by `widget.availableOffline` below, not by
    // this flag.
    final downloadEnabled = !isDownloading;
    // Delete is refused (not hidden -- the hiker should see it exists
    // and understand why it's momentarily unavailable) while this trail's
    // local id is in the drain provider's in-flight set.
    final isDraining =
        trail.localId != null &&
        ref.watch(trailSyncProvider).contains(trail.localId);
    // A local-sentinel id is blanked, so '/trail/${trail.id}/map' is
    // '/trail//map' for a not-yet-uploaded trail -- go_router
    // canonicalizes that to '/trail/map', which matches no route.
    final String? mapLocation = trailMapLocation(trail);
    return PopupMenuButton<TrailAction>(
      offset: const Offset(0, 48),
      borderRadius: const BorderRadius.all(Radius.circular(56)),
      icon: FaIcon(
        FontAwesomeIcons.ellipsisVertical,
        color: Theme.of(context).colorScheme.onSurface,
        size: 18,
      ),
      style: IconButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.surface,
      ),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<TrailAction>>[
        PopupMenuItem<TrailAction>(
          value: TrailAction.open,
          onTap: mapLocation == null ? null : () => context.push(mapLocation),
          enabled: mapLocation != null,
          child: ListTile(
            leading: FaIcon(
              FontAwesomeIcons.map,
              size: 18,
              color: mapLocation == null ? Colors.grey : null,
            ),
            title: Text(
              l18n.show_on_map,
              style: mapLocation == null
                  ? const TextStyle(color: Colors.grey)
                  : null,
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem<TrailAction>(
          value: TrailAction.directions,
          onTap: trail.lat != null && trail.lon != null
              ? () => _openDirections(trail.lat!, trail.lon!)
              : null,
          child: ListTile(
            leading: FaIcon(
              FontAwesomeIcons.car,
              size: 18,
              color: trail.lat == null ? Colors.grey : null,
            ),
            title: Text(
              l18n.directions,
              style: trail.lat == null
                  ? const TextStyle(color: Colors.grey)
                  : null,
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (widget.onGroupTap != null)
          PopupMenuItem<TrailAction>(
            key: const ValueKey('trail-dropdown-group-item'),
            value: TrailAction.group,
            onTap: widget.onGroupTap,
            child: ListTile(
              leading: const Icon(Icons.group_outlined, size: 20),
              title: Text(l18n.trail_menu_group),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (_canEditTrail(ref, isOwnLiveCapture: isOwnLiveCapture)) ...[
          const PopupMenuDivider(),
          PopupMenuItem<TrailAction>(
            value: TrailAction.edit,
            onTap: () => openEditTrailFromDropdown(
              context,
              ref,
              trail,
              isMounted: () => mounted,
            ),
            child: ListTile(
              leading: const FaIcon(FontAwesomeIcons.pen, size: 18),
              title: Text(l18n.edit),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
        // Hidden entirely (not disabled) when
        // `showDownloadFamily` is false -- see the comment above where it is
        // computed. This file has no tooltip-on-disabled convention, so a
        // disabled item with no explanation reads as broken.
        if (showDownloadFamily) ...[
          const PopupMenuDivider(),
          if (widget.availableOffline) ...[
            // The old single inert "Available offline" item becomes
            // two flat items -- flat `PopupMenuItem` + `ListTile`, no
            // sub-sheet; this app has no menu-item-opens-a-sub-sheet pattern
            // anywhere and a sheet would bury both actions two taps deep.
            PopupMenuItem<TrailAction>(
              value: TrailAction.update,
              onTap: downloadEnabled
                  ? () => ref
                        .read(downloadingTrailIdsProvider.notifier)
                        .download(trail)
                  : null,
              enabled: downloadEnabled,
              child: ListTile(
                leading: isDownloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const FaIcon(FontAwesomeIcons.arrowsRotate, size: 18),
                // Reuses the already-translated `regions_update_action`
                // key ("Update") rather than minting a trail-scoped
                // duplicate -- it is translated in all 14 locales, including
                // a real German "Aktualisieren". Do not "fix" this into a
                // new key.
                title: Text(l18n.regions_update_action),
                // The status the old inert item carried survives here,
                // now translated -- it was previously a hardcoded English
                // literal.
                subtitle: Text(
                  l18n.available_offline,
                  style: const TextStyle(color: Colors.green),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
            PopupMenuItem<TrailAction>(
              value: TrailAction.removeDownload,
              onTap: downloadEnabled
                  ? () => _confirmRemoveDownload(context, trail)
                  : null,
              enabled: downloadEnabled,
              child: ListTile(
                // Not red -- a removal is not a deletion; the red lives on
                // the confirm dialog's own confirm action.
                leading: FaIcon(
                  FontAwesomeIcons.circleMinus,
                  size: 18,
                  color: downloadEnabled ? null : Colors.grey,
                ),
                title: Text(
                  l18n.remove,
                  style: downloadEnabled
                      ? null
                      : const TextStyle(color: Colors.grey),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ] else ...[
            PopupMenuItem<TrailAction>(
              value: TrailAction.download,
              onTap: downloadEnabled
                  ? () => ref
                        .read(downloadingTrailIdsProvider.notifier)
                        .download(trail)
                  : null,
              enabled: downloadEnabled,
              child: ListTile(
                leading: isDownloading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const FaIcon(FontAwesomeIcons.download, size: 18),
                title: Text(l18n.download),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ],
        ],
        if (_allowDelete(ref, isOwnLiveCapture: isOwnLiveCapture)) ...[
          const PopupMenuDivider(),
          PopupMenuItem<TrailAction>(
            value: TrailAction.delete,
            onTap: isDraining ? null : () => _confirmDelete(context, trail),
            enabled: !isDraining,
            child: ListTile(
              leading: FaIcon(
                FontAwesomeIcons.trash,
                color: isDraining ? Colors.grey : Colors.red,
                size: 18,
              ),
              title: Text(
                l18n.delete,
                style: TextStyle(color: isDraining ? Colors.grey : Colors.red),
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ],
    );
  }

  bool _canEditTrail(WidgetRef ref, {required bool isOwnLiveCapture}) {
    final trail = widget.trail;
    if (isOwnLiveCapture && isUnsyncedState(trail.syncState)) {
      return true;
    }

    final user = ref.watch(authProvider).value;
    if (user == null) return false;

    return trail.author == user.actorId ||
        (trail.expand?.trailShareViaTrail?.any(
              (s) =>
                  s.permission == TrailPermission.edit &&
                  s.actor == user.actorId,
            ) ??
            false);
  }

  /// The escape hatch is gated on THIS account owning the
  /// local row, resolved through `ownLiveCaptureProvider` -> `build()`'s
  /// `isOwnLiveCapture` -> an owner-scoped ObjectBox query
  /// (`isOwnLiveCapture` in `local_trail_store.dart`) that consults the
  /// row's own `owner` and `syncState` and never calls `toModel()`.
  ///
  /// Without that gate, `TrailNotifier._readCached` -- scoped only by
  /// `savedByUserIds` -- could hand account B a model carrying account A's
  /// `localId` and `failed` `syncState`, and a bare `isUnsyncedState` branch
  /// would arm Delete for them with no authorship check at all.
  bool _allowDelete(WidgetRef ref, {required bool isOwnLiveCapture}) {
    // Load-bearing escape hatch, checked first: an unsynced capture is the
    // only copy on earth, and its `author` can be the `Trail.author`
    // placeholder rather than a real actor id, so an authorship-only gate
    // would silently strip the hiker's ability to delete their own
    // recording. The hatch is kept, but scoped to THIS account's own row
    // via `isOwnLiveCapture` -- it can never fire for a row this account
    // merely downloaded.
    if (isOwnLiveCapture) {
      return true;
    }

    final user = ref.watch(authProvider).value;
    if (user == null) return false;

    // Independent of `widget.availableOffline` -- a trail the hiker
    // authored AND downloaded now shows both Remove download and Delete
    // trail. Someone else's downloaded trail shows Remove download only,
    // which is correct: it was never theirs to delete.
    return widget.trail.author == user.actorId;
  }

  /// Mirrors `settings_offline_regions_screen.dart`'s `_onDeleteRegion`
  /// -- the awaited `showDialog<bool>` + `if (confirmed != true) return;`
  /// form, not this file's own fire-and-forget `_confirmDelete`.
  Future<void> _confirmRemoveDownload(BuildContext context, Trail trail) async {
    final l18n = AppLocalizations.of(context)!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(trail.name),
        content: Text(l18n.remove_download_confirm_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l18n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l18n.remove, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    await ref.read(trailLibraryProvider.notifier).deleteTrail(trail.id);
  }

  void _confirmDelete(BuildContext context, Trail trail) {
    final l18n = AppLocalizations.of(context)!;

    // `delete_trail_confirm` is the server-delete confirm only; an unsynced
    // trail has only a device copy (decide on `trail.id`, not `syncState`).
    final confirmCopy = trailHasServerId(trail.id)
        ? l18n.delete_trail_confirm
        : l18n.delete_unsynced_trail_confirm;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(confirmCopy),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l18n.cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _deleteTrail(context, trail);
            },
            child: Text(l18n.delete, style: const TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteTrail(BuildContext context, Trail trail) async {
    if (isUnsyncedState(trail.syncState)) {
      final localId = trail.localId;

      if (localId == null) {
        if (trailHasServerId(trail.id)) {
          return _deleteOnServer(context, trail);
        }
        if (!mounted) return;
        final l18n = AppLocalizations.of(context)!;
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.error,
                icon: FontAwesomeIcons.xmark,
                text: l18n.error_deleting_trail,
              ),
            );
        return;
      }

      final l18n = AppLocalizations.of(context)!;
      final result = await ref
          .read(trailSyncProvider.notifier)
          .deleteUnsynced(localId);
      if (!mounted) return;

      switch (result) {
        case UnsyncedDeleteResult.deleted:
          ref.read(trailDeletionsProvider.notifier).announce(trail.id);
          if (context.mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
          return;
        case UnsyncedDeleteResult.blockedInFlight:
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.warning,
                  icon: FontAwesomeIcons.circleExclamation,
                  text: l18n.delete_blocked_while_uploading,
                ),
              );
          return;
        case UnsyncedDeleteResult.needsConnection:
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.warning,
                  icon: FontAwesomeIcons.circleExclamation,
                  text: l18n.delete_needs_connection,
                ),
              );
          return;
        case UnsyncedDeleteResult.failed:
          {
            final retiredId = ref
                .read(trailSyncProvider.notifier)
                .serverIdForRetired(localId);
            if (retiredId != null && context.mounted) {
              await _deleteOnServer(context, trail.copyWith(id: retiredId));
              return;
            }
            ref
                .read(toastProvider.notifier)
                .add(
                  ToastMessage(
                    type: ToastType.error,
                    icon: FontAwesomeIcons.xmark,
                    text: l18n.error_deleting_trail,
                  ),
                );
            return;
          }
      }
    }

    if (!context.mounted) return;
    await _deleteOnServer(context, trail);
  }

  /// The real `DELETE /trail/{id}` path, extracted so the unsynced branch's
  /// null-`localId` fall-through can route here directly instead of
  /// falling through the rest of `_deleteTrail`.
  Future<void> _deleteOnServer(BuildContext context, Trail trail) async {
    final l18n = AppLocalizations.of(context)!;
    final router = GoRouter.of(context);

    try {
      await ref.read(trailSaveProvider.notifier).deleteTrail(trail);
      ref.invalidate(trailLibraryProvider);
      ref.invalidate(trailSearchProvider);
      ref.read(trailDeletionsProvider.notifier).announce(trail.id);
      final handle = ref.read(authProvider).value?.preferredUsername;
      if (handle != null) {
        ref.invalidate(profileTrailsProvider('@$handle'));
      }
      if (router.canPop()) router.pop();
    } catch (e) {
      debugPrint('trail_dropdown: _deleteOnServer("${trail.id}") failed: $e');
      if (!mounted) return;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.xmark,
              text: l18n.error_deleting_trail,
            ),
          );
    }
  }

  Future<void> _openDirections(double lat, double lon) =>
      openExternalDirections(context, lat, lon);
}
