import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart' show AdapterPower;
import 'package:hiiko/services/ble/bluetooth_power_prompt.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.supportPath);
  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

void main() {
  group('dayKey', () {
    test('formats local date as zero-padded yyyy-MM-dd', () {
      expect(dayKey(DateTime(2026, 3, 5, 8, 15)), '2026-03-05');
      expect(dayKey(DateTime(2026, 11, 23, 23, 59)), '2026-11-23');
    });
  });

  group('shouldAskBluetoothPower', () {
    test('asks when power is off, permission granted, and never asked', () {
      expect(
        shouldAskBluetoothPower(
          power: AdapterPower.off,
          permissionGranted: true,
          state: const BluetoothPowerPromptState(),
          now: DateTime(2026, 11, 23, 10, 0),
        ),
        isTrue,
      );
    });

    test('does not ask when power is on, unknown, or unsupported', () {
      for (final power in [
        AdapterPower.on,
        AdapterPower.unknown,
        AdapterPower.unsupported,
      ]) {
        expect(
          shouldAskBluetoothPower(
            power: power,
            permissionGranted: true,
            state: const BluetoothPowerPromptState(),
            now: DateTime(2026, 11, 23, 10, 0),
          ),
          isFalse,
          reason: 'power=$power should not prompt',
        );
      }
    });

    test('does not ask when Bluetooth permission is not granted', () {
      expect(
        shouldAskBluetoothPower(
          power: AdapterPower.off,
          permissionGranted: false,
          state: const BluetoothPowerPromptState(),
          now: DateTime(2026, 11, 23, 10, 0),
        ),
        isFalse,
      );
    });

    test('does not ask when neverAsk is true', () {
      expect(
        shouldAskBluetoothPower(
          power: AdapterPower.off,
          permissionGranted: true,
          state: const BluetoothPowerPromptState(neverAsk: true),
          now: DateTime(2026, 11, 23, 10, 0),
        ),
        isFalse,
      );
    });

    test('does not ask twice on the same local calendar day', () {
      expect(
        shouldAskBluetoothPower(
          power: AdapterPower.off,
          permissionGranted: true,
          state: const BluetoothPowerPromptState(lastAskedDay: '2026-11-23'),
          now: DateTime(2026, 11, 23, 23, 59),
        ),
        isFalse,
      );
    });

    test('asks again on the next local calendar day (not 24h)', () {
      expect(
        shouldAskBluetoothPower(
          power: AdapterPower.off,
          permissionGranted: true,
          state: const BluetoothPowerPromptState(lastAskedDay: '2026-11-23'),
          now: DateTime(2026, 11, 24, 0, 1),
        ),
        isTrue,
      );
    });
  });

  group('BluetoothPowerPromptStore', () {
    late Directory tempDir;
    late PathProviderPlatform originalPathProvider;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bt_power_store_test_');
      originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProviderPlatform(tempDir.path);
    });

    tearDown(() async {
      PathProviderPlatform.instance = originalPathProvider;
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('returns defaults when file is missing', () async {
      final store = BluetoothPowerPromptStore();
      final state = await store.read();
      expect(state.lastAskedDay, isNull);
      expect(state.neverAsk, isFalse);
    });

    test('returns defaults without throwing when JSON is corrupt', () async {
      final file = File('${tempDir.path}/wanderer_bluetooth_power_prompt.json');
      await file.writeAsString('{broken json', flush: true);

      final store = BluetoothPowerPromptStore();
      final state = await store.read();
      expect(state.lastAskedDay, isNull);
      expect(state.neverAsk, isFalse);

      await file.writeAsString('["not-a-map"]', flush: true);
      final state2 = await store.read();
      expect(state2.lastAskedDay, isNull);
      expect(state2.neverAsk, isFalse);
    });

    test('round-trips lastAskedDay and neverAsk', () async {
      final store = BluetoothPowerPromptStore();
      await store.write(
        const BluetoothPowerPromptState(
          lastAskedDay: '2026-11-23',
          neverAsk: true,
        ),
      );
      final state = await store.read();
      expect(state.lastAskedDay, '2026-11-23');
      expect(state.neverAsk, isTrue);
    });
  });

  group('maybeAskBluetoothPower', () {
    late Directory tempDir;
    late BluetoothPowerPromptStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('bt_power_flow_test_');
      final file = File('${tempDir.path}/prompt.json');
      store = BluetoothPowerPromptStore(file: () async => file);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'turnOn saves day before requesting enable and calls requestEnable once',
      () async {
        var enableCalls = 0;
        String? savedDayWhenEnabling;

        await maybeAskBluetoothPower(
          readPower: () async => AdapterPower.off,
          permissionGranted: () async => true,
          store: store,
          showDialog: () async => BluetoothPowerChoice.turnOn,
          requestEnable: () async {
            enableCalls++;
            savedDayWhenEnabling = (await store.read()).lastAskedDay;
            return true;
          },
          now: () => DateTime(2026, 11, 23, 12, 0),
        );

        expect(enableCalls, 1);
        expect(savedDayWhenEnabling, '2026-11-23');
        final persisted = await store.read();
        expect(persisted.lastAskedDay, '2026-11-23');
        expect(persisted.neverAsk, isFalse);
      },
    );

    test('notNow does not enable and saves today', () async {
      var enableCalls = 0;

      await maybeAskBluetoothPower(
        readPower: () async => AdapterPower.off,
        permissionGranted: () async => true,
        store: store,
        showDialog: () async => BluetoothPowerChoice.notNow,
        requestEnable: () async {
          enableCalls++;
          return true;
        },
        now: () => DateTime(2026, 11, 23, 12, 0),
      );

      expect(enableCalls, 0);
      final persisted = await store.read();
      expect(persisted.lastAskedDay, '2026-11-23');
      expect(persisted.neverAsk, isFalse);
    });

    test('dismissing dialog (null) does not enable and saves today', () async {
      var enableCalls = 0;

      await maybeAskBluetoothPower(
        readPower: () async => AdapterPower.off,
        permissionGranted: () async => true,
        store: store,
        showDialog: () async => null,
        requestEnable: () async {
          enableCalls++;
          return true;
        },
        now: () => DateTime(2026, 11, 23, 12, 0),
      );

      expect(enableCalls, 0);
      final persisted = await store.read();
      expect(persisted.lastAskedDay, '2026-11-23');
      expect(persisted.neverAsk, isFalse);
    });

    test('never does not enable and saves neverAsk=true', () async {
      var enableCalls = 0;

      await maybeAskBluetoothPower(
        readPower: () async => AdapterPower.off,
        permissionGranted: () async => true,
        store: store,
        showDialog: () async => BluetoothPowerChoice.never,
        requestEnable: () async {
          enableCalls++;
          return true;
        },
        now: () => DateTime(2026, 11, 23, 12, 0),
      );

      expect(enableCalls, 0);
      final persisted = await store.read();
      expect(persisted.lastAskedDay, '2026-11-23');
      expect(persisted.neverAsk, isTrue);
    });

    test('skips dialog and saving when decision says no', () async {
      var dialogShown = false;

      await maybeAskBluetoothPower(
        readPower: () async => AdapterPower.on,
        permissionGranted: () async => true,
        store: store,
        showDialog: () async {
          dialogShown = true;
          return BluetoothPowerChoice.turnOn;
        },
        requestEnable: () async => true,
        now: () => DateTime(2026, 11, 23, 12, 0),
      );

      expect(dialogShown, isFalse);
      final persisted = await store.read();
      expect(persisted.lastAskedDay, isNull);
      expect(persisted.neverAsk, isFalse);
    });

    test('skips native checks completely when neverAsk is already saved', () async {
      await store.write(
        const BluetoothPowerPromptState(
          lastAskedDay: '2026-11-20',
          neverAsk: true,
        ),
      );
      var readPowerCalls = 0;
      var permCalls = 0;
      var dialogCalls = 0;

      await maybeAskBluetoothPower(
        readPower: () async {
          readPowerCalls++;
          return AdapterPower.off;
        },
        permissionGranted: () async {
          permCalls++;
          return true;
        },
        store: store,
        showDialog: () async {
          dialogCalls++;
          return BluetoothPowerChoice.turnOn;
        },
        requestEnable: () async => true,
        now: () => DateTime(2026, 11, 24, 12, 0),
      );

      expect(readPowerCalls, 0);
      expect(permCalls, 0);
      expect(dialogCalls, 0);
    });

    test(
      'calls openSettingsFallback when requestEnable returns false (iOS fallback)',
      () async {
        var fallbackCalls = 0;

        await maybeAskBluetoothPower(
          readPower: () async => AdapterPower.off,
          permissionGranted: () async => true,
          store: store,
          showDialog: () async => BluetoothPowerChoice.turnOn,
          requestEnable: () async => false,
          openSettingsFallback: () async {
            fallbackCalls++;
          },
          now: () => DateTime(2026, 11, 23, 12, 0),
        );

        expect(fallbackCalls, 1);
      },
    );

    test(
      'does not call openSettingsFallback when requestEnable returns true',
      () async {
        var fallbackCalls = 0;

        await maybeAskBluetoothPower(
          readPower: () async => AdapterPower.off,
          permissionGranted: () async => true,
          store: store,
          showDialog: () async => BluetoothPowerChoice.turnOn,
          requestEnable: () async => true,
          openSettingsFallback: () async {
            fallbackCalls++;
          },
          now: () => DateTime(2026, 11, 23, 12, 0),
        );

        expect(fallbackCalls, 0);
      },
    );
  });

  group('showBluetoothPowerDialog widget', () {
    Future<BluetoothPowerChoice?> pumpAndOpenDialog(
      WidgetTester tester, {
      required bool isIos,
      Brightness brightness = Brightness.light,
      Size? surfaceSize,
      double textScale = 1.0,
    }) async {
      if (surfaceSize != null) {
        tester.view.physicalSize = surfaceSize;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
      }

      BluetoothPowerChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ro'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(brightness: brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    choice = await showBluetoothPowerDialog(
                      context,
                      isIos: isIos,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return choice;
    }

    testWidgets(
      'renders Romanian copy without iOS hint on Android and uses HiikoTokens styling',
      (tester) async {
        BluetoothPowerChoice? choice;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ro'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    choice = await showBluetoothPowerDialog(
                      context,
                      isIos: false,
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Pornești Bluetooth?'), findsOneWidget);
        expect(
          find.text(
            'Cu Bluetooth pornit, poți trimite și primi SOS chiar dacă nu ai semnal, iar cei din grup te văd pe hartă.',
          ),
          findsOneWidget,
        );
        expect(find.text('Pornește'), findsOneWidget);
        expect(find.text('Nu acum'), findsOneWidget);
        expect(find.text('Nu mai întreba'), findsOneWidget);
        expect(
          find.textContaining('Pe iPhone îl pornești din Setări'),
          findsNothing,
        );

        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.backgroundColor, HiikoTokens.surface);

        await tester.tap(find.text('Pornește'));
        await tester.pumpAndSettle();
        expect(choice, BluetoothPowerChoice.turnOn);
      },
    );

    testWidgets('renders iOS hint when isIos is true and returns chosen action', (
      tester,
    ) async {
      BluetoothPowerChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ro'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  choice = await showBluetoothPowerDialog(context, isIos: true);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Pornești Bluetooth?'), findsOneWidget);
      expect(
        find.textContaining(
          'Pe iPhone îl pornești din Setări sau din Centrul de control.',
        ),
        findsOneWidget,
      );
      expect(find.text('Pornește'), findsOneWidget);
      expect(find.text('Nu acum'), findsOneWidget);
      expect(find.text('Nu mai întreba'), findsOneWidget);

      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      expect(dialog.backgroundColor, HiikoTokens.darkSurface);

      await tester.tap(find.text('Nu mai întreba'));
      await tester.pumpAndSettle();
      expect(choice, BluetoothPowerChoice.never);
    });

    testWidgets('does not overflow on compact 320x568 viewport at 1.3x scale', (
      tester,
    ) async {
      await pumpAndOpenDialog(
        tester,
        isIos: true,
        surfaceSize: const Size(320, 568),
        textScale: 1.3,
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Pornești Bluetooth?'), findsOneWidget);
    });
  });
}
