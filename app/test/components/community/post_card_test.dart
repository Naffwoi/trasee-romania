import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/community/bravo_pill.dart';
import 'package:hiiko/components/community/post_card.dart';
import 'package:hiiko/components/community/track_inset_painter.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/community_feed_providers.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/util/geo/polyline.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubTrailNotifier extends TrailNotifier {
  _StubTrailNotifier(this._trail);
  final Trail _trail;

  @override
  Future<Trail> build(String id) async => _trail;
}

class _RecordingDownloader extends DownloadingTrailIds {
  final List<String> downloadedIds = [];

  @override
  Set<String> build() => const {};

  @override
  Future<void> download(Trail trail, {bool silent = false}) async {
    downloadedIds.add(trail.id);
  }
}

final _samplePolyline = PolylineUtil.encode(const [
  Geographic(lat: 45.40, lon: 25.45),
  Geographic(lat: 45.44, lon: 25.48),
  Geographic(lat: 45.45, lon: 25.46),
]);

Widget _host(
  CommunityPost post, {
  ClimbedPeak? peak,
  String? massifName,
  int commentCount = 4,
  List<String>? pushedLocations,
  _RecordingDownloader? downloader,
}) {
  final pushed = pushedLocations ?? <String>[];
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: SingleChildScrollView(
            child: PostCard(
              post: post,
              photoBuilder: (context, url) => Container(
                key: ValueKey('mock-photo-$url'),
                color: Colors.green.shade100,
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/trail/:id',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Trail route'));
        },
      ),
      GoRoute(
        path: '/list/:id',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('List route'));
        },
      ),
      GoRoute(
        path: '/profile/:handle',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Profile route'));
        },
      ),
    ],
  );

  final trailId = post.trailId ?? 'trail-1';
  return ProviderScope(
    key: ValueKey('scope-${post.id}'),
    overrides: [
      authProvider.overrideWith(() => _StubAuth(null)),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      unitProvider.overrideWithValue('metric'),
      trailPeakHeadlineProvider(
        post.polyline ?? '',
      ).overrideWith((ref) async => peak),
      if (post.polyline != null && post.polyline!.isNotEmpty)
        communityMassifNameProvider(
          post.polyline!,
        ).overrideWith((ref) async => massifName),
      commentCountProvider(trailId).overrideWith((ref) async => commentCount),
      trailProvider(trailId).overrideWith(
        () => _StubTrailNotifier(
          Trail.empty().copyWith(id: trailId, name: post.title),
        ),
      ),
      downloadingTrailIdsProvider.overrideWith(
        () => downloader ?? _RecordingDownloader(),
      ),
      downloadedTrailIdsProvider.overrideWithValue(const {}),
      ownedListsProvider.overrideWith((ref) async => const <HiikoList>[]),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
    ),
  );
}

