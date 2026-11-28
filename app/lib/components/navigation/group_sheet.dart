import 'dart:math' as math;

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart'
    show kOfflineGroupCodeAlphabet;
import 'package:hiiko/services/group_session_store.dart'
    show GroupErrorKind, classifyGroupError;
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/theme/colors.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/live/eta_to_me.dart';

/// Accepts legacy 6-character and new 8-character group invite codes using the
/// unambiguous alphabet `A-H, J-N, P-Z, 2-9`.
final RegExp kValidGroupCodeRegex = RegExp(
  r'^[A-HJ-NP-Z2-9]{6}([A-HJ-NP-Z2-9]{2})?$',
);

/// Strips whitespace and uppercases user-typed group codes (e.g. `"k7p4 2x9m"`
/// -> `"K7P42X9M"`).
String normalizeGroupCodeInput(String raw) =>
    raw.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Formats an 8-character group code as `XXXX XXXX` (4+4), preserving legacy
/// 6-character codes as-is.
String formatGroupCode(String raw) {
  final clean = normalizeGroupCodeInput(raw);
  if (clean.length == 8) {
    return '${clean.substring(0, 4)} ${clean.substring(4)}';
  }
  return clean;
}

/// Generates an unambiguous 8-character uppercase group code for offline group
/// creation.
String generateOfflineGroupCode8({math.Random? random}) {
  final rng = random ?? math.Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < 8; i++) {
    sb.write(
      kOfflineGroupCodeAlphabet[rng.nextInt(kOfflineGroupCodeAlphabet.length)],
    );
  }
  return sb.toString();
}

Color parseGroupHexColor(String? rawHex) {
  if (rawHex == null) return AppColors.primaryLight;
  final cleaned = rawHex.trim().replaceFirst('#', '');
  if (cleaned.length == 6) {
    final parsed = int.tryParse('FF$cleaned', radix: 16);
    if (parsed != null) return Color(parsed);
  } else if (cleaned.length == 8) {
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed != null) return Color(parsed);
  }
  return AppColors.primaryLight;
}

Locale _fallbackLocale(bool isRo) {
  if (isRo) return const Locale('ro');
  return const Locale('en');
}

String _fmtMeters(double meters) {
  if (!meters.isFinite || meters <= 0.0) return '0 m';
  return formatDistance(meters);
}

const Color _kGroupNearGreen = HiikoTokens.safe;
const Color _kGroupAlertRed = Color(0xFFDC2626);

/// A member not heard from for this many minutes is drawn grey.
const int kGroupMemberGreyAfterMin = 3;

({String text, Color? color}) _describeMemberStatus({
  required AppLocalizations l10n,
  required GroupMemberModel member,
  double? userAlongTrackM,
  ml.Geographic? userPos,
}) {
  if (member.isSelf) {
    return (text: l10n.group_you_label, color: null);
  }
  if (member.offTrail) {
    return (text: l10n.group_member_off_trail, color: _kGroupAlertRed);
  }
  final memberAlong = member.alongTrackM;
  if (userAlongTrackM != null &&
      userAlongTrackM.isFinite &&
      memberAlong != null &&
      memberAlong.isFinite) {
    final delta = memberAlong - userAlongTrackM;
    if (delta.abs() < 50.0) {
      return (
        text: l10n.group_member_with_you(_fmtMeters(delta.abs())),
        color: _kGroupNearGreen,
      );
    }
    if (delta > 0.0) {
      return (text: l10n.group_member_ahead(_fmtMeters(delta)), color: null);
    }
    final behindM = delta.abs();
    return (
      text: l10n.group_member_behind(_fmtMeters(behindM)),
      color: behindM >= 1000.0 ? _kGroupAlertRed : null,
    );
  }
  if (userPos != null &&
      userPos.lat.isFinite &&
      userPos.lon.isFinite &&
      member.lat.isFinite &&
      member.lon.isFinite &&
      !(member.lat == 0.0 && member.lon == 0.0)) {
    final d = ml.SphericalGreatCircle(userPos)
        .distanceTo(ml.Geographic(lat: member.lat, lon: member.lon));
    if (d.isFinite) {
      if (d < 50.0) {
        return (
          text: l10n.group_member_with_you(_fmtMeters(d)),
          color: _kGroupNearGreen,
        );
      }
      return (text: l10n.group_away(_fmtMeters(d)), color: null);
    }
  }
  return (text: '', color: null);
}

String formatRelativeGroupDistance({
  AppLocalizations? l10n,
  required GroupMemberModel member,
  double? userAlongTrackM,
  ml.Geographic? userPos,
  bool isRo = true,
}) {
  final strings = l10n ?? lookupAppLocalizations(_fallbackLocale(isRo));
  return _describeMemberStatus(
    l10n: strings,
    member: member,
    userAlongTrackM: userAlongTrackM,
    userPos: userPos,
  ).text;
}

typedef WatchLinkCreateCallback =
    Future<({String token, String url, DateTime? expiresAt})?> Function(
      String code,
    );

