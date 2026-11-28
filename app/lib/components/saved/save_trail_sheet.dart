import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/saved/create_collection_dialog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/saved/favorite_trails_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/list_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/util/account_gate.dart';

/// Opens the Save trail bottom sheet (Favorite, Collections, Download offline).
Future<void> showSaveTrailSheet(
  BuildContext context,
  WidgetRef ref, {
  required String trailId,
  required String trailName,
  bool preselectDownload = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SaveTrailSheet(
      trailId: trailId,
      trailName: trailName,
      preselectDownload: preselectDownload,
    ),
  );
}

class SaveTrailSheet extends ConsumerStatefulWidget {
  const SaveTrailSheet({
    super.key,
    required this.trailId,
    required this.trailName,
    this.preselectDownload = false,
  });

  final String trailId;
  final String trailName;
  final bool preselectDownload;

  @override
  ConsumerState<SaveTrailSheet> createState() => _SaveTrailSheetState();
}

class _SaveTrailSheetState extends ConsumerState<SaveTrailSheet> {
  final Set<String> _busyListIds = {};
  final Map<String, bool> _membershipOverrides = {};
  bool _likeBusy = false;
  bool? _likedOverride;
  bool _creatingCollection = false;
  String? _errorMessage;

  void _reportMutationError(String message) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.circleExclamation,
            text: message,
          ),
        );
    setState(() => _errorMessage = message);
  }

  Future<void> _toggleFavorite(String actorId, bool currentlyLiked) async {
    if (_likeBusy) return;
    final errorText = AppLocalizations.of(context)!.something_went_wrong;
    setState(() {
      _errorMessage = null;
      _likeBusy = true;
      _likedOverride = !currentlyLiked;
    });
    try {
      final notifier = ref.read(trailProvider(widget.trailId).notifier);
      if (currentlyLiked) {
        await notifier.unlike(actorId);
      } else {
        await notifier.like(actorId);
      }
      ref.invalidate(favoriteTrailsProvider);
    } catch (_) {
      if (mounted) {
        setState(() => _likedOverride = currentlyLiked);
        _reportMutationError(errorText);
      }
    } finally {
      if (mounted) {
        setState(() => _likeBusy = false);
      }
    }
  }

  Future<void> _toggleCollection(HiikoList list, bool shouldInclude) async {
    if (_busyListIds.contains(list.id)) return;
    final errorText = AppLocalizations.of(context)!.something_went_wrong;
    final previous =
        _membershipOverrides[list.id] ?? list.trails.contains(widget.trailId);

    setState(() {
      _errorMessage = null;
      _busyListIds.add(list.id);
      _membershipOverrides[list.id] = shouldInclude;
    });

    try {
      final listApi = ref.read(listApiProvider);
      if (shouldInclude) {
        await listApi.addTrail(list.id, widget.trailId);
      } else {
        await listApi.removeTrail(list.id, widget.trailId);
      }
      ref.invalidate(ownedListsProvider);
      ref.invalidate(myCollectionsProvider);
      ref.invalidate(listProvider(list.id));
    } catch (_) {
      if (mounted) {
        setState(() => _membershipOverrides[list.id] = previous);
        _reportMutationError(errorText);
      }
    } finally {
      if (mounted) {
        setState(() => _busyListIds.remove(list.id));
      }
    }
  }

  Future<void> _createCollectionAndAdd(String actorId) async {
    if (_creatingCollection) return;
    final input = await showCreateCollectionDialog(context);
    if (input == null || !mounted) return;
    final errorText = AppLocalizations.of(context)!.something_went_wrong;

    setState(() {
      _errorMessage = null;
      _creatingCollection = true;
    });
    try {
      await ref
          .read(listApiProvider)
          .create(
            name: input.name,
            author: actorId,
            public: input.public,
            trails: [widget.trailId],
          );
      ref.invalidate(ownedListsProvider);
      ref.invalidate(myCollectionsProvider);
    } catch (_) {
      if (mounted) {
        _reportMutationError(errorText);
      }
    } finally {
      if (mounted) {
        setState(() => _creatingCollection = false);
      }
    }
  }

  Future<void> _triggerDownload() async {
    final isOnline = ref.read(onlineStatusProvider);
    final downloadedIds = ref.read(downloadedTrailIdsProvider);
    final downloadingIds = ref.read(downloadingTrailIdsProvider);
    if (!isOnline ||
        downloadedIds.contains(widget.trailId) ||
        downloadingIds.contains(widget.trailId)) {
      return;
    }

    try {
      final loaded = ref.read(trailProvider(widget.trailId)).value;
      final trail =
          loaded ?? await ref.read(trailProvider(widget.trailId).future);
      if (!mounted || trail == null) return;
      // Capture before awaiting: the sheet may be closed when this finishes.
      final toasts = ref.read(toastProvider.notifier);
      final savedText = AppLocalizations.of(context)!.community_saved_toast;
      await ref.read(downloadingTrailIdsProvider.notifier).download(trail);
      if (widget.preselectDownload) {
        toasts.add(
          ToastMessage(
            type: ToastType.success,
            icon: FontAwesomeIcons.circleCheck,
            text: savedText,
          ),
        );
      }
    } catch (_) {
      // Download errors are surfaced via DownloadingTrailIds toast/notification.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final user = ref.watch(authProvider).value;
    final isOnline = ref.watch(onlineStatusProvider);
    final downloadedIds = ref.watch(downloadedTrailIdsProvider);
    final downloadingIds = ref.watch(downloadingTrailIdsProvider);
    final trailAsync = ref.watch(trailProvider(widget.trailId));
    final ownedListsAsync = user != null ? ref.watch(ownedListsProvider) : null;

    final isDownloaded = downloadedIds.contains(widget.trailId);
    final isDownloading = downloadingIds.contains(widget.trailId);
    final serverLiked =
        user != null &&
        (trailAsync.value?.expand?.trailLikeViaTrail?.any(
              (l) => l.actor == user.actorId,
            ) ??
            false);
    final isLiked = _likedOverride ?? serverLiked;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.save_sheet_title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (widget.trailName.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                widget.trailName,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (!isOnline) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.cloud_off,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.offline_title,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 8),
              Row(
                key: const ValueKey('save-sheet-error'),
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            if (user != null) ...[
              ListTile(
                key: const ValueKey('save-sheet-favorite-row'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                enabled: isOnline && !_likeBusy,
                leading: Icon(
                  isLiked ? Icons.favorite : Icons.favorite_border,
                  color: isLiked && isOnline ? theme.colorScheme.error : null,
                ),
                title: Text(l10n.saved_favorites),
                subtitle: !isOnline ? Text(l10n.offline_title) : null,
                onTap: isOnline && !_likeBusy
                    ? () => _toggleFavorite(user.actorId, isLiked)
                    : null,
              ),
              const Divider(height: 1),
              if (ownedListsAsync != null)
                ownedListsAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (lists) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final list in lists)
                        CheckboxListTile(
                          key: ValueKey('save-sheet-collection-${list.id}'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          value:
                              _membershipOverrides[list.id] ??
                              list.trails.contains(widget.trailId),
                          title: Text(list.name),
                          subtitle: !isOnline ? Text(l10n.offline_title) : null,
                          onChanged:
                              (!isOnline || _busyListIds.contains(list.id))
                              ? null
                              : (checked) =>
                                    _toggleCollection(list, checked ?? false),
                        ),
                    ],
                  ),
                ),
              ListTile(
                key: const ValueKey('save-sheet-new-collection'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                enabled: isOnline && !_creatingCollection,
                leading: _creatingCollection
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add),
                title: Text(l10n.collection_new),
                subtitle: !isOnline ? Text(l10n.offline_title) : null,
                onTap: isOnline && !_creatingCollection
                    ? () => _createCollectionAndAdd(user.actorId)
                    : null,
              ),
            ] else ...[
              ListTile(
                key: const ValueKey('save-sheet-guest-signin-row'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const Icon(Icons.bookmarks_outlined),
                title: Text(l10n.account_needed_collections),
                trailing: TextButton(
                  onPressed: () {
                    ref.read(accountGateProvider)(
                      context,
                      ref,
                      AccountReason.collections,
                    );
                  },
                  child: Text(l10n.welcome_sign_in),
                ),
              ),
            ],
            const Divider(height: 1),
            const SizedBox(height: 4),
            ListTile(
              key: const ValueKey('save-sheet-download-row'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: widget.preselectDownload
                    ? BorderSide(color: theme.colorScheme.primary)
                    : BorderSide.none,
              ),
              tileColor: widget.preselectDownload
                  ? theme.colorScheme.primaryContainer
                  : null,
              leading: isDownloading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      isDownloaded ? Icons.download_done : Icons.download,
                    ),
              title: Text(l10n.save_sheet_download),
              enabled: isOnline && !isDownloaded && !isDownloading,
              onTap: (isOnline && !isDownloaded && !isDownloading)
                  ? _triggerDownload
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
