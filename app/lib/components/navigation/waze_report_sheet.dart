import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/live/exif_photo_verifier.dart';

class WazeReportSubmission {
  const WazeReportSubmission({
    required this.category,
    required this.note,
    this.photoJpegBytes,
    this.photoVerified = false,
  });

  final TrailReportCategory category;
  final String note;
  final Uint8List? photoJpegBytes;
  final bool photoVerified;
}

Future<WazeReportSubmission?> showWazeReportSheet(
  BuildContext context, {
  bool isRo = true,
  double? userLat,
  double? userLon,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<WazeReportSubmission>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? HiikoTokens.darkSurface : HiikoTokens.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => WazeReportSheet(
      isRo: isRo,
      userLat: userLat,
      userLon: userLon,
    ),
  );
}

/// Delegates to hiiko's non-SOS-red [reportCategoryAccentColor] so external
/// callers keep compiling while never rendering SOS red on community reports.
Color categoryAccentColor(
  TrailReportCategory category, {
  bool isDark = false,
}) => reportCategoryAccentColor(category, isDark: isDark);

/// Delegates to [reportCategoryIconData] (Material line/rounded icons only).
IconData categoryIcon(TrailReportCategory category) =>
    reportCategoryIconData(category);

String reportCategoryLabel(
  AppLocalizations l10n,
  TrailReportCategory category,
) => switch (category) {
  TrailReportCategory.bear => l10n.report_kind_bear,
  TrailReportCategory.deer => l10n.report_kind_deer,
  TrailReportCategory.shepherdDogs => l10n.report_kind_dogs,
  TrailReportCategory.iceMud => l10n.report_kind_ice_mud,
  TrailReportCategory.fallenTreeTerrain => l10n.report_kind_fallen_tree,
  TrailReportCategory.snow => l10n.report_kind_snow,
  TrailReportCategory.spring => l10n.report_kind_spring,
  TrailReportCategory.viewpoint => l10n.report_kind_viewpoint,
  TrailReportCategory.shelter => l10n.report_kind_shelter,
};

const List<TrailReportCategory> _kReportBoardOrder = [
  TrailReportCategory.bear,
  TrailReportCategory.deer,
  TrailReportCategory.shepherdDogs,
  TrailReportCategory.iceMud,
  TrailReportCategory.fallenTreeTerrain,
  TrailReportCategory.snow,
  TrailReportCategory.spring,
  TrailReportCategory.viewpoint,
  TrailReportCategory.shelter,
];

AppLocalizations _resolveReportL10n(
  BuildContext context, {
  required bool preferRo,
}) {
  final existing = AppLocalizations.of(context);
  if (existing != null) return existing;
  if (!preferRo) return lookupAppLocalizations(const Locale('en'));
  return lookupAppLocalizations(const Locale('ro'));
}

class WazeReportSheet extends StatefulWidget {
  const WazeReportSheet({
    super.key,
    this.isRo = true,
    this.userLat,
    this.userLon,
  });

  final bool isRo;
  final double? userLat;
  final double? userLon;

  @override
  State<WazeReportSheet> createState() => _WazeReportSheetState();
}

class _WazeReportSheetState extends State<WazeReportSheet> {
  final TextEditingController _noteController = TextEditingController();
  TrailReportCategory? _selectedCategory;
  Uint8List? _photoJpegBytes;
  bool _photoVerified = false;
  bool _photoBusy = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickAndSanitizePhoto(ImageSource source) async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    try {
      final picked = await ImagePicker().pickImage(source: source);
      if (picked == null) return;
      final rawBytes = await picked.readAsBytes();
      final sanitized = await verifyAndStripReportPhotoBytes(
        rawBytes: rawBytes,
        pinLat: widget.userLat ?? 0.0,
        pinLon: widget.userLon ?? 0.0,
      );
      try {
        await File(picked.path).delete();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _photoJpegBytes = sanitized.strippedJpegBytes;
        _photoVerified = sanitized.photoVerified;
      });
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  void _toggleCategory(TrailReportCategory category) {
    setState(() {
      _selectedCategory = _selectedCategory == category ? null : category;
    });
  }

  void _submitCategory(TrailReportCategory category) {
    Navigator.of(context).pop(
      WazeReportSubmission(
        category: category,
        note: _noteController.text.trim(),
        photoJpegBytes: _photoJpegBytes,
        photoVerified: _photoVerified,
      ),
    );
  }

