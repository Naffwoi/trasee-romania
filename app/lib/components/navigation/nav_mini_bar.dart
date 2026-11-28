import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/sos/sos_controller.dart' show mySosProvider;
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';

/// One line of text at 14 sp plus vertical padding: the same height as the
/// navigation controls, so the bar reads as part of the same system and
/// costs the content below only 44 px.
const double kNavMiniBarHeight = 44;

/// The SOS red already used by NavRightControlsColumn.
const Color kNavMiniBarSosColor = Color(0xFFC8261B);

/// True while the phone's own SOS is active. Separate provider so widget
/// tests can override it without building the SOS controller.
final navMiniBarSosActiveProvider = Provider<bool>(
  (ref) => ref.watch(mySosProvider).active != null,
);

/// The bar text. [meters] is remaining (navigation) or walked (recording).
String miniBarLabel(
  AppLocalizations l10n,
  ActiveNavSession? session,
  double? meters,
) {
  final km = meters == null || !meters.isFinite || meters < 0
      ? null
      : NumberFormat('0.0', l10n.localeName).format(meters / 1000);
  if (session == null || km == null) return l10n.nav_mini_bar_return;
  if (session.isRecordingOnly) return l10n.nav_mini_bar_recording(km);
  if (session.trailName.isEmpty) return l10n.nav_mini_bar_return;
  return l10n.nav_mini_bar(session.trailName, km);
}

/// Shown above everything while the hike is minimised. Mounted by
/// ActiveNavigationHost in the root builder, which has no Overlay: no
/// Tooltip here.
class NavMiniBar extends ConsumerWidget {
  const NavMiniBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final host = ref.read(activeNavigationHostProvider.notifier);
    final sos = ref.watch(navMiniBarSosActiveProvider);
    final background = sos ? kNavMiniBarSosColor : theme.colorScheme.primary;
    final foreground = sos ? Colors.white : theme.colorScheme.onPrimary;
    final topInset = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        key: const ValueKey('nav-mini-bar'),
        color: background,
        elevation: 2,
        child: InkWell(
          onTap: host.show,
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: SizedBox(
              height: kNavMiniBarHeight,
              child: ValueListenableBuilder<ActiveNavSession?>(
                valueListenable: host.sessionListenable,
                builder: (context, session, _) =>
                    ValueListenableBuilder<ActiveNavigationSessionHandle?>(
                      valueListenable: host.handleListenable,
                      builder: (context, handle, _) => _withDistance(
                        handle,
                        (meters) => _row(
                          l10n,
                          theme,
                          foreground,
                          sos,
                          miniBarLabel(l10n, session, meters),
                        ),
                      ),
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _withDistance(
    ActiveNavigationSessionHandle? handle,
    Widget Function(double? meters) build,
  ) {
    final listenable = handle?.miniBarDistanceM;
    if (listenable == null) return build(null);
    return ValueListenableBuilder<double?>(
      valueListenable: listenable,
      builder: (_, meters, _) => build(meters),
    );
  }

  Widget _row(
    AppLocalizations l10n,
    ThemeData theme,
    Color foreground,
    bool sos,
    String label,
  ) {
    final returnLabel = l10n.nav_mini_bar_return;
    final style = theme.textTheme.titleSmall?.copyWith(color: foreground);
    return Semantics(
      container: true,
      button: true,
      label: label == returnLabel ? returnLabel : '$label. $returnLabel',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(sos ? Icons.sos : Icons.hiking, color: foreground, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            if (label != returnLabel) ...[
              const SizedBox(width: 8),
              Text(
                returnLabel,
                maxLines: 1,
                style: style?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
            Icon(Icons.chevron_right, color: foreground, size: 20),
          ],
        ),
      ),
    );
  }
}

/// Round icon-only button on the navigation screen, above the right
/// controls column: hides the hike and opens the main map.
class NavMinimiseMapButton extends ConsumerWidget {
  const NavMinimiseMapButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final surfaceBg = theme.colorScheme.surface.withValues(alpha: 0.94);
    return IconButton(
      key: const ValueKey('nav-minimise-btn'),
      tooltip: l10n.nav_minimize_map,
      style: IconButton.styleFrom(
        backgroundColor: surfaceBg,
        side: BorderSide(
          color: theme.colorScheme.outline.withValues(alpha: 0.55),
        ),
        minimumSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
        fixedSize: const Size(kNavControlButtonSize, kNavControlButtonSize),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
      icon: Icon(Icons.map_outlined, color: theme.colorScheme.onSurface),
      onPressed: () =>
          ref.read(activeNavigationHostProvider.notifier).minimise(),
    );
  }
}
