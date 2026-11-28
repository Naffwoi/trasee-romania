import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/notifications/notification_providers.dart';
import 'package:hiiko/util/account_gate.dart';

/// Header bell button opening `/notifications`, showing an unread dot when
/// [unreadNotificationCountProvider] is positive and gating guests via
/// [accountGateProvider].
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key, this.onDarkOverlay = false});

  /// When true, renders white foreground and subtle dark-overlay ring so the
  /// bell stays legible over full-bleed Reels photos.
  final bool onDarkOverlay;

  Future<void> _onTap(BuildContext context, WidgetRef ref) async {
    final isGuest = ref.read(authProvider).value == null;
    final hasPendingConsents = ref.read(pendingConsentsProvider).isNotEmpty;
    if (isGuest || hasPendingConsents) {
      final allowed = await ref.read(accountGateProvider)(
        context,
        ref,
        AccountReason.community,
      );
      if (!allowed || !context.mounted) return;
    }
    context.push('/notifications');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final unreadCount = ref.watch(unreadNotificationCountProvider).value ?? 0;
    final hasUnread = unreadCount > 0;
    final semanticLabel = hasUnread
        ? '${l10n.notifications_title} ($unreadCount)'
        : l10n.notifications_title;

    return Semantics(
      label: semanticLabel,
      button: true,
      child: SizedBox(
        width: 42,
        height: 42,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                  backgroundColor: onDarkOverlay
                      ? Colors.black.withValues(alpha: 0.25)
                      : null,
                  foregroundColor: onDarkOverlay ? Colors.white : null,
                  side: BorderSide(
                    color: onDarkOverlay
                        ? Colors.white.withValues(alpha: 0.35)
                        : scheme.outlineVariant,
                  ),
                ),
                onPressed: () => _onTap(context, ref),
                child: Icon(
                  Icons.notifications_none,
                  size: 20,
                  color: onDarkOverlay ? Colors.white : null,
                ),
              ),
            ),
            if (hasUnread)
              Positioned(
                top: 4,
                right: 4,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('notification-bell-dot'),
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: scheme.error,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
