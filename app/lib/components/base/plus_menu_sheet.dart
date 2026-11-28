import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/actions/new_hike_actions.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

enum PlusMenuAction { record, draw, group, importFile }

Future<void> showPlusMenuSheet(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onSheetClosed,
}) async {
  final theme = Theme.of(context);
  final sheetBg = theme.brightness == Brightness.dark
      ? theme.colorScheme.surface
      : Colors.white;

  final action = await showModalBottomSheet<PlusMenuAction>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isDismissible: true,
    enableDrag: true,
    isScrollControlled: true,
    barrierColor: HiikoTokens.ink.withValues(alpha: 0.45),
    backgroundColor: sheetBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (sheetContext) {
      final l10n = AppLocalizations.of(sheetContext)!;
      final sheetTheme = Theme.of(sheetContext);

      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          MediaQuery.paddingOf(sheetContext).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: sheetTheme.colorScheme.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                l10n.plus_title,
                style: sheetTheme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 12),
            PlusMenuList(
              onSelect: (selected) => Navigator.of(sheetContext).pop(selected),
            ),
          ],
        ),
      );
    },
  );

  onSheetClosed?.call();
  if (action == null || !context.mounted) return;

  switch (action) {
    case PlusMenuAction.record:
      await startRecording(context, ref);
    case PlusMenuAction.draw:
      await openPlanner(context, ref);
    case PlusMenuAction.group:
      await openGlobalGroupSheet(context, ref);
    case PlusMenuAction.importFile:
      await pickAndImportTrailFile(context, ref);
  }
}

class PlusMenuList extends ConsumerWidget {
  const PlusMenuList({
    super.key,
    this.onSelect,
    this.loadingAction,
    this.busy = false,
  });

  final void Function(PlusMenuAction action)? onSelect;
  final PlusMenuAction? loadingAction;
  final bool busy;

  void _trigger(BuildContext context, WidgetRef ref, PlusMenuAction action) {
    final handler = onSelect;
    if (handler != null) {
      handler(action);
      return;
    }
    switch (action) {
      case PlusMenuAction.record:
        startRecording(context, ref);
      case PlusMenuAction.draw:
        openPlanner(context, ref);
      case PlusMenuAction.group:
        openGlobalGroupSheet(context, ref);
      case PlusMenuAction.importFile:
        pickAndImportTrailFile(context, ref);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isOnline = ref.watch(onlineStatusProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PlusMenuRow(
          icon: FontAwesomeIcons.solidCircleDot,
          tileBackground: isDark
              ? HiikoTokens.darkDangerBg
              : HiikoTokens.dangerBg,
          iconColor: isDark ? HiikoTokens.darkDangerText : HiikoTokens.sos,
          title: l10n.plus_record_title,
          body: l10n.plus_record_body,
          isLoading: loadingAction == PlusMenuAction.record,
          onTap: busy ? null : () => _trigger(context, ref, PlusMenuAction.record),
        ),
        const SizedBox(height: 8),
        _PlusMenuRow(
          icon: FontAwesomeIcons.route,
          tileBackground: isDark
              ? HiikoTokens.darkSurfaceElevated
              : HiikoTokens.mint,
          iconColor: isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
          title: l10n.plus_draw_title,
          body: l10n.plus_draw_body,
          isLoading: loadingAction == PlusMenuAction.draw,
          onTap: (busy || !isOnline)
              ? null
              : () => _trigger(context, ref, PlusMenuAction.draw),
        ),
        const SizedBox(height: 8),
        _PlusMenuRow(
          key: const ValueKey('source-select-group-card'),
          icon: FontAwesomeIcons.userGroup,
          tileBackground: isDark
              ? HiikoTokens.darkSurfaceElevated
              : HiikoTokens.mint,
          iconColor: isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
          title: l10n.trail_source_group_title,
          body: l10n.plus_group_body,
          isLoading: loadingAction == PlusMenuAction.group,
          onTap: busy ? null : () => _trigger(context, ref, PlusMenuAction.group),
        ),
        const SizedBox(height: 8),
        _PlusMenuRow(
          icon: FontAwesomeIcons.fileArrowUp,
          tileBackground: isDark
              ? HiikoTokens.darkSurfaceElevated
              : HiikoTokens.sage,
          iconColor: isDark ? HiikoTokens.darkInk : HiikoTokens.ink,
          title: l10n.plus_import_title,
          body: l10n.plus_import_body,
          isLoading: loadingAction == PlusMenuAction.importFile,
          onTap: busy
              ? null
              : () => _trigger(context, ref, PlusMenuAction.importFile),
        ),
      ],
    );
  }
}

class _PlusMenuRow extends StatelessWidget {
  const _PlusMenuRow({
    super.key,
    required this.icon,
    required this.tileBackground,
    required this.iconColor,
    required this.title,
    required this.body,
    required this.onTap,
    this.isLoading = false,
  });

  final FaIconData icon;
  final Color tileBackground;
  final Color iconColor;
  final String title;
  final String body;
  final VoidCallback? onTap;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = onTap == null && !isLoading;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.38);
    final bodyColor = disabled
        ? muted
        : theme.colorScheme.onSurface.withValues(alpha: 0.62);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Row(
            children: [
              Opacity(
                opacity: disabled ? 0.45 : 1.0,
                child: Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tileBackground,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: FaIcon(icon, size: 20, color: iconColor),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: disabled ? muted : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: bodyColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (isLoading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                FaIcon(
                  FontAwesomeIcons.chevronRight,
                  size: 14,
                  color: disabled
                      ? muted
                      : theme.colorScheme.onSurface.withValues(alpha: 0.45),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