Future<void> showLiveGroupSheet(
  BuildContext context, {
  required ValueListenable<GroupSessionModel?> sessionListenable,
  ValueListenable<bool>? busyListenable,
  ValueListenable<bool>? bleAdapterOnListenable,
  bool isOnline = true,
  bool isBleAdapterOn = true,
  String initialDisplayName = '',
  double? userAlongTrackM,
  ml.Geographic? userPosition,
  String? shareUrlBase,
  String? initialTrailName,
  String? initialJoinCode,
  int initialTab = 0,
  required Future<GroupSessionModel?> Function(String displayName)
  onCreateGroup,
  Future<bool> Function(BuildContext context)? onBeforeCreateGroup,
  required Future<GroupSessionModel?> Function(String code, String displayName)
  onJoinGroup,
  required Future<void> Function() onLeaveGroup,
  ValueChanged<GroupMemberModel>? onFocusMember,
  WatchLinkCreateCallback? onCreateWatchLink,
  Future<void> Function(String code)? onRevokeWatchLink,
  Future<void> Function(String code)? onExtendWatchEta30m,
  ValueListenable<int>? watchExtendedMinutesListenable,
  Future<void> Function(String text)? onShareText,
  ValueListenable<bool>? waitingForNetworkListenable,
  String? rejoinCode,
  DateTime Function()? clock,
  bool isRo = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SizedBox(
      height: MediaQuery.sizeOf(ctx).height * 0.92,
      child: LiveGroupSheet(
        sessionListenable: sessionListenable,
        busyListenable: busyListenable,
        bleAdapterOnListenable: bleAdapterOnListenable,
        isOnline: isOnline,
        isBleAdapterOn: isBleAdapterOn,
        initialDisplayName: initialDisplayName,
        userAlongTrackM: userAlongTrackM,
        userPosition: userPosition,
        shareUrlBase: shareUrlBase,
        initialTrailName: initialTrailName,
        initialJoinCode: initialJoinCode,
        initialTab: initialTab,
        onCreateGroup: onCreateGroup,
        onBeforeCreateGroup: onBeforeCreateGroup,
        onJoinGroup: onJoinGroup,
        onLeaveGroup: onLeaveGroup,
        onFocusMember: onFocusMember,
        onCreateWatchLink: onCreateWatchLink,
        onRevokeWatchLink: onRevokeWatchLink,
        onExtendWatchEta30m: onExtendWatchEta30m,
        watchExtendedMinutesListenable: watchExtendedMinutesListenable,
        onShareText: onShareText,
        waitingForNetworkListenable: waitingForNetworkListenable,
        rejoinCode: rejoinCode,
        clock: clock,
        isRo: isRo,
      ),
    ),
  );
}

class LiveGroupSheet extends StatefulWidget {
  const LiveGroupSheet({
    super.key,
    required this.sessionListenable,
    this.busyListenable,
    this.bleAdapterOnListenable,
    this.isOnline = true,
    this.isBleAdapterOn = true,
    this.initialDisplayName = '',
    this.userAlongTrackM,
    this.userPosition,
    this.shareUrlBase,
    this.initialTrailName,
    this.initialJoinCode,
    this.initialTab = 0,
    required this.onCreateGroup,
    this.onBeforeCreateGroup,
    required this.onJoinGroup,
    required this.onLeaveGroup,
    this.onFocusMember,
    this.onCreateWatchLink,
    this.onRevokeWatchLink,
    this.onExtendWatchEta30m,
    this.watchExtendedMinutesListenable,
    this.onShareText,
    this.waitingForNetworkListenable,
    this.rejoinCode,
    this.clock,
    this.isRo = true,
  });

  final ValueListenable<GroupSessionModel?> sessionListenable;
  final ValueListenable<bool>? busyListenable;
  final ValueListenable<bool>? bleAdapterOnListenable;
  final bool isOnline;
  final bool isBleAdapterOn;
  final String initialDisplayName;
  final double? userAlongTrackM;
  final ml.Geographic? userPosition;
  final String? shareUrlBase;
  final String? initialTrailName;
  final String? initialJoinCode;
  final int initialTab;
  final Future<GroupSessionModel?> Function(String displayName) onCreateGroup;
  final Future<bool> Function(BuildContext context)? onBeforeCreateGroup;
  final Future<GroupSessionModel?> Function(String code, String displayName)
  onJoinGroup;
  final Future<void> Function() onLeaveGroup;
  final ValueChanged<GroupMemberModel>? onFocusMember;
  final WatchLinkCreateCallback? onCreateWatchLink;
  final Future<void> Function(String code)? onRevokeWatchLink;
  final Future<void> Function(String code)? onExtendWatchEta30m;
  final ValueListenable<int>? watchExtendedMinutesListenable;
  final Future<void> Function(String text)? onShareText;

  /// True while a restored group waits for the network (B1).
  final ValueListenable<bool>? waitingForNetworkListenable;

  /// Code of the last group left, offered when there is no group (B2).
  final String? rejoinCode;

  /// Clock for „văzut acum X min” (B3). Defaults to [DateTime.now].
  final DateTime Function()? clock;
  final bool isRo;

  @override
  State<LiveGroupSheet> createState() => _LiveGroupSheetState();
}

