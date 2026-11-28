import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/util/app_config.dart';

/// Dismissible screen shown at most once per app start when the server's
/// `X-Min-App-Version` response header exceeds the installed app version (D14).
class UpdateRequiredScreen extends ConsumerWidget {
  const UpdateRequiredScreen({super.key, this.onLaunchUrl});

  static const String routePath = '/update-required';

  final Future<bool> Function(Uri uri)? onLaunchUrl;

  static Uri get downloadsUri => Uri.parse('$kDefaultServerUrl/downloads/');

  Future<void> _openDownloads() async {
    final uri = downloadsUri;
    final launcher = onLaunchUrl;
    if (launcher != null) {
      await launcher(uri);
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _dismiss(BuildContext context, WidgetRef ref) {
    ref.read(appUpdateRequiredProvider.notifier).dismiss();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/map');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.system_update_outlined,
                size: 64,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 24),
              Text(
                l10n.update_required_title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.update_required_body,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 32),
              FilledButton(
                key: const ValueKey('update-required-action-btn'),
                onPressed: _openDownloads,
                child: Text(l10n.update_required_action),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('update-required-later-btn'),
                onPressed: () => _dismiss(context, ref),
                child: Text(l10n.update_required_later),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
