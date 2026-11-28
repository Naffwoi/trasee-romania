import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/base/hiiko_text_field.dart';
import 'package:hiiko/components/welcome/oauth_provider_buttons.dart';
import 'package:hiiko/components/welcome/server_compatibility_alert.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/welcome/server_compatibility_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_routes.dart';

import '/i18n/app_localizations.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.isGated = false});

  final bool isGated;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormBuilderState>();
  bool _didPop = false;
  bool _pendingPop = false;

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
    _pendingPop = true;
  }

  @override
  Widget build(BuildContext context) {
    final loginState = ref.watch(authProvider);
    final isServerIncompatible = ref.watch(selectedServerIncompatibleProvider);
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryText = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final pageBg = isDark ? HiikoTokens.darkBackground : Colors.white;
    final backBg = isDark ? HiikoTokens.darkSurface : HiikoTokens.sage;
    final primaryColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    void submit() {
      if (isServerIncompatible) return;
      if (_formKey.currentState?.saveAndValidate() ?? false) {
        final data = _formKey.currentState!.value;
        ref
            .read(authProvider.notifier)
            .login(data['username'], data['password']);
      }
    }

    ref.listen(authProvider, (previous, next) {
      // Sign-in worked: close the autofill context so the password manager
      // offers to save (or update) the credentials that were just used. Has
      // to happen while the fields are still mounted, i.e. before the router
      // swaps this screen out.
      if (next is AsyncData && next.value != null) {
        TextInput.finishAutofillContext();
        if (widget.isGated && !_didPop && context.mounted) {
          _didPop = true;
          _popOwnRoute();
        }
      }

      next.whenOrNull(
        error: (error, _) {
          final message = authErrorMessage(
            error,
            AppLocalizations.of(context)!,
          );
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

    // Leaving mid-sign-in would abandon a request whose result still lands
    // in authProvider, so neither the back button nor a system back gesture
    // is offered until it settles.
    return PopScope(
      canPop: !loginState.isLoading,
      child: Scaffold(
        backgroundColor: pageBg,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, top: 8),
                  child: !loginState.isLoading
                      ? Material(
                          color: backBg,
                          shape: const CircleBorder(),
                          child: IconButton(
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
                          ),
                        )
                      : const SizedBox(height: 48),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: FormBuilder(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUnfocus,
                    // Groups the two credential fields into one autofill
                    // context, so a password manager fills them together
                    // and knows they belong to the same login.
                    child: AutofillGroup(
                      child: Column(
                        spacing: 14,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            l10n.login_title,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: inkColor,
                            ),
                          ),
                          Text(
                            l10n.login_subtitle,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: secondaryText,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (isServerIncompatible)
                            const ServerCompatibilityAlert(),
                          HiikoTextField(
                            name: 'username',
                            label: l10n.email,
                            autofillHints: const [
                              AutofillHints.username,
                              AutofillHints.email,
                            ],
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            validator: FormBuilderValidators.required(),
                          ),
                          HiikoTextField(
                            name: 'password',
                            label: l10n.password,
                            isPassword: true,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => submit(),
                            validator: FormBuilderValidators.compose([
                              FormBuilderValidators.required(),
                              FormBuilderValidators.minLength(8),
                            ]),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: double.infinity,
                            child: HiikoButton(
                              primary: true,
                              large: true,
                              loading: loginState.isLoading,
                              disabled: isServerIncompatible,
                              onPressed: submit,
                              child: Flexible(
                                child: Text(
                                  l10n.login_cta,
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
                          const OAuthProviderButtons(),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              Text(
                                l10n.login_no_account,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontFamily: HiikoTokens.fontFamily,
                                  color: secondaryText,
                                ),
                              ),
                              GestureDetector(
                                onTap: loginState.isLoading
                                    ? null
                                    : () => context.push(
                                        AccountRoutes.register,
                                      ),
                                child: Text(
                                  l10n.login_create_one,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontWeight: FontWeight.w700,
                                    color: primaryColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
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
