import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Displays and edits the user's emergency contact (`name`, `phone`,
/// `relation`, and optional `medical_notes`).
///
/// The medical notes input stays disabled until the user explicitly grants
/// `emergency_data` consent via the checkbox (or already has an active
/// `emergency_data` consent record).
class EmergencyContactScreen extends ConsumerStatefulWidget {
  const EmergencyContactScreen({super.key});

  @override
  ConsumerState<EmergencyContactScreen> createState() =>
      _EmergencyContactScreenState();
}

class _EmergencyContactScreenState
    extends ConsumerState<EmergencyContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _relationController = TextEditingController();
  final _medicalNotesController = TextEditingController();

  bool _contactInitialized = false;
  bool _listInitialized = false;
  bool _consentInitialized = false;
  bool _medicalConsent = false;
  bool _consentRecordedOnServer = false;
  bool _saving = false;
  String? _privacyDocVersion;
  List<EmergencyContact> _extraContacts = [];

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _relationController.dispose();
    _medicalNotesController.dispose();
    super.dispose();
  }

  void _hydrateContact(EmergencyContact? contact) {
    if (_contactInitialized) return;
    _contactInitialized = true;
    if (contact == null) return;
    _nameController.text = contact.name;
    _phoneController.text = contact.phone;
    _relationController.text = contact.relation;
    _medicalNotesController.text = contact.medicalNotes;
    if (contact.medicalNotes.trim().isNotEmpty &&
        ref.read(authProvider).value == null) {
      _medicalConsent = true;
    }
  }

  void _hydrateContactsList(List<EmergencyContact> list) {
    if (_listInitialized) return;
    _listInitialized = true;
    if (list.length > 1) {
      _extraContacts = list.sublist(1);
    }
  }

  void _hydrateConsents(List<ConsentRecord> consents) {
    if (_consentInitialized) return;
    _consentInitialized = true;
    final hasEmergencyConsent = consents.any(
      (c) => c.document == 'emergency_data',
    );
    if (hasEmergencyConsent) {
      _medicalConsent = true;
      _consentRecordedOnServer = true;
    }
  }

  Future<String> _resolveEmergencyConsentVersion({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _privacyDocVersion != null &&
        _privacyDocVersion!.isNotEmpty) {
      return _privacyDocVersion!;
    }
    final version = await resolveLegalVersion(
      fetchLegalDocument: (doc) =>
          ref.read(accountApiProvider).getLegalDocument(doc),
      document: 'emergency_data',
      fallback: null,
    );
    _privacyDocVersion = version;
    return version;
  }

  /// The consent POST currently in flight, so the checkbox handler and
  /// [_save] never both post `emergency_data` at the same time.
  Future<void>? _consentInFlight;

  Future<void> _recordEmergencyConsent({bool forceRefresh = false}) async {
    final inFlight = _consentInFlight;
    if (inFlight != null) {
      // Wait for the running request; if it failed, fall through and try
      // once ourselves.
      try {
        await inFlight;
      } catch (_) {}
      if (!forceRefresh && _consentRecordedOnServer) return;
    }
    final future = _recordEmergencyConsentOnce(forceRefresh: forceRefresh);
    _consentInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_consentInFlight, future)) _consentInFlight = null;
    }
  }

  Future<void> _recordEmergencyConsentOnce({bool forceRefresh = false}) async {
    final version = await _resolveEmergencyConsentVersion(
      forceRefresh: forceRefresh,
    );
    final created = await ref
        .read(consentsProvider.notifier)
        .recordConsent(document: 'emergency_data', version: version);
    if (created.version.isNotEmpty) {
      _privacyDocVersion = created.version;
    }
    if (mounted) {
      _consentRecordedOnServer = true;
    }
  }

  Future<void> _onMedicalConsentChanged(bool? value) async {
    final accepted = value ?? false;
    setState(() {
      _medicalConsent = accepted;
    });

    final syncRemote =
        ref.read(authProvider).value != null && ref.read(onlineStatusProvider);
    if (accepted && syncRemote && !_consentRecordedOnServer) {
      try {
        await _recordEmergencyConsent();
      } catch (_) {
        // Will retry before PUT /account/emergency on save so the server
        // never receives medical notes without consent.
      }
    }
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? true)) return;

    setState(() => _saving = true);
    try {
      final medicalNotes = _medicalConsent
          ? _medicalNotesController.text.trim()
          : '';
      final syncRemote =
          ref.read(authProvider).value != null &&
          ref.read(onlineStatusProvider);

      if (syncRemote &&
          _medicalConsent &&
          medicalNotes.isNotEmpty &&
          !_consentRecordedOnServer) {
        await _recordEmergencyConsent();
      }

      final contact = EmergencyContact(
        name: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
        relation: _relationController.text.trim(),
        medicalNotes: medicalNotes,
      );

      final allContacts = [contact, ..._extraContacts];
      try {
        await ref
            .read(emergencyContactsListProvider.notifier)
            .saveList(allContacts, syncRemote: syncRemote);
      } on ConsentRequiredException {
        if (!syncRemote || !_medicalConsent) rethrow;
        _consentRecordedOnServer = false;
        await _recordEmergencyConsent(forceRefresh: true);
        await ref
            .read(emergencyContactsListProvider.notifier)
            .saveList(allContacts, syncRemote: syncRemote);
      }

      if (!mounted) return;
      context.pop();
    } catch (_) {
      if (!mounted) return;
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
        setState(() => _saving = false);
      }
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required OutdoorTokens tokens,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: tokens.hairlineBorder,
        width: tokens.borderWidth,
      ),
    );
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: tokens.inkSecondary),
      filled: true,
      fillColor: tokens.surfaceCard,
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: tokens.actionPrimary, width: 2),
      ),
    );
  }

  Widget _hairlineCard({
    required OutdoorTokens tokens,
    required Widget child,
  }) {
    final radius = BorderRadius.circular(18);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: SoftCard(child: child),
    );
  }

  Future<void> _showAddExtraContactDialog(
    AppLocalizations l10n,
    OutdoorTokens tokens,
  ) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final relationCtrl = TextEditingController();
    final dialogFormKey = GlobalKey<FormState>();

    final added = await showDialog<EmergencyContact>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.emergency_contact_add),
        content: Form(
          key: dialogFormKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('emergency_extra_name_field'),
                controller: nameCtrl,
                decoration: _fieldDecoration(
                  label: l10n.emergency_name,
                  tokens: tokens,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? l10n.emergency_name : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('emergency_extra_phone_field'),
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: _fieldDecoration(
                  label: l10n.emergency_phone,
                  tokens: tokens,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.emergency_phone
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('emergency_extra_relation_field'),
                controller: relationCtrl,
                decoration: _fieldDecoration(
                  label: l10n.emergency_relation,
                  tokens: tokens,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('emergency_extra_save_button'),
            onPressed: () {
              if (!(dialogFormKey.currentState?.validate() ?? false)) return;
              Navigator.of(ctx).pop(
                EmergencyContact(
                  name: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  relation: relationCtrl.text.trim(),
                ),
              );
            },
            child: Text(l10n.save),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    relationCtrl.dispose();

    if (added != null && mounted) {
      setState(() => _extraContacts.add(added));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final contactAsync = ref.watch(emergencyContactProvider);
    final contactsListAsync = ref.watch(emergencyContactsListProvider);
    final consentsAsync = ref.watch(consentsProvider);

    contactAsync.whenData(_hydrateContact);
    contactsListAsync.whenData(_hydrateContactsList);
    consentsAsync.whenData(_hydrateConsents);

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: HiikoPageHeader(
        backgroundColor: tokens.canvas,
        onBack: () => context.pop(),
        titleText: l10n.emergency_title,
      ),
      body: contactAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            value: disableAnimations ? 0.7 : null,
            color: tokens.actionPrimary,
          ),
        ),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.something_went_wrong,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: tokens.inkPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size(48, 48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () {
                    ref.invalidate(emergencyContactProvider);
                    ref.invalidate(consentsProvider);
                  },
                  child: Text(l10n.offline_try_again),
                ),
              ],
            ),
          ),
        ),
        data: (_) => Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              _hairlineCard(
                tokens: tokens,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: const Key('emergency_primary_sos_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? tokens.surfaceElevated
                            : HiikoTokens.mint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.sos_rounded,
                            size: 15,
                            color: tokens.actionPrimary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              l10n.emergency_primary_sos_label,
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w700,
                                color: tokens.actionPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('emergency_name_field'),
                      controller: _nameController,
                      enabled: !_saving,
                      textInputAction: TextInputAction.next,
                      decoration: _fieldDecoration(
                        label: l10n.emergency_name,
                        tokens: tokens,
                      ),
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? l10n.emergency_name
                          : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('emergency_phone_field'),
                      controller: _phoneController,
                      enabled: !_saving,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      decoration: _fieldDecoration(
                        label: l10n.emergency_phone,
                        tokens: tokens,
                      ),
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? l10n.emergency_phone
                          : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('emergency_relation_field'),
                      controller: _relationController,
                      enabled: !_saving,
                      textInputAction: TextInputAction.next,
                      decoration: _fieldDecoration(
                        label: l10n.emergency_relation,
                        tokens: tokens,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _hairlineCard(
                tokens: tokens,
                child: Column(
                  children: [
                    CheckboxListTile(
                      key: const Key('emergency_medical_consent_checkbox'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: tokens.actionPrimary,
                      checkColor: tokens.onActionPrimary,
                      side: BorderSide(color: tokens.inkSecondary, width: 1.5),
                      value: _medicalConsent,
                      onChanged: !_saving ? _onMedicalConsentChanged : null,
                      title: Text(
                        l10n.emergency_medical_consent,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      key: const Key('emergency_medical_field'),
                      controller: _medicalNotesController,
                      enabled: _medicalConsent && !_saving,
                      maxLines: 3,
                      decoration: _fieldDecoration(
                        label: l10n.emergency_medical,
                        tokens: tokens,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size(double.infinity, 54),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _saving ? null : () => _save(l10n),
                  child: _saving
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            value: disableAnimations ? 0.7 : null,
                            strokeWidth: 2,
                            color: tokens.onActionPrimary,
                          ),
                        )
                      : Text(
                          l10n.save,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
              for (var i = 0; i < _extraContacts.length; i++) ...[
                const SizedBox(height: 12),
                _hairlineCard(
                  tokens: tokens,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _extraContacts[i].name,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _extraContacts[i].relation.isNotEmpty
                                  ? '${_extraContacts[i].phone} · ${_extraContacts[i].relation}'
                                  : _extraContacts[i].phone,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: Key('emergency_extra_delete_$i'),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _extraContacts.removeAt(i)),
                        icon: Icon(
                          Icons.delete_outline,
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('emergency_add_contact_button'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tokens.actionPrimary,
                  side: BorderSide(color: tokens.hairlineBorder),
                  minimumSize: const Size(double.infinity, 48),
                  shape: const StadiumBorder(),
                ),
                onPressed: _saving
                    ? null
                    : () => _showAddExtraContactDialog(l10n, tokens),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: Text(l10n.emergency_contact_add),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isDark ? tokens.surfaceElevated : HiikoTokens.mint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 16,
                        color: tokens.actionPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.emergency_local_info,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
