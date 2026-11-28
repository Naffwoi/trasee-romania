import 'package:flutter/widgets.dart';

/// Pings listeners whenever a route is pushed, popped, replaced or removed on
/// the navigator it is registered with (the root navigator).
///
/// Pages living in a nested navigator (the ShellRoute's) never see routes that
/// cover them on the root navigator through `ModalRoute.isCurrent`;
/// [TrailLivePollScope] listens to this instead.
class RootRouteChangeObserver extends NavigatorObserver {
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  void _bump() => revision.value++;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _bump();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _bump();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _bump();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _bump();
}

/// Registered on the app's root navigator in `router_provider.dart`.
final RootRouteChangeObserver rootRouteChangeObserver =
    RootRouteChangeObserver();

/// Whether any route of an ENCLOSING navigator covers [context]: walks up the
/// navigator chain and checks that each host route is the current one.
/// Does not subscribe [context] to anything.
bool isCoveredByOuterRoute(BuildContext context) {
  var navigator = Navigator.maybeOf(context);
  while (navigator != null) {
    final host = navigator.context;
    // Not Navigator.maybeOf: it returns the navigator itself for its own
    // context.
    final outer = host.findAncestorStateOfType<NavigatorState>();
    if (outer == null) return false;
    final route = ModalRoute.of(host);
    if (route != null && !route.isCurrent) return true;
    navigator = outer;
  }
  return false;
}
