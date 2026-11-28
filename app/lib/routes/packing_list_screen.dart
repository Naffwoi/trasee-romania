import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/soft_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';
import 'package:hiiko/util/packing/packing_list.dart';

/// Ce iau cu mine screen: interactive packing checklist driven by season,
/// duration, and altitude band with a dialable Salvamont footer.
class PackingListScreen extends StatefulWidget {
  const PackingListScreen({
    super.key,
    this.initialSeason,
    this.initialDuration,
    this.initialAltitude,
    this.onDialSalvamont,
  });

  final String? initialSeason;
  final String? initialDuration;
  final String? initialAltitude;

  /// Optional test seam overriding [dialPhone] for the Salvamont footer.
  @visibleForTesting
  final Future<bool> Function()? onDialSalvamont;

  @override
  State<PackingListScreen> createState() => _PackingListScreenState();
}

class _PackingListScreenState extends State<PackingListScreen> {
  late PackSeason _season;
  late PackDuration _duration;
  late PackAltitude _altitude;
  final Set<String> _checkedKeys = <String>{};

  @override
  void initState() {
    super.initState();
    _season =
        parsePackSeason(widget.initialSeason) ??
        defaultPackSeason(DateTime.now());
    _duration = parsePackDuration(widget.initialDuration) ?? PackDuration.day;
    _altitude = parsePackAltitude(widget.initialAltitude) ?? PackAltitude.mid;
  }

  Future<void> _dialSalvamont() async {
    final handler = widget.onDialSalvamont;
    if (handler != null) {
      await handler();
      return;
    }
    await dialPhone(kSalvamontNationalPhone);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final items = packingList(_season, _duration, _altitude);

    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      appBar: HiikoPageHeader(
        titleText: l10n.packing_title,
        backgroundColor: cs.surfaceContainerLow,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ChipGroupLabel(text: l10n.packing_season),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.packing_summer),
                      selected: _season == PackSeason.summer,
                      onSelected: (_) =>
                          setState(() => _season = PackSeason.summer),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_shoulder),
                      selected: _season == PackSeason.shoulder,
                      onSelected: (_) =>
                          setState(() => _season = PackSeason.shoulder),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_winter),
                      selected: _season == PackSeason.winter,
                      onSelected: (_) =>
                          setState(() => _season = PackSeason.winter),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _ChipGroupLabel(text: l10n.packing_duration),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.packing_hours),
                      selected: _duration == PackDuration.hours,
                      onSelected: (_) =>
                          setState(() => _duration = PackDuration.hours),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_day),
                      selected: _duration == PackDuration.day,
                      onSelected: (_) =>
                          setState(() => _duration = PackDuration.day),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_days),
                      selected: _duration == PackDuration.days,
                      onSelected: (_) =>
                          setState(() => _duration = PackDuration.days),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _ChipGroupLabel(text: l10n.packing_altitude),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(l10n.packing_low),
                      selected: _altitude == PackAltitude.low,
                      onSelected: (_) =>
                          setState(() => _altitude = PackAltitude.low),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_mid),
                      selected: _altitude == PackAltitude.mid,
                      onSelected: (_) =>
                          setState(() => _altitude = PackAltitude.mid),
                    ),
                    ChoiceChip(
                      label: Text(l10n.packing_high),
                      selected: _altitude == PackAltitude.high,
                      onSelected: (_) =>
                          setState(() => _altitude = PackAltitude.high),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: cs.outlineVariant.withValues(alpha: 0.45),
                    ),
                  CheckboxListTile(
                    value: _checkedKeys.contains(items[i].key),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _checkedKeys.add(items[i].key);
                        } else {
                          _checkedKeys.remove(items[i].key);
                        }
                      });
                    },
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(
                      items[i].label(l10n),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: cs.onSurface,
                        decoration: _checkedKeys.contains(items[i].key)
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          SoftCard(
            onTap: _dialSalvamont,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.phone_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.packing_footer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipGroupLabel extends StatelessWidget {
  const _ChipGroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
