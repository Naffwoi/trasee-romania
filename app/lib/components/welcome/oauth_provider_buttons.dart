import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/welcome/server_compatibility_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Renders an optional "or" divider followed by one button per OAuth2 provider
/// configured on the server — meant to sit below the Login button or inside
/// onboarding's account step. Renders nothing while loading, on fetch error,
/// or when the server has no providers configured.
///
/// Error toasts are emitted by the enclosing [LoginScreen] via
/// [authErrorMessage] so an OAuth failure never produces duplicate toasts.
class OAuthProviderButtons extends ConsumerStatefulWidget {
  const OAuthProviderButtons({
    super.key,
    this.showDivider = true,
    this.pill = false,
  });

  final bool showDivider;
  final bool pill;

  @override
  ConsumerState<OAuthProviderButtons> createState() =>
      _OAuthProviderButtonsState();
}

class _OAuthProviderButtonsState extends ConsumerState<OAuthProviderButtons> {
  // Tracks which provider button triggered the in-flight login, so only that
  // button shows a spinner while the others are simply disabled.
  String? _pendingProviderName;

  @override
  Widget build(BuildContext context) {
    final authMethods = ref.watch(authMethodsProvider);
    final authState = ref.watch(authProvider);
    final isServerIncompatible = ref.watch(selectedServerIncompatibleProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final dividerColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final mutedText = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;

    ref.listen(authProvider, (previous, next) {
      next.whenOrNull(
        error: (_, _) {
          if (_pendingProviderName != null) {
            setState(() => _pendingProviderName = null);
          }
        },
        data: (_) => _pendingProviderName = null,
      );
    });

    return authMethods.when(
      data: (methods) {
        final list = methods.oauthProviders;
        if (list.isEmpty || isServerIncompatible) {
          return const SizedBox.shrink();
        }
        return AnimatedSize(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showDivider) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: Divider(color: dividerColor)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        AppLocalizations.of(context)!.or,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w600,
                          color: mutedText,
                        ),
                      ),
                    ),
                    Expanded(child: Divider(color: dividerColor)),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              for (var i = 0; i < list.length; i++) ...[
                HiikoButton(
                  secondary: true,
                  pill: widget.pill,
                  loading:
                      authState.isLoading &&
                      _pendingProviderName == list[i].name,
                  disabled:
                      authState.isLoading &&
                      _pendingProviderName != list[i].name,
                  onPressed: () {
                    setState(() => _pendingProviderName = list[i].name);
                    ref.read(authProvider.notifier).loginWithOAuth(list[i]);
                  },
                  child: Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (list[i].img != null) ...[
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(16),
                              ),
                              color: HiikoTokens.surface,
                              border: Border.all(color: dividerColor),
                            ),
                            child: _ProviderIcon(list[i].img!),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Flexible(
                          child: Text(
                            list[i].displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontWeight: FontWeight.w600,
                              color: inkColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (i < list.length - 1) const SizedBox(height: 12),
              ],
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

/// Decodes an OAuth provider's base64 data-URL logo (SVG or raster) for
/// display. PocketBase serves provider icons as SVGs, so [SvgPicture.memory]
/// is the common path; raster falls back to [Image.memory].
class _ProviderIcon extends StatelessWidget {
  final String dataUrl;

  const _ProviderIcon(this.dataUrl);

  static final _dataUrlPattern = RegExp(r'^data:([^;]+);base64,(.*)$');

  @override
  Widget build(BuildContext context) {
    final match = _dataUrlPattern.firstMatch(dataUrl);
    if (match == null) return const SizedBox(width: 20, height: 20);

    final mimeType = match.group(1)!;
    final bytes = base64Decode(match.group(2)!);

    if (mimeType.contains('svg')) {
      return SvgPicture.memory(bytes, width: 20, height: 20);
    }
    return Image.memory(bytes, width: 20, height: 20);
  }
}
