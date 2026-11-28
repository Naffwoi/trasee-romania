import 'package:hiiko/util/route/root_route_observer.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/pending_launch_location_provider.dart';
import 'package:hiiko/provider/pending_trail_import_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/account_profile_screen.dart';
import 'package:hiiko/routes/activity_heatmap_screen.dart';
import 'package:hiiko/routes/community_screen.dart';
import 'package:hiiko/routes/compare_activities_screen.dart';
import 'package:hiiko/routes/connected_devices_screen.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/routes/emergency_contact_screen.dart';
import 'package:hiiko/routes/global_search_screen.dart';
import 'package:hiiko/routes/home_screen.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/routes/legal_document_screen.dart';
import 'package:hiiko/routes/update_required_screen.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/map/map_page.dart';
import 'package:hiiko/routes/list_detail_map_screen.dart';
import 'package:hiiko/routes/list_detail_screen.dart';
import 'package:hiiko/routes/location_search_screen.dart';
import 'package:hiiko/routes/login_screen.dart';
import 'package:hiiko/routes/journal_screen.dart';
import 'package:hiiko/provider/vf4_5_routes.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/routes/massif_screen.dart';
import 'package:hiiko/routes/me_screen.dart';
import 'package:hiiko/routes/multi_day_planner_screen.dart';
import 'package:hiiko/routes/navigation_screen.dart';
import 'package:hiiko/routes/notifications_screen.dart';
import 'package:hiiko/routes/onboarding/onboarding_flow_screen.dart';
import 'package:hiiko/routes/packing_list_screen.dart';
import 'package:hiiko/routes/profile_follow_screen.dart';
import 'package:hiiko/routes/profile_list_screen.dart';
import 'package:hiiko/routes/profile_screen.dart';
import 'package:hiiko/routes/profile_share_screen.dart';
import 'package:hiiko/routes/profile_trail_map_screen.dart';
import 'package:hiiko/routes/profile_trail_screen.dart';
import 'package:hiiko/routes/register_screen.dart';
import 'package:hiiko/routes/route_planner_screen.dart';
import 'package:hiiko/routes/saved_screen.dart';
import 'package:hiiko/routes/settings_about_screen.dart';
import 'package:hiiko/routes/settings_account_screen.dart';
import 'package:hiiko/routes/settings_appearance_screen.dart';
import 'package:hiiko/routes/settings_categories_screen.dart';
import 'package:hiiko/routes/settings_climbs_screen.dart';
import 'package:hiiko/routes/settings_language_screen.dart';
import 'package:hiiko/routes/settings_notifications_screen.dart';
import 'package:hiiko/routes/settings_offline_regions_map_screen.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/routes/settings_privacy_screen.dart';
import 'package:hiiko/routes/settings_screen.dart';
import 'package:hiiko/routes/settings_subcategories_screen.dart';
import 'package:hiiko/routes/trail_create_screen.dart';
import 'package:hiiko/routes/trail_detail_map_screen.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/routes/trail_filter_screen.dart';
import 'package:hiiko/routes/trail_source_select_screen.dart';
import 'package:hiiko/routes/trail_sort_screen.dart';
import 'package:hiiko/routes/trip_assistant_screen.dart';
import 'package:hiiko/routes/waypoint_create_screen.dart';
import 'package:hiiko/routes/welcome_screen.dart';
import 'package:hiiko/services/journal/activity_heatmap_aggregator.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/inbound_uri_guard.dart';
import 'package:hiiko/actions/import_trail_file.dart';

part 'router_provider.g.dart';

final navigatorKey = GlobalKey<NavigatorState>();

/// [GoRoute.pageBuilder] for the shell's root tabs: swaps them instantly.
///
/// Each tab replaces the shell Navigator's only page, so the default page
/// plays a full push: the outgoing tab can't be removed until that finishes,
/// and stays visible under the incoming one for all 500ms on iOS.
GoRouterPageBuilder _tabPageBuilder(GoRouterWidgetBuilder builder) =>
    (context, state) => NoTransitionPage<void>(
      key: state.pageKey,
      name: state.name ?? state.path,
      arguments: <String, String>{
        ...state.pathParameters,
        ...state.uri.queryParameters,
      },
      restorationId: state.pageKey.value,
      child: builder(context, state),
    );

class RouterNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Whether the splash screen's trail reveal has finished, been skipped, or hit
/// its failsafe deadline.
///
/// `HomeScreen` cannot time its own exit: the redirect below leaves `/` the
/// moment auth settles, tearing the splash down mid-animation. This flag is how
/// the splash asks the router to wait for it.
///
/// One-way by construction — it flips false→true exactly once per process and
/// never back. Anything that holds a route on it is therefore guaranteed to be
/// released, provided *someone* calls [SplashReveal.complete]; `HomeScreen`
/// arms a wall-clock failsafe so that holds even if the animation never runs.
@riverpod
class SplashReveal extends _$SplashReveal {
  @override
  bool build() => false;

  void complete() {
    if (!state) state = true;
  }
}

@riverpod
Listenable routerListenable(Ref ref) {
  final notifier = RouterNotifier();

  // The redirect below depends on exactly one property of the auth state:
  // whether a user is signed in. Notifying on every non-loading emission made a
  // background re-validation that emits a fresh-but-equivalent UserEntity
  // refresh the router, rebuilding the route stack and tearing down any open
  // modal route (see main.dart's share import). Only flips are relevant.
  bool? lastLoggedIn;

  ref.listen<AsyncValue<UserEntity?>>(authProvider, (
    AsyncValue<UserEntity?>? previous,
    AsyncValue<UserEntity?> next,
  ) {
    if (next.isLoading) return;
    final loggedIn = next.value != null;
    if (loggedIn == lastLoggedIn) return;
    lastLoggedIn = loggedIn;
    notifier.notify();
  });

  // Second, independent trigger for the splash hold. Deliberately a separate
  // listen rather than a widened condition above: that filter exists to stop
  // equivalent-value auth emissions from rebuilding the route stack, and
  // relaxing it to carry this flag would reintroduce the modal teardown it was
  // added to prevent. This one fires at most once, on the false→true flip.
  ref.listen<bool>(splashRevealProvider, (bool? previous, bool next) {
    if (next) notifier.notify();
  });

  ref.listen<List<String>>(pendingConsentsProvider, (previous, next) {
    final prevEmpty = previous == null || previous.isEmpty;
    final nextEmpty = next.isEmpty;
    if (prevEmpty != nextEmpty) {
      notifier.notify();
    }
  });

  ref.listen<bool>(appUpdateRequiredProvider, (previous, next) {
    if (previous != next) {
      notifier.notify();
    }
  });

  return notifier;
}

/// Whether the fixed server is known to refuse signups. Only consults
/// sign-in options already fetched, so the redirect never starts a request
/// of its own.
bool _signupDisabled(Ref ref) {
  if (!ref.exists(authMethodsProvider)) return false;
  return ref.read(authMethodsProvider).value?.signupDisabled ?? false;
}

const Set<String> _authRoutes = {
  AccountRoutes.login,
  AccountRoutes.register,
  AccountRoutes.welcome,
  AccountRoutes.onboarding,
};

/// Account-only routes that are blocked until pending legal consents are
/// accepted. Map, trail browsing, navigation, recording, SOS, library, and
/// general settings routes are deliberately excluded so consent is never a trap.
const Set<String> _consentGatedAccountRoutes = {
  '/profile/share',
  AccountRoutes.profile,
  AccountRoutes.emergency,
  '/settings/account',
};

/// Consumes any pending shortcut launch location and chooses the destination
/// after leaving splash, `/welcome`, `/login`, `/register`, or `/account/consent`.
///
/// An inbound file import ([pendingTrailImport]) takes precedence over a
/// shortcut launch location (which is still consumed so it is not replayed on a
/// later sign-in), falling back to `/map`.
String consumePostAuthLocation({
  required String? Function() takeLaunchLocation,
  required String? pendingTrailImport,
}) {
  final launchLocation = takeLaunchLocation();
  if (pendingTrailImport != null) {
    return '/trail/create';
  }
  return launchLocation ?? '/map';
}

