import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';
import 'package:hiiko/components/trail/edit_conflict_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';

class _NullAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _AlwaysOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _SpyLiveOutbox extends LiveOutboxNotifier {
  _SpyLiveOutbox(this._initialState);

  final LiveOutboxState _initialState;
  final List<String> keptMineIds = [];
  final List<String> tookServerIds = [];

  @override
  LiveOutboxState build() => _initialState;

  void setItems(List<LiveOutboxItem> items) {
    state = state.copyWith(items: items, loaded: true);
  }

  @override
  Future<bool> resolveConflictKeepMine(String id) async {
    keptMineIds.add(id);
    state = state.copyWith(
      items: state.items.where((i) => i.id != id).toList(growable: false),
    );
    return true;
  }

  @override
  Future<void> resolveConflictTakeServer(String id) async {
    tookServerIds.add(id);
    state = state.copyWith(
      items: state.items.where((i) => i.id != id).toList(growable: false),
    );
  }
}

LiveOutboxItem _conflictItem({String id = 'c1', String trailName = 'Bucegi'}) {
  final now = DateTime.utc(2026, 11, 19, 12, 0, 0);
  return LiveOutboxItem(
    id: id,
    kind: LiveOutboxKind.trailEdit,
    payload: {
      'trailId': 'trail-1',
      'baseUpdated': '2026-11-19T10:00:00.000Z',
      'fields': {'name': trailName},
      'removedPhotos': const <String>[],
    },
    files: const <String>[],
    createdAt: now,
    attempts: 0,
    nextAttemptAt: now,
    state: LiveOutboxItemState.conflict,
    serverRecord: const {'id': 'trail-1', 'name': 'Server Bucegi'},
  );
}

void main() {
  testWidgets('EditConflictSheet Keep Mine button triggers onKeepMine', (
    tester,
  ) async {
    var keepMineCalls = 0;
    var takeServerCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: EditConflictSheet(
            item: _conflictItem(),
            onKeepMine: () async {
              keepMineCalls++;
            },
            onTakeServer: () async {
              takeServerCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Traseul s-a schimbat pe server'), findsOneWidget);
    expect(
      find.text(
        'A fost modificat de pe alt dispozitiv cât timp erai fără semnal.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Păstrează varianta mea'));
    await tester.pumpAndSettle();

    expect(keepMineCalls, 1);
    expect(takeServerCalls, 0);
  });

  testWidgets('EditConflictSheet Take Server button triggers onTakeServer', (
    tester,
  ) async {
    var keepMineCalls = 0;
    var takeServerCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: EditConflictSheet(
            item: _conflictItem(),
            onKeepMine: () async {
              keepMineCalls++;
            },
            onTakeServer: () async {
              takeServerCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ia varianta de pe server'));
    await tester.pumpAndSettle();

    expect(keepMineCalls, 0);
    expect(takeServerCalls, 1);
  });

  testWidgets(
    'HiikoLayout opens EditConflictSheet on conflict and wires both actions',
    (tester) async {
      final spyOutbox = _SpyLiveOutbox(const LiveOutboxState(loaded: true));
      final router = GoRouter(
        initialLocation: '/map',
        routes: [
          ShellRoute(
            builder: (context, state, child) => HiikoLayout(child: child),
            routes: [
              GoRoute(path: '/map', builder: (_, _) => const SizedBox.shrink()),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_NullAuth.new),
            onlineStatusProvider.overrideWith(_AlwaysOnline.new),
            routerProvider.overrideWithValue(router),
            liveOutboxProvider.overrideWith(() => spyOutbox),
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
        ),
      );
      await tester.pumpAndSettle();

      // Emit first conflict -> Keep Mine.
      spyOutbox.setItems([_conflictItem(id: 'c-keep')]);
      await tester.pumpAndSettle();

      expect(find.byType(EditConflictSheet), findsOneWidget);
      await tester.tap(find.text('Păstrează varianta mea'));
      await tester.pumpAndSettle();

      expect(spyOutbox.keptMineIds, ['c-keep']);
      expect(find.byType(EditConflictSheet), findsNothing);

      // Emit second conflict -> Take Server.
      spyOutbox.setItems([_conflictItem(id: 'c-server')]);
      await tester.pumpAndSettle();

      expect(find.byType(EditConflictSheet), findsOneWidget);
      await tester.tap(find.text('Ia varianta de pe server'));
      await tester.pumpAndSettle();

      expect(spyOutbox.tookServerIds, ['c-server']);
      expect(find.byType(EditConflictSheet), findsNothing);
    },
  );
}
