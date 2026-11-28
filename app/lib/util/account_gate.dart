import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/util/account_routes.dart';

/// Signature of [requireAccount], exposed as a provider seam so widget tests
/// can override the account gate without mounting the sign-in sheet or router.
typedef AccountGateFn =
    Future<bool> Function(
      BuildContext context,
      WidgetRef ref,
      AccountReason reason,
    );

/// Plain Riverpod provider (no codegen) defaulting to [requireAccount].
final accountGateProvider = Provider<AccountGateFn>((ref) => requireAccount);

/// Why the user is asked to sign in; picks the explanation text.
enum AccountReason { publish, like, follow, createGroup, collections, community }

String _reasonText(AppLocalizations l10n, AccountReason reason) =>
    switch (reason) {
      AccountReason.publish => l10n.account_needed_publish,
      AccountReason.like => l10n.account_needed_like,
      AccountReason.follow => l10n.account_needed_follow,
      AccountReason.createGroup => l10n.account_needed_group,
      AccountReason.collections => l10n.account_needed_collections,
      AccountReason.community => l10n.account_needed_community,
    };

bool _isAccountReady(ProviderContainer container) =>
    container.read(authProvider).value != null &&
    container.read(pendingConsentsProvider).isEmpty;

/// Pushes [location] on [router] and completes once that route pops, even if a
/// `refreshListenable` rebuild (e.g. auth or pending-consent state changing
/// while the screen is open) replaced GoRouter's internal `ImperativeRouteMatch`
/// completer (flutter/flutter#128122).
Future<void> _pushAndAwaitPop(GoRouter router, String location) {
  final targetPath = Uri.parse(location).path;
  final completer = Completer<void>();
  var sawRoute = false;

  void onRouteChange() {
    final hasRoute = router.routerDelegate.currentConfiguration.matches.any(
      (m) => m.matchedLocation == targetPath,
    );
    if (hasRoute) {
      sawRoute = true;
    } else if (sawRoute && !completer.isCompleted) {
      router.routerDelegate.removeListener(onRouteChange);
      completer.complete();
    }
  }

  router.routerDelegate.addListener(onRouteChange);
  router.push<Object?>(location).whenComplete(() {
    router.routerDelegate.removeListener(onRouteChange);
    if (!completer.isCompleted) {
      completer.complete();
    }
  });
  return completer.future;
}

Future<void> _pushRouteAndAwaitPop(BuildContext context, String location) async {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    await _pushAndAwaitPop(router, location);
  } else {
    await Navigator.of(context).pushNamed(location);
  }
}

Future<bool> _resolvePendingConsents(
  BuildContext context,
  ProviderContainer container,
) async {
  if (!context.mounted) return _isAccountReady(container);
  await _pushRouteAndAwaitPop(context, AccountRoutes.consent);
  return _isAccountReady(container);
}

/// Returns true when the user is signed in with no pending legal consents
/// (immediately) or completes sign-in / registration / consent from the
/// prompt; false when they dismiss or sign out.
Future<bool> requireAccount(
  BuildContext context,
  WidgetRef ref,
  AccountReason reason,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final current = ref.read(authProvider);
  UserEntity? signedInUser = current.value;
  if (signedInUser == null && current.isLoading && !current.hasValue) {
    try {
      signedInUser = await ref.read(authProvider.future);
    } catch (_) {
      // Fall through to the sign-in prompt if auth failed to load.
    }
    if (!context.mounted) {
      return false;
    }
  }

  if (signedInUser != null) {
    if (container.read(pendingConsentsProvider).isEmpty) {
      return true;
    }
    return _resolvePendingConsents(context, container);
  }

  String? targetRoute;

  final proceed = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      return Consumer(
        builder: (sheetContext, sheetRef, _) {
          final l10n = AppLocalizations.of(sheetContext)!;
          final theme = Theme.of(sheetContext);
          final signupDisabled = sheetRef.watch(
            authMethodsProvider.select((m) => m.value?.signupDisabled ?? false),
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              24 + MediaQuery.paddingOf(sheetContext).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.account_needed_title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  _reasonText(l10n, reason),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (!signupDisabled) ...[
                  HiikoButton(
                    primary: true,
                    onPressed: () {
                      targetRoute = '${AccountRoutes.register}?gate=1';
                      Navigator.of(sheetContext).pop(true);
                    },
                    child: Text(l10n.welcome_create_account),
                  ),
                  const SizedBox(height: 12),
                ],
                HiikoButton(
                  primary: signupDisabled,
                  secondary: !signupDisabled,
                  onPressed: () {
                    targetRoute = '${AccountRoutes.login}?gate=1';
                    Navigator.of(sheetContext).pop(true);
                  },
                  child: Text(l10n.welcome_sign_in),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                  child: Text(l10n.account_not_now),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  if (proceed != true || targetRoute == null) {
    return false;
  }

  if (!context.mounted) return _isAccountReady(container);

  await _pushRouteAndAwaitPop(context, targetRoute!);

  if (container.read(authProvider).value == null) {
    return false;
  }
  if (container.read(pendingConsentsProvider).isNotEmpty) {
    return _resolvePendingConsents(context, container);
  }
  return true;
}