class _LiveGroupSheetState extends State<LiveGroupSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _codeController;
  late final TextEditingController _planTrailController;
  late final TextEditingController _planMeetingController;
  late final String _plannedGroupCode = generateOfflineGroupCode8();
  late DateTime _plannedDateTime;
  bool _showPlanSubpage = false;
  bool _showQr = false;
  bool _localBusy = false;
  bool _copiedFeedback = false;
  bool _planCopiedFeedback = false;
  String? _errorText;
  String? _createErrorText;
  String? _infoText;
  GroupSessionModel? _localOfflineFallbackSession;
  String? _localWatchCode;
  bool? _localWatchOverride;
  String? _activeWatchUrl;
  int _localWatchExtendedMinutes = 0;

  static const int _kMaxWatchExtendMinutes = 240;

  static final RegExp _validGroupCode = kValidGroupCodeRegex;

  @override
  void initState() {
    super.initState();
    final defaultName = lookupAppLocalizations(_fallbackLocale(widget.isRo))
        .group_hiker_default;
    final seedName = widget.initialDisplayName.trim();
    _nameController = TextEditingController(
      text: seedName.isNotEmpty ? seedName : defaultName,
    );
    final seedCode = normalizeGroupCodeInput(widget.initialJoinCode ?? '');
    _codeController = TextEditingController(
      text: _validGroupCode.hasMatch(seedCode) ? formatGroupCode(seedCode) : '',
    );
    _planTrailController = TextEditingController(
      text: widget.initialTrailName?.trim() ?? '',
    );
    _planMeetingController = TextEditingController();
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    _plannedDateTime = DateTime(
      tomorrow.year,
      tomorrow.month,
      tomorrow.day,
      8,
      30,
    );
    _showPlanSubpage = widget.initialTab == 1;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _planTrailController.dispose();
    _planMeetingController.dispose();
    super.dispose();
  }

  AppLocalizations _l10n(BuildContext context) =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(_fallbackLocale(widget.isRo));

  String _effectiveName(AppLocalizations l10n) {
    final trimmed = _nameController.text.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return l10n.group_hiker_default;
  }

  Future<void> _shareText(String text) async {
    final customShare = widget.onShareText;
    if (customShare != null) {
      await customShare(text);
      return;
    }
    await SharePlus.instance.share(ShareParams(text: text));
  }

  GroupSessionModel _buildOfflineFallbackSession(String code, String name) {
    final pos = widget.userPosition;
    return GroupSessionModel(
      code: code,
      selfMemberId: 'ble-self',
      isOfflineBleGroup: true,
      members: <GroupMemberModel>[
        GroupMemberModel(
          memberId: 'ble-self',
          displayName: name,
          colorHex: '#1F5A4E',
          lat: pos?.lat ?? 0.0,
          lon: pos?.lon ?? 0.0,
          alongTrackM: widget.userAlongTrackM,
          inNavigation: true,
          isSelf: true,
          viaBluetooth: true,
          updatedAt: DateTime.now().toUtc(),
        ),
      ],
    );
  }

  void _assignFallbackSession(GroupSessionModel fallback) {
    final listenable = widget.sessionListenable;
    if (listenable is ValueNotifier<GroupSessionModel?>) {
      listenable.value = fallback;
    } else {
      setState(() {
        _localOfflineFallbackSession = fallback;
      });
    }
  }

  void _updateSessionWatchActive(String code, bool active) {
    final listenable = widget.sessionListenable;
    if (listenable is ValueNotifier<GroupSessionModel?>) {
      final current = listenable.value;
      if (current != null && current.code == code) {
        listenable.value = current.copyWith(watchActive: active);
      }
    }
    if (mounted) {
      setState(() {
        _localWatchCode = code;
        _localWatchOverride = active;
        if (!active) _activeWatchUrl = null;
      });
    }
  }

  bool _isWatchActiveFor(GroupSessionModel? session) {
    if (session == null) return false;
    if (_localWatchCode == session.code && _localWatchOverride != null) {
      return _localWatchOverride!;
    }
    return session.watchActive;
  }

  Future<bool> _passesCreateAccountGate(WidgetRef? ref) async {
    if (widget.onBeforeCreateGroup != null) {
      return widget.onBeforeCreateGroup!(context);
    }
    if (ref != null) {
      return ref.read(accountGateProvider)(
        context,
        ref,
        AccountReason.createGroup,
      );
    }
    return true;
  }

  Future<void> _handleCreate(AppLocalizations l10n, {WidgetRef? ref}) async {
    if (_localBusy) return;
    final allowed = await _passesCreateAccountGate(ref);
    if (!mounted || !allowed) return;
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
      _createErrorText = null;
      _infoText = null;
    });
    try {
      final created = await widget.onCreateGroup(name);
      if (!mounted) return;
      if (created == null) {
        _assignFallbackSession(
          _buildOfflineFallbackSession(generateOfflineGroupCode8(), name),
        );
        setState(() => _infoText = l10n.group_offline_fallback);
      } else if (created.isOfflineBleGroup) {
        setState(() => _infoText = l10n.group_offline_fallback);
      }
    } catch (e) {
      if (!mounted) return;
      if (classifyGroupError(e) == GroupErrorKind.network) {
        // A caller that did not handle the network itself: same as offline.
        _assignFallbackSession(
          _buildOfflineFallbackSession(generateOfflineGroupCode8(), name),
        );
        setState(() => _infoText = l10n.group_offline_fallback);
      } else {
        setState(() => _createErrorText = l10n.something_went_wrong);
      }
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleJoin(AppLocalizations l10n) async {
    if (_localBusy) return;
    final code = normalizeGroupCodeInput(_codeController.text);
    if (!_validGroupCode.hasMatch(code)) {
      setState(() {
        _errorText = l10n.group_code_invalid;
      });
      return;
    }
    await _joinWithCode(l10n, code, fromInput: true);
  }

  Future<void> _joinWithCode(
    AppLocalizations l10n,
    String code, {
    required bool fromInput,
  }) async {
    if (_localBusy) return;
    final name = _effectiveName(l10n);
    setState(() {
      _localBusy = true;
      _errorText = null;
      _createErrorText = null;
      _infoText = null;
    });
    try {
      final joined = await widget.onJoinGroup(code, name);
      if (!mounted) return;
      if (joined == null) {
        _assignFallbackSession(_buildOfflineFallbackSession(code, name));
        setState(() => _infoText = l10n.group_offline_fallback);
      } else if (joined.isOfflineBleGroup) {
        setState(() => _infoText = l10n.group_offline_fallback);
      }
      if (fromInput) _codeController.clear();
    } catch (e) {
      if (!mounted) return;
      switch (classifyGroupError(e)) {
        case GroupErrorKind.network:
          _assignFallbackSession(_buildOfflineFallbackSession(code, name));
          setState(() => _infoText = l10n.group_offline_fallback);
          if (fromInput) _codeController.clear();
        case GroupErrorKind.expired:
          setState(() => _errorText = l10n.group_expired);
        case GroupErrorKind.invalidCode:
          setState(() => _errorText = l10n.group_code_invalid);
        case GroupErrorKind.other:
          setState(() => _errorText = l10n.something_went_wrong);
      }
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleLeave() async {
    if (_localBusy) return;
    setState(() {
      _localBusy = true;
      _errorText = null;
      _createErrorText = null;
      _infoText = null;
      _localOfflineFallbackSession = null;
      _localWatchCode = null;
      _localWatchOverride = null;
      _activeWatchUrl = null;
      _localWatchExtendedMinutes = 0;
      _showQr = false;
    });
    try {
      await widget.onLeaveGroup();
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleStartFamilyLink(
    AppLocalizations l10n,
    GroupSessionModel? currentSession, {
    WidgetRef? ref,
  }) async {
    if (_localBusy || !widget.isOnline) return;
    GroupSessionModel? targetSession = currentSession;

    if (targetSession == null) {
      final allowed = await _passesCreateAccountGate(ref);
      if (!mounted || !allowed) return;
      final name = _effectiveName(l10n);
      setState(() {
        _localBusy = true;
        _errorText = null;
      });
      try {
        targetSession = await widget.onCreateGroup(name);
      } catch (_) {
        targetSession = null;
      }
      if (!mounted) return;
      if (targetSession == null || targetSession.isOfflineBleGroup) {
        setState(() => _localBusy = false);
        return;
      }
    } else {
      if (targetSession.isOfflineBleGroup) return;
      setState(() {
        _localBusy = true;
        _errorText = null;
      });
    }

    try {
      ({String token, String url, DateTime? expiresAt})? created;
      if (widget.onCreateWatchLink != null) {
        created = await widget.onCreateWatchLink!(targetSession.code);
      } else if (ref != null) {
        final service = ref.read(trailLiveServiceProvider);
        if (service != null) {
          created = await service.createWatchLink(targetSession.code);
        }
      }
      if (!mounted || created == null || created.url.isEmpty) return;
      _activeWatchUrl = created.url;
      _updateSessionWatchActive(targetSession.code, true);
      await _shareText(l10n.group_family_link_share(created.url));
    } catch (_) {
      // Leave UI idle if creating watch link fails.
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleStopFamilyLink(
    GroupSessionModel session, {
    WidgetRef? ref,
  }) async {
    if (_localBusy) return;
    setState(() => _localBusy = true);
    try {
      if (widget.onRevokeWatchLink != null) {
        await widget.onRevokeWatchLink!(session.code);
      } else if (ref != null) {
        final service = ref.read(trailLiveServiceProvider);
        if (service != null) {
          await service.revokeWatchLink(session.code);
        }
      }
      if (!mounted) return;
      _localWatchExtendedMinutes = 0;
      _updateSessionWatchActive(session.code, false);
    } catch (_) {
      // Keep active state if revoke failed.
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _handleExtendWatchEta30m(
    AppLocalizations l10n,
    GroupSessionModel session, {
    WidgetRef? ref,
  }) async {
    final currentExtended =
        widget.watchExtendedMinutesListenable?.value ??
        _localWatchExtendedMinutes;
    if (_localBusy || currentExtended >= _kMaxWatchExtendMinutes) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _localBusy = true);
    try {
      if (widget.onExtendWatchEta30m != null) {
        await widget.onExtendWatchEta30m!(session.code);
      } else if (widget.isOnline && ref != null && ref.exists(apiProvider)) {
        final dio = ref.read(apiProvider);
        final host = Uri.tryParse(dio.options.baseUrl)?.host ?? '';
        if (host.isEmpty) {
          throw StateError('API host not configured');
        }
        final token = await LiveDeviceTokenStore.getOrCreateToken();
        final normalized = normalizeGroupCodeInput(session.code);
        await dio.post<Object?>(
          '/live/groups/${Uri.encodeComponent(normalized)}/watch',
          data: const <String, Object?>{'extendMinutes': 30},
          options: Options(headers: <String, dynamic>{'X-Device-Token': token}),
        );
      } else {
        throw StateError('Offline or live service unavailable');
      }

      if (!mounted) return;
      setState(() {
        _localWatchExtendedMinutes = (currentExtended + 30).clamp(
          0,
          _kMaxWatchExtendMinutes,
        );
      });
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.liveCheckInExtendedToast),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
    } catch (_) {
      if (!mounted) return;
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            key: const ValueKey('group-watch-extend-error-snackbar'),
            content: Text(l10n.liveCheckInExtendFailed),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  String _shareUrl(String code) {
    final base = widget.shareUrlBase?.trim() ?? '';
    if (base.isEmpty) return '';
    final sep = base.contains('?') ? '&' : '?';
    return '$base${sep}group=${normalizeGroupCodeInput(code)}';
  }

  String _shareCodeText(AppLocalizations l10n, String code) {
    final formatted = formatGroupCode(code);
    final url = _shareUrl(code);
    final line = l10n.group_code_share(formatted);
    if (url.isNotEmpty) return '$line\n$url';
    return line;
  }

  String _qrPayload(AppLocalizations l10n, String code) {
    final url = _shareUrl(code);
    if (url.isNotEmpty) return url;
    return l10n.group_code_share(formatGroupCode(code));
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: formatGroupCode(code)));
    if (!mounted) return;
    setState(() => _copiedFeedback = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedFeedback = false);
    });
  }

  Widget _withOptionalRef(
    BuildContext context,
    Widget Function(BuildContext context, WidgetRef? ref) builder,
  ) {
    final hasProviderScope =
        context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() !=
        null;
    if (!hasProviderScope) return builder(context, null);
    return Consumer(builder: (ctx, ref, _) => builder(ctx, ref));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = _l10n(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final busySource =
        widget.busyListenable ?? const _ConstantBoolListenable(false);
    final bleAdapterSource =
        widget.bleAdapterOnListenable ??
        _ConstantBoolListenable(widget.isBleAdapterOn);

    return ValueListenableBuilder<GroupSessionModel?>(
      valueListenable: widget.sessionListenable,
      builder: (context, externalSession, _) {
        final session = externalSession ?? _localOfflineFallbackSession;
        return ValueListenableBuilder<bool>(
          valueListenable: busySource,
          builder: (context, externalBusy, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: bleAdapterSource,
              builder: (context, adapterOn, _) {
                final isBusy = _localBusy || externalBusy;
                final isOfflineBleOnly =
                    session != null &&
                    (session.isOfflineBleGroup || !widget.isOnline);
                final isWatchActive = _isWatchActiveFor(session);

                final tokens = OutdoorTokens.of(context);
                GroupMemberModel? selfMember;
                if (session != null) {
                  for (final m in session.members) {
                    if (m.isSelf ||
                        (session.selfMemberId.isNotEmpty &&
                            m.memberId == session.selfMemberId)) {
                      selfMember = m;
                      break;
                    }
                  }
                }

                return _withOptionalRef(context, (context, ref) {
                  return Padding(
                    padding: EdgeInsets.only(
                      left: 18,
                      right: 18,
                      top: 8,
                      bottom: 18 + bottomInset,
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
                                color: tokens.hairlineBorder,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          _buildHeader(context, l10n),
                          if (_showPlanSubpage) ...[
                            const SizedBox(height: 12),
                            _buildPlanSubpage(
                              context,
                              l10n,
                              activeSession: session,
                            ),
                          ] else ...[
                            const SizedBox(height: 4),
                            Text(
                              l10n.group_intro,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: tokens.inkSecondary,
                                height: 1.32,
                              ),
                            ),
                            if (!adapterOn) ...[
                              const SizedBox(height: 8),
                              _buildBleOffNotice(context, l10n),
                            ],
                            if (session != null && isWatchActive) ...[
                              const SizedBox(height: 8),
                              _buildFamilyWatchingBanner(context, l10n),
                            ],
                            const SizedBox(height: 10),
                            if (session == null)
                              _buildNoGroupCard(
                                context,
                                l10n,
                                isBusy: isBusy,
                                ref: ref,
                              )
                            else ...[
                              _buildActiveCodeCard(
                                context,
                                l10n,
                                session,
                                isOfflineBleOnly: isOfflineBleOnly,
                              ),
                              if (_infoText != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _infoText!,
                                  key: const ValueKey('group-info-text'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: tokens.inkSecondary,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ],
                            if (session != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                l10n.group_members_title(
                                  session.members.length,
                                ),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: tokens.inkPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final member in session.members)
                                _buildMemberRow(
                                  context,
                                  l10n,
                                  member,
                                  selfMember: selfMember,
                                ),
                            ],
                            const SizedBox(height: 10),
                            _buildFamilyLinkRow(
                              context,
                              l10n,
                              session: session,
                              isWatchActive: isWatchActive,
                              isBusy: isBusy,
                              ref: ref,
                            ),
                            const SizedBox(height: 12),
                            _buildJoinSection(context, l10n, isBusy: isBusy),
                            const SizedBox(height: 10),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 1),
                                  child: Icon(
                                    Icons.bluetooth_rounded,
                                    size: 16,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.group_ble_note,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: tokens.inkSecondary,
                                      height: 1.32,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _buildBottomLinks(
                              context,
                              l10n,
                              hasSession: session != null,
                              isBusy: isBusy,
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                });
              },
            );
          },
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final materialL10n = MaterialLocalizations.of(context);
    return Row(
      children: [
        IconButton(
          key: _showPlanSubpage
              ? const ValueKey('group-plan-back-btn')
              : const ValueKey('group-back-btn'),
          tooltip: materialL10n.backButtonTooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () {
            if (_showPlanSubpage) {
              setState(() => _showPlanSubpage = false);
            } else {
              Navigator.of(context).pop();
            }
          },
          icon: Icon(
            Icons.arrow_back_rounded,
            size: 22,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            _showPlanSubpage ? l10n.group_tab_plan : l10n.group_sheet_title,
            style: theme.textTheme.titleLarge?.copyWith(
              color: tokens.inkPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        IconButton(
          tooltip: materialL10n.closeButtonTooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.close_rounded, size: 20, color: tokens.inkPrimary),
        ),
      ],
    );
  }

  Widget _buildBleOffNotice(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('group-ble-off-notice'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? tokens.surfaceElevated : HiikoTokens.mint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.bluetooth_disabled_rounded,
            size: 17,
            color: tokens.actionPrimary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.group_ble_note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFamilyWatchingBanner(
    BuildContext context,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Container(
      key: const ValueKey('group-family-watching-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.statusSafe.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.statusSafe.withValues(alpha: 0.35),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.visibility_rounded,
            size: 18,
            color: tokens.statusSafe,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.group_family_watching,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.statusSafe,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoGroupCard(
    BuildContext context,
    AppLocalizations l10n, {
    required bool isBusy,
    required WidgetRef? ref,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final heroBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.forest;
    final heroFg = isDark ? HiikoTokens.darkInk : Colors.white;
    final ctaBg = isDark ? HiikoTokens.darkPrimary : Colors.white;
    final ctaFg = isDark ? HiikoTokens.darkOnPrimary : HiikoTokens.forest;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('group-name-input'),
          controller: _nameController,
          maxLength: 24,
          textInputAction: TextInputAction.next,
          style: theme.textTheme.bodyMedium,
          decoration: InputDecoration(
            isDense: true,
            counterText: '',
            labelText: l10n.group_display_name,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          key: const ValueKey('group-dark-card'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: heroBg,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.rejoinCode != null) ...[
                OutlinedButton.icon(
                  key: const ValueKey('group-rejoin-last-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: heroFg,
                    side: BorderSide(color: heroFg, width: 1.2),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: isBusy
                      ? null
                      : () => _joinWithCode(
                          l10n,
                          widget.rejoinCode!,
                          fromInput: false,
                        ),
                  icon: const Icon(Icons.history_rounded, size: 19),
                  label: Text(
                    l10n.group_rejoin_last(formatGroupCode(widget.rejoinCode!)),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              FilledButton.icon(
                key: const ValueKey('group-create-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: ctaBg,
                  foregroundColor: ctaFg,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: isBusy ? null : () => _handleCreate(l10n, ref: ref),
                icon: const Icon(Icons.group_add_rounded, size: 19),
                label: Text(
                  l10n.group_create,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              if (_createErrorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _createErrorText!,
                  key: const ValueKey('group-create-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: HiikoTokens.darkDangerText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActiveCodeCard(
    BuildContext context,
    AppLocalizations l10n,
    GroupSessionModel session, {
    required bool isOfflineBleOnly,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final heroBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.forest;
    final heroFg = isDark ? HiikoTokens.darkInk : Colors.white;
    final ctaBg = isDark ? HiikoTokens.darkPrimary : Colors.white;
    final ctaFg = isDark ? HiikoTokens.darkOnPrimary : HiikoTokens.forest;
    final formattedCode = formatGroupCode(session.code);
    final modeBadgeText = isOfflineBleOnly
        ? l10n.group_mode_ble
        : l10n.group_mode_online;

    return Container(
      key: const ValueKey('group-dark-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: heroBg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              key: const ValueKey('group-mode-badge'),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: heroFg.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isOfflineBleOnly
                        ? Icons.bluetooth_connected_rounded
                        : Icons.bluetooth_rounded,
                    size: 13,
                    color: heroFg,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      modeBadgeText,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: heroFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.waitingForNetworkListenable != null)
            ValueListenableBuilder<bool>(
              valueListenable: widget.waitingForNetworkListenable!,
              builder: (context, waiting, _) {
                if (!waiting) return const SizedBox.shrink();
                return Padding(
                  key: const ValueKey('group-waiting-network'),
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 16,
                        color: heroFg,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.group_waiting_network,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: heroFg.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
          Text(
            l10n.group_your_code,
            style: theme.textTheme.labelMedium?.copyWith(
              color: heroFg.withValues(alpha: 0.78),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formattedCode,
                    key: const ValueKey('group-active-code'),
                    style: tabularMetricStyle(
                      theme.textTheme.headlineMedium ??
                          const TextStyle(fontSize: 28),
                    ).copyWith(
                      color: heroFg,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3.0,
                    ),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('group-copy-code-btn'),
                tooltip: l10n.group_copy_code_tooltip,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => _copyCode(session.code),
                icon: Icon(
                  _copiedFeedback ? Icons.check_rounded : Icons.copy_rounded,
                  size: 20,
                  color: heroFg,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('group-share-code-btn'),
                  style: FilledButton.styleFrom(
                    backgroundColor: ctaBg,
                    foregroundColor: ctaFg,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () =>
                      _shareText(_shareCodeText(l10n, session.code)),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: Text(
                    l10n.group_send_code,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: heroFg.withValues(alpha: _showQr ? 0.24 : 0.14),
                borderRadius: BorderRadius.circular(12),
                child: IconButton(
                  key: const ValueKey('group-qr-toggle-btn'),
                  tooltip: l10n.group_show_qr,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => setState(() => _showQr = !_showQr),
                  icon: Icon(
                    Icons.qr_code_2_rounded,
                    color: heroFg,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
          if (_showQr) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('group-qr-invite'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  QrImageView(
                    data: _qrPayload(l10n, session.code),
                    version: QrVersions.auto,
                    size: 92,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.group_qr_hint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: HiikoTokens.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLiveShareExplainerCard(
    BuildContext context,
    AppLocalizations l10n,
    OutdoorTokens tokens,
  ) {
    final theme = Theme.of(context);
    Widget bullet(IconData icon, String text) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: tokens.actionPrimary),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
                height: 1.28,
              ),
            ),
          ),
        ],
      );
    }

    return Container(
      key: const ValueKey('group-live-share-explainer'),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.group_live_share_title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: tokens.inkPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 5),
          bullet(Icons.my_location_rounded, l10n.group_live_share_item_where),
          const SizedBox(height: 3),
          bullet(Icons.schedule_rounded, l10n.group_live_share_item_eta),
          const SizedBox(height: 3),
          bullet(Icons.link_off_rounded, l10n.group_live_share_item_stop),
        ],
      ),
    );
  }

  Widget _buildFamilyLinkRow(
    BuildContext context,
    AppLocalizations l10n, {
    required GroupSessionModel? session,
    required bool isWatchActive,
    required bool isBusy,
    required WidgetRef? ref,
  }) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isOffline =
        !widget.isOnline || (session != null && session.isOfflineBleGroup);
    final explainer = _buildLiveShareExplainerCard(context, l10n, tokens);

    if (session != null && isWatchActive && !session.isOfflineBleGroup) {
      Widget buildActiveCard(int extendedMins) {
        final canExtend = !isBusy && extendedMins < _kMaxWatchExtendMinutes;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const ValueKey('group-family-link-row'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.statusSafe.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.statusSafe.withValues(alpha: 0.35),
                  width: tokens.borderWidth,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 20,
                        color: tokens.statusSafe,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.group_family_link,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: tokens.statusSafe,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    extendedMins > 0
                                        ? '${l10n.group_family_link_active} · +$extendedMins min'
                                        : l10n.group_family_link_active,
                                    style: tabularMetricStyle(
                                      theme.textTheme.bodySmall ??
                                          const TextStyle(fontSize: 12),
                                    ).copyWith(
                                      color: tokens.statusSafe,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (_activeWatchUrl != null)
                        IconButton(
                          tooltip: l10n.group_share_code_tooltip,
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          onPressed: isBusy
                              ? null
                              : () => _shareText(
                                  l10n.group_family_link_share(
                                    _activeWatchUrl!,
                                  ),
                                ),
                          icon: const Icon(Icons.ios_share_rounded, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey('group-watch-extend-30m-btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.statusSafe,
                          side: BorderSide(
                            color: tokens.statusSafe.withValues(alpha: 0.45),
                          ),
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onPressed: canExtend
                            ? () => _handleExtendWatchEta30m(
                                l10n,
                                session,
                                ref: ref,
                              )
                            : null,
                        icon: const Icon(Icons.more_time_rounded, size: 16),
                        label: Text(
                          l10n.liveCheckInExtend30m,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('group-family-link-stop-btn'),
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.statusDanger,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                        ),
                        onPressed: (isBusy || !widget.isOnline)
                            ? null
                            : () => _handleStopFamilyLink(session, ref: ref),
                        child: Text(
                          l10n.group_family_link_stop,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            explainer,
          ],
        );
      }

      if (widget.watchExtendedMinutesListenable != null) {
        return ValueListenableBuilder<int>(
          valueListenable: widget.watchExtendedMinutesListenable!,
          builder: (ctx, extendedMins, _) => buildActiveCard(extendedMins),
        );
      }
      return buildActiveCard(_localWatchExtendedMinutes);
    }

    if (isOffline) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const ValueKey('group-family-link-row'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.link_off_rounded,
                  size: 20,
                  color: tokens.inkSecondary.withValues(alpha: 0.6),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.group_family_link,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: tokens.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.group_family_link_offline,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          explainer,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            key: const ValueKey('group-family-link-row'),
            borderRadius: BorderRadius.circular(14),
            onTap: isBusy
                ? null
                : () => _handleStartFamilyLink(l10n, session, ref: ref),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.link_rounded,
                    size: 20,
                    color: tokens.actionPrimary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.group_family_link,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          l10n.group_family_link_body,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.ios_share_rounded,
                    size: 18,
                    color: tokens.actionPrimary,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        explainer,
      ],
    );
  }

  Widget _buildJoinSection(
    BuildContext context,
    AppLocalizations l10n, {
    required bool isBusy,
  }) {
    final theme = Theme.of(context);
    final err = _errorText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.group_join_label,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('group-code-input'),
                controller: _codeController,
                maxLength: 12,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9\s]')),
                ],
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.0,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  hintText: l10n.group_join_hint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onSubmitted: (_) => _handleJoin(l10n),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              key: const ValueKey('group-join-btn'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: isBusy ? null : () => _handleJoin(l10n),
              child: Text(
                l10n.group_join,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        if (err != null) ...[
          const SizedBox(height: 8),
          Text(
            err,
            style: theme.textTheme.bodySmall?.copyWith(
              color: OutdoorTokens.of(context).statusDanger,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBottomLinks(
    BuildContext context,
    AppLocalizations l10n, {
    required bool hasSession,
    required bool isBusy,
  }) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        TextButton(
          key: const ValueKey('group-plan-link'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          ),
          onPressed: () => setState(() => _showPlanSubpage = true),
          child: Text(
            l10n.group_tab_plan,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: tokens.inkPrimary,
            ),
          ),
        ),
        if (hasSession)
          TextButton(
            key: const ValueKey('group-leave-btn'),
            style: TextButton.styleFrom(
              foregroundColor: tokens.statusDanger,
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            ),
            onPressed: isBusy ? null : _handleLeave,
            child: Text(
              l10n.group_leave,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  DateTime _nextWeekdayAt(int targetWeekday, int hour, int minute) {
    final now = DateTime.now();
    var daysAhead = (targetWeekday - now.weekday + 7) % 7;
    if (daysAhead == 0) daysAhead = 7;
    final target = now.add(Duration(days: daysAhead));
    return DateTime(target.year, target.month, target.day, hour, minute);
  }

  String _formatPlannedDate(DateTime dt, AppLocalizations l10n) {
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    if (l10n.localeName.toLowerCase().startsWith('ro')) {
      return '$dd.$mm.${dt.year}, $hh:$min';
    }
    return '${dt.year}-$mm-$dd $hh:$min';
  }

  String _buildPlanInviteText(String code, AppLocalizations l10n) {
    final trail = _planTrailController.text.trim();
    final meeting = _planMeetingController.text.trim();
    final whenStr = _formatPlannedDate(_plannedDateTime, l10n);
    final url = _shareUrl(code);
    final formattedCode = formatGroupCode(code);
    return <String>[
      trail.isNotEmpty
          ? '${l10n.group_plan_invite_title}: $trail'
          : l10n.group_plan_invite_title,
      l10n.group_plan_when(whenStr),
      if (meeting.isNotEmpty) l10n.group_plan_meeting_prefix(meeting),
      l10n.group_code_share(formattedCode),
      if (url.startsWith('http')) url,
    ].join('\n');
  }

  Widget _buildPlanSubpage(
    BuildContext context,
    AppLocalizations l10n, {
    required GroupSessionModel? activeSession,
  }) {
    final theme = Theme.of(context);
    final inviteCode = activeSession?.code ?? _plannedGroupCode;
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 8, 30);
    final saturday = _nextWeekdayAt(DateTime.saturday, 8, 0);
    final sunday = _nextWeekdayAt(DateTime.sunday, 8, 30);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('group-plan-trail-input'),
          controller: _planTrailController,
          decoration: InputDecoration(
            isDense: true,
            labelText: l10n.group_plan_trail_label,
            hintText: l10n.group_plan_trail_hint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            ChoiceChip(
              label: Text(l10n.group_plan_tomorrow),
              selected:
                  _plannedDateTime.day == tomorrow.day &&
                  _plannedDateTime.month == tomorrow.month,
              onSelected: (_) => setState(() => _plannedDateTime = tomorrow),
            ),
            ChoiceChip(
              label: Text(l10n.group_plan_saturday),
              selected:
                  _plannedDateTime.day == saturday.day &&
                  _plannedDateTime.month == saturday.month,
              onSelected: (_) => setState(() => _plannedDateTime = saturday),
            ),
            ChoiceChip(
              label: Text(l10n.group_plan_sunday),
              selected:
                  _plannedDateTime.day == sunday.day &&
                  _plannedDateTime.month == sunday.month,
              onSelected: (_) => setState(() => _plannedDateTime = sunday),
            ),
            ActionChip(
              avatar: const Icon(Icons.calendar_today_outlined, size: 14),
              label: Text(_formatPlannedDate(_plannedDateTime, l10n)),
              onPressed: () async {
                final pickedDate = await showDatePicker(
                  context: context,
                  initialDate: _plannedDateTime,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 365)),
                );
                if (pickedDate == null || !context.mounted) return;
                final pickedTime = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_plannedDateTime),
                );
                if (!mounted) return;
                setState(() {
                  _plannedDateTime = DateTime(
                    pickedDate.year,
                    pickedDate.month,
                    pickedDate.day,
                    pickedTime?.hour ?? _plannedDateTime.hour,
                    pickedTime?.minute ?? _plannedDateTime.minute,
                  );
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('group-plan-meeting-input'),
          controller: _planMeetingController,
          decoration: InputDecoration(
            isDense: true,
            labelText: l10n.group_plan_meeting_label,
            hintText: l10n.group_plan_meeting_hint,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: OutdoorTokens.of(context).surfaceCard,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: OutdoorTokens.of(context).hairlineBorder,
              width: OutdoorTokens.of(context).borderWidth,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  l10n.group_plan_attached_code,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: OutdoorTokens.of(context).inkSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  formatGroupCode(inviteCode),
                  style: tabularMetricStyle(
                    theme.textTheme.titleSmall ??
                        const TextStyle(fontSize: 14),
                  ).copyWith(
                    color: OutdoorTokens.of(context).inkPrimary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2.0,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('group-plan-copy-btn'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: _buildPlanInviteText(inviteCode, l10n)),
                  );
                  if (!mounted) return;
                  setState(() => _planCopiedFeedback = true);
                  Future<void>.delayed(const Duration(seconds: 2), () {
                    if (mounted) setState(() => _planCopiedFeedback = false);
                  });
                },
                icon: Icon(
                  _planCopiedFeedback
                      ? Icons.check_rounded
                      : Icons.copy_rounded,
                  size: 16,
                ),
                label: Text(
                  _planCopiedFeedback
                      ? l10n.group_plan_copied
                      : l10n.group_plan_copy,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                key: const ValueKey('group-plan-share-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: OutdoorTokens.of(context).actionPrimary,
                  foregroundColor: OutdoorTokens.of(context).onActionPrimary,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () =>
                    _shareText(_buildPlanInviteText(inviteCode, l10n)),
                icon: const Icon(Icons.ios_share_rounded, size: 17),
                label: Text(
                  l10n.group_plan_send_invite,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMemberRow(
    BuildContext context,
    AppLocalizations l10n,
    GroupMemberModel member, {
    GroupMemberModel? selfMember,
  }) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final badgeColor = parseGroupHexColor(member.colorHex);
    final focusCallback = widget.onFocusMember;
    final isSelf =
        member.isSelf ||
        (selfMember != null && member.memberId == selfMember.memberId);
    final status = _describeMemberStatus(
      l10n: l10n,
      member: member,
      userAlongTrackM: widget.userAlongTrackM,
      userPos: widget.userPosition,
    );
    final statusColor = status.color ?? tokens.inkSecondary;
    final now = (widget.clock ?? DateTime.now)().toUtc();
    final seenAt = member.updatedAt;
    final notSeenMin = (!isSelf && seenAt != null)
        ? now.difference(seenAt.toUtc()).inMinutes
        : 0;
    final isGrey = notSeenMin >= kGroupMemberGreyAfterMin;
    final statusText = isGrey
        ? <String>[
            if (status.text.isNotEmpty) status.text,
            l10n.group_member_last_seen(notSeenMin),
          ].join(' · ')
        : status.text;

    int? etaMin;
    if (!isSelf) {
      double? toLat;
      double? toLon;
      double? fromEleM;
      double? toEleM;
      if (selfMember != null &&
          selfMember.lat.isFinite &&
          selfMember.lon.isFinite &&
          !(selfMember.lat == 0.0 && selfMember.lon == 0.0)) {
        toLat = selfMember.lat;
        toLon = selfMember.lon;
        if (member.ele != 0.0 && selfMember.ele != 0.0) {
          fromEleM = member.ele;
          toEleM = selfMember.ele;
        }
      } else if (widget.userPosition != null) {
        toLat = widget.userPosition!.lat;
        toLon = widget.userPosition!.lon;
      }
      if (toLat != null && toLon != null) {
        etaMin = estimateEtaToMeMinutes(
          fromLat: member.lat,
          fromLon: member.lon,
          fromEleM: fromEleM,
          toLat: toLat,
          toLon: toLon,
          toEleM: toEleM,
          positionUpdatedAt: member.updatedAt,
          now: now,
        );
      }
    }

    return Opacity(
      key: ValueKey('group-member-${member.memberId}'),
      opacity: isGrey ? 0.5 : 1.0,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: (!isSelf && focusCallback != null)
                ? () {
                    focusCallback(member);
                    Navigator.of(context).pop();
                  }
                : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: badgeColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      member.initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                member.isSelf
                                    ? '${member.displayName} (${l10n.group_you_label})'
                                    : member.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: tokens.inkPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (member.viaBluetooth && !member.isSelf) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.actionPrimary,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.bluetooth_rounded,
                                      size: 11,
                                      color: tokens.onActionPrimary,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      'Bluetooth',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: tokens.onActionPrimary,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (statusText.isNotEmpty)
                          Text(
                            statusText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: status.color != null
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        if (etaMin != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            l10n.group_member_eta_to_me(etaMin),
                            key: ValueKey('group-member-eta-${member.memberId}'),
                            style: tabularMetricStyle(
                              theme.textTheme.labelSmall ??
                                  const TextStyle(fontSize: 11),
                            ).copyWith(
                              color: tokens.actionPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!isSelf && focusCallback != null)
                    Icon(
                      Icons.my_location_rounded,
                      size: 17,
                      color: tokens.inkSecondary,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConstantBoolListenable extends ValueListenable<bool> {
  const _ConstantBoolListenable(this._value);

  final bool _value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  bool get value => _value;
}