void main() {
  testWidgets('a drawn route past a peak is not announced as climbed', (
    tester,
  ) async {
    final post = CommunityPost(
      id: 't9',
      kind: CommunityPostKind.trail,
      trailId: 't9',
      authorName: 'Ana',
      title: 'Traseul Omu',
      created: DateTime.now().subtract(const Duration(hours: 2)),
      polyline: _samplePolyline,
    );
    await tester.pumpWidget(
      _host(
        post,
        peak: ClimbedPeak(
          name: 'Vârful Omu',
          lat: 45.445,
          lon: 25.456,
          ele: 2505,
          firstDate: DateTime(2026),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ana a urcat pe Vârful Omu'), findsNothing);
    expect(find.text('Ana a adăugat traseul Traseul Omu'), findsOneWidget);
  });

  testWidgets('an imported route with only an estimated duration is not announced as climbed', (
    tester,
  ) async {
    final post = CommunityPost(
      id: 't9',
      kind: CommunityPostKind.trail,
      trailId: 't9',
      authorName: 'Ana',
      title: 'Traseul Omu',
      created: DateTime.now().subtract(const Duration(hours: 2)),
      polyline: _samplePolyline,
      durationS: 9660,
    );
    await tester.pumpWidget(
      _host(
        post,
        peak: ClimbedPeak(
          name: 'Vârful Omu',
          lat: 45.445,
          lon: 25.456,
          ele: 2505,
          firstDate: DateTime(2026),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ana a urcat pe Vârful Omu'), findsNothing);
    expect(find.text('Ana a adăugat traseul Traseul Omu'), findsOneWidget);
  });

  testWidgets('renders summit peak headline, subline, carousel counter, track inset, and Cross-wave Rule 5 stats', (
    tester,
  ) async {
    final post = CommunityPost(
      id: 't1',
      kind: CommunityPostKind.trail,
      trailId: 't1',
      authorId: 'a1',
      authorName: 'Ana',
      authorHandle: 'ana',
      title: 'Traseul Omu',
      location: 'Bucegi',
      created: DateTime.now().subtract(const Duration(hours: 2)),
      completed: true,
      photos: const ['https://example.ro/1.jpg', 'https://example.ro/2.jpg'],
      polyline: _samplePolyline,
      distanceM: 12500,
      gainM: 840,
      durationS: 14400,
      text: 'O tură minunată pe creastă.',
      likeCount: 6,
    );

    await tester.pumpWidget(
      _host(
        post,
        peak: ClimbedPeak(
          name: 'Vârful Omu',
          lat: 45.445,
          lon: 25.456,
          ele: 2505,
          firstDate: DateTime(2026),
        ),
        massifName: 'Munții Bucegi',
        commentCount: 9,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ana a urcat pe Vârful Omu'), findsOneWidget);
    expect(find.textContaining('Munții Bucegi'), findsOneWidget);

    // Carousel badge 1 / 2 -> swipe -> 2 / 2
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-500, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    // Track inset painted
    expect(find.byType(TrackInset), findsOneWidget);

    // Cross-wave Rule 5 stats labels
    expect(find.text('Distanță'), findsOneWidget);
    expect(find.text('Urcare'), findsOneWidget);
    expect(find.text('Timp'), findsOneWidget);
    expect(find.text('12,5 km'), findsOneWidget);
    expect(find.text('840 m'), findsOneWidget);
    expect(find.text('4 h'), findsOneWidget);

    // Actions
    expect(find.byType(BravoPill), findsOneWidget);
    expect(find.text('Comentarii · 9'), findsOneWidget);
    expect(find.text('Vreau și eu'), findsOneWidget);
  });

  testWidgets('Cross-wave Rule 3: Vreau și eu opens SaveTrailSheet with preselectDownload=true', (
    tester,
  ) async {
    final downloader = _RecordingDownloader();
    final post = CommunityPost(
      id: 't-save',
      kind: CommunityPostKind.trail,
      trailId: 't-save',
      authorName: 'Dan',
      title: 'Piatra Craiului',
      created: DateTime.now().subtract(const Duration(minutes: 20)),
      completed: false,
    );

    await tester.pumpWidget(_host(post, downloader: downloader));
    await tester.pumpAndSettle();

    expect(find.text('Dan a adăugat traseul Piatra Craiului'), findsOneWidget);

    await tester.tap(find.text('Vreau și eu'));
    await tester.pumpAndSettle();

    final sheet = tester.widget<SaveTrailSheet>(find.byType(SaveTrailSheet));
    expect(sheet.trailId, 't-save');
    expect(sheet.trailName, 'Piatra Craiului');
    expect(sheet.preselectDownload, isTrue);
  });

  testWidgets('DD-4.9: BravoPill is omitted on summitLog and list posts', (
    tester,
  ) async {
    final summitPost = CommunityPost(
      id: 'sl-1',
      kind: CommunityPostKind.summitLog,
      trailId: 't-mold',
      authorName: 'Ion',
      title: 'Moldoveanu',
      created: DateTime.now().subtract(const Duration(days: 1)),
      completed: true,
    );

    await tester.pumpWidget(_host(summitPost));
    await tester.pumpAndSettle();

    expect(find.text('Ion a făcut tura Moldoveanu'), findsOneWidget);
    expect(find.byType(BravoPill), findsNothing);
    expect(find.text('Vreau și eu'), findsOneWidget);
    // No photos / thumbnail -> no PageView
    expect(find.byType(PageView), findsNothing);

    final listPost = CommunityPost(
      id: 'list-7',
      kind: CommunityPostKind.list,
      authorName: 'Mara',
      title: 'Preferate',
      created: DateTime.now().subtract(const Duration(days: 2)),
    );

    await tester.pumpWidget(_host(listPost));
    await tester.pumpAndSettle();

    expect(find.text('Mara a făcut lista Preferate'), findsOneWidget);
    expect(find.byType(BravoPill), findsNothing);
  });

  testWidgets('taps navigate to profile, comments, trail, and list routes', (
    tester,
  ) async {
    final pushed = <String>[];
    final post = CommunityPost(
      id: 't-nav',
      kind: CommunityPostKind.trail,
      trailId: 't-nav',
      authorId: 'a1',
      authorName: 'Elena',
      authorHandle: 'elena_m',
      title: 'Ciucaș',
      created: DateTime.now().subtract(const Duration(hours: 3)),
      completed: true,
    );

    await tester.pumpWidget(_host(post, pushedLocations: pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('post-author-avatar-t-nav')));
    await tester.pumpAndSettle();
    expect(pushed, ['/profile/elena_m']);
  });

  testWidgets('tapping Comentarii pushes /trail/:id?section=comments', (
    tester,
  ) async {
    final pushed = <String>[];
    final post = CommunityPost(
      id: 't-comm',
      kind: CommunityPostKind.trail,
      trailId: 't-comm',
      authorName: 'Elena',
      title: 'Ciucaș',
      created: DateTime.now().subtract(const Duration(hours: 3)),
      completed: true,
    );

    await tester.pumpWidget(
      _host(post, commentCount: 5, pushedLocations: pushed),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Comentarii · 5'));
    await tester.pumpAndSettle();
    expect(pushed, ['/trail/t-comm?section=comments']);
  });

  testWidgets('tapping list card pushes /list/:id', (tester) async {
    final pushed = <String>[];
    final post = CommunityPost(
      id: 'list-42',
      kind: CommunityPostKind.list,
      authorName: 'Mara',
      title: 'Ture ușoare',
      created: DateTime.now().subtract(const Duration(hours: 1)),
    );

    await tester.pumpWidget(_host(post, pushedLocations: pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mara a făcut lista Ture ușoare'));
    await tester.pumpAndSettle();
    expect(pushed, ['/list/list-42']);
  });
}
