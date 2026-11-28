import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:hiiko/actions/confirm_signout.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Widget _sectionHeader(BuildContext context, String title) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          fontFamily: HiikoTokens.fontFamily,
          color: isDark
              ? HiikoTokens.darkTextSecondary
              : HiikoTokens.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _groupCard(
    BuildContext context, {
    required Widget child,
    EdgeInsetsGeometry padding = EdgeInsets.zero,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    return Material(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: padding == EdgeInsets.zero
          ? child
          : Padding(padding: padding, child: child),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final loginState = ref.watch(authProvider);
    final isSignedIn = loginState.value != null;

    Widget divider() => Divider(height: 1, indent: 16, endIndent: 16, color: border);

    return Scaffold(
      backgroundColor: canvas,
      appBar: HiikoPageHeader(
        backgroundColor: canvas,
        backTooltip: l10n.trail_action_back,
        onBack: () => context.pop(),
        titleText: l10n.settings,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionHeader(context, l10n.settings_section_account),
            _groupCard(
              context,
              child: Column(
                children: [
                  if (isSignedIn) ...[
                    _CleanSettingsRow(
                      title: l10n.my_account,
                      onTap: () => context.push('/settings/account'),
                    ),
                    divider(),
                  ],
                  _CleanSettingsRow(
                    title: l10n.privacy,
                    onTap: () => context.push('/settings/privacy'),
                  ),
                ],
              ),
            ),
            _sectionHeader(context, l10n.settings_section_on_mountain),
            _groupCard(
              context,
              child: Column(
                children: [
                  _CleanSettingsRow(
                    title: l10n.settings_language_and_units,
                    onTap: () => context.push('/settings/language'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.categories,
                    onTap: () => context.push('/settings/categories'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.notifications,
                    onTap: () => context.push('/settings/notifications'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.navClimbsTitle,
                    onTap: () => context.push('/settings/climbs'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.appearance,
                    onTap: () => context.push('/settings/appearance'),
                  ),
                ],
              ),
            ),
            _sectionHeader(context, l10n.settings_section_safety),
            _groupCard(
              context,
              child: Column(
                children: [
                  _CleanSettingsRow(
                    title: l10n.emergency_contact_title,
                    onTap: () => context.push('/settings/emergency-contact'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.settings_offline_regions_title,
                    onTap: () => context.push('/settings/regions'),
                  ),
                ],
              ),
            ),
            _sectionHeader(context, l10n.settings_section_help),
            _groupCard(
              context,
              child: Column(
                children: [
                  _CleanSettingsRow(
                    title: l10n.about,
                    onTap: () => context.push('/settings/about'),
                  ),
                  divider(),
                  _CleanSettingsRow(
                    title: l10n.settings_replay_onboarding,
                    onTap: () => context.push(AccountRoutes.onboarding),
                  ),
                ],
              ),
            ),
            if (isSignedIn) ...[
              const SizedBox(height: 24),
              Center(
                child: TextButton(
                  onPressed: loginState.isLoading
                      ? null
                      : () async {
                          if (!await confirmSignOutWithUnsyncedTrails(
                            context,
                            ref,
                          )) {
                            return;
                          }
                          ref.read(authProvider.notifier).logout();
                        },
                  child: Text(
                    l10n.logout,
                    style: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w700,
                      color: HiikoTokens.sos,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const _SettingsVersionFooter(),
          ],
        ),
      ),
    );
  }
}

class _CleanSettingsRow extends StatelessWidget {
  const _CleanSettingsRow({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 20, color: muted),
          ],
        ),
      ),
    );
  }
}

class _SettingsVersionFooter extends StatefulWidget {
  const _SettingsVersionFooter();

  @override
  State<_SettingsVersionFooter> createState() => _SettingsVersionFooterState();
}

class _SettingsVersionFooterState extends State<_SettingsVersionFooter> {
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    return FutureBuilder<PackageInfo>(
      future: _packageInfo,
      builder: (context, snapshot) {
        final info = snapshot.data;
        final label = info == null
            ? 'hiiko'
            : info.buildNumber.isEmpty
            ? 'hiiko ${info.version}'
            : 'hiiko ${info.version} (${info.buildNumber})';
        return Text(
          label,
          key: const ValueKey('settings-version-line'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 13,
            color: muted,
          ),
        );
      },
    );
  }
}