String _postAuthLocation(Ref ref) => consumePostAuthLocation(
  takeLaunchLocation: ref.read(pendingLaunchLocationProvider.notifier).take,
  pendingTrailImport: ref.read(pendingTrailImportProvider),
);

String _guestLandingLocation(Ref ref) =>
    ref.read(welcomeSeenProvider)
        ? _postAuthLocation(ref)
        : AccountRoutes.onboarding;

/// Pure redirect resolver shared by [Router.build] and router tests.
@visibleForTesting
String? resolveRouterRedirect(Ref ref, String location) {
  final authState = ref.read(authProvider);

  if (authState.isLoading && !authState.hasValue) {
    return null;
  }

  final uri = Uri.tryParse(location);
  final path = uri?.path ?? location;
  final isGated = uri?.queryParameters['gate'] == '1';

  final loggedIn = authState.value != null;
  final isAtSplash = path == '/';
  final isAtAuthRoute = _authRoutes.contains(path);

  // Hold the splash until its trail reveal lands on the summit — an
  // unfinished ascent reads as a failure rather than a load.
  if (isAtSplash && !ref.read(splashRevealProvider)) {
    return null;
  }

  final updateRequired = ref.read(appUpdateRequiredProvider);
  if (updateRequired) {
    if (path == UpdateRequiredScreen.routePath) return null;
    // Only take over from the start/splash or the map. Redirecting replaces
    // the whole stack, which would close navigation, recording or an SOS
    // sheet when a heartbeat response happens to carry the header; the flag
    // stays set, so the page still appears the next time the map is shown.
    if (isAtSplash || path == '/map') return UpdateRequiredScreen.routePath;
  } else if (path == UpdateRequiredScreen.routePath) {
    return '/map';
  }

  if (path == '/library') {
    return '/saved?tab=mine';
  }
  if (path == '/list') {
    return '/saved?tab=collections';
  }
  if (path == '/trips') {
    return '/map';
  }

  if (!loggedIn) {
    if (isAtSplash ||
        (path == AccountRoutes.register && _signupDisabled(ref) && !isGated)) {
      return _guestLandingLocation(ref);
    }
    return null;
  }

  // Gated sign-in / registration (/login?gate=1 or /register?gate=1): never
  // replace the navigation stack on auth completion — the screen itself pops
  // back to the caller (trail page, group sheet, etc.).
  if (isGated &&
      (path == AccountRoutes.login || path == AccountRoutes.register)) {
    return null;
  }

  if (ref.read(pendingConsentsProvider).isNotEmpty) {
    if (_consentGatedAccountRoutes.contains(path) || isAtAuthRoute) {
      return AccountRoutes.consent;
    }
    if (isAtSplash) {
      return _postAuthLocation(ref);
    }
    // Never trap map, trail pages, navigation, SOS, library, or settings.
    return null;
  }

  if (isAtSplash || isAtAuthRoute) {
    return _postAuthLocation(ref);
  }

  return null;
}

