import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Returns true when [err] represents an HTTP 401 response (either directly
/// via [DioException] or wrapped in [RegionCatalogException]).
bool isUnauthorizedError(Object err) {
  final Object target =
      err is RegionCatalogException && err.cause != null ? err.cause! : err;
  if (target is DioException) {
    return target.response?.statusCode == 401;
  }
  return false;
}

/// Maps [err] to a plain, user-friendly localized message without exposing
/// raw exception classes, stack traces, or developer URLs.
String friendlyErrorMessage(Object err, AppLocalizations l10n) {
  final Object target =
      err is RegionCatalogException && err.cause != null ? err.cause! : err;

  if (target is DioException) {
    if (target.type == DioExceptionType.connectionError ||
        target.type == DioExceptionType.connectionTimeout ||
        target.type == DioExceptionType.receiveTimeout ||
        target.type == DioExceptionType.sendTimeout ||
        target.error is SocketException) {
      return l10n.error_network_friendly;
    }
    if (err is RegionCatalogException) {
      if (target.response?.statusCode == 401) {
        return l10n.error_offline_maps_auth_required;
      }
      return l10n.error_offline_maps_load_failed;
    }
    return l10n.error_generic_friendly;
  }

  if (target is SocketException) {
    return l10n.error_network_friendly;
  }
  if (err is RegionCatalogException) {
    return l10n.error_offline_maps_load_failed;
  }
  return l10n.error_generic_friendly;
}

class HiikoError extends StatelessWidget {
  final Object err;
  final StackTrace? stack;
  final String? title;
  final String? message;
  final VoidCallback? onRetry;
  final String? retryLabel;
  final String? primaryActionLabel;
  final VoidCallback? onPrimaryAction;

  const HiikoError({
    super.key,
    required this.err,
    this.stack,
    this.title,
    this.message,
    this.onRetry,
    this.retryLabel,
    this.primaryActionLabel,
    this.onPrimaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context)!;
    final isAuthError = isUnauthorizedError(err);

    final wellBg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final iconColor = isDark ? HiikoTokens.cabinet : HiikoTokens.forest;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong;

    final resolvedTitle = title ?? l10n.something_went_wrong;
    final resolvedMessage = message ?? friendlyErrorMessage(err, l10n);
    final hasPrimary = primaryActionLabel != null && onPrimaryAction != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.hasBoundedHeight
                  ? (constraints.maxHeight - 40).clamp(0.0, double.infinity)
                  : 0.0,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: wellBg,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        isAuthError
                            ? Icons.lock_outline_rounded
                            : Icons.cloud_off_rounded,
                        color: iconColor,
                        size: 24,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      resolvedTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      resolvedMessage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 14,
                        color: secondary,
                        height: 1.4,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (hasPrimary || onRetry != null) ...[
                      const SizedBox(height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.center,
                        children: [
                          if (hasPrimary)
                            FilledButton(
                              key: const ValueKey('hiiko-error-primary-btn'),
                              onPressed: onPrimaryAction,
                              style: FilledButton.styleFrom(
                                backgroundColor: HiikoTokens.forest,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                ),
                                shape: const StadiumBorder(),
                                textStyle: const TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              child: Text(primaryActionLabel!),
                            ),
                          if (onRetry != null)
                            hasPrimary
                                ? OutlinedButton(
                                    key: const ValueKey(
                                      'hiiko-error-retry-btn',
                                    ),
                                    onPressed: onRetry,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: ink,
                                      side: BorderSide(color: border),
                                      minimumSize: const Size(0, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      shape: const StadiumBorder(),
                                      textStyle: const TextStyle(
                                        fontFamily: HiikoTokens.fontFamily,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    child: Text(retryLabel ?? l10n.error_retry),
                                  )
                                : FilledButton(
                                    key: const ValueKey(
                                      'hiiko-error-retry-btn',
                                    ),
                                    onPressed: onRetry,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: HiikoTokens.forest,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      shape: const StadiumBorder(),
                                      textStyle: const TextStyle(
                                        fontFamily: HiikoTokens.fontFamily,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    child: Text(retryLabel ?? l10n.error_retry),
                                  ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
