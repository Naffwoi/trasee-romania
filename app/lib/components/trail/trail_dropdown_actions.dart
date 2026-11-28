import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';

/// Opens the trail editor from `TrailDropdown` without passing a cached
/// offline copy that contains local photo paths.
Future<void> openEditTrailFromDropdown(
  BuildContext context,
  WidgetRef ref,
  Trail trail, {
  required bool Function() isMounted,
}) async {
  final l18n = AppLocalizations.of(context)!;

  // Unsynced: no server copy exists to fetch, and `trailProvider('')` would be
  // a meaningless family instance, so the local model is the only one there
  // is. This is a routing decision, not a destructive-action gate.
  if (isUnsyncedState(trail.syncState)) {
    await context.push('/trail/create/edit', extra: trail);
    final localId = trail.localId;
    if (localId != null) {
      ref.invalidate(localTrailProvider(localId));
    }
    return;
  }

  // Fetching the server copy prevents passing downloaded local photo paths back
  // through `photos+` on save and keeps server photo removal working.
  final api = ref.read(apiProvider);
  final Trail fetched;
  try {
    fetched = await fetchServerTrail(api, trail.id);
  } catch (e) {
    debugPrint(
      'trail_dropdown: fetchServerTrail("${trail.id}") failed for edit: $e',
    );
    if (!isMounted()) return;
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.warning,
            icon: FontAwesomeIcons.circleExclamation,
            text: l18n.edit_needs_connection,
          ),
        );
    return;
  }

  if (!context.mounted) return;
  await context.push('/trail/create/edit', extra: fetched);
  ref.invalidate(trailProvider(trail.id));
}
