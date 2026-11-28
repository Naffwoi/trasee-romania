import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/actions/import_trail_file.dart';
import 'package:hiiko/actions/new_hike_actions.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/plus_menu_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ActivitySportMode;

class TrailSourceSelectScreen extends ConsumerStatefulWidget {
  const TrailSourceSelectScreen({super.key});

  @override
  ConsumerState<TrailSourceSelectScreen> createState() =>
      _TrailSourceSelectScreenState();
}

class _TrailSourceSelectScreenState
    extends ConsumerState<TrailSourceSelectScreen> {
  bool _importLoading = false;
  bool _plannerLoading = false;
  bool _recorderLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _takePendingImport();
    });
  }

  /// Imports a file the OS handed to the app ("Open with" or the share sheet),
  /// parked in [pendingTrailImportProvider] by main.dart. Runs on first build
  /// for a cold start and from the listener in [build] when the file arrives
  /// while this screen is already open.
  void _takePendingImport() {
    // Only the visible instance: another one may sit further down the stack.
    if (_importLoading || !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    final path = ref.read(pendingTrailImportProvider.notifier).take();
    if (path == null) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    _importFile(path, p.basename(path), l10n);
  }

  Future<void> _importFile(
    String path,
    String name,
    AppLocalizations l10n,
  ) async {
    setState(() => _importLoading = true);
    try {
      if (!mounted) return;
      await importTrailFile(
        ref: ref,
        path: path,
        name: name,
        navContext: context,
        l10n: l10n,
      );
    } finally {
      if (mounted) setState(() => _importLoading = false);
    }
  }

  Future<void> _handleSelect(PlusMenuAction action) async {
    if (_importLoading || _plannerLoading || _recorderLoading) return;
    switch (action) {
      case PlusMenuAction.record:
        await startRecording(
          context,
          ref,
          onLoadingChanged: (loading) {
            if (mounted) setState(() => _recorderLoading = loading);
          },
        );
      case PlusMenuAction.draw:
        await openPlanner(
          context,
          ref,
          onLoadingChanged: (loading) {
            if (mounted) setState(() => _plannerLoading = loading);
          },
        );
      case PlusMenuAction.group:
        await openGlobalGroupSheet(context, ref);
      case PlusMenuAction.importFile:
        await pickAndImportTrailFile(
          context,
          ref,
          onLoadingChanged: (loading) {
            if (mounted) setState(() => _importLoading = loading);
          },
        );
    }
  }

  PlusMenuAction? get _loadingAction {
    if (_recorderLoading) return PlusMenuAction.record;
    if (_plannerLoading) return PlusMenuAction.draw;
    if (_importLoading) return PlusMenuAction.importFile;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final canvasColor = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkBackground : HiikoTokens.sage);
    final cardSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);

    // Deferred: [_takePendingImport] clears the provider, which must not
    // happen while it is still notifying its listeners.
    ref.listen<String?>(pendingTrailImportProvider, (_, next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _takePendingImport();
      });
    });

    final busy = _importLoading || _plannerLoading || _recorderLoading;
    final selectedSportMode = ref.watch(preferredSportModeProvider);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: HiikoPageHeader(
        backgroundColor: canvasColor,
        titleText: l10n.plus_title,
        automaticallyImplyLeading: false,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _SportModeSelector(
              selectedMode: selectedSportMode,
              enabled: !busy,
              onSelect: (mode) {
                unawaited(
                  ref
                      .read(smartOutdoorPrefsProvider.notifier)
                      .setPreferredSportMode(mode),
                );
              },
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cardSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: borderColor,
                  width: tokens.borderWidth,
                ),
              ),
              child: PlusMenuList(
                busy: busy,
                loadingAction: _loadingAction,
                onSelect: _handleSelect,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SportModeSelector extends StatelessWidget {
  const _SportModeSelector({
    required this.selectedMode,
    required this.enabled,
    required this.onSelect,
  });

  final ActivitySportMode selectedMode;
  final bool enabled;
  final ValueChanged<ActivitySportMode> onSelect;

  static String _labelFor(AppLocalizations l10n, ActivitySportMode mode) =>
      switch (mode) {
        ActivitySportMode.hiking => l10n.winterSportHiking,
        ActivitySportMode.skiTouring => l10n.winterSportSkiTouring,
        ActivitySportMode.alpineSki => l10n.winterSportAlpineSki,
        ActivitySportMode.snowboard => l10n.winterSportSnowboard,
        ActivitySportMode.snowshoe => l10n.winterSportSnowshoe,
      };

  static IconData _iconFor(ActivitySportMode mode) => switch (mode) {
    ActivitySportMode.hiking => Icons.hiking_rounded,
    ActivitySportMode.skiTouring => Icons.terrain_rounded,
    ActivitySportMode.alpineSki => Icons.downhill_skiing_rounded,
    ActivitySportMode.snowboard => Icons.snowboarding_rounded,
    ActivitySportMode.snowshoe => Icons.snowshoeing_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final cardSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final inkSecondary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final accentPrimary = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final onAccentPrimary = tokens.isSunMode
        ? Colors.white
        : (isDark ? HiikoTokens.darkOnPrimary : Colors.white);

    return Column(
      key: const ValueKey('trail-source-sport-mode-selector'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            l10n.winterSportModeLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              fontFamily: HiikoTokens.fontFamily,
              color: inkSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < ActivitySportMode.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Builder(
                  builder: (context) {
                    final mode = ActivitySportMode.values[i];
                    final isSelected = mode == selectedMode;
                    return ChoiceChip(
                      key: ValueKey('sport-mode-chip-${mode.name}'),
                      selected: isSelected,
                      showCheckmark: false,
                      avatar: Icon(
                        _iconFor(mode),
                        size: 16,
                        color: isSelected ? onAccentPrimary : inkSecondary,
                      ),
                      label: Text(_labelFor(l10n, mode)),
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: isSelected ? onAccentPrimary : inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      selectedColor: accentPrimary,
                      backgroundColor: cardSurface,
                      side: BorderSide(
                        color: isSelected ? accentPrimary : borderColor,
                        width: tokens.borderWidth,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      onSelected: enabled ? (_) => onSelect(mode) : null,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
