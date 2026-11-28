import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _screen = File('lib/routes/navigation_screen.dart').readAsStringSync();
final _coordinators = File(
  'lib/services/navigation/nav_screen_coordinators.dart',
).readAsStringSync();
final _initFlows = File(
  'lib/services/navigation/nav_screen_init_flows.dart',
).readAsStringSync();
final _overlaysHost = File(
  'lib/components/navigation/nav_screen_overlays_host.dart',
).readAsStringSync();
final _rightOverlays = File(
  'lib/components/navigation/nav_map_overlays_layer.dart',
).readAsStringSync();
final _maneuverHelpers = File(
  'lib/services/navigation/nav_maneuver_helpers.dart',
).readAsStringSync();
final _lifecycle = File(
  'lib/services/navigation/nav_session_lifecycle_coordinator.dart',
).readAsStringSync();
final _pipeline = File(
  'lib/services/navigation/nav_position_pipeline_coordinator.dart',
).readAsStringSync();
final _offTrailVoice = File(
  'lib/services/navigation/nav_off_trail_and_voice_helper.dart',
).readAsStringSync();
final _routeSwitch = File(
  'lib/services/navigation/nav_route_switch_coordinator.dart',
).readAsStringSync();
final _mapInteraction = File(
  'lib/services/navigation/nav_map_interaction_coordinator.dart',
).readAsStringSync();
final _groupBle = File(
  'lib/services/navigation/nav_group_ble_coordinator.dart',
).readAsStringSync();
final _router = File('lib/provider/router_provider.dart').readAsStringSync();
final _mapSources = File(
  'lib/services/navigation/nav_map_sources_controller.dart',
).readAsStringSync();

final _navAll = <String>[
  _screen,
  _coordinators,
  _initFlows,
  _overlaysHost,
  _rightOverlays,
  _maneuverHelpers,
  _lifecycle,
  _pipeline,
  _offTrailVoice,
  _routeSwitch,
  _mapInteraction,
  _groupBle,
].join('\n');

/// Body of the first method whose declaration contains [signature]
/// (from the signature to the matching closing brace).
String _method(String source, String signature) {
  final start = source.indexOf(signature);
  expect(start, isNot(-1), reason: 'missing: $signature');
  final parenOpen = source.indexOf('(', start);
  var parenDepth = 0;
  var afterParams = start;
  for (var i = parenOpen; i < source.length; i++) {
    if (source[i] == '(') parenDepth++;
    if (source[i] == ')') {
      parenDepth--;
      if (parenDepth == 0) {
        afterParams = i + 1;
        break;
      }
    }
  }
  final open = source.indexOf('{', afterParams);
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '{') depth++;
    if (source[i] == '}') {
      depth--;
      if (depth == 0) return source.substring(start, i + 1);
    }
  }
  fail('unbalanced braces after $signature');
}

