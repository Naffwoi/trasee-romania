import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/actions/guard_online.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_rich_text_editor.dart';
import 'package:hiiko/components/settings/email_change_sheet.dart';
import 'package:hiiko/components/settings/password_change_sheet.dart';
import 'package:hiiko/components/settings/settings_offline_banner.dart';
import 'package:hiiko/components/settings/settings_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/profile/profile_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/routes/connected_devices_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/image_cache.dart';

/// Whether [err] from `POST /account/delete` indicates that an OAuth-only
/// session must sign in again before deleting the account
/// (`403 {"error": "reauth_required"}`).
@visibleForTesting
bool isReauthRequiredError(Object err) {
  if (err is ReauthRequiredException) return true;
  if (err is DioException && err.response?.statusCode == 403) {
    return ApiErrorEnvelope.fromDio(err)?.code == 'reauth_required';
  }
  return false;
}

/// Maps an error from `POST /account/delete` to the user-facing localized
/// message, surfacing [AppLocalizations.delete_account_reauth] on
/// `403 {"error": "reauth_required"}` and
/// [AppLocalizations.wrong_username_or_password] on `400 {"error": "invalid_password"}`
/// (or legacy 403 invalid password).
@visibleForTesting
String resolveDeleteAccountErrorMessage(Object err, AppLocalizations l10n) {
  if (isReauthRequiredError(err)) {
    return l10n.delete_account_reauth;
  }
  if (err is InvalidPasswordException) {
    return l10n.wrong_username_or_password;
  }
  if (err is DioException) {
    final statusCode = err.response?.statusCode;
    final code = ApiErrorEnvelope.fromDio(err)?.code;
    if (statusCode == 400 && code == 'invalid_password') {
      return l10n.wrong_username_or_password;
    }
    if (statusCode == 403) {
      return l10n.wrong_username_or_password;
    }
  }
  return l10n.error_saving_settings;
}

/// Presents the error returned by `POST /account/delete`:
/// - `403 reauth_required`: shows [AppLocalizations.delete_account_reauth] with
///   an action button that signs out and opens [AccountRoutes.login].
/// - Other errors (incl. `400 invalid_password`): displays a localized error
///   toast.
@visibleForTesting
Future<void> handleDeleteAccountError(
  BuildContext context,
  WidgetRef ref,
  AppLocalizations l10n,
  Object err,
) async {
  if (!context.mounted) return;
  if (isReauthRequiredError(err)) {
    final reauth = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.account_delete),
        content: Text(l10n.delete_account_reauth),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('delete-account-reauth-btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.welcome_sign_in),
          ),
        ],
      ),
    );
    if (reauth == true) {
      // Deliberately NOT routed through the shared unsynced-trails sign-out
      // guard: the user explicitly chose to re-authenticate solely in order
      // to delete the account immediately afterwards.
      await ref.read(authProvider.notifier).logout();
      if (!context.mounted) return;
      context.go(AccountRoutes.login);
    }
    return;
  }

  ref
      .read(toastProvider.notifier)
      .add(
        ToastMessage(
          type: ToastType.error,
          icon: FontAwesomeIcons.circleExclamation,
          text: resolveDeleteAccountErrorMessage(err, l10n),
        ),
      );
}

class SettingsAccountScreen extends ConsumerStatefulWidget {
  const SettingsAccountScreen({super.key});

  @override
  ConsumerState<SettingsAccountScreen> createState() =>
      _SettingsAccountScreenState();
}

class _SettingsAccountScreenState extends ConsumerState<SettingsAccountScreen> {
  bool _avatarLoading = false;
  bool _exportLoading = false;

  Future<void> _pickAndUploadAvatar(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    String userId,
  ) async {
    if (!guardOnline(ref, l10n)) return;

    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    try {
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(picked.path),
      });
      setState(() {
        _avatarLoading = true;
      });
      await ref.read(apiProvider).post('/user/$userId/file', data: formData);

      if (!context.mounted) return;

