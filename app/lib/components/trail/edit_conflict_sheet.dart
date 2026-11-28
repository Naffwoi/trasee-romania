import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

/// Presents [EditConflictSheet] as a modal bottom sheet for a conflicted
/// offline trail edit (`409 conflict`, D5).
Future<void> showEditConflictSheet(
  BuildContext context, {
  required LiveOutboxItem item,
  required Future<void> Function() onKeepMine,
  required Future<void> Function() onTakeServer,
  bool whileOnline = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return EditConflictSheet(
        item: item,
        whileOnline: whileOnline,
        onKeepMine: () async {
          await onKeepMine();
          if (sheetContext.mounted) {
            Navigator.of(sheetContext).pop();
          }
        },
        onTakeServer: () async {
          await onTakeServer();
          if (sheetContext.mounted) {
            Navigator.of(sheetContext).pop();
          }
        },
      );
    },
  );
}

/// Resolution sheet for a `409 conflict` encountered while replaying an
/// offline trail edit.
class EditConflictSheet extends StatefulWidget {
  const EditConflictSheet({
    super.key,
    required this.item,
    required this.onKeepMine,
    required this.onTakeServer,
    this.whileOnline = false,
  });

  /// `true` when the conflict came from an online save rather than from
  /// replaying an offline edit (only changes the explanatory text).
  final bool whileOnline;

  final LiveOutboxItem item;
  final Future<void> Function() onKeepMine;
  final Future<void> Function() onTakeServer;

  @override
  State<EditConflictSheet> createState() => _EditConflictSheetState();
}

class _EditConflictSheetState extends State<EditConflictSheet> {
  bool _busy = false;

  String? _trailDisplayName() {
    final fields = widget.item.payload['fields'];
    if (fields is Map) {
      final localName = fields['name']?.toString().trim();
      if (localName != null && localName.isNotEmpty) return localName;
    }
    final serverName = widget.item.serverRecord?['name']?.toString().trim();
    if (serverName != null && serverName.isNotEmpty) return serverName;
    return null;
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final trailName = _trailDisplayName();

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                FaIcon(
                  FontAwesomeIcons.codeCompare,
                  size: 20,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    l10n.edit_conflict_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (trailName != null) ...[
              const SizedBox(height: 8),
              Text(
                trailName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              widget.whileOnline
                  ? l10n.edit_conflict_body_online
                  : l10n.edit_conflict_body,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : () => _runAction(widget.onKeepMine),
              child: Text(l10n.edit_conflict_keep_mine),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _busy ? null : () => _runAction(widget.onTakeServer),
              child: Text(l10n.edit_conflict_take_server),
            ),
          ],
        ),
      ),
    );
  }
}
