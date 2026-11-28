import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/pending_launch_location_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

/// Shown after login when the server returned `X-Consent-Required` indicating
/// one or more legal documents have a newer version to accept.
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _submitting = false;

  /// Documents already recorded on the server by an earlier tap of "Accept"
  /// whose batch later failed; a retry must not post them again.
  final Set<String> _recordedDocuments = {};

  String _documentLabel(AppLocalizations l10n, String doc) {
    switch (doc) {
      case 'privacy':
        return l10n.legal_privacy;
      case 'terms':
        return l10n.legal_terms;
      default:
        return doc;
    }
  }

  void _exitScreen({required bool accepted}) {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop(accepted);
      return;
    }
    final destination = consumePostAuthLocation(
      takeLaunchLocation: ref.read(pendingLaunchLocationProvider.notifier).take,
      pendingTrailImport: ref.read(pendingTrailImportProvider),
    );
    context.go(destination);
  }

  Future<void> _accept(List<String> documents) async {
    if (_submitting) return;
    setState(() => _submitting = true);

    try {
      final consentsNotifier = ref.read(consentsProvider.notifier);
      await recordLegalConsents(
        api: ref.read(accountApiProvider),
        documents: documents.where((d) => !_recordedDocuments.contains(d)),
        fetchLegalDocument: (doc) => ref.read(legalDocumentProvider(doc).future),
        recordOne: ({required document, required version}) async {
          final record = await consentsNotifier.recordConsent(
            document: document,
            version: version,
          );
          _recordedDocuments.add(document);
          return record;
        },
      );

      ref.read(pendingConsentsProvider.notifier).clear();
      _exitScreen(accepted: true);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.something_went_wrong,
            ),
          );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _logout() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await ref.read(authProvider.notifier).logout();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(false);
      } else {
        context.go('/map');
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final subtle = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryText = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    final pending = ref.watch(pendingConsentsProvider);
    final documents = pending.isEmpty ? const ['privacy', 'terms'] : pending;

    // Warm legal doc versions while the user reads.
    for (final doc in documents) {
      ref.watch(legalDocumentProvider(doc));
    }

    return Scaffold(
      backgroundColor: canvas,
      appBar: HiikoPageHeader(
        automaticallyImplyLeading: false,
        backgroundColor: canvas,
        titleText: l10n.consent_updated_title,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  children: [
                    Text(
                      l10n.consent_updated_title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 16),
                    for (var i = 0; i < documents.length; i++) ...[
                      Card(
                        margin: EdgeInsets.zero,
                        elevation: 0,
                        color: surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: border),
                        ),
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: subtle,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.description_outlined,
                              color: primary,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            _documentLabel(l10n, documents[i]),
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontWeight: FontWeight.w600,
                              color: ink,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            color: secondaryText,
                          ),
                          onTap: () => context.push(
                            '${AccountRoutes.legal}/${documents[i]}',
                          ),
                        ),
                      ),
                      if (i < documents.length - 1) const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              HiikoButton(
                key: const Key('consent_accept_button'),
                primary: true,
                large: true,
                loading: _submitting,
                onPressed: () => _accept(documents),
                child: Flexible(
                  child: Text(
                    l10n.consent_accept,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    style: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                key: const Key('consent_not_now_button'),
                onPressed: _submitting
                    ? null
                    : () => _exitScreen(accepted: false),
                child: Text(
                  l10n.account_not_now,
                  textAlign: TextAlign.center,
                  softWrap: true,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: secondaryText,
                  ),
                ),
              ),
              TextButton(
                key: const Key('consent_logout_button'),
                onPressed: _submitting ? null : _logout,
                child: Text(
                  l10n.logout,
                  textAlign: TextAlign.center,
                  softWrap: true,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontWeight: FontWeight.w700,
                    color: isDark ? HiikoTokens.darkSos : HiikoTokens.sos,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
