import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';

const _githubUrl = 'https://github.com/open-wanderer/wanderer';
const _discordUrl = 'https://discord.gg/USSEBY98CP';
const _licenseUrl = '$_githubUrl/blob/main/LICENSE';

class SettingsAboutScreen extends StatefulWidget {
  const SettingsAboutScreen({
    super.key,
    this.buildErrorLog,
    this.shareErrorLog,
  });

  /// Tests only; default zips crash_log.jsonl, launches.json and the nav
  /// trace files.
  @visibleForTesting
  final Future<File> Function()? buildErrorLog;

  /// Tests only; default opens the system share sheet.
  @visibleForTesting
  final Future<void> Function(File file, Rect? origin)? shareErrorLog;

  @override
  State<SettingsAboutScreen> createState() => _SettingsAboutScreenState();
}

class _SettingsAboutScreenState extends State<SettingsAboutScreen> {
  // Held in state so a rebuild (theme switch) doesn't re-query the platform.
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  bool _sharingLog = false;

  Future<File> _defaultBuildErrorLog() async {
    final extra = <String>[await CrashLoopGuard.instance.filePath()];
    // C-6 field trace (Wave F A5): current + previous trace file.
    extra.addAll(await NavTrace.instance.files());
    return buildErrorLogBundle(extraPaths: extra);
  }

  Future<void> _defaultShareErrorLog(File file, Rect? origin) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/zip')],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<void> _shareErrorLog(
    BuildContext tileContext,
    AppLocalizations l10n,
  ) async {
    if (_sharingLog) return;
    // iPad needs an anchor for the share popover.
    final box = tileContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharingLog = true);
    try {
      final file = await (widget.buildErrorLog ?? _defaultBuildErrorLog)();
      await (widget.shareErrorLog ?? _defaultShareErrorLog)(file, origin);
    } catch (e) {
      CrashLog.instance.record(
        'note',
        'error log share failed',
        data: <String, Object?>{'error': '$e'},
      );
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.something_went_wrong)),
      );
    } finally {
      if (mounted) setState(() => _sharingLog = false);
    }
  }

  /// Formats the version the way the app bug report template asks for it,
  /// e.g. "0.1.0 (10)", so users can copy it straight into an issue.
  String _formatVersion(PackageInfo info) => info.buildNumber.isEmpty
      ? info.version
      : '${info.version} (${info.buildNumber})';

  /// Opens the app bug report form with the app version already filled in.
  Uri _bugReportUri(String? version) =>
      Uri.parse('$_githubUrl/issues/new').replace(
        queryParameters: {
          'template': 'app_bug_report.yml',
          'app-version': ?version,
        },
      );

  Future<void> _open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: HiikoPageHeader(
        onBack: () => context.pop(),
        titleText: l10n.about,
      ),
      body: FutureBuilder<PackageInfo>(
        future: _packageInfo,
        builder: (context, snapshot) {
          final version = snapshot.hasData
              ? _formatVersion(snapshot.data!)
              : null;
          return ListView(
            children: [
              const SizedBox(height: 32),
              Center(
                child: SvgPicture.asset(
                  "assets/svgs/logo_text_twoline_${theme.brightness.name}.svg",
                  semanticsLabel: 'hiiko',
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: SelectableText(
                  version == null ? '' : l10n.about_version(version),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              const Divider(),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.github, size: 18),
                title: const Text('GitHub'),
                subtitle: Text(l10n.about_github_subtitle),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(Uri.parse(_githubUrl)),
              ),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.discord, size: 18),
                title: const Text('Discord'),
                subtitle: Text(l10n.about_discord_subtitle),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(Uri.parse(_discordUrl)),
              ),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.bug, size: 18),
                title: Text(l10n.about_report_bug),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(_bugReportUri(version)),
              ),
              Builder(
                builder: (tileContext) => ListTile(
                  leading: const FaIcon(FontAwesomeIcons.fileExport, size: 18),
                  title: Text(l10n.crash_log_share),
                  trailing: _sharingLog
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share, size: 18),
                  onTap: _sharingLog
                      ? null
                      : () => _shareErrorLog(tileContext, l10n),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.shieldHalved, size: 18),
                title: Text(l10n.about_privacy_policy),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('${AccountRoutes.legal}/privacy'),
              ),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.scaleBalanced, size: 18),
                title: Text(l10n.about_license),
                subtitle: const Text('GNU AGPL v3.0'),
                trailing: const Icon(Icons.open_in_new, size: 18),
                onTap: () => _open(Uri.parse(_licenseUrl)),
              ),
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.fileLines, size: 18),
                title: Text(l10n.about_licenses),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'hiiko',
                  applicationVersion: version,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