  void _handleLongPress(TrailReportCategory category) {
    HapticFeedback.mediumImpact();
    _submitCategory(category);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = _resolveReportL10n(context, preferRo: widget.isRo);
    final effectiveIsRo =
        AppLocalizations.of(context)?.localeName.toLowerCase().startsWith(
          'ro',
        ) ??
        widget.isRo;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final selected = _selectedCategory;

    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final surfaceElevated = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final verifiedColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final textScale = MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
    final tileExtent =
        (106.0 + (textScale - 1.0).clamp(0.0, 1.0) * 34.0).ceilToDouble();

    Color? submitBg;
    Color? submitFg;
    if (selected != null) {
      final selPalette = reportCategoryPalette(selected, isDark: isDark);
      submitBg = selPalette.fg;
      submitFg = isDark
          ? (isReportCategoryHazard(selected)
                ? HiikoTokens.darkDangerBg
                : HiikoTokens.darkOnPrimary)
          : Colors.white;
    }

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 10,
        bottom: 16 + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.report_title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.report_subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.close,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, size: 20, color: ink),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              itemCount: _kReportBoardOrder.length,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                mainAxisExtent: tileExtent,
              ),
              itemBuilder: (context, index) => _buildTile(
                context,
                _kReportBoardOrder[index],
                l10n,
                isDark: isDark,
                isRo: effectiveIsRo,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.report_note_label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: _noteController,
                    maxLength: 160,
                    maxLines: 1,
                    textInputAction: TextInputAction.done,
                    style: theme.textTheme.bodySmall?.copyWith(color: ink),
                    decoration: InputDecoration(
                      isDense: true,
                      counterText: '',
                      hintText: l10n.report_note_hint,
                      hintStyle: theme.textTheme.bodySmall?.copyWith(
                        color: textSecondary,
                      ),
                      filled: true,
                      fillColor: surfaceElevated,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? HiikoTokens.darkPrimary
                              : HiikoTokens.forest,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _RoundPhotoButton(
                  buttonKey: const ValueKey('waze-photo-camera-btn'),
                  icon: Icons.photo_camera_outlined,
                  tooltip: l10n.report_take_photo,
                  isDark: isDark,
                  onPressed: _photoBusy
                      ? null
                      : () => _pickAndSanitizePhoto(ImageSource.camera),
                ),
                const SizedBox(width: 6),
                _RoundPhotoButton(
                  buttonKey: const ValueKey('waze-photo-gallery-btn'),
                  icon: Icons.photo_library_outlined,
                  tooltip: l10n.report_gallery,
                  isDark: isDark,
                  onPressed: _photoBusy
                      ? null
                      : () => _pickAndSanitizePhoto(ImageSource.gallery),
                ),
              ],
            ),
            if (_photoJpegBytes != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _photoJpegBytes!,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _photoVerified
                              ? l10n.waze_photo_verified
                              : l10n.waze_photo_exif_stripped,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: _photoVerified ? verifiedColor : ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${(_photoJpegBytes!.length / 1024).round()} KB · JPEG',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 10.5,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l10n.delete,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _photoJpegBytes = null;
                      _photoVerified = false;
                    }),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: textSecondary,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const ValueKey('waze-report-submit-btn'),
                onPressed: selected == null
                    ? null
                    : () => _submitCategory(selected),
                style: FilledButton.styleFrom(
                  backgroundColor: submitBg,
                  foregroundColor: submitFg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  selected == null
                      ? l10n.report_pick_first
                      : l10n.report_send(reportCategoryLabel(l10n, selected)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.report_hold_hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.cloud_done_outlined,
                  size: 14,
                  color: textSecondary,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    l10n.report_offline_queue_hint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(
    BuildContext context,
    TrailReportCategory cat,
    AppLocalizations l10n, {
    required bool isDark,
    required bool isRo,
  }) {
    final theme = Theme.of(context);
    final palette = reportCategoryPalette(cat, isDark: isDark);
    final isSelected = _selectedCategory == cat;
    final label = reportCategoryLabel(l10n, cat);
    final ttlLabel = cat.isPermanent
        ? l10n.report_ttl_permanent
        : cat.ttlBadgeLabel(isRo: isRo);

    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final tileBg = isSelected
        ? palette.bg
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final borderColor = isSelected
        ? palette.fg
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final badgeBg = isSelected
        ? palette.fg.withValues(alpha: isDark ? 0.22 : 0.14)
        : palette.bg;

    return Semantics(
      button: true,
      selected: isSelected,
      toggled: isSelected,
      label: '$label, $ttlLabel',
      child: Material(
        color: tileBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor, width: isSelected ? 1.8 : 1),
        ),
        child: InkWell(
          key: ValueKey('waze-cat-${cat.apiValue}'),
          onTap: () => _toggleCategory(cat),
          onLongPress: () => _handleLongPress(cat),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ReportCategoryIcon(
                  category: cat,
                  size: 18,
                  wellSize: 30,
                  isDark: isDark,
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      height: 1.12,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? palette.fg : ink,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    ttlLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HiikoTokens.numbers.merge(
                      theme.textTheme.labelSmall?.copyWith(
                        fontSize: 9.5,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        color: palette.fg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundPhotoButton extends StatelessWidget {
  const _RoundPhotoButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final bool isDark;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong;
    final bg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final fg = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20, color: fg),
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        shape: const CircleBorder(),
        side: BorderSide(color: border),
        backgroundColor: bg,
      ),
    );
  }
}
