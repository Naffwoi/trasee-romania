import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_text_field.dart';
import 'package:hiiko/components/welcome/topography_background.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

const Map<String, String> _kDiacriticMap = {
  'ă': 'a',
  'â': 'a',
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'î': 'i',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'ĩ': 'i',
  'ī': 'i',
  'ș': 's',
  'ş': 's',
  'š': 's',
  'ś': 's',
  'ț': 't',
  'ţ': 't',
  'ť': 't',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ę': 'e',
  'ě': 'e',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ō': 'o',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ç': 'c',
  'ć': 'c',
  'č': 'c',
  'ñ': 'n',
  'ń': 'n',
  'ň': 'n',
  'ý': 'y',
  'ÿ': 'y',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ł': 'l',
  'đ': 'd',
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
};

final RegExp _kCombiningMarks = RegExp(r'[\u0300-\u036f]');
final RegExp _kInvalidUsernameChars = RegExp(r'[^a-z0-9_.]');
final RegExp _kLeadingDots = RegExp(r'^\.+');

String _stripDiacritics(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    buffer.write(_kDiacriticMap[ch] ?? ch);
  }
  return buffer.toString().replaceAll(_kCombiningMarks, '');
}

String _fourRandomDigits([Random? random]) {
  final rng = random ?? Random.secure();
  return rng.nextInt(10000).toString().padLeft(4, '0');
}

/// Generates a server-valid username slug from [email]'s local part:
/// lower-cased, diacritics stripped, `[^a-z0-9_.]` removed, leading dots
/// trimmed, and guaranteed at least 3 characters long.
String usernameFromEmail(String email, {Random? random}) {
  final localPart = email.trim().split('@').first.toLowerCase();
  var slug = _stripDiacritics(
    localPart,
  ).replaceAll(_kInvalidUsernameChars, '').replaceFirst(_kLeadingDots, '');
  if (slug.length < 3) {
    final base = slug.isEmpty ? 'user' : slug;
    slug = '${base}_${_fourRandomDigits(random)}';
  }
  return slug;
}

/// Appends `_` + 4 random digits to [base] for retrying after a taken or
/// rejected username.
String appendRandomUsernameSuffix(String base, {Random? random}) {
  final cleanBase = base.isEmpty ? 'user' : base;
  return '${cleanBase}_${_fourRandomDigits(random)}';
}

