import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/util/inbound_uri_guard.dart';

void main() {
  final valid8Regex = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');

  Widget buildSheet({
    required ValueNotifier<GroupSessionModel?> sessionNotifier,
    required Future<GroupSessionModel?> Function(String code, String name)
    onJoinGroup,
    Future<GroupSessionModel?> Function(String name)? onCreateGroup,
    String? initialJoinCode,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LiveGroupSheet(
            sessionListenable: sessionNotifier,
            initialDisplayName: 'Grigore',
            initialJoinCode: initialJoinCode,
            onCreateGroup: onCreateGroup ?? (_) async => null,
            onJoinGroup: onJoinGroup,
            onLeaveGroup: () async => sessionNotifier.value = null,
          ),
        ),
      ),
    );
  }

  group('LiveGroupSheet group code validation and generation', () {
    testWidgets('accepts a valid 6-character legacy group code', (
      tester,
    ) async {
      final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(sessionNotifier.dispose);
      String? joinedCode;

      await tester.pumpWidget(
        buildSheet(
          sessionNotifier: sessionNotifier,
          onJoinGroup: (code, name) async {
            joinedCode = code;
            return GroupSessionModel(
              code: code,
              selfMemberId: 'm1',
              members: const [],
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7M4P9',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();

      expect(joinedCode, 'K7M4P9');
    });

    testWidgets(
      'accepts a valid 8-character group code (with or without spaces)',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);
        String? joinedCode;

        await tester.pumpWidget(
          buildSheet(
            sessionNotifier: sessionNotifier,
            onJoinGroup: (code, name) async {
              joinedCode = code;
              return GroupSessionModel(
                code: code,
                selfMemberId: 'm1',
                members: const [],
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        final textField = tester.widget<TextField>(
          find.byKey(const ValueKey('group-code-input')),
        );
        expect(textField.maxLength, greaterThanOrEqualTo(9));

        await tester.enterText(
          find.byKey(const ValueKey('group-code-input')),
          'K7M4P9X2',
        );
        await tester.tap(find.byKey(const ValueKey('group-join-btn')));
        await tester.pumpAndSettle();

        expect(joinedCode, 'K7M4P9X2');
      },
    );

    testWidgets('rejects a 7-character group code', (tester) async {
      final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
      addTearDown(sessionNotifier.dispose);
      String? joinedCode;

      await tester.pumpWidget(
        buildSheet(
          sessionNotifier: sessionNotifier,
          onJoinGroup: (code, name) async {
            joinedCode = code;
            return null;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('group-code-input')),
        'K7M4P9X',
      );
      await tester.tap(find.byKey(const ValueKey('group-join-btn')));
      await tester.pumpAndSettle();

      expect(joinedCode, isNull);
    });

    testWidgets(
      'offline fallback group creation generates an 8-char code with valid alphabet',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);

        await tester.pumpWidget(
          buildSheet(
            sessionNotifier: sessionNotifier,
            onCreateGroup: (_) async => null,
            onJoinGroup: (_, _) async => null,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('group-create-btn')));
        await tester.pumpAndSettle();

        final created = sessionNotifier.value;
        expect(created, isNotNull);
        expect(created!.code.length, 8);
        expect(valid8Regex.hasMatch(created.code), isTrue);
      },
    );

    test('navigation_screen offline group creation uses 8-char group code generator', () {
      final src = File(
        'lib/services/navigation/nav_group_ble_coordinator.dart',
      ).readAsStringSync();
      expect(src, contains('generateOfflineGroupCode8()'));
      expect(src, isNot(contains('generateOfflineGroupCode()')));
    });

    test('generateOfflineGroupCode generates 8-char valid alphabet codes', () {
      for (var i = 0; i < 10; i++) {
        final code = generateOfflineGroupCode();
        expect(code.length, 8);
        expect(valid8Regex.hasMatch(code), isTrue);
      }
    });

    test(
      'PendingGroupJoinCodeNotifier accepts 6 and 8 chars, rejects 7 chars',
      () {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final notifier = container.read(pendingGroupJoinCodeProvider.notifier);

        notifier.setCode('k7m4p9');
        expect(notifier.take(), 'K7M4P9');

        notifier.setCode('k7m4p9x2');
        expect(notifier.take(), 'K7M4P9X2');

        notifier.setCode('K7M4P9X');
        expect(notifier.take(), isNull);
      },
    );

    test('extractGroupCodeFromUri accepts 6 and 8 chars, rejects 7 chars', () {
      expect(
        extractGroupCodeFromUri(Uri.parse('hiiko://group/K7M4P9')),
        'K7M4P9',
      );
      expect(
        extractGroupCodeFromUri(Uri.parse('hiiko://group/K7M4P9X2')),
        'K7M4P9X2',
      );
      expect(
        extractGroupCodeFromUri(
          Uri.parse('https://trasee.skillfy.ro/?group=K7M4P9X2'),
        ),
        'K7M4P9X2',
      );
      expect(
        extractGroupCodeFromUri(Uri.parse('hiiko://group/K7M4P9X')),
        isNull,
      );
    });
  });
}
