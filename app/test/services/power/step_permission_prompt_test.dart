import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/step_permission_prompt.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = 'test/step_permission_prompt';
  const methodChannel = MethodChannel(channelName);

  setUp(() {
    resetStepPermissionPromptForTest();
  });

  tearDown(() {
    resetStepPermissionPromptForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
  });

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return captured;
  }

  MountainMotionChannel createMotionChannel({
    required List<String> calls,
    required Map<String, bool> responses,
  }) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (call) async {
          calls.add(call.method);
          return responses[call.method] ?? false;
        });
    final motion = MountainMotionChannel(
      methodChannel: methodChannel,
      eventStreamOverride: const Stream<Object?>.empty(),
      isSupportedPlatformOverride: true,
    );
    addTearDown(motion.dispose);
    return motion;
  }

  testWidgets(
    'permanently denied permission skips explanation dialog and never requests',
    (tester) async {
      final ctx = await pumpHost(tester);
      final calls = <String>[];
      final motion = createMotionChannel(
        calls: calls,
        responses: const <String, bool>{
          'hasStepPermission': false,
          'canRequestStepPermission': false,
        },
      );

      unawaited(askStepPermissionOnce(ctx, motion));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, ['hasStepPermission', 'canRequestStepPermission']);
    },
  );

  testWidgets(
    'when OS allows prompting, shows explanation once and requests on allow',
    (tester) async {
      final ctx = await pumpHost(tester);
      final calls = <String>[];
      final motion = createMotionChannel(
        calls: calls,
        responses: const <String, bool>{
          'hasStepPermission': false,
          'canRequestStepPermission': true,
          'requestStepPermission': true,
          'startStepMonitoring': true,
        },
      );

      unawaited(askStepPermissionOnce(ctx, motion));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(calls, [
        'hasStepPermission',
        'canRequestStepPermission',
        'requestStepPermission',
        'startStepMonitoring',
      ]);

      // A second call in the same app run never shows the dialog again.
      calls.clear();
      unawaited(askStepPermissionOnce(ctx, motion));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, ['hasStepPermission']);
    },
  );

  testWidgets(
    'already granted starts monitoring without checking canRequest or showing dialog',
    (tester) async {
      final ctx = await pumpHost(tester);
      final calls = <String>[];
      final motion = createMotionChannel(
        calls: calls,
        responses: const <String, bool>{
          'hasStepPermission': true,
          'canRequestStepPermission': false,
          'startStepMonitoring': true,
        },
      );

      unawaited(askStepPermissionOnce(ctx, motion));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, ['hasStepPermission', 'startStepMonitoring']);
    },
  );
}
