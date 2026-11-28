import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/search_history_item.dart';
import 'package:hiiko/provider/search/search_history_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Shows a confirmation dialog and clears [items] from the signed-in account's
/// search history when confirmed.
Future<void> confirmClearSearchHistory(
  BuildContext context,
  WidgetRef ref,
  List<SearchHistoryItem> items,
) async {
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.clear_search_history),
      content: Text(l10n.clear_search_history_confirm),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(
            l10n.delete,
            style: const TextStyle(color: HiikoTokens.sos),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  ref.read(searchHistoryProvider.notifier).remove(items);
}

/// "Recente" search history section with "Șterge" clear action and swipe-to-
/// dismiss items.
class SearchHistoryList extends ConsumerWidget {
  final List<SearchHistoryItem> items;
  final Widget Function(SearchHistoryItem item) tileBuilder;

  const SearchHistoryList({
    super.key,
    required this.items,
    required this.tileBuilder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.search_recent_heading,
                  style: TextStyle(
                    color: ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Tooltip(
                message: l10n.clear_search_history,
                excludeFromSemantics: true,
                child: TextButton(
                  key: const ValueKey('search-clear-history-btn'),
                  onPressed: () =>
                      confirmClearSearchHistory(context, ref, items),
                  style: TextButton.styleFrom(
                    foregroundColor: muted,
                    minimumSize: const Size(48, 40),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(l10n.search_clear_short),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final item in items)
                Dismissible(
                  key: ValueKey(item.key),
                  background: const _DismissBackground(
                    alignment: Alignment.centerLeft,
                  ),
                  secondaryBackground: const _DismissBackground(
                    alignment: Alignment.centerRight,
                  ),
                  onDismissed: (_) =>
                      ref.read(searchHistoryProvider.notifier).remove([item]),
                  child: tileBuilder(item),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DismissBackground extends StatelessWidget {
  final Alignment alignment;

  const _DismissBackground({required this.alignment});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: HiikoTokens.sos,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: const FaIcon(
        FontAwesomeIcons.trashCan,
        size: 18,
        color: Colors.white,
      ),
    );
  }
}