      await ref.read(authProvider.notifier).refresh();
      ref.invalidate(ownProfileProvider);
    } catch (_) {
      if (!context.mounted) return;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: l10n.error_saving_settings,
            ),
          );
    } finally {
      if (mounted) {
        setState(() {
          _avatarLoading = false;
        });
      }
    }
  }

  Future<void> _exportData(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    if (_exportLoading) return;
    if (!guardOnline(ref, l10n)) return;

    setState(() => _exportLoading = true);
    try {
      final bytes = await ref.read(accountApiProvider).exportData();
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/trasee-romania-date.zip');
      await file.writeAsBytes(bytes, flush: true);

      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path, mimeType: 'application/zip')]),
      );
    } catch (_) {
      if (!context.mounted) return;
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
        setState(() => _exportLoading = false);
      }
    }
  }

  Future<void> _deleteAccount(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
  ) async {
    if (!guardOnline(ref, l10n)) return;

    final password = await showDialog<String>(
      context: context,
      builder: (_) => DeleteAccountDialog(l10n: l10n),
    );

    if (password == null) return;
    if (!context.mounted) return;

    try {
      await ref.read(accountApiProvider).deleteAccount(password);

      if (!context.mounted) return;

      // Deliberately NOT routed through the shared unsynced-trails sign-out
      // guard: account was destroyed server-side, so any pending trails can
      // never upload regardless. Return to the map as guest.
      await ref.read(authProvider.notifier).logout();
      if (!context.mounted) return;
      context.go('/map');
    } catch (err) {
      if (!context.mounted) return;
      await handleDeleteAccountError(context, ref, l10n, err);
    }
  }

  Widget _sectionHeader(BuildContext context, String label, Color color) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  String _initials(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '?';
    final parts = trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
    }
    return trimmed[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final user = ref.watch(authProvider).value;
    final settings = ref.watch(settingsProvider);
    final online = ref.watch(onlineStatusProvider);

    if (user == null) {
      return Scaffold(
        backgroundColor: theme.colorScheme.surfaceContainerLow,
        appBar: HiikoPageHeader(
          backgroundColor: theme.colorScheme.surfaceContainerLow,
          onBack: () => context.pop(),
          titleText: l10n.account,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SoftCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.account_needed_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  HiikoButton(
                    primary: true,
                    onPressed: () => context.push(AccountRoutes.login),
                    child: Text(l10n.welcome_sign_in),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final avatarUrl = user.getFileUrl(user.serverUrl, user.avatar);
    final displayName = user.preferredUsername.isNotEmpty
        ? user.preferredUsername
        : user.username;

    return Scaffold(
      backgroundColor: theme.colorScheme.surfaceContainerLow,
      appBar: HiikoPageHeader(
        backgroundColor: theme.colorScheme.surfaceContainerLow,
        onBack: () => context.pop(),
        titleText: l10n.account,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          const SettingsOfflineBanner(),

          // --- Avatar row ---
          SoftCard(
            child: Center(
              child: GestureDetector(
                onTap: !online
                    ? null
                    : () => _pickAndUploadAvatar(context, ref, l10n, user.id),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (avatarUrl != null)
                      CircleAvatar(
                        radius: 56,
                        backgroundColor: HiikoTokens.forest,
                        backgroundImage: hiikoImageProvider(avatarUrl),
                        onBackgroundImageError: (e, _) {},
                      )
                    else
                      CircleAvatar(
                        radius: 56,
                        backgroundColor: HiikoTokens.forest,
                        child: Text(
                          _initials(displayName),
                          style: const TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.4),
                        ),
                      ),
                    ),
                    if (_avatarLoading) ...{
                      const CircularProgressIndicator(color: Colors.white),
                    } else ...{
                      const Icon(Icons.edit_outlined, color: Colors.white),
                    },
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // --- Profile & Emergency ---
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingsRow(
                  icon: const Icon(Icons.person_outline),
                  title: l10n.profile_title,
                  onTap: () => context.push(AccountRoutes.profile),
                ),
                const Divider(height: 1, indent: 66),
                SettingsRow(
                  icon: const Icon(Icons.emergency_outlined),
                  title: l10n.emergency_title,
                  onTap: () => context.push(AccountRoutes.emergency),
                ),
              ],
            ),
          ),

          // --- Bio section ---
          _sectionHeader(
            context,
            "${l10n.about} $displayName",
            theme.colorScheme.onSurfaceVariant,
          ),
          SoftCard(
            child: _BioSection(settings: settings, l10n: l10n),
          ),

          const SizedBox(height: 16),

          // --- Security & Devices ---
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingsRow(
                  icon: const Icon(Icons.email_outlined),
                  title: l10n.change_email,
                  onTap: () {
                    showModalBottomSheet<void>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      builder: (_) => EmailChangeSheet(userId: user.id),
                    );
                  },
                ),
                const Divider(height: 1, indent: 66),
                SettingsRow(
                  icon: const Icon(Icons.lock_outline),
                  title: l10n.change_password,
                  onTap: () {
                    showModalBottomSheet<void>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      builder: (_) => PasswordChangeSheet(userId: user.id),
                    );
                  },
                ),
                const Divider(height: 1, indent: 66),
                SettingsRow(
                  key: const ValueKey('settings-connected-devices-tile'),
                  icon: const Icon(Icons.devices_outlined),
                  title: l10n.connected_devices_title,
                  onTap: () => context.push(ConnectedDevicesScreen.routePath),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // --- Legal & Data Export ---
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingsRow(
                  icon: const Icon(Icons.privacy_tip_outlined),
                  title: l10n.legal_privacy,
                  onTap: () => context.push('${AccountRoutes.legal}/privacy'),
                ),
                const Divider(height: 1, indent: 66),
                SettingsRow(
                  icon: const Icon(Icons.description_outlined),
                  title: l10n.legal_terms,
                  onTap: () => context.push('${AccountRoutes.legal}/terms'),
                ),
                const Divider(height: 1, indent: 66),
                SettingsRow(
                  icon: const Icon(Icons.download_outlined),
                  title: l10n.account_export,
                  trailing: _exportLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const SizedBox.shrink(),
                  onTap: (!online || _exportLoading)
                      ? null
                      : () => _exportData(context, ref, l10n),
                ),
              ],
            ),
          ),

          _sectionHeader(context, l10n.danger_zone, theme.colorScheme.error),
          // --- Delete account ---
          SoftCard(
            padding: EdgeInsets.zero,
            child: SettingsRow(
              icon: const Icon(Icons.delete_outline),
              iconColor: theme.colorScheme.error,
              title: l10n.account_delete,
              titleColor: theme.colorScheme.error,
              trailing: const SizedBox.shrink(),
              onTap: !online
                  ? null
                  : () => _deleteAccount(context, ref, l10n),
            ),
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.l10n});

  final AppLocalizations l10n;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(l10n.account_delete),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.account_delete_confirm),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordController,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l10n.password,
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_passwordController.text),
          child: Text(
            l10n.account_delete,
            style: const TextStyle(color: HiikoTokens.sos),
          ),
        ),
      ],
    );
  }
}

