import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the C09 "Mergi cu grupul" sheet from the trail page.
Future<void> showTrailGroupSheet(
  BuildContext context, {
  required String groupCode,
  required VoidCallback onStartGroupHike,
  List<TrailGroupMember> members = const [],
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => TrailGroupSheet(
      groupCode: groupCode,
      onStartGroupHike: onStartGroupHike,
      members: members,
    ),
  );
}

class TrailGroupMember {
  final String name;
  final String status;
  final bool ready;

  const TrailGroupMember({
    required this.name,
    required this.status,
    this.ready = true,
  });
}

class TrailGroupSheet extends StatelessWidget {
  final String groupCode;
  final VoidCallback onStartGroupHike;
  final List<TrailGroupMember> members;

  const TrailGroupSheet({
    super.key,
    required this.groupCode,
    required this.onStartGroupHike,
    this.members = const [],
  });

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final chars = groupCode.padRight(6).substring(0, 6).split('');

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.group_sheet_title,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.group_sheet_subtitle,
              style: TextStyle(
                fontSize: 14,
                color: tokens.inkSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    l10n.group_sheet_code_label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final ch in chars)
                        Container(
                          width: 40,
                          height: 46,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: tokens.hairlineBorder,
                              width: tokens.borderWidth,
                            ),
                          ),
                          child: Text(
                            ch,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  QrImageView(
                    data: 'https://hiiko.ro/group/$groupCode',
                    size: 130,
                    backgroundColor: tokens.surfaceCard,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.group_sheet_scan_hint,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('group-sheet-whatsapp-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(
                          text: 'https://hiiko.ro/group/$groupCode',
                        ),
                      );
                    },
                    child: Text(l10n.group_sheet_whatsapp),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonal(
                    key: const ValueKey('group-sheet-copy-btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: 'https://hiiko.ro/group/$groupCode',
                        ),
                      );
                    },
                    child: Text(l10n.group_sheet_copy_link),
                  ),
                ),
              ],
            ),
            if (members.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                l10n.group_sheet_members_count(members.length),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              for (final member in members)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: tokens.actionPrimary.withValues(alpha: 0.12),
                        child: Text(
                          member.name.isNotEmpty
                              ? member.name[0].toUpperCase()
                              : '?',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: tokens.actionPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          member.name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: member.ready
                              ? tokens.statusSafe
                              : tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        member.status,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('group-sheet-start-btn'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
              ),
              onPressed: () {
                Navigator.of(context).pop();
                onStartGroupHike();
              },
              child: Text(l10n.group_sheet_start_cta),
            ),
          ],
        ),
      ),
    );
  }
}
