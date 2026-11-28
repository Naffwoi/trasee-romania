import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/tour/post_tour_highlight_wizard_sheet.dart'
    show PostTourHighlightWizardSheet;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:maplibre/maplibre.dart' as ml;

Future<void> showNavPinHighlightSheet({
  required BuildContext context,
  required WidgetRef ref,
  required bool Function() isMounted,
  required AppLocalizations l10n,
  required String trailId,
  required ml.Geographic? geo,
  required double ele,
  required double? alongM,
  required bool ro,
}) async {
  if (geo == null) {
    ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: ToastType.error,
            icon: FontAwesomeIcons.locationDot,
            text: l10n.location_unavailable,
          ),
        );
    return;
  }

  final titleController = TextEditingController();
  final tipController = TextEditingController();
  var category = HighlightCategory.viewpoint;
  var submitting = false;
  String? tipError;

  try {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            final theme = Theme.of(sheetCtx);
            final tokens = OutdoorTokens.of(sheetCtx);
            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.add_location_alt_outlined,
                        size: 20,
                        color: tokens.statusInfo,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.postTourPinHighlightButton,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: l10n.close,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        onPressed: submitting
                            ? null
                            : () => Navigator.of(sheetCtx).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cat in HighlightCategory.values)
                        ChoiceChip(
                          label: Text(
                            PostTourHighlightWizardSheet.categoryLabel(
                              cat,
                              isRo: ro,
                            ),
                          ),
                          avatar: Icon(
                            PostTourHighlightWizardSheet.categoryIcon(cat),
                            size: 16,
                          ),
                          selected: category == cat,
                          onSelected: submitting
                              ? null
                              : (_) => setModalState(() => category = cat),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleController,
                    maxLength: 80,
                    enabled: !submitting,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: PostTourHighlightWizardSheet.categoryLabel(
                        category,
                        isRo: ro,
                      ),
                      counterText: '',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: tipController,
                    minLines: 2,
                    maxLines: 3,
                    maxLength: kMaxHighlightTipRunes,
                    enabled: !submitting,
                    onChanged: (_) {
                      if (tipError != null) {
                        setModalState(() => tipError = null);
                      }
                    },
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.trailHighlightTipHint,
                      errorText: tipError,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    key: const ValueKey('nav-pin-highlight-submit-btn'),
                    onPressed: submitting
                        ? null
                        : () async {
                            final tip = tipController.text.trim();
                            if (tip.isNotEmpty && !isValidHighlightTip(tip)) {
                              setModalState(
                                () => tipError = l10n.trailHighlightTipTooShort,
                              );
                              return;
                            }
                            setModalState(() => submitting = true);
                            try {
                              final title = titleController.text.trim();
                              final TrailHighlightsRepository repo = ref.read(
                                trailHighlightsRepositoryProvider,
                              );
                              await repo.addHighlight(
                                trailId: trailId,
                                category: category,
                                title: title.isEmpty
                                    ? PostTourHighlightWizardSheet
                                          .categoryLabel(category, isRo: ro)
                                    : title,
                                lat: geo.lat,
                                lon: geo.lon,
                                ele: ele,
                                alongTrackStartM: alongM,
                                tip: tip.isEmpty ? null : tip,
                                seasonTag: TrailSeasonFilter.fromMonth(
                                  DateTime.now().month,
                                ),
                              );
                              if (isMounted()) {
                                ref.invalidate(
                                  trailHighlightsProvider(trailId),
                                );
                                ref
                                    .read(toastProvider.notifier)
                                    .add(
                                      ToastMessage(
                                        type: ToastType.success,
                                        icon: FontAwesomeIcons.circleCheck,
                                        text:
                                            l10n.trailHighlightGpsVerifiedLabel,
                                      ),
                                    );
                              }
                              if (sheetCtx.mounted) {
                                Navigator.of(sheetCtx).pop();
                              }
                            } catch (_) {
                              if (sheetCtx.mounted) {
                                setModalState(() => submitting = false);
                              }
                              if (isMounted()) {
                                ref
                                    .read(toastProvider.notifier)
                                    .add(
                                      ToastMessage(
                                        type: ToastType.error,
                                        icon: FontAwesomeIcons
                                            .circleExclamation,
                                        text: l10n.something_went_wrong,
                                      ),
                                    );
                              }
                            }
                          },
                    child: submitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l10n.postTourHighlightsPublishButton),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  } finally {
    titleController.dispose();
    tipController.dispose();
  }
}