/// Stateful bio editing widget wrapping [HiikoRichTextEditor], tracking
/// the current HTML so the Save button enables only once it diverges from
/// the persisted value.
class _BioSection extends ConsumerStatefulWidget {
  const _BioSection({required this.settings, required this.l10n});

  final Settings? settings;
  final AppLocalizations l10n;

  @override
  ConsumerState<_BioSection> createState() => _BioSectionState();
}

class _BioSectionState extends ConsumerState<_BioSection> {
  String _persisted = '';
  late String _current;

  // Bumped whenever the persisted value changes from under an unedited
  // editor, forcing HiikoRichTextEditor to remount with the fresh
  // initialValue (it only seeds once and never re-reads it otherwise).
  int _editorGeneration = 0;

  @override
  void initState() {
    super.initState();
    _persisted = widget.settings?.bio ?? '';
    _current = _persisted;
  }

  @override
  void didUpdateWidget(_BioSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newPersisted = widget.settings?.bio ?? '';
    if (newPersisted != _persisted) {
      final unedited = _current == _persisted;
      _persisted = newPersisted;
      if (unedited) {
        _current = newPersisted;
        _editorGeneration++;
      }
    }
  }

  bool get _hasChanged => _current != _persisted;

  Future<void> _save() async {
    final settings = widget.settings;
    if (settings == null) return;
    if (!guardOnline(ref, widget.l10n)) return;
    try {
      await ref
          .read(settingsProvider.notifier)
          .saveToServer(settings.copyWith(bio: _current));
      ref.invalidate(ownProfileProvider);
    } catch (_) {
      if (!mounted) return;
      ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.error,
              icon: FontAwesomeIcons.circleExclamation,
              text: widget.l10n.error_saving_settings,
            ),
          );
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineStatusProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HiikoRichTextEditor(
          key: ValueKey(_editorGeneration),
          initialValue: _persisted,
          label: widget.l10n.add_bio,
          onChanged: (html) => setState(() => _current = html),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: (_hasChanged && online) ? _save : null,
            child: Text(widget.l10n.save),
          ),
        ),
      ],
    );
  }
}
