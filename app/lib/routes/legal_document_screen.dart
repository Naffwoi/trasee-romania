import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';

/// Displays a legal document (`privacy` or `terms`) fetched from
/// `GET /api/v1/legal/{doc}`, including a draft notice banner when the
/// document version ends with `-draft`.
class LegalDocumentScreen extends ConsumerWidget {
  const LegalDocumentScreen({super.key, required this.document});

  final String document;

  String _fallbackTitle(AppLocalizations l10n) {
    switch (document) {
      case 'privacy':
        return l10n.legal_privacy;
      case 'terms':
        return l10n.legal_terms;
      default:
        return document;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final docAsync = ref.watch(legalDocumentProvider(document));
    final title = docAsync.whenOrNull(
      data: (doc) => doc.title.isNotEmpty ? doc.title : null,
    );

    return Scaffold(
      appBar: HiikoPageHeader(
        onBack: () => context.pop(),
        titleText: title ?? _fallbackTitle(l10n),
      ),
      body: docAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.something_went_wrong,
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.invalidate(legalDocumentProvider(document)),
                  child: Text(l10n.offline_try_again),
                ),
              ],
            ),
          ),
        ),
        data: (doc) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (doc.isDraft) ...[
              _DraftBanner(notice: l10n.legal_draft_notice),
              const SizedBox(height: 16),
            ],
            if (doc.version.isNotEmpty) ...[
              Text(
                doc.version,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
            ],
            _SimpleMarkdownBody(bodyMd: doc.bodyMd),
          ],
        ),
      ),
    );
  }
}

class _DraftBanner extends StatelessWidget {
  const _DraftBanner({required this.notice});

  final String notice;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            color: colorScheme.onSecondaryContainer,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              notice,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Renders basic markdown blocks (headings, bullet items, and paragraphs)
/// cleanly using selectable Flutter text without extra dependencies.
class _SimpleMarkdownBody extends StatelessWidget {
  const _SimpleMarkdownBody({required this.bodyMd});

  final String bodyMd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = bodyMd.split('\n');
    final children = <Widget>[];
    final paragraphBuffer = <String>[];

    void flushParagraph() {
      if (paragraphBuffer.isEmpty) return;
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(
            paragraphBuffer.join('\n'),
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
      paragraphBuffer.clear();
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushParagraph();
        continue;
      }
      if (line.startsWith('### ')) {
        flushParagraph();
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 6),
            child: SelectableText(
              line.substring(4),
              style: theme.textTheme.titleMedium,
            ),
          ),
        );
      } else if (line.startsWith('## ')) {
        flushParagraph();
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: SelectableText(
              line.substring(3),
              style: theme.textTheme.titleLarge,
            ),
          ),
        );
      } else if (line.startsWith('# ')) {
        flushParagraph();
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: SelectableText(
              line.substring(2),
              style: theme.textTheme.headlineSmall,
            ),
          ),
        );
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        flushParagraph();
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: theme.textTheme.bodyLarge),
                Expanded(
                  child: SelectableText(
                    line.substring(2),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        paragraphBuffer.add(line);
      }
    }
    flushParagraph();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