/// Whether [error] indicates the server rejected the generated `username`
/// (taken or invalid-username), so registration should retry once with a
/// random numeric suffix.
bool isUsernameRejectionError(Object? error) {
  if (error is! DioException) return false;
  final data = error.response?.data;
  if (data is! Map) return false;

  final usernameCode = extractAuthFieldErrorCode(data, 'username');
  if (usernameCode != null && usernameCode.isNotEmpty) {
    return true;
  }

  final message = data['message'];
  if (message is String && message.contains('invalid-username')) {
    return true;
  }

  final detail = data['detail'];
  if (detail is List) {
    for (final issue in detail) {
      if (issue is Map) {
        final issueMsg = issue['message']?.toString() ?? '';
        final path = issue['path'];
        final targetsUsername =
            path is List && path.any((segment) => segment == 'username');
        if (targetsUsername || issueMsg == 'invalid-username') {
          return true;
        }
      }
    }
  }
  return false;
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.isGated = false});

  final bool isGated;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _acceptedTerms = false;
  bool _acceptedPrivacy = false;
  bool _submitting = false;
  bool _suppressUsernameErrorToast = false;
  bool _pendingPop = false;

  bool get _consentsAccepted => _acceptedTerms && _acceptedPrivacy;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_pendingPop && route != null && route.isCurrent) {
      _pendingPop = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
          Navigator.of(context).pop(true);
        }
      });
    }
  }

  void _popOwnRoute() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      _pendingPop = false;
      Navigator.of(context).pop(true);
      return;
    }
    // Another route (e.g. a dialog) sits above this auth screen. Wait until
    // this route becomes current again so we never pop/confirm the overlaying
    // route.
    _pendingPop = true;
  }

  Future<void> _submit() async {
    if (!_consentsAccepted || _submitting) return;
    if (!(_formKey.currentState?.saveAndValidate() ?? false)) return;

    final data = _formKey.currentState!.value;
    final displayName = (data['display_name'] as String? ?? '').trim();
    final email = (data['email'] as String? ?? '').trim();
    final password = data['password'] as String? ?? '';
    final username = usernameFromEmail(email);

    // Capture the root ProviderContainer and localized string BEFORE awaiting
    // register(): in non-gated flows GoRouter redirects away as soon as auth
    // becomes signed-in, unmounting RegisterScreen while post-registration
    // consents and the verification snackbar still need to complete.
    final container = ProviderScope.containerOf(context, listen: false);
    final checkEmailMessage = AppLocalizations.of(context)!.register_check_email;

    setState(() => _submitting = true);
    try {
      _suppressUsernameErrorToast = true;
      var user = await container
          .read(authProvider.notifier)
          .register(username, email, password);

      if (user == null &&
          isUsernameRejectionError(container.read(authProvider).error)) {
        _suppressUsernameErrorToast = false;
        final retryUsername = appendRandomUsernameSuffix(username);
        user = await container
            .read(authProvider.notifier)
            .register(retryUsername, email, password);
      }
      _suppressUsernameErrorToast = false;

      if (user == null) return;

      final accountApi = container.read(accountApiProvider);
      final failedConsents = await recordLegalConsents(
        api: accountApi,
        documents: const ['terms', 'privacy'],
        fetchLegalDocument: (doc) =>
            container.read(legalDocumentProvider(doc).future),
        onInvalidateLegalDocument: (doc) =>
            container.invalidate(legalDocumentProvider(doc)),
        swallowErrors: true,
      );
      final unrecordedConsents = <String>[
        if (failedConsents.contains('privacy')) 'privacy',
        if (failedConsents.contains('terms')) 'terms',
      ];
      if (unrecordedConsents.isNotEmpty) {
        container
            .read(pendingConsentsProvider.notifier)
            .setPending(unrecordedConsents);
      } else {
        container.read(pendingConsentsProvider.notifier).clear();
      }

      if (displayName.isNotEmpty) {
        try {
          await accountApi.updateProfile(displayName: displayName);
        } catch (_) {
          // Best-effort sync of display_name alongside generated username.
        }
      }

      // Emit via the root ToastOverlay (which stays mounted across route
      // transitions) so the verification snackbar is always shown.
      container
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.success,
              icon: FontAwesomeIcons.envelopeCircleCheck,
              text: checkEmailMessage,
            ),
          );

      if (widget.isGated && mounted) {
        _popOwnRoute();
      }
    } finally {
      _suppressUsernameErrorToast = false;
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
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenWidth < 360 ? 16.0 : 28.0;

    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final cardSurface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final cardBorder = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final primaryColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final registerState = ref.watch(authProvider);
    final isLoading = registerState.isLoading || _submitting;

    ref.listen(authProvider, (previous, next) {
      if (next is AsyncData && next.value != null) {
        TextInput.finishAutofillContext();
      }

      next.whenOrNull(
        error: (error, _) {
          if (_suppressUsernameErrorToast && isUsernameRejectionError(error)) {
            return;
          }

          final message = authErrorMessage(error, l10n);
          if (message == null) return;
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.error,
                  icon: FontAwesomeIcons.circleExclamation,
                  text: message,
                ),
              );
        },
      );
    });

    return PopScope(
      canPop: !isLoading,
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: TopographyBackground()),
            SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 4, top: 4),
                      child: !isLoading
                          ? IconButton(
                              icon: const BackButtonIcon(),
                              color: inkColor,
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).backButtonTooltip,
                              onPressed: () {
                                if (context.canPop()) {
                                  context.pop();
                                }
                              },
                            )
                          : const SizedBox(height: 48),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(
                          horizontalPad,
                          8,
                          horizontalPad,
                          24,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: cardSurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: cardBorder),
                          ),
                          child: FormBuilder(
                            key: _formKey,
                            autovalidateMode: AutovalidateMode.onUnfocus,
                            child: AutofillGroup(
                              child: Column(
                                spacing: 12,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  SvgPicture.asset(
                                    'assets/svgs/logo_text_twoline_${theme.brightness.name}.svg',
                                    semanticsLabel: kServerDisplayName,
                                    height: 60,
                                  ),
                                  Text(
                                    l10n.register_title,
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontFamily: HiikoTokens.fontFamily,
                                          fontWeight: FontWeight.w700,
                                          color: inkColor,
                                        ),
                                  ),
                                  const SizedBox(height: 6),
                                  HiikoTextField(
                                    name: 'display_name',
                                    label: l10n.register_display_name,
                                    autofillHints: const [AutofillHints.name],
                                    textInputAction: TextInputAction.next,
                                    validator: FormBuilderValidators.required(),
                                  ),
                                  HiikoTextField(
                                    name: 'email',
                                    label: l10n.register_email,
                                    autofillHints: const [AutofillHints.email],
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    validator: FormBuilderValidators.compose([
                                      FormBuilderValidators.required(),
                                      FormBuilderValidators.email(),
                                    ]),
                                  ),
                                  HiikoTextField(
                                    name: 'password',
                                    label: l10n.register_password,
                                    placeholder: l10n.register_password_hint,
                                    isPassword: true,
                                    autofillHints: const [
                                      AutofillHints.newPassword,
                                    ],
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => _submit(),
                                    validator: FormBuilderValidators.compose([
                                      FormBuilderValidators.required(),
                                      FormBuilderValidators.minLength(8),
                                    ]),
                                  ),
                                  _ConsentCheckboxRow(
                                    checkboxKey: const Key(
                                      'register_terms_checkbox',
                                    ),
                                    value: _acceptedTerms,
                                    enabled: !isLoading,
                                    accentColor: primaryColor,
                                    label: l10n.register_accept_terms,
                                    onChanged: (value) => setState(
                                      () => _acceptedTerms = value ?? false,
                                    ),
                                    onOpenDocument: () => context.push(
                                      '${AccountRoutes.legal}/terms',
                                    ),
                                  ),
                                  _ConsentCheckboxRow(
                                    checkboxKey: const Key(
                                      'register_privacy_checkbox',
                                    ),
                                    value: _acceptedPrivacy,
                                    enabled: !isLoading,
                                    accentColor: primaryColor,
                                    label: l10n.register_accept_privacy,
                                    onChanged: (value) => setState(
                                      () => _acceptedPrivacy = value ?? false,
                                    ),
                                    onOpenDocument: () => context.push(
                                      '${AccountRoutes.legal}/privacy',
                                    ),
                                  ),
                                  SizedBox(
                                    width: double.infinity,
                                    child: HiikoButton(
                                      key: const Key('register_submit_button'),
                                      primary: true,
                                      large: true,
                                      loading: isLoading,
                                      disabled: !_consentsAccepted,
                                      onPressed: _consentsAccepted
                                          ? _submit
                                          : null,
                                      child: Flexible(
                                        child: Text(
                                          l10n.register_submit,
                                          textAlign: TextAlign.center,
                                          softWrap: true,
                                          style: const TextStyle(
                                            fontFamily: HiikoTokens.fontFamily,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsentCheckboxRow extends StatelessWidget {
  const _ConsentCheckboxRow({
    required this.checkboxKey,
    required this.value,
    required this.enabled,
    required this.accentColor,
    required this.label,
    required this.onChanged,
    required this.onOpenDocument,
  });

  final Key checkboxKey;
  final bool value;
  final bool enabled;
  final Color accentColor;
  final String label;
  final ValueChanged<bool?> onChanged;
  final VoidCallback onOpenDocument;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Checkbox(
          key: checkboxKey,
          value: value,
          activeColor: accentColor,
          onChanged: enabled ? onChanged : null,
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onOpenDocument,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w600,
                  color: accentColor,
                  decoration: TextDecoration.underline,
                  decorationColor: accentColor,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
