import 'dart:async';

import 'package:flutter/widgets.dart';

/// Holds the Bluetooth radio in its passive scan while the app is in the
/// foreground, so a nearby SOS reaches the app-wide bus without a hike
/// (02-amendments AM-5). Never asks for a permission.
class SosPassiveListen {
  SosPassiveListen({
    required Future<bool> Function() hasPermission,
    required void Function() retain,
    required Future<void> Function() release,
  }) : _hasPermission = hasPermission,
       _retain = retain,
       _release = release;

  final Future<bool> Function() _hasPermission;
  final void Function() _retain;
  final Future<void> Function() _release;

  bool _held = false;
  bool _foreground = false;
  int _check = 0;

  bool get isHeld => _held;

  /// Call with the state at start-up and on every lifecycle change.
  Future<void> onLifecycle(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_held) return;
      final check = ++_check;
      final granted = await _hasPermission();
      // The app may have left the foreground, or a newer check may have
      // started, while the platform call was in flight.
      if (!granted || !_foreground || check != _check || _held) return;
      _held = true;
      _retain();
      return;
    }
    if (state == AppLifecycleState.inactive) return; // a system sheet, a call
    _foreground = false;
    _check++;
    if (!_held) return;
    _held = false;
    await _release();
  }

  Future<void> dispose() => onLifecycle(AppLifecycleState.detached);
}
