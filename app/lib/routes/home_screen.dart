import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// How long the ascent takes. Nothing shortens it any more — the auth
/// catch-up that used to is gone, because auth no longer races it.
const Duration _revealDuration = Duration(milliseconds: 650);

/// Wall-clock release for the router hold, independent of the animation.
const Duration _revealDeadline = Duration(milliseconds: 1150);

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _failsafe;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _revealDuration)
      ..addStatusListener((AnimationStatus status) {
        if (status == AnimationStatus.completed) _releaseHold();
      });
    _failsafe = Timer(_revealDeadline, _releaseHold);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    // Reduced motion: show the finished trail and get out of the way. Holding
    // the route for an animation that will not play would be a pure delay.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      _releaseHold();
      return;
    }

    _controller.forward();
  }

  @override
  void dispose() {
    _failsafe?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Lets the router leave `/`. Safe to call repeatedly and from any of the
  /// three paths that can trigger it (completion, reduced motion, failsafe).
  void _releaseHold() {
    _failsafe?.cancel();
    _failsafe = null;
    if (!mounted) return;
    ref.read(splashRevealProvider.notifier).complete();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: HiikoTokens.forest,
        body: Center(
          child: Semantics(
            label: 'hiiko',
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.asset(
                    'assets/brand/hiiko_wordmark.svg',
                    width: 164,
                    colorFilter: const ColorFilter.mode(
                      Colors.white,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(height: 14),
                  AnimatedBuilder(
                    animation: _controller,
                    builder: (BuildContext context, Widget? child) {
                      final double t = Curves.easeOutCubic.transform(
                        _controller.value,
                      );
                      return Opacity(
                        opacity: 0.75 + 0.25 * t,
                        child: Transform.translate(
                          offset: Offset(0, 6 * (1 - t)),
                          child: child,
                        ),
                      );
                    },
                    child: Text(
                      l10n?.splash_tagline ?? 'Trasee și siguranță în Carpați',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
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
