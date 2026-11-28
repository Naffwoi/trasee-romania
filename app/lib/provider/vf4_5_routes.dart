import 'package:go_router/go_router.dart';
import 'package:hiiko/routes/climb_companions_screen.dart';
import 'package:hiiko/routes/nearby_friends_screen.dart';
import 'package:hiiko/routes/official_map_screen.dart';
import 'package:hiiko/routes/ski_slopes_screen.dart';
import 'package:hiiko/routes/snow_day_screen.dart';

/// Routes added for VF4-5 (S04, S08, S09, I04, I07).
List<RouteBase> vf45Routes() => [
  GoRoute(
    path: '/friends/nearby',
    builder: (context, state) => const NearbyFriendsScreen(),
  ),
  GoRoute(
    path: '/map/official',
    builder: (context, state) => const OfficialMapScreen(),
  ),
  GoRoute(
    path: '/journal/companions',
    builder: (context, state) => const ClimbCompanionsScreen(),
  ),
  GoRoute(
    path: '/journal/snow-day',
    builder: (context, state) => const SnowDayScreen(),
  ),
  GoRoute(
    path: '/ski/slopes',
    builder: (context, state) => const SkiSlopesScreen(),
  ),
];