void main() {
  test('the screen never pops or replaces a router route', () {
    expect(_navAll.contains('context.pop('), isFalse);
    expect(_navAll.contains('pushReplacement('), isFalse);
    expect(_lifecycle.contains("'/tour/done'"), isTrue);
  });

  test('the screen is a session handle and binds to the host', () {
    expect(_screen.contains('implements ActiveNavigationSessionHandle'), isTrue);
    expect(_screen.contains('.attach(this)'), isTrue);
    expect(_screen.contains('.detach(this)'), isTrue);
    expect(_navAll.contains('navSessionHibernation'), isFalse);
    expect(_navAll.contains('_hibernationContainer'), isFalse);
  });

  test('hiding drops the native map and its style', () {
    final hostBody = _method(_lifecycle, 'void onHostVisibilityChanged(');
    expect(hostBody.contains('_onDetachMapForHostHidden()'), isTrue);
    expect(hostBody.contains('_onSyncCompassSamplingRate()'), isTrue);
    final detachBody = _method(_mapInteraction, 'void detachMapForHostHidden(');
    expect(detachBody.contains('_mapSources.detachStyle()'), isTrue);
    expect(detachBody.contains('controller = null'), isTrue);
    expect(detachBody.contains('pendingStyle = null'), isTrue);
    expect(detachBody.contains('mapOptions = null'), isTrue);
    expect(detachBody.contains('activePointers = 0'), isTrue);
    expect(_overlaysHost.contains("ValueKey('nav-map-slot')"), isTrue);
    expect(_overlaysHost.contains('hostVisible'), isTrue);
  });

  test('map work is gated on the map being shown, the hike is not', () {
    expect(_coordinators.contains('isUiVisible: () => c.lifecycle.mapShown'), isTrue);
    expect(_screen.contains('if (!_c.lifecycle.mapShown) return;'), isTrue);
    final compass = _method(_pipeline, 'void syncCompassSamplingRate(');
    expect(compass.contains('uiVisible: _mapShown()'), isTrue);
    final alert = _method(_offTrailVoice, 'void onOffTrailAlertWithSide(');
    expect(alert.contains('if (_mapShown())'), isTrue);
    expect(alert.contains('_hostController()?.show()'), isTrue);
    final action = _method(_offTrailVoice, 'void onOffTrailNotificationAction(');
    expect(action.contains('_hostController()?.show()'), isTrue);
  });

  test('both exits end the hosted session', () {
    final exit = _method(_lifecycle, 'void confirmExit(');
    expect(exit.contains('endHostedSession()'), isTrue);
    final end = _method(_lifecycle, 'void endHostedSession(');
    expect(end.contains('.end()'), isTrue);
  });

  test('the routes hand over instead of building the screen as a page', () {
    expect(_router.contains('NavigationRouteHandoff('), isTrue);
    expect('navigationHandoffPage('.allMatches(_router).length, 2);
  });

  test('the map sources controller can forget a destroyed style', () {
    final body = _method(_mapSources, 'void detachStyle(');
    expect(body.contains('_loadedStyle = null'), isTrue);
  });

  test('right controls and D02 menu switch-trail wiring match VF2-3 pas 2', () {
    expect(_rightOverlays.contains('const NavMinimiseMapButton()'), isFalse);
    expect(_mapInteraction.contains('_hostController()?.minimise()'), isTrue);
    expect(_rightOverlays.contains('show3d: false'), isTrue);
    expect(_rightOverlays.contains('showLayers: showLayers'), isTrue);
    expect(_initFlows.contains('miniBarDistanceM.value ='), isTrue);
  });

  test('confirmExit dismisses Pause before opening exit confirmation sheet', () {
    final body = _method(_lifecycle, 'void confirmExit(');
    final unpauseIdx = body.indexOf('syncPauseOverlayTimer(false)');
    final exitSheetIdx = body.indexOf('showNavExitSheet(');
    expect(unpauseIdx, greaterThan(-1));
    expect(exitSheetIdx, greaterThan(unpauseIdx));
  });

  test('live sync can follow a new trail and stops sharing along-track', () {
    final sync = File(
      'lib/services/navigation/nav_live_sync_controller.dart',
    ).readAsStringSync();
    expect(sync.contains('void retargetTrail(String newTrailId)'), isTrue);
    expect(sync.contains('selfAlongM: _selfAlongM()'), isTrue);
    expect(sync.contains('alongTrackM: _selfAlongM()'), isTrue);
    expect(sync.contains('final String trailId;'), isFalse);
  });

  test('switchToTrail swaps the route through G3 and keeps the group', () {
    final body = _method(_routeSwitch, 'Future<bool> switchToTrail(');
    expect(body.contains('planTrailSwitch('), isTrue);
    expect(body.contains('replaceActiveRoute('), isTrue);
    expect(body.contains('RouteReplaceReason.switchTrail'), isTrue);
    expect(body.contains('newTrailId: trailId'), isTrue);
    final adopt = _method(_routeSwitch, 'void _adoptSwitchedTrail(');
    expect(adopt.contains('_liveSync.retargetTrail(trailId)'), isTrue);
    for (final forbidden in [
      '_groupSession.value = null',
      'clearBleGroupPeers',
      'clearGroup',
      'leaveGroup',
      'breadcrumb.clear',
    ]) {
      expect(body.contains(forbidden), isFalse, reason: forbidden);
      expect(adopt.contains(forbidden), isFalse, reason: forbidden);
    }
  });

  test('the active trail id follows the switch, group create does not', () {
    expect(_screen.contains('trailProvider(_c.routeSwitch.activeTrailId)'), isTrue);
    expect(_screen.contains('activeResponse.maneuvers'), isTrue);
    expect(_groupBle.contains('trailId: _isRecording || _trailId.isEmpty'), isTrue);
    expect(_coordinators.contains('trailId: baseTrailId'), isTrue);
  });

  test('a restored hike re-applies a switched trail', () {
    expect(_routeSwitch.contains('readSwitchedTrailOverride()'), isTrue);
    expect(_routeSwitch.contains('retargetSession('), isTrue);
  });
}
