import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/util/account_gate.dart';

String _reasonLabel(AppLocalizations l10n, ContentReportReason reason) =>
    switch (reason) {
      ContentReportReason.inappropriate => l10n.moderation_reason_inappropriate,
      ContentReportReason.dangerousInfo =>
        l10n.moderation_reason_dangerous_info,
      ContentReportReason.privacy => l10n.moderation_reason_privacy,
      ContentReportReason.spam => l10n.moderation_reason_spam,
      ContentReportReason.harassment => l10n.moderation_reason_harassment,
    };

/// Opens the action sheet (`Raportează`, `Blochează`) for a community post
/// or comment. Requires a signed-in account via [accountGateProvider].
Future<void> showModerationActionsSheet({
  required BuildContext context,
  required WidgetRef ref,
  required ContentReportTargetType targetType,
  required String targetId,
  String? authorId,
  String? authorLabel,
  VoidCallback? onReported,
  VoidCallback? onBlockedAuthor,
}) async {
  final gate = ref.read(accountGateProvider);
  final ok = await gate(context, ref, AccountReason.community);
  if (!ok || !context.mounted) return;

  final l10n =
      AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('ro'));
  final scheme = Theme.of(context).colorScheme;
  final currentActorId = ref.read(authProvider).value?.actorId;
  final canBlockAuthor =
      authorId != null &&
      authorId.trim().isNotEmpty &&
      authorId.trim() != currentActorId;
  final displayAuthor = authorLabel?.trim() ?? '';

  final action = await showModalBottomSheet<_ModerationAction>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('moderation-action-report'),
            leading: Icon(Icons.flag_outlined, color: scheme.onSurface),
            title: Text(l10n.moderation_report),
            onTap: () => Navigator.of(sheetCtx).pop(_ModerationAction.report),
          ),
          if (canBlockAuthor)
            ListTile(
              key: const ValueKey('moderation-action-block'),
              leading: Icon(Icons.block_outlined, color: scheme.error),
              title: Text(
                displayAuthor.isNotEmpty
                    ? l10n.moderation_block_user(displayAuthor)
                    : l10n.moderation_block_generic,
                style: TextStyle(color: scheme.error),
              ),
              onTap: () => Navigator.of(sheetCtx).pop(_ModerationAction.block),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );

  if (action == null || !context.mounted) return;

  switch (action) {
    case _ModerationAction.report:
      final reported = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) =>
            ReportContentSheet(targetType: targetType, targetId: targetId),
      );
      if (reported == true) {
        onReported?.call();
      }
    case _ModerationAction.block:
      if (!canBlockAuthor) return;
      final blocked = await showBlockUserConfirmDialog(
        context: context,
        ref: ref,
        authorId: authorId.trim(),
        authorLabel: displayAuthor,
      );
      if (blocked) {
        onBlockedAuthor?.call();
      }
  }
}

enum _ModerationAction { report, block }

/// Confirmation dialog for blocking a user/author.
Future<bool> showBlockUserConfirmDialog({
  required BuildContext context,
  required WidgetRef ref,
  required String authorId,
  required String authorLabel,
}) async {
  final l10n =
      AppLocalizations.of(context) ?? lookupAppLocalizations(const Locale('ro'));
  final scheme = Theme.of(context).colorScheme;
  final displayName = authorLabel.isNotEmpty ? authorLabel : authorId;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Text(l10n.moderation_block_confirm_title(displayName)),
      content: Text(l10n.moderation_block_confirm_body(displayName)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('moderation-block-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(dialogCtx).pop(true),
          child: Text(l10n.moderation_block_confirm_action),
        ),
      ],
    ),
  );

  if (confirmed != true) return false;

  final success = await ref
      .read(moderationProvider.notifier)
      .blockAuthor(authorId);
  if (!context.mounted) return success;

  if (success) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.info,
            icon: FontAwesomeIcons.ban,
            text: l10n.moderation_blocked_toast(displayName),
          ),
        );
  } else {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.circleExclamation,
            text: l10n.moderation_block_error,
          ),
        );
  }
  return success;
}

/// Bottom sheet allowing the user to pick a moderation report reason and
/// optional note, then submit to `/moderation/reports`.
class ReportContentSheet extends ConsumerStatefulWidget {
  const ReportContentSheet({
    super.key,
    required this.targetType,
    required this.targetId,
  });

  final ContentReportTargetType targetType;
  final String targetId;

  @override
  ConsumerState<ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends ConsumerState<ReportContentSheet> {
  ContentReportReason? _selectedReason;
  final _noteController = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _selectedReason;
    if (reason == null || _submitting) return;
    setState(() => _submitting = true);

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));

    final result = await ref
        .read(moderationProvider.notifier)
        .reportContent(
          targetType: widget.targetType,
          targetId: widget.targetId,
          reason: reason,
          note: _noteController.text,
        );

    if (!mounted) return;
    setState(() => _submitting = false);

    switch (result) {
      case ModerationReportResult.submitted:
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.success,
                icon: FontAwesomeIcons.check,
                text: l10n.moderation_report_sent,
              ),
            );
        Navigator.of(context).pop(true);
      case ModerationReportResult.rateLimited:
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.warning,
                icon: FontAwesomeIcons.clock,
                text: l10n.moderation_report_rate_limited,
              ),
            );
      case ModerationReportResult.failed:
        ref
            .read(toastProvider.notifier)
            .add(
              ToastMessage(
                type: ToastType.error,
                icon: FontAwesomeIcons.circleExclamation,
                text: l10n.moderation_report_error,
              ),
            );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.moderation_report_title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.moderation_report_subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (final reason in ContentReportReason.values)
              ListTile(
                key: ValueKey('moderation-reason-${reason.wireValue}'),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                dense: true,
                leading: Icon(
                  _selectedReason == reason
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: _selectedReason == reason
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
                title: Text(_reasonLabel(l10n, reason)),
                onTap: _submitting
                    ? null
                    : () => setState(() => _selectedReason = reason),
              ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('moderation-report-note'),
              controller: _noteController,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              enabled: !_submitting,
              decoration: InputDecoration(
                hintText: l10n.moderation_report_note_hint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('moderation-report-submit'),
              onPressed: (_selectedReason == null || _submitting)
                  ? null
                  : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.moderation_report_submit),
            ),
          ],
        ),
      ),
    );
  }
}