@riverpod
class Router extends _$Router {
  @override
  GoRouter build() {
    final refreshListenable = ref.watch(routerListenableProvider);

    final router = GoRouter(
      initialLocation: '/',
      // Flutter hands the data URI of an ACTION_VIEW intent ("Open with",
      // content://...) to the router as the platform's initial route, and the
      // router adopts it over `initialLocation` unless told not to. The file is
      // imported by main.dart via receive_sharing_intent; the router must not
      // try to resolve it as a location. Cold-start half of the guard, see
      // [ignoreInboundUris] for the warm-start half.
      overridePlatformDefaultLocation: true,
      onEnter: ignoreInboundUris,
      navigatorKey: navigatorKey,
      observers: [rootRouteChangeObserver],
      refreshListenable: refreshListenable,
      redirect: (context, state) =>
          resolveRouterRedirect(ref, state.uri.toString()),
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
        GoRoute(
          path: UpdateRequiredScreen.routePath,
          builder: (context, state) => const UpdateRequiredScreen(),
        ),
        // Someone near you sent an SOS (Wave F D2). Top level, on the root
        // navigator, so it covers navigation and every tab. No redirect rule
        // is needed: guests and pending consents already pass every path
        // except `/`.
        GoRoute(
          path: IncomingSosScreen.routePath,
          builder: buildIncomingSosRoute,
        ),

        GoRoute(
          path: AccountRoutes.welcome,
          builder: (context, state) => const WelcomeScreen(),
        ),
        GoRoute(
          path: AccountRoutes.onboarding,
          builder: (context, state) => const OnboardingFlowScreen(),
        ),
        GoRoute(
          path: AccountRoutes.login,
          builder: (context, state) =>
              LoginScreen(isGated: state.uri.queryParameters['gate'] == '1'),
        ),
        GoRoute(
          path: AccountRoutes.register,
          builder: (context, state) =>
              RegisterScreen(isGated: state.uri.queryParameters['gate'] == '1'),
        ),
        GoRoute(
          path: AccountRoutes.consent,
          builder: (context, state) => const ConsentScreen(),
        ),
        GoRoute(
          path: AccountRoutes.profile,
          builder: (context, state) => const AccountProfileScreen(),
        ),
        GoRoute(
          path: AccountRoutes.emergency,
          builder: (context, state) => const EmergencyContactScreen(),
        ),
        GoRoute(
          path: '${AccountRoutes.legal}/:doc',
          builder: (context, state) => LegalDocumentScreen(
            document: state.pathParameters['doc'] ?? 'privacy',
          ),
        ),

        ShellRoute(
          builder: (BuildContext context, GoRouterState state, Widget child) {
            return HiikoLayout(child: child);
          },
          routes: [
            GoRoute(
              path: '/map',
              pageBuilder: _tabPageBuilder((context, state) {
                Geographic? initialCenter;
                double? initialZoom;
                if (state.extra is Map<String, dynamic>) {
                  final extra = state.extra as Map<String, dynamic>;
                  final lat = extra['lat'] as double?;
                  final lon = extra['lon'] as double?;
                  if (lat != null && lon != null) {
                    initialCenter = Geographic(lat: lat, lon: lon);
                  }
                  initialZoom = extra['zoom'] as double?;
                }
                return MapScreen(
                  initialCenter: initialCenter,
                  initialZoom: initialZoom,
                  focusRequest: state.extra,
                );
              }),
            ),
            GoRoute(
              path: '/community',
              pageBuilder: _tabPageBuilder(
                (context, state) => const CommunityScreen(),
              ),
            ),
            GoRoute(
              path: '/profile',
              pageBuilder: _tabPageBuilder(
                (context, state) => const MeScreen(),
              ),
            ),
          ],
        ),
        GoRoute(
          path: '/trail/create',
          builder: (context, state) => const TrailSourceSelectScreen(),
        ),
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const NotificationsScreen(),
        ),
        GoRoute(
          path: '/journal',
          builder: (context, state) => const JournalScreen(),
        ),
        GoRoute(
          path: '/massif/:id',
          builder: (context, state) {
            final massifId = state.pathParameters['id']!;
            return MassifScreen(massifId: massifId);
          },
        ),
        GoRoute(
          path: '/packing',
          builder: (context, state) => PackingListScreen(
            initialSeason: state.uri.queryParameters['season'],
            initialDuration: state.uri.queryParameters['duration'],
            initialAltitude: state.uri.queryParameters['altitude'],
          ),
        ),
        GoRoute(
          path: '/trip-assistant',
          builder: (context, state) => const TripAssistantScreen(),
        ),
        GoRoute(
          path: '/me/heatmap',
          pageBuilder: mapPageBuilder((context, state) {
            final extra = state.extra;
            return ActivityHeatmapScreen(
              initialData: extra is ActivityHeatmapData ? extra : null,
            );
          }),
        ),
        GoRoute(
          path: '/saved',
          builder: (context, state) => Scaffold(
            appBar: HiikoPageHeader(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              leading: HiikoHeaderIconButton(
                key: const ValueKey('saved-back-button'),
                icon: Icons.arrow_back_rounded,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () {
                  final router = GoRouter.maybeOf(context);
                  if (router != null && router.canPop()) {
                    router.pop();
                  } else if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    router?.go('/map');
                  }
                },
              ),
            ),
            body: SavedScreen(initialTab: state.uri.queryParameters['tab']),
          ),
        ),
        GoRoute(
          path: '/library',
          redirect: (context, state) => '/saved?tab=mine',
        ),
        GoRoute(
          path: '/list',
          redirect: (context, state) => '/saved?tab=collections',
        ),
        GoRoute(
          path: '/profile/share',
          builder: (context, state) => const ProfileShareScreen(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(),
          routes: [
            GoRoute(
              path: 'account',
              builder: (context, state) => const SettingsAccountScreen(),
              routes: [
                GoRoute(
                  path: 'devices',
                  builder: (context, state) => const ConnectedDevicesScreen(),
                ),
              ],
            ),
            GoRoute(
              path: 'privacy',
              builder: (context, state) => const SettingsPrivacyScreen(),
            ),
            GoRoute(
              path: 'language',
              builder: (context, state) => const SettingsLanguageScreen(),
            ),
            GoRoute(
              path: 'notifications',
              builder: (context, state) => const SettingsNotificationsScreen(),
            ),
            GoRoute(
              path: 'appearance',
              builder: (context, state) => const SettingsAppearanceScreen(),
            ),
            GoRoute(
              path: 'about',
              builder: (context, state) => const SettingsAboutScreen(),
            ),
            GoRoute(
              path: 'categories',
              builder: (context, state) => const SettingsCategoriesScreen(),
              routes: [
                GoRoute(
                  path: 'subcategories',
                  builder: (context, state) {
                    final extra = state.extra;
                    if (extra is! Category) {
                      // extra is lost across process restart / deep-link — fall back.
                      return const SettingsCategoriesScreen();
                    }
                    return SettingsSubcategoriesScreen(category: extra);
                  },
                ),
              ],
            ),
            GoRoute(
              path: 'regions',
              builder: (context, state) => const SettingsOfflineRegionsScreen(),
            ),
            GoRoute(
              path: 'climbs',
              builder: (context, state) => const SettingsClimbsScreen(),
            ),
          ],
        ),
        GoRoute(
          path: '/settings/region/map',
          pageBuilder: mapPageBuilder((context, state) {
            final path = state.uri.queryParameters['path'] ?? '';
            return SettingsOfflineRegionsMapScreen(path: path);
          }),
        ),
        GoRoute(
          path: '/search',
          builder: (context, state) => const GlobalSearchScreen(),
        ),
        GoRoute(
          path: '/location-search',
          builder: (context, state) => const LocationSearchScreen(),
        ),
        GoRoute(
          path: '/trail/filter',
          builder: (context, state) => const TrailFilterScreen(),
        ),
        GoRoute(
          path: '/trail/sort',
          builder: (context, state) => const TrailSortScreen(),
        ),
        GoRoute(
          path: '/route-planner',
          pageBuilder: mapPageBuilder((context, state) {
            final extra = state.extra as Map<String, dynamic>?;
            final profile = extra?['travelProfile'] as String? ?? 'pedestrian';
            final costingOptions =
                extra?['costingOptions'] as Map<String, dynamic>?;
            final lat = extra?['lat'] as double?;
            final lon = extra?['lon'] as double?;
            final center = (lat != null && lon != null)
                ? Geographic(lat: lat, lon: lon)
                : const Geographic(lat: 0, lon: 0);
            // Edit-mode seed anchors; edit mode is inferred from this list being
            // non-empty, not from a separate flag.
            final seedAnchors = extra?['seedAnchors'] as List<Geographic>?;
            // Full-resolution per-segment polylines aligned with seedAnchors —
            // preserves the original recorded route until the user edits it.
            final seedSegmentPolylines =
                extra?['seedSegmentPolylines'] as List<List<Geographic>>?;
            // Ignored without a real lat/lon — it would anchor (0,0).
            final anchorAtCenter =
                extra?['anchorAtCenter'] == true && lat != null && lon != null;
            return RoutePlannerScreen(
              travelProfile: profile,
              initialCostingOptions: costingOptions,
              initialCenter: center,
              seedAnchors: seedAnchors,
              seedSegmentPolylines: seedSegmentPolylines,
              anchorAtCenter: anchorAtCenter,
            );
          }),
        ),
        GoRoute(
          path: '/planner/multi-day',
          builder: (context, state) {
            final extra = state.extra;
            final seed = extra is MultiDayItinerarySeed ? extra : null;
            return MultiDayPlannerScreen(seed: seed);
          },
        ),
        GoRoute(
          path: '/journal/compare',
          builder: (context, state) => CompareActivitiesScreen(seed: state.extra is CompareActivitiesSeed ? state.extra as CompareActivitiesSeed : null),
        ),
        ...vf45Routes(),
        GoRoute(
          path: '/record',
          pageBuilder: (context, state) {
            // extra: either an ActiveNavigationEntity resume seed when
            // re-entering an in-progress recording (see main.dart's
            // _maybeResume rec branch), or a {'lat', 'lon', 'position',
            // 'costing'} map with the real GPS fix and chosen travel
            // profile resolved before starting a fresh recording (see
            // trail_source_select_screen.dart's _openRecorder) — null for
            // neither case falls back to NavigationScreen's own default.
            final extra = state.extra;
            final resume = extra is ActiveNavigationEntity ? extra : null;
            final center = extra is Map
                ? Geographic(
                    lat: extra['lat'] as double,
                    lon: extra['lon'] as double,
                  )
                // A resumed session has no fresh GPS fix yet either (that's
                // still pending, same as a brand-new recording) — center on
                // its last known breadcrumb point instead of falling all the
                // way through to Geographic(0, 0).
                : (resume?.breadcrumbPolyline != null
                      ? PolylineUtil.decode(
                          resume!.breadcrumbPolyline!,
                        ).lastOrNull
                      : null);
            final seedPosition = extra is Map
                ? extra['position'] as geo.Position?
                : null;
            final recordingCosting = extra is Map
                ? extra['costing'] as String?
                : null;
            return navigationHandoffPage(
              state,
              NavigationRouteHandoff(
                session: const ActiveNavSession(
                  trailId: null,
                  trailName: '',
                  isRecordingOnly: true,
                ),
                screenBuilder: (_) => NavigationScreen(
                  id: '',
                  response: const NavigateResponse(maneuvers: [], shape: []),
                  isRecording: true,
                  resumeSession: resume,
                  initialCenter: center,
                  initialPosition: seedPosition,
                  recordingCosting: recordingCosting,
                ),
              ),
            );
          },
        ),
        GoRoute(
          path: '/tour/done',
          builder: (context, state) {
            final extra = state.extra;
            if (extra is TourDoneArgs) {
              return TourDoneScreen(args: extra);
            }
            return const MapScreen();
          },
        ),
        GoRoute(
          path: '/trail/create/edit',
          pageBuilder: mapPageBuilder((context, state) {
            final extra = state.extra;
            if (extra is Trail) {
              pendingImportedTrail = null;
              return TrailCreateScreen(trail: extra);
            }
            // extra is lost across process restart / deep-link, or a same-process
            // router refresh mid-navigation — recover a pending imported trail if
            // any, else fall back to the source selector.
            final pending = pendingImportedTrail;
            if (pending != null) return TrailCreateScreen(trail: pending);
            return const TrailSourceSelectScreen();
          }),
        ),
        GoRoute(
          // Declared before '/trail/:id' by convention (same as
          // '/trail/create' and '/trail/create/edit'). A not-yet-uploaded
          // trail has no server id (a local-sentinel id is blanked at the
          // model boundary), so '/trail/${trail.id}' would emit '/trail/',
          // which go_router canonicalizes to '/trail', a path with no route.
          // `Trail.localId` is the only stable handle a local capture has.
          path: '/trail/local/:localId',
          builder: (context, state) {
            final localId = state.pathParameters['localId']!;
            final section = state.uri.queryParameters['section'];
            return TrailDetailScreen(
              id: '',
              localId: localId,
              initialSection: section,
            );
          },
          routes: [
            GoRoute(
              path: 'map',
              pageBuilder: mapPageBuilder((context, state) {
                final localId = state.pathParameters['localId']!;
                return TrailDetailMapScreen(id: '', localId: localId);
              }),
            ),
          ],
        ),
        GoRoute(
          path: '/trail/:id',
          builder: (context, state) {
            final trailId = state.pathParameters['id']!;
            final section = state.uri.queryParameters['section'];
            return TrailDetailScreen(id: trailId, initialSection: section);
          },
          routes: [
            GoRoute(
              path: 'map',
              pageBuilder: mapPageBuilder((context, state) {
                final trailId = state.pathParameters['id']!;
                return TrailDetailMapScreen(id: trailId);
              }),
            ),
            GoRoute(
              path: 'navigate',
              pageBuilder: (context, state) {
                final trailId = state.pathParameters['id']!;
                final extra = state.extra;
                if (extra
                    is! (
                      NavigateResponse,
                      ActiveNavigationEntity?,
                      geo.Position?,
                    )) {
                  // extra is lost across process restart / deep-link — fall back.
                  return mapPageBuilder(
                    (context, state) => TrailDetailScreen(id: trailId),
                  )(context, state);
                }
                final (response, resumeSession, seedPosition) = extra;
                // G6: the hike lives in ActiveNavigationHost, above the
                // router. This page only hands the session over and pops.
                return navigationHandoffPage(
                  state,
                  NavigationRouteHandoff(
                    session: ActiveNavSession(
                      trailId: trailId,
                      trailName: '',
                      isRecordingOnly: false,
                    ),
                    screenBuilder: (_) => NavigationScreen(
                      id: trailId,
                      response: response,
                      resumeSession: resumeSession,
                      initialPosition: seedPosition,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        GoRoute(
          path: '/waypoint/create',
          builder: (context, state) {
            final extra = state.extra;
            if (extra is! Waypoint) return const MapScreen();
            return WaypointCreateScreen(waypoint: extra);
          },
        ),
        GoRoute(
          path: '/list/:id',
          builder: (context, state) {
            final listId = state.pathParameters['id']!;
            return ListDetailScreen(id: listId);
          },
          routes: [
            GoRoute(
              path: 'map',
              pageBuilder: mapPageBuilder((context, state) {
                final listId = state.pathParameters['id']!;
                return ListDetailMapScreen(id: listId);
              }),
            ),
          ],
        ),
        GoRoute(
          path: '/profile/:handle',
          builder: (context, state) {
            final handle = state.pathParameters['handle']!;
            return ProfileScreen(handle: handle);
          },
          routes: [
            GoRoute(
              path: 'trails',
              builder: (context, state) {
                final handle = state.pathParameters['handle']!;
                return ProfileTrailScreen(handle: handle);
              },
              routes: [
                GoRoute(
                  path: 'map',
                  pageBuilder: mapPageBuilder((context, state) {
                    final handle = state.pathParameters['handle']!;
                    return ProfileTrailMapScreen(handle: handle);
                  }),
                ),
              ],
            ),
            GoRoute(
              path: 'lists',
              builder: (context, state) {
                final handle = state.pathParameters['handle']!;
                return ProfileListScreen(handle: handle);
              },
            ),
            GoRoute(
              path: 'followers',
              builder: (context, state) {
                final handle = state.pathParameters['handle']!;
                return ProfileFollowScreen(handle: handle, type: 'followers');
              },
            ),
            GoRoute(
              path: 'following',
              builder: (context, state) {
                final handle = state.pathParameters['handle']!;
                return ProfileFollowScreen(handle: handle, type: 'following');
              },
            ),
          ],
        ),
      ],
    );
    ref.read(consentNavigationControllerProvider).attachRouter(router);
    ref.read(consentPromptPolicyProvider).attachRouter(router);
    return router;
  }
}
