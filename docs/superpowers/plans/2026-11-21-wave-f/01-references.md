# Wave F: references worth reading before coding

Part of [Wave F](../2026-11-21-wave-f-field-test-fixes.md). This page lists the outside sources (open-source code, platform docs, papers) that bear on the Wave F tasks, and says what each one changes in the plan. Sources were opened and read on 2026-11-21/22: GitHub code through the API, Apple docs through their JSON pages, Android docs through the reference pages. Where I only saw a search summary, or could not verify something, the text says so. Task IDs are the plan's (A1…A10, B1…B4, C1…C8, D1…D4, E0…E5, G6.x).

**Licence note.** The repo is **AGPL-3.0** (`/LICENSE`; `app/` has no licence file of its own, so the root one applies).
- **May copy, keeping the notice:** MIT (mad-location-manager, Valhalla, geolocator), BSD-2/3 (MapLibre Native, OSRM, flutter-maplibre, flutter_local_notifications), Apache-2.0 (Organic Maps, OpenTracks, GraphHopper, gpxpy, tracelet, Berty). Apache-2.0 code can go into a GPLv3/AGPLv3 work.
- **May copy, because AGPLv3 §13 allows combining with GPLv3:** GPL-3.0 code (OsmAnd *code*, Meshtastic firmware/Android, GPXSee, Briar "v3 or later"). OsmAnd *artwork* is CC-BY-NC-ND, and some of it is proprietary: never copy it.
- **Learn only:** GPSLogger (its `LICENSE.md` is the plain GPLv2 text; I did not check whether the files say "or later", so treat it as GPLv2-only, which AGPLv3 can't take in). Papers, Apple/Google docs and blog posts: learn from them, don't paste.
- In practice the Wave F code is small, pure Dart, so "copy" means porting a formula or a constant with a comment that names the source. That is fine under every licence above.

## Top 15: read these first

| # | Source | What it gives us | Task |
|---|---|---|---|
| 1 | [MapLibre Native #4796](https://github.com/maplibre/maplibre-native/issues/4796) + `maplibre_ios-0.3.7/lib/src/map_state.dart:229-250` | The iOS `setCamera` → `mbgl::LatLng` "latitude must not be NaN" abort happens **inside MapLibre** when the view frame is still 0×0. Our Dart values can be perfectly valid when it happens. This matches the stack in T5 exactly. | **E0, E5, E0b, G6.1** |
| 2 | tracelet 3.8.8 iOS `ConfigManager.swift:129, :574` + our `tracelet_position_source.dart` | The native default is `pausesLocationUpdatesAutomatically = true`. We never pass an `IosConfig`, so iOS is allowed to pause the GPS. Apple: after a pause, the app has to restart updates itself. | **A3, T2** |
| 3 | tracelet `LocationEngine.swift:168-191` + our `tracelet_position_source.dart:99` (`useKalmanFilter: true`) | tracelet already runs a native Kalman filter. A7 would filter fixes that are already filtered. | **A7, A1** |
| 4 | [Android `Location`](https://developer.android.com/reference/android/location/Location) | `getAccuracy()` is a 68th-percentile *radius*. `getAltitude()` is height above the **WGS84 ellipsoid**, not above sea level. `getMslAltitudeMeters()` exists on API 34+. `getElapsedRealtimeNanos` is the clock to use for intervals. | **A7, A8, A10, A2** |
| 5 | [Organic Maps `libs/map/gps_track_filter.cpp`](https://github.com/organicmaps/organicmaps/blob/master/libs/map/gps_track_filter.cpp) | The simplest proven rule against stationary drift in a recorded track: overlapping-accuracy-circle rejection, a 10 m minimum step, a 2 m/s² acceleration cap and a 45° direction check. | **A1, A2** |
| 6 | [Newson & Krumm 2009](https://www.microsoft.com/en-us/research/publication/hidden-markov-map-matching-noise-sparseness/) (PDF §3-4) | σz = 4.07 m (a robust median-absolute-deviation estimate), β from the median route-vs-great-circle difference. Drop points within 2σz of the previous one. Map matching stays good at 30 s sampling. | **C8, A9** |
| 7 | [Apple CMAttitudeReferenceFrame](https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe) / `xTrueNorthZVertical` | In that frame X points to **true north** and Z is vertical, so it is *not* the contract's X-east/Y-north frame. It needs location services, and Core Motion shows the calibration prompt by itself. | **A6** |
| 8 | [Android `SensorEvent`](https://developer.android.com/reference/android/hardware/SensorEvent) + [AOSP sensor types](https://source.android.com/docs/core/interaction/sensors/sensor-types) | The rotation vector's `values[4]` is the heading accuracy in radians (−1 = unknown), with a required 95 % bound. The step counter may lag up to 10 s, the step detector < 2 s. Significant motion must fire within 10 s of walking but may miss "as long as it isn't repeated". | **A4, A6, A3** |
| 9 | [OsmAnd `OsmAndLocationProvider.java`](https://github.com/osmandapp/OsmAnd/blob/master/OsmAnd/src/net/osmand/plus/OsmAndLocationProvider.java) | Compass: sin/cos low-pass with k = 0.04, `GeomagneticField` declination, screen-rotation correction. Fixes count as stale after 2 min and gone after 20 min. Dynamic geoid correction from `getMslAltitudeMeters`. | **A6, A8, B3** |
| 10 | [OsmAnd `RoutingHelper.java`](https://github.com/osmandapp/OsmAnd/blob/master/OsmAnd/src/net/osmand/plus/routing/RoutingHelper.java) + `RouteRecalculationHelper.java` | Off-route threshold = 2 × (30 m + accuracy). Recalculation back-off starts at 3 s, grows ×1.5 per recalculation, capped at 120 s. A full recalculation after 3 recalculations within 2 min. | **C1, C4** |
| 11 | [Organic Maps `routing_session.cpp`](https://github.com/organicmaps/organicmaps/blob/master/libs/routing/routing_session.cpp) + `routing_settings.cpp` | Rebuild only after more than 10 "moving away" fixes. Pedestrian `m_matchRoute = false`: they deliberately do **not** snap the walker's arrow to the route. Matching threshold 20 m. | **C8, C1** |
| 12 | [OpenTracks `PressureSensorUtils.java`](https://github.com/OpenTracksApp/OpenTracks/blob/main/src/main/java/de/dennisguse/opentracks/sensors/PressureSensorUtils.java) + OsmAnd `ElevationDiffsCalculator.kt` | Barometric gain: 3 m dead band, exponential smoothing α = 0.3. GPS/DEM gain: Douglas-Peucker over (distance, elevation) with a 7 m threshold. | **A8** |
| 13 | [Valhalla route API reference](https://github.com/valhalla/valhalla/blob/master/docs/docs/api/route/api-reference.md) + [Meili configuration](https://github.com/valhalla/valhalla/blob/master/docs/docs/contributing/architecture/meili/configuration.md) | Pedestrian options (`max_hiking_difficulty` defaults to 1, `use_tracks`, `walking_speed`, `shortest`), `trace_attributes` for matching a walked segment to OSM paths, and Meili defaults (σz 4.07, β 3, search radius 50 m). | **C1, C2, G6.4** |
| 14 | [Android full-screen intent limits](https://source.android.com/docs/core/permissions/fsi-limits) + [Play policy](https://support.google.com/googleplay/android-developer/answer/13392821) + flutter_local_notifications README | On Play installs, the full-screen intent is revoked unless the app does calling or alarms. A safety app isn't on the list, so it has to ask the user. `requestFullScreenIntentPermission()` exists in v18. A raw sound referenced only by name needs a `keep.xml` entry. | **D3, 0.3** |
| 15 | Apple [`timeSensitive`](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive) / [`critical`](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/critical) | Time Sensitive gets through Focus and Summary but does **not** get past the mute switch. Only Critical does, and it needs the approved entitlement. | **D3, DF-4** |

---

## 1. Pedestrian GPS filtering on phones (A1, A2, A3, A7)

### Sources and takeaways

**tracelet 3.8.8 (Apache-2.0, our own dependency, pub cache `~/.ext-sdk/pub-cache/hosted/pub.dev/tracelet_*-3.8.8`)**
- `tracelet_ios/.../TraceletSDK/location/LocationEngine.swift:168-191`: a Rust-backed `KalmanLocationFilter` is built whenever `useKalmanFilter` is true. Our config sets it true (`tracelet_position_source.dart:99`). The same engine runs a `LocationProcessor` with `trackingAccuracyThreshold`, `maxImpliedSpeed`, **elasticity** (`disableElasticity` defaults to `false`, `ConfigManager.swift` ≈ `:541`; this is the transistorsoft-style feature that widens the distance filter with speed), adaptive mode and sparse updates.
- `ConfigManager.swift:129` / `:574`: the native default is `pausesLocationUpdatesAutomatically = true`. The Dart `IosConfig` getter says the default is `false` (`tracelet-3.8.8/lib/src/models/ios_config.dart`, `pausesLocationUpdatesAutomatically => … ?? false`). But `toMap()` leaves out unset keys, and `TraceletHostApiImpl.swift:85` forwards `nil`, so the **native `true` wins**. `LocationEngine.swift:937` applies it in `configureLocationManager()`. `grep` over our `lib/` finds no `IosConfig` and no `ios:` argument, so this is our state today.
- `activityType`: the Dart default is `.other`, and so is the native fallback when it isn't set. Native falls back to `.otherNavigation` only when a value can't be parsed (`ConfigManager.swift:144-170`).

**Apple Core Location** ([`pausesLocationUpdatesAutomatically`](https://developer.apple.com/documentation/corelocation/cllocationmanager/pauseslocationupdatesautomatically), [`CLActivityType.fitness`](https://developer.apple.com/documentation/corelocation/clactivitytype/fitness), [`.otherNavigation`](https://developer.apple.com/documentation/corelocation/clactivitytype/othernavigation), [`horizontalAccuracy`](https://developer.apple.com/documentation/corelocation/cllocation/horizontalaccuracy), [`allowDeferredLocationUpdates`](https://developer.apple.com/documentation/corelocation/cllocationmanager/allowdeferredlocationupdates(untiltraveled:timeout:)))
- On a pause, the system "powers down the appropriate hardware", and it is "your responsibility to restart location services". With when-in-use permission, a pause "ends access to location changes until the app launches again".
- `.fitness` is for "dedicated fitness sessions" and "disables indoor positioning". `.otherNavigation` covers "pedestrian navigation tracking that's not tied to a road network, paths, or trails". Both "might cause the system to pause" **if** pausing is allowed.
- `horizontalAccuracy` is "the radius of uncertainty". Apple states **no confidence level**, unlike Android.
- Deferred updates need `kCLLocationAccuracyBest` and `distanceFilter = kCLDistanceFilterNone`. The API is old (deprecated since iOS 13 in the SDK headers, as far as I recall; not re-verified). Don't build on it.

**Android `Location`** ([reference](https://developer.android.com/reference/android/location/Location))
- `getAccuracy()`: "horizontal accuracy radius … at the 68th percentile confidence level". The same 68 % wording applies to speed, bearing and vertical accuracy.
- `getAltitude()`: "meters above the WGS84 reference ellipsoid". `getMslAltitudeMeters()` / `getMslAltitudeAccuracyMeters()` (API 34) give height above sea level.
- Fixes carry both Unix time and elapsed-realtime-since-boot. Intervals should use elapsed realtime, because wall-clock time can jump.

**mad-location-manager** ([GitHub](https://github.com/maddevsio/mad-location-manager), MIT, last push 2025-06, 575★, effectively dormant)
- `madlocationmanager/.../Filters/GPSAccKalmanFilter.java`: 4-state [x, y, vx, vy] filter. The control input is the accelerometer rotated to east/north. `rebuildQ` grows Q with `m_predictCount` (the number of predictions since the last update) instead of dt.
- **Pitfall in their code:** `rebuildR` calls `m_kf.R.scale(posSigma)` with `posDev = loc.getAccuracy()` (`KalmanLocationService.java:563`). That uses the accuracy in metres *as a variance*, so the noise model is wrong by a factor of `accuracy`. Velocity error is faked as `accuracy × 0.1` (`:567`).
- The README targets "driver's and couriers' apps". With a phone in a pocket, accelerometer integration is not usable for walking. Take the structure and the GeoHash idea, not the tuning.
- `Loggers/GeohashRTFilter.java` (precision 6, at least 2 points per cell, `Utils.java:23-24`) only reports a point once two fixes fall in the same ≈ 1.2 km × 0.6 km cell. Too coarse for a hiking dot.

**Organic Maps** ([GitHub](https://github.com/organicmaps/organicmaps), Apache-2.0, pushed daily, 16k★)
- `libs/map/gps_track_filter.cpp`, `GpsTrackFilter::IsGoodPoint` / `IsGoodVector`, filtering the **recorded** track:
  - `kMinHorizontalAccuracyMeters = 250`;
  - `kClosePointDistanceMeters = 10`: drop the point if it is < 10 m from the last accepted one;
  - **drop it if it is closer to the last accepted point than that point's accuracy AND its own accuracy > 0.5 × the last accepted accuracy** ("accuracy areas are intersected");
  - `kMaxAcceptableAcceleration = 2 m/s²` (speed between fixes against the previous fix's speed);
  - `IsGoodVector`: direction within 45° of the previous step and distance ≤ max(10 m, 2 × the previous step);
  - fixes without speed are skipped altogether.
- `iphone/Maps/Core/Location/MWMLocationManager.mm:434-464`: pedestrian routing uses `CLActivityTypeOtherNavigation`, `pausesLocationUpdatesAutomatically = NO`, `headingFilter = 3.0`, distance filter 2 m, `kCLLocationAccuracyBest` on battery and `…BestForNavigation` while charging.

**OsmAnd** ([GitHub](https://github.com/osmandapp/OsmAnd), GPLv3 code, pushed daily)
- `OsmAnd/src/net/osmand/plus/OsmAndLocationProvider.java`:
  - `ACCURACY_FOR_GPX_AND_ROUTING = 50` (`:93`);
  - `LOCATION_TIMEOUT_TO_BE_STALE = 2 min`, `STALE_LOCATION_TIMEOUT_TO_BE_GONE = 20 min` (`:97-98`);
  - `NOT_SWITCH_TO_NETWORK_WHEN_GPS_LOST_MS = 12000` (`:95`): for 12 s after a GPS fix, network fixes are ignored;
  - `LOST_LOCATION_CHECK_DELAY = 18000` (`:89`).
- `SavingTrackHelper.java:557-567` + `OsmandSettings.java:1877-1895` (recording): pedestrian interval 10 s, `SAVE_TRACK_PRECISION` 50 m. Minimum distance and minimum speed default to 0, and the code comment says they *must* stay 0 for the default profile.

**OpenTracks** ([GitHub](https://github.com/OpenTracksApp/OpenTracks), Apache-2.0, **archived on GitHub 2025-08**; development moved to Codeberg, which I did not open)
- `res/values/settings.xml:57-121`: recording distance interval 10 m; `max_recording_distance` 200 m (a larger jump starts a new segment, `TrackRecordingManager.java:197-198`); GPS accuracy threshold 50 m; idle after 10 s without a 10 m move (`TrackStatisticsUpdater.java:156-163`).

**GPSLogger** ([GitHub](https://github.com/mendhak/gpslogger), GPLv2, active), learn only
- `GpsLoggingService.java:1111-1135`: when a fix is worse than the minimum accuracy, it keeps listening for a "retry period" and only then gives up. That is a better answer to "first fix after a tier change is poor" than a flat reject (A1 rule 2).

**Strava / Komoot / Garmin / Gaia engineering posts on auto-pause and stationary drift:** I did not find primary engineering posts with algorithm details in the time available; what I saw were support pages. **Not verified, not used.** The owner's own Strava data (T1: about 2.5 km of drift while sitting) is better evidence than any blog post.

### What this changes or confirms in our plan
- **A3: add.** Pass `ios: tl.IosConfig(pausesLocationUpdatesAutomatically: false, activityType: tl.LocationActivityType.otherNavigation)` in `buildConfigForTier`, and add a unit test that the built config carries both. Evidence: tracelet `ConfigManager.swift:129/:574` (native default `true`) and Apple's pause docs. This is a plausible contributor to the iPhone's 3–16 min holes (T2) that the plan doesn't mention. Choose `.otherNavigation` over `.fitness`: Apple's wording fits, Organic Maps uses it for pedestrians, and `.fitness` turns indoor positioning off (cabins).
- **A7 / A1: change.** Set `useKalmanFilter: false` in `_locationFilter` (`tracelet_position_source.dart:99`) once A7 is wired, so the Dart filter sees **raw** fixes. Two filters in series give time-correlated input. A7's innovation test assumes independent fixes, so it would accept drift and reject real turns. The A9 replay then measures our filter rather than tracelet's. Also consider `disableElasticity: true` for hiking tiers: with elasticity, the 3 m filter quietly widens with speed.
- **A7: change R.** For a 2-D isotropic Gaussian, the 68 % radius is 1.515 σ (from 1 − e^(−k²/2) = 0.68). So `R = diag((acc/1.515)², (acc/1.515)²)`, not `acc²`. With `acc²` the χ² gate at 9.21 behaves like a gate at ≈ 21, which lets 2.3× larger jumps through. Keep the `max(acc, 4 m)` floor. iOS states no confidence level, so use the same conversion there and **check it on the A9 replay**: the mean of d² on accepted fixes (the "NIS") should be about 2.
- **A1 / A2: change the min-step rule** to Organic Maps' overlap rule: drop a fix if it is within the last accepted fix's accuracy and its own accuracy is > 0.5 × that one, plus the 10 m minimum step **for the recorded track**. This is what stops the "sitting adds km" effect without a step counter. Keep 3 m (or none) for the *dot*.
- **A1 rule 2: change** "reject the first fix after a tier change unless ≤ 15 m" to "after a tier change, wait up to 20 s for a fix ≤ 15 m; if none comes, accept the best one seen" (GPSLogger's retry period). Otherwise a forest with 20 m fixes gets locked out after every tier change.
- **A2: confirm**, using the fix's own time. On Android, `Location.getElapsedRealtimeNanos` is the reliable interval clock. If tracelet only exposes the wall-clock timestamp, use it but clamp a negative dt to "reject".
- **A2 gap marker: confirm.** OpenTracks starts a new segment on a jump > 200 m, our plan on a time gap > 120 s. Do both.
- **B3 / C6: confirm** the stale semantics. OsmAnd treats an own fix as stale at 2 min and gone at 20 min. Our A3 "`stale: true` when the fix is > 60 s old" is stricter, which is fine for a group.

## 2. Pedestrian dead reckoning and step detection (A4, A7 stride)

### Sources and takeaways
- **Android [`Sensor`](https://developer.android.com/reference/android/hardware/Sensor):** `TYPE_STEP_COUNTER` is "steps since the last reboot while activated", is "reset to zero only on a system reboot", and the event timestamp is "the time when the last step for that event was taken". The app "needs to stay registered", because the counter "does not count steps if it is not activated". `TYPE_STEP_DETECTOR` sends one event per step, timed at foot strike, "for example to perform dead reckoning". Both need `ACTIVITY_RECOGNITION`.
- **AOSP [sensor types](https://source.android.com/docs/core/interaction/sensors/sensor-types):** step detector latency "less than two seconds"; step counter "can have a higher latency (up to 10 seconds)", with a full day's count within 10 %.
- **Apple [`CMPedometer.startUpdates(from:)`](https://developer.apple.com/documentation/coremotion/cmpedometer/startupdates(from:withhandler:)):** the data is *cumulative* from the start date. "When the app is suspended, the delivery of updates stops temporarily." That is fine for us, because a location-background app isn't suspended. [`currentCadence`](https://developer.apple.com/documentation/coremotion/cmpedometerdata/currentcadence) is in steps per second and is nil when not yet available or not supported. Apple gives no latency figure. In my experience updates arrive every few seconds, but **I did not verify a number**.
- **Stride models (Weinberg, cadence-based):** I did not open a primary paper in this pass, so I won't quote constants. The plan's approach, learning stride = GPS distance / steps on good fixes and clamping it to 0.45–1.0 m, is the standard pragmatic one and needs no model.

### What this changes or confirms in our plan
- **A4: change** "0 steps for 15 s → stationary". With counter batching of up to 10 s (AOSP), 15 s gives false "still" on some phones. Either (a) also register `TYPE_STEP_DETECTOR` (< 2 s latency, same permission) and use it for *moving/still*, keeping the counter for totals; or (b) keep the counter only, and use 25–30 s for "still" and "≥ 1 increment" for "moving". (a) is better for the dot and costs nothing extra.
- **A4: add** handling for counter resets. The value restarts at 0 after a reboot and is a float. Compute deltas, and treat a negative delta as a reset. On iOS, start `CMPedometer` from the navigation start date, so a restart re-delivers the cumulative total instead of 0.
- **A7 stride: confirm.** Also cap the speed prior at 2.5 m/s, so a wrong stride on a descent can't run away.
- **A3 watchdog: confirm.** AOSP explicitly allows significant motion to miss ("acceptable as long as it isn't done repeatedly"), so the app must not rely on it alone. The step or accelerometer watchdog is the right fix for T11.

## 3. Map matching to a known trail; off-route (C1, C6, C8)

### Sources and takeaways
- **Newson & Krumm, "Hidden Markov Map Matching Through Noise and Sparseness", ACM SIGSPATIAL 2009** ([MSR page](https://www.microsoft.com/en-us/research/publication/hidden-markov-map-matching-noise-sparseness/), PDF read):
  - σz = 1.4826 × the median of |fix − true road point| = **4.07 m** on their data;
  - β = (1/ln 2) × the median of |great-circle − route distance|;
  - **preprocessing removes points within 2σz of the previous kept point**, "until we see a point that is at least 2σz away … our confidence is low that the apparent movement is due to actual vehicle movement", which removed 38.9 % of their 1 Hz data;
  - accuracy "barely degraded" at 30 s sampling (0.11 % error);
  - §4.2 lists the HMM-break conditions and the fix (drop unmatchable points).
- **Valhalla Meili** ([configuration](https://github.com/valhalla/valhalla/blob/master/docs/docs/contributing/architecture/meili/configuration.md), MIT, very active): `sigma_z` 4.07, `beta` 3, `search_radius` 50 m (at most 100), `breakage_distance` 2000 m, `interpolation_distance` 10 m, `turn_penalty_factor` 0. [map-matching API](https://github.com/valhalla/valhalla/blob/master/docs/docs/api/map-matching.md): `trace_route` / `trace_attributes`, `shape_match` = `map_snap` for GPS input, and per-request `trace_options.search_radius`, `gps_accuracy` and `breakage_distance`.
- **OsmAnd `RoutingHelper.java`** (GPLv3):
  - `POS_TOLERANCE = 60`;
  - `getPosTolerance(acc) = 30 + acc` (`:761-766`);
  - default allowed deviation = 2 × posTolerance (`:768-780`), i.e. **76 m at 8 m accuracy**;
  - a wrong direction is checked against a point 15 m back (`:486-494`);
  - pedestrians use posTolerance/2 for projection (`:559, :581`).
- **OsmAnd `RouteRecalculationHelper.java`:** the wait between recalculations starts at 3000 ms, grows ×1.5 and is capped at 120 000 ms (`:173-178`). `RECALCULATE_THRESHOLD_COUNT_CAUSING_FULL_RECALCULATE = 3` within 2 min (`:42-43`).
- **Organic Maps `routing_session.cpp:335-363`:**
  - `m_moveAwayCounter` grows by 1 per fix moving away from the last good projection (by 2 if speed is above the minimum), and a rebuild happens when it exceeds `kOnRouteMissedCount = 10`;
  - fixes that don't change the distance by more than 1 cm are ignored;
  - for a followed **track**, fixes with accuracy > `m_matchingThresholdM` are ignored entirely (`:292`).
  - `routing_settings.cpp`, pedestrian: `m_matchRoute = false`, `m_matchingThresholdM = 20`, `m_finishToleranceM = 15`.
- **GraphHopper map matching** (Apache-2.0) and **OSRM `match`** (BSD-2): both are server HMMs from the same family. Not needed on the device, because we already have a single-route streaming HMM (`util/route/map_matcher.dart`).

### What this changes or confirms in our plan
- **C8: keep, but be aware the sources disagree.** Organic Maps chose *not* to snap pedestrians (`m_matchRoute = false`). On narrow mountain trails a snapped dot hides the 20–40 m offset that tells a hiker they took the wrong fork. Keep C8's snap, but (a) never snap when the matcher has been on a segment for < 3 fixes *or* the filtered accuracy is > 20 m (Organic Maps' pedestrian threshold), and (b) unsnap at once (not after 2 fixes) when the cross-track distance exceeds `max(25 m, 1.5 × acc)` **and** the step count says the user moved more than that distance. Add a replay assertion: at the km 1.6 fork the dot leaves the line within 30 s.
- **C8 / A9: add** Newson & Krumm's 2σz rule to the **matcher input**: with σz ≈ max(4 m, acc/1.515), skip matcher updates for filtered fixes that moved < 2σz. This is a cheap second guard against stationary jitter flipping the matched segment.
- **C1: confirm the thresholds.** The plan's ≥ 120 m off and confirmed is more conservative than OsmAnd's 2 × (30 + acc), which is right for "offer another route" (as opposed to "you're off the route"). **Add** OsmAnd's back-off to C2's Valhalla calls: wait 3 s, then ×1.5 per call, capped at 120 s, alongside `MoveOrElapsedGate`. That way a dead zone doesn't spam the server.
- **C1: add**, if you want a stronger signal than "the distance to the end shrank". Send the last ≈ 600 m of filtered fixes to Valhalla `trace_attributes` (pedestrian, `shape_match: map_snap`, `gps_accuracy` = the median accuracy). If the match comes back with mostly `path`/`footway`/`track` edges, the user *is on a mapped path*, and only then ask for the alternate route. This is one more request per check, from the same backend. Optional.

## 4. Barometric altitude on phones (A8, A10)

### Sources and takeaways
- **Apple:** [`CLLocation.altitude`](https://developer.apple.com/documentation/corelocation/cllocation/altitude) is **orthometric (EGM2008)**; [`ellipsoidalAltitude`](https://developer.apple.com/documentation/corelocation/cllocation/ellipsoidalaltitude) is WGS84. [`CMAltimeter.startAbsoluteAltitudeUpdates`](https://developer.apple.com/documentation/coremotion/cmaltimeter/startabsolutealtitudeupdates(to:withhandler:)) works on iPhone 12 and later only, and [`CMAbsoluteAltitudeData.accuracy`](https://developer.apple.com/documentation/coremotion/cmabsolutealtitudedata/accuracy) is "one standard deviation". `startRelativeAltitudeUpdates` "does nothing" when there is no barometer.
- **Android:** `getAltitude()` is **ellipsoidal**. `getMslAltitudeMeters()` is on API 34+. AOSP: for elevation, "sea-level pressure (changing depending on the weather) must be used as a reference".
- **OsmAnd `OsmAndLocationProvider.java:595-640`:** when the fix has an MSL altitude with accuracy ≤ 10 m (`MSL_CALIBRATION_MAX_ACCURACY`), it caches the geoid offset `getAltitude() − getMslAltitudeMeters()` and reuses it for fixes without MSL within 100 km (`DYNAMIC_GEOID_OFFSET_MAX_DISTANCE`). Otherwise it uses a bundled geoid grid.
- **OpenTracks `sensors/PressureSensorUtils.java`:**
  - `ALTITUDE_CHANGE_DIFF_M = 3.0` dead band;
  - `EXPONENTIAL_SMOOTHING = 0.3` on hPa;
  - `p0 = PRESSURE_STANDARD_ATMOSPHERE`;
  - when the change exceeds 3 m, it credits exactly ±3 m and moves the reference by 3 m (a "ratchet", not a jump to the new value);
  - `AggregatorBarometer.java` sums gain and loss this way.
- **OsmAnd `OsmAnd-shared/.../gpx/ElevationDiffsCalculator.kt`:** `ELE_THRESHOLD = 7.0`. It finds extremes with Douglas-Peucker on (distance, elevation) and sums the climbs between consecutive extremes. This is for GPS/SRTM elevation, which is much noisier than a barometer.
- **gpxpy** (Apache-2.0) and **GPXSee** (GPLv3) use smoothing plus thresholds too. I did not open their code in this pass.

### What this changes or confirms in our plan
- **A10: confirm "never GPS altitude"**, and **add the reason** to the code comment. On Android the raw `altitude` is ellipsoidal, and the geoid in Romania is about +40 m above the ellipsoid. That alone explains much of the "+60 m" the plan saw. (The ≈ 40 m figure is from memory of EGM2008 maps for Romania and was not re-checked today; the direction of the error is certain.)
- **A2 / A8: add.** Any GPS `ele` written to the GPX on Android must be MSL: use `getMslAltitudeMeters` when tracelet exposes it, otherwise the DEM. Check what tracelet's `location.coords.altitude` is on Android before trusting it (not verified).
- **A8: confirm** baro + a slow DEM anchor. **Change** the gain computation to OpenTracks' **3 m ratchet**: the reference moves by exactly 3 m, so a slow drift isn't counted and a +3.4 m step isn't rounded away. **Keep** hysteresis at 3 m for baro, but **use 7 m (OsmAnd's DP threshold) for the GPS/DEM fallback**, not 3 m. With DEM noise, 3 m over-counts gain badly on long hikes.
- **A8: add.** On iOS 12+ devices, `CMAltimeter.startAbsoluteAltitudeUpdates` already gives an absolute value with a 1σ accuracy. Use it as the observer height for A10 when `accuracy` ≤ 10 m, and keep relative + DEM as the general path.

## 5. Compass and heading; peak identification (A6, A10)

### Sources and takeaways
- **Apple [`CMAttitudeReferenceFrame`](https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe):** "it's your responsibility to specify a reference frame that's available on the current device" (`availableAttitudeReferenceFrames()`). [`.xTrueNorthZVertical`](https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe/xtruenorthzvertical): "X axis points to the geographic north pole", Z vertical; "Location services must also be available"; "If the magnetometer isn't currently calibrated, Core Motion prompts the person to move the device to calibrate it". [`.xArbitraryZVertical`](https://developer.apple.com/documentation/coremotion/cmattitudereferenceframe/xarbitraryzvertical): "sets the frame of reference to the device's initial orientation". This confirms T10's root cause.
- **Apple [`CLHeading.headingAccuracy`](https://developer.apple.com/documentation/corelocation/clheading/headingaccuracy):** a negative value means invalid (uncalibrated or interference). [`trueHeading`](https://developer.apple.com/documentation/corelocation/clheading/trueheading) needs location updates running and follows `headingOrientation`.
- **Android [`SensorEvent`](https://developer.android.com/reference/android/hardware/SensorEvent):** rotation vector world frame is X ≈ east, Y = **magnetic** north, Z = sky. `values[4]` is the "estimated heading Accuracy (in radians) (-1 if unavailable)", available from SDK 18. `TYPE_GAME_ROTATION_VECTOR` has no north reference. AOSP: the rotation vector's heading error "must be less than estimated_accuracy 95% of the time".
- **Android [`SensorManager.remapCoordinateSystem`](https://developer.android.com/reference/android/hardware/SensorManager):** the documented AR case is "Using the camera (Y axis along the camera's axis) for an augmented reality application: `remapCoordinateSystem(inR, AXIS_X, AXIS_Z, outR)`".
- **Google Play services [Fused Orientation Provider](https://android-developers.googleblog.com/2024/03/introducing-fused-orientation-provider-api.html)** ([`DeviceOrientation`](https://developers.google.com/android/reference/com/google/android/gms/location/DeviceOrientation)):
  - attitude quaternion in an **east-north-up** frame (exactly contract C-3);
  - `getHeadingErrorDegrees()` is a half-cone of about 2σ, and 180 = unknown;
  - heading is from **true north when declination is available, otherwise magnetic**, and the API does **not** say which you got;
  - foreground only, needs `play-services-location` ≥ 21.2.0. tracelet already brings in 21.4.0 (`tracelet_android-3.8.8/android/build.gradle:66`), but the app module would have to declare it to compile against it.
- **OsmAnd `OsmAndLocationProvider.java:436-535`:** `getRotationMatrixFromVector` → `getOrientation` → screen-rotation correction → `GeomagneticField(lat, lon, alt, now).getDeclination()` (computed once, `:486-494`). Smoothing is done on **sin/cos** with `KALMAN_COEFFICIENT = 0.04` (`:129, :510-519`), on by default (`USE_KALMAN_FILTER_FOR_COMPASS`, `OsmandSettings.java:1499`). Note: OsmAnd uses the Euler azimuth, so it has the same upright problem we have.
- **Organic Maps `SensorHelper.java`:** `TYPE_ROTATION_VECTOR`, falling back to `TYPE_GEOMAGNETIC_ROTATION_VECTOR`. It drops events with `SENSOR_STATUS_UNRELIABLE` and shows a calibration toast on LOW/MEDIUM.
- **AR peak identification:** the PeakLens papers from Politecnico di Milano ([framework, 2016](https://re.public.polimi.it/bitstream/11311/1009316/1/framework-outdoor-mobile.pdf), [CNN skyline](https://re.public.polimi.it/bitstream/11311/1058516/1/convolutional-neural-network.pdf); I read the search summary, not the full PDFs) align the DEM-rendered skyline with the camera's skyline, precisely because phone compass error is often 10–30° ([Springer article](https://link.springer.com/article/10.1007/s41064-020-00093-1)). I did not find an open-source PeakFinder-like app with readable code in this pass.
- **Our `peak_finder_engine.dart`** already does curvature + refraction (k = 0.13, `ridge_sunset_calculator.dart:10`) and stops the line of sight short of the peak (`:243-246`). That matches the textbook method, so no change is needed there.

### What this changes or confirms in our plan
- **A6 iOS: change** the frame conversion, and say so in the contract. `.xTrueNorthZVertical` gives X = north, Y = west, Z = up. Contract C-3 wants X = east, Y = north, Z = up. Map it as `east = −Y_ref`, `north = X_ref`, `up = Z_ref` (a 90° rotation about Z). Also check whether `CMAttitude.rotationMatrix` is reference→device or device→reference. Apple's page doesn't say, and the common reading is that the matrix rows are the device axes in the reference frame, which would need a transpose. **Add a native self-test:** phone flat, top edge toward a known bearing (use `CLHeading.trueHeading` as the oracle), and assert that the Dart heading is within 10°. Also check `availableAttitudeReferenceFrames()` contains `.xTrueNorthZVertical` before using it, as Apple requires.
- **A6 Android: change** the accuracy source. Use `event.values[4]` (radians → degrees; −1 = unknown) instead of mapping `SENSOR_STATUS_*` to 10°/20°/45°. Keep `SENSOR_STATUS_UNRELIABLE` → "unknown". **Option:** the Fused Orientation Provider gives the ENU attitude and heading error directly. I would *not* switch in Wave F: you can't tell true from magnetic north (double-correction risk), it is foreground only, and it adds a Gradle dependency. Note it for later.
- **A6 both: confirm** the upright rule (project the device −Z axis on the ground). It is the same thing as Android's documented `remapCoordinateSystem(AXIS_X, AXIS_Z)` AR remap, so cite that in the code. **Add** OsmAnd-style sin/cos smoothing (k ≈ 0.04 at 50 Hz is about a 0.5 s time constant; at 20 Hz use k ≈ 0.1). The plan has no smoothing at all.
- **A10: add** a manual "drag to align" correction that **persists for the session** (PeakVisor's support pages tell users to adjust by hand; I couldn't load the full tutorial). Today A10 resets the drag offset when the sheet closes. Keep the offset as `compassCorrectionDeg`, apply it to the cone too, and reset it after 30 min or a 2 km move.

## 6. Cooperative / group positioning (B4, C6)

### Sources and takeaways
- **Meshtastic firmware** ([GitHub](https://github.com/meshtastic/firmware), GPL-3.0, very active), `src/modules/PositionModule.cpp`:
  - "smart broadcast" sends only after `broadcast_smart_minimum_distance` (default **100 m**, `:685-686`) and at least `default_broadcast_smart_minimum_interval_secs = 5 min` (`src/mesh/Default.h:21`);
  - a "stationary broadcast" floor exists (`Default.h:22-26`);
  - power-saving trackers clear their position at start "to avoid waking up and sending a stale position" (`:49`);
  - position precision is truncated per channel (`applyPositionPrecision`);
  - the packet carries the fix's own `timestamp`, separate from receive time.
- **Briar** (GPLv3) and **Berty** (Apache-2.0/MIT): I listed them, but neither does location sharing in a way relevant here. Not read further.
- **I found no open implementation of "phones fuse each other's GNSS"** for consumer phones. Phones a few metres apart see the same sky, multipath and canopy, so their errors are strongly correlated. That is the reasoning behind DF-2, and nothing I found contradicts it.

### What this changes or confirms in our plan
- **B4 / DF-2: confirm** outlier rejection, not averaging.
- **B4: add** the fix time to *every* peer position. This is Meshtastic's split between the fix timestamp and the receive time, and the plan already has `fix_age_s`. Also never forward a position restored from disk as fresh (Meshtastic `:49`). That matters for G2's B1 restore.
- **B4: confirm** 5 s over BLE while in a group. Meshtastic's 100 m / 5 min is for LoRa airtime, so it doesn't apply to BLE.

## 7. Alternate routes and rerouting for hikers (C1–C4, G6.4)

### Sources and takeaways
- **Valhalla pedestrian costing** ([API reference](https://github.com/valhalla/valhalla/blob/master/docs/docs/api/route/api-reference.md) `:234-252`):
  - `walking_speed` 0.5–25 km/h, default 5.1;
  - `max_hiking_difficulty` 0–6 (OSM `sac_scale`), **default 1**;
  - `use_tracks` default 0.5, `use_hills`, `walkway_factor`, `step_penalty`, `driveway_factor` 5;
  - `shortest` (pure distance);
  - locations take `heading` / `heading_tolerance` (general location options, same document).
- Our code: `off_trail_router.dart:812-818` sends `max_hiking_difficulty: 3`; `route_travel_bucket.dart:71` sends 6.
- **OsmAnd / Organic Maps:** see §3 for the reroute-versus-nag logic. Neither has a "you took another path to the same place, switch?" offer. Both just recalculate to the target (OsmAnd: `GPX_ROUTE_CALC*` settings, `OsmandSettings.java:1826-1828`). So DF-3's offer-with-a-cost-check is *more* careful than both, which is good for hikers following a marked trail.

### What this changes or confirms in our plan
- **C2: add** `heading` = the filtered course with `heading_tolerance` ≈ 60 on the origin when speed > 0.5 m/s. Without it Valhalla may route you back the way you came, and the offer then looks like "go back".
- **C2: confirm** `max_hiking_difficulty: 3`, and **use the same value as the planned trail's difficulty + 1, at most 6**. With the default 1, Valhalla refuses most Carpathian ridge paths (sac_scale 2–3), and the detector would never find the real path.
- **C2: add** `alternates: 1`, and accept whichever candidate passes DF-3. It costs little and catches the case where the shortest path is a forest road the group didn't take.

## 8. MapLibre robustness (E0, E0b, E3, E5)

### Sources and takeaways
- **[maplibre-native #4796](https://github.com/maplibre/maplibre-native/issues/4796)** (open, 2026-10):
  - iOS 6.26–6.31: "a cold launch can abort with an uncaught C++ exception … while the `MLNMapView` frame is still 0×0. Hybrid frameworks such as Flutter … create platform views at `CGRectZero` and size them later";
  - the stack ends in `mbgl::LatLng::LatLng` "latitude must not be NaN" from `constrainCameraAndZoomToBounds`;
  - "`setCamera:animated:` … has the same zero-size problem", and "the same throw site has also been reached through `easeTo` on a real device";
  - the cause is `MLNZoomLevelForAltitude(…, self.frame.size)` with height 0 → NaN zoom;
  - the reporter's workaround: start tracking "only after the first `mapViewDidFinishRenderingMap`/idle at a non-zero size".
- **Our `maplibre_ios-0.3.7/lib/src/map_state.dart:229-250` `moveCamera`** reads `mapView.camera` (an `MLNMapCamera` whose altitude is derived from the frame size), edits it and calls `setCamera(…, withDuration: 0, …)`. This is **exactly** the zero-size path. Valid Dart coordinates don't help if the frame is 0×0. We also set `maxBounds` (`navigation_screen.dart`), which is what puts `constrainCameraAndZoomToBounds` on the path.
- **[maplibre-native #4295](https://github.com/maplibre/maplibre-native/issues/4295):** an uncaught `std::domain_error` when the style URL is unreachable offline. Another uncaught throw that kills the host app. Our offline-first app should keep a local style fallback (out of scope, noted).
- **flutter-maplibre `maplibre_platform_interface-0.3.7/lib/src/options/`:**
  - `android_platform_view_mode.dart`: the `tlhc_*` modes use Texture Layer Hybrid Composition "with fallback … when … MapWidget.textureView is false";
  - `map_options.dart:98-108`: "textureMode comes at a significant performance penalty"; translucent texture "may cause buffer management issues on some Android devices, so `AndroidPlatformViewMode.hc` use is recommended";
  - the package defaults are `androidTextureMode = true`, `androidMode = tlhc_vd` (`:28-29`). Our navigation map uses `androidTextureMode: false, androidMode: hc`.
- **Crash-loop breakers:** Firefox's automatic safe mode triggers when "recent_crashes > max_resumed_crashes", with a default of **2** according to a [2012 Mozilla bug](https://bugzilla.mozilla.org/show_bug.cgi?id=731613) (not re-checked against current source), and −1 disables it. Firefox counts a crash as a *startup* crash if it happens before its "startup finished" marker, not on a timer.

### What this changes or confirms in our plan
- **E0: add a size/ready gate. Range checks on the values alone will not stop the T5 crash.** `safe_camera.dart` must also skip (and queue the latest) camera call while (a) the map widget's layout size is zero (`LayoutBuilder`/`RenderBox.size` of the `MapLibreMap`), or (b) the style hasn't loaded or no frame has rendered since the native view was (re)created (`onStyleLoaded`, plus one post-frame callback). Log it as `bad_camera` with `reason: 'not_ready'`. This also explains why a **restored** session crashed 5–10 s after start (T5) and why resume crashed (T12): the follow camera starts ticking while the rebuilt platform view is still 0×0.
- **E0: also add** a zoom check: finite and within [minZoom, maxZoom]. Clamp the center into `maxBounds` before calling, so MapLibre's constrain path has nothing to fix.
- **E5 / G6.1: add** the same "ready" gate after resume and after the minimised map is rebuilt. The first camera move goes after `onStyleLoaded`, not after "one frame" (E5 currently says one frame).
- **E0b: confirm** 2 short launches → safe start (the same threshold Firefox uses). **Change** "died before 30 s" to "died before the map reported its first idle/render, or before 30 s, whichever is later". On a slow phone, 30 s can pass before the risky code runs.
- **E3: change "texture-layer hybrid composition instead of Hybrid Composition".** In maplibre 0.3.7, TLHC needs `androidTextureMode: true`, which the package itself documents as a significant performance penalty and a source of buffer issues, and it recommends `hc`. **Keep `hc`** and fix the black screen through the other half of E3 (keep the map-tab map alive, don't create and destroy GL surfaces). Try `tlhc_hc` + texture mode only behind a flag, on the Samsung, after reading its `dropbox` crash stack.
- **Add (no code):** follow #4796 and bump `maplibre_ios` when a fix lands. Pinning `maplibre: 0.3.7` means we won't get it automatically.

## 9. Emergency alerts on phones (D1–D4, DF-4)

### Sources and takeaways
- **Android [FSI limits](https://source.android.com/docs/core/permissions/fsi-limits):** on Android 14+, the full-screen-intent permission "can be granted only to apps that provide calling and alarm functionalities"; Google Play "revokes the full-screen intent (FSI) permission for apps that don't have calling or alarm functionalities"; check with `NotificationManager#canUseFullScreenIntent()` and send the user to the "Manage full screen intents" settings screen. **[Play policy](https://support.google.com/googleplay/android-developer/answer/13392821):** "Other apps may still use the permission, but only after they have been granted the permission from the user." Emergency or safety apps are not named.
- **flutter_local_notifications README** (BSD-3):
  - the activity needs `showWhenLocked` / `turnScreenOn`;
  - when a full-screen intent actually fires, "the plugin will act as though the user has tapped on a notification";
  - `requestFullScreenIntentPermission()` was added in the v17→18 line (CHANGELOG `:232`);
  - `bypassDnd` needs `requestNotificationPolicyAccess()` *before* the channel is created, and "does _not_ ignore the device's silent mode";
  - resources referenced only by name (icons, **raw sounds**) must be listed in `keep.xml`, or R8 strips them in release builds.
- **Our `android/app/src/main/res/raw/keep.xml`** keeps only `ic_notification_icon` and `ic_shortcut_*`.
- **Apple:** [Time Sensitive](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive) "can break through system controls such as Notification Summary and Focus" and the user can turn it off. [Critical](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/critical) "bypasses the mute switch" and "requires an approved entitlement". [Entitlement page](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.usernotifications.critical-alerts). Apple publishes no approval criteria beyond the request form; I could not verify how apps get approved.
- **CallKit misuse rules and open-source SAR/mesh reference implementations:** not researched in this pass (time). Using CallKit for a non-call is an App Review rejection risk, as far as I know; not verified today.

### What this changes or confirms in our plan
- **0.3 / D3: add** `@raw/sos_alarm` to `tools:keep` in `keep.xml`. Without it, release builds may silently play the default sound or nothing.
- **DF-4 / D3 iOS: correct the claim.** A Time Sensitive notification with `sos_alarm.caf` does **not** sound when the ringer switch is on silent. Only Critical Alerts do. Say this in the owner note, and in-app: on the incoming-SOS screen, play the alarm through `AVAudioSession` category `.playback`. That does play with the switch on silent, but only while the app is in the foreground or already has background audio/location running.
- **D3 Android: confirm** `canUseFullScreenIntent()` + ask once. **Use the plugin's** `requestFullScreenIntentPermission()` instead of a hand-built settings intent. **Add** a test that the D2 screen opens through `onDidReceiveNotificationResponse` as well, because a full-screen intent arrives there like a tap.
- **D3 Android: add** to the channel `sos_alarm_v2`: audio usage `alarm`, so it plays on the alarm stream, which most phones don't mute in ringer-silent mode (not re-verified per OEM). Optionally add `bypassDnd` after asking for notification-policy access. Don't touch ringer mode.

## 10. Background location reliability (A3, B1, T11)

### Sources and takeaways
- **[dontkillmyapp: Motorola](https://dontkillmyapp.com/motorola):** "Improve battery while inactive" (the Battery care app) and Adaptive battery are the suspects. User fixes: set battery to Unrestricted, remove background restriction. "Developer solutions: none listed."
- **[dontkillmyapp: Samsung](https://dontkillmyapp.com/samsung):** "Put unused apps to sleep" (about 3 days), the Sleeping / Deep sleeping apps lists, the Never sleeping apps list, Adaptive battery. Samsung says foreground services of Android-14-targeting apps "should work as intended" from One UI 6.
- **T11 evidence** (the plan's own `dumpsys`): the process stayed alive all day, and what went off was *our* high-accuracy request. So **T11 is not an OEM killer**. It is our tier and stationary logic, plus tracelet's stationary mode, plus significant motion missing (allowed by AOSP, §2).

### What this changes or confirms in our plan
- **A3: confirm** that the fix is in our own logic (one stationary machine, the step watchdog, never GPS-off > 10 min).
- **Add (Step 0 copy, no code):** a one-time hint for Samsung and Motorola when navigation starts: „Setează bateria aplicației pe «Fără restricții»”, linking to `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`. This is what the owner's phones need for B1/B4 reliability. If you want it in Wave F, it needs an arb key.

## 11. Keeping a live navigation session alive (G6)

### Sources and takeaways
- Flutter [`OverlayPortal`](https://api.flutter.dev/flutter/widgets/OverlayPortal-class.html) and go_router [`StatefulShellRoute`](https://pub.dev/documentation/go_router/latest/go_router/StatefulShellRoute-class.html) keep a branch's `State` alive across tab switches. G6.1's "host above the router in `MaterialApp.router(builder:)`" is the usual pattern for a mini-player. I did not find an open-source Flutter navigation app that does exactly this in the time available.
- The MapLibre zero-size crash (§8) applies directly to G6.1. When the minimised screen rebuilds its `MapLibreMap`, the new iOS view starts at `CGRectZero`.

### What this changes or confirms in our plan
- **G6.1: confirm** the approach (keep `State`, drop the map). **Add:** the rebuilt map goes through E0's ready gate, so no camera call happens before `onStyleLoaded` with a non-zero size.
- **G6.1: add** `Offstage` + `TickerMode(enabled: false)` around the minimised screen. Note that `Offstage` gives a **zero size** to its child. Any `LayoutBuilder` inside must not treat that as "map ready", which is another reason the gate needs both the size *and* the `onStyleLoaded` check.

## 12. Replay and regression testing (A9)

### Sources and takeaways
- **OsmAnd `OsmAnd/src/net/osmand/plus/simulation/OsmAndLocationSimulation.java`** (GPLv3) replays GPX through the live provider, so the whole pipeline runs. **Organic Maps `libs/map/extrapolation_benchmark/`** (Apache-2.0) is a benchmark that measures the extrapolator against recorded tracks. I saw it in the tree but did not read the code.
- **Newson & Krumm §5:** their evaluation adds Gaussian noise and subsampling to a ground-truth trace and reports how matching degrades. That is the right shape for our harness.
- **Noise models for forest canyons:** I found no primary source with numbers in this pass. The plan's choice is better anyway: use the *measured* field pattern (60–400 m jumps while still, 3–16 min gaps).

### What this changes or confirms in our plan
- **A9: add three metrics**, besides distance: (1) **NIS** (mean d² of accepted fixes ≈ 2) to check the R conversion in §1; (2) the **share of time the dot moved > 5 m while steps = 0**; (3) the **95th-percentile distance from the dot to the Strava line**, not just the mean.
- **A9: add** a subsampled run at 10 s and 30 s (Newson & Krumm's sparse case), so the matcher and C8 are tested at the rates the sleep tier produces.
- **A9: add** a replay mode that feeds fixes with `accuracy` inflated ×2 and keeps tracelet's Kalman off. This keeps the test honest about what A7 sees once §1's change is made.

---

## Ideas for a later wave (ranked by value for a hiking group app)

1. **Server push for SOS (FCM/APNs) + the Critical Alerts entitlement** (DF-5). This is the only way a killed or suspended app rings. Source: Apple `critical` docs and the entitlement page.
2. **Server-side map matching of finished recordings** with Valhalla `trace_attributes` (pedestrian, `map_snap`). It gives clean distance, the real path names and sac_scale per segment for the hike summary and the leaderboard. Sources: Valhalla map-matching API, Meili configuration.
3. **Fused Orientation Provider on Android** for the compass: an ENU attitude with an error cone straight from Play services. It needs a way to know true versus magnetic (for example, compare against a `GeomagneticField`-corrected rotation vector at start). Source: Google blog + `DeviceOrientation` reference.
4. **Skyline alignment for "Ce vârf văd"**: match the DEM horizon to the camera's horizon to correct a 10–30° compass error (PeakLens). Large effort, but this is what makes peak naming reliable.
5. **Local offline routing on paths** (a small Valhalla tile set, or GraphHopper on-device) instead of A* over terrain. Sources: Valhalla and GraphHopper (both permissive).
6. **A local style fallback for offline starts**, given MapLibre #4295 (uncaught throw on an unreachable style URL).
7. **The Organic Maps extrapolator** (`libs/map/extrapolation/`) for smooth dot motion between 1 Hz fixes. Read it before writing another tween.

## Not worth it

- **Accelerometer-integration Kalman (mad-location-manager style) for walking.** Double integration of a pocketed phone's accelerometer drifts within seconds, and the library targets cars and couriers and models R wrongly (§1). Steps + zero-velocity is the right input.
- **Averaging group members' GPS.** The errors are correlated between phones that share a sky (DF-2). No source showed a benefit for phones a few metres apart.
- **Deferred location updates on iOS** (`allowDeferredLocationUpdates`). Old, restrictive (needs Best accuracy and no distance filter), and it doesn't help a live dot.
- **Texture-mode TLHC for the navigation map** in maplibre 0.3.7 (§8). The package itself recommends `hc`.
- **Relying on `TYPE_SIGNIFICANT_MOTION` alone to wake GPS.** AOSP explicitly allows it to miss.
- **GeoHash cell filtering** (mad-location-manager `GeohashRTFilter`). Cells of about 1 km are too coarse for a trail dot.
- **CallKit for incoming SOS.** It is a call API, and using it for alerts is a review risk (not verified today; avoid it unless Apple guidance says otherwise).
