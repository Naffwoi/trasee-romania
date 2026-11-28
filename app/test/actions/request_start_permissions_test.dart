import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/actions/request_start_permissions.dart';

void main() {
  group('runStartPermissions', () {
    test('order is location, then notifications, then Bluetooth', () async {
      final calls = <String>[];
      await runStartPermissions(
        checkLocation: () async {
          calls.add('loc');
          return LocationPermission.whileInUse;
        },
        notificationsEnabled: () async {
          calls.add('notif?');
          return false;
        },
        requestNotifications: () async {
          calls.add('notif!');
        },
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async {
          calls.add('bt?');
          return false;
        },
        requestBluetooth: () async {
          calls.add('bt!');
          return true;
        },
        pollInterval: Duration.zero,
      );
      expect(calls, ['loc', 'notif?', 'notif!', 'bt?', 'bt!']);
    });

    test('asks once the location prompt has been answered', () async {
      final locationStates = <LocationPermission>[
        LocationPermission.denied,
        LocationPermission.denied,
        LocationPermission.whileInUse,
      ];
      var index = 0;
      var asked = 0;

      await runStartPermissions(
        checkLocation: () async {
          final current = locationStates[index];
          if (index < locationStates.length - 1) {
            index++;
          }
          return current;
        },
        notificationsEnabled: () async => true,
        requestNotifications: () async {},
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async => false,
        requestBluetooth: () async {
          asked++;
          return true;
        },
        pollInterval: Duration.zero,
        maxWait: const Duration(seconds: 20),
      );

      expect(asked, 1);
    });

    test('does not ask when Bluetooth is already granted', () async {
      var asked = 0;

      await runStartPermissions(
        checkLocation: () async => LocationPermission.always,
        notificationsEnabled: () async => true,
        requestNotifications: () async {},
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async => true,
        requestBluetooth: () async {
          asked++;
          return true;
        },
        pollInterval: Duration.zero,
      );

      expect(asked, 0);
    });

    test('a notifications error does not stop the Bluetooth step', () async {
      final calls = <String>[];

      await runStartPermissions(
        checkLocation: () async {
          calls.add('loc');
          return LocationPermission.whileInUse;
        },
        notificationsEnabled: () async {
          calls.add('notif?');
          return false;
        },
        requestNotifications: () async {
          calls.add('notif!');
          throw StateError('plugin failure');
        },
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async {
          calls.add('bt?');
          return false;
        },
        requestBluetooth: () async {
          calls.add('bt!');
          return true;
        },
        pollInterval: Duration.zero,
      );

      expect(calls, ['loc', 'notif?', 'notif!', 'bt?', 'bt!']);
    });

    test('no notifications request when already enabled', () async {
      final calls = <String>[];

      await runStartPermissions(
        checkLocation: () async {
          calls.add('loc');
          return LocationPermission.always;
        },
        notificationsEnabled: () async {
          calls.add('notif?');
          return true;
        },
        requestNotifications: () async {
          calls.add('notif!');
        },
        bluetoothPromptAllowed: () async => true,
        checkBluetooth: () async {
          calls.add('bt?');
          return false;
        },
        requestBluetooth: () async {
          calls.add('bt!');
          return true;
        },
        pollInterval: Duration.zero,
      );

      expect(calls, ['loc', 'notif?', 'bt?', 'bt!']);
    });

    test(
      'Bluetooth is not requested at start when the platform maps it to location',
      () async {
        final calls = <String>[];

        await runStartPermissions(
          checkLocation: () async {
            calls.add('loc');
            return LocationPermission.whileInUse;
          },
          notificationsEnabled: () async {
            calls.add('notif?');
            return false;
          },
          requestNotifications: () async {
            calls.add('notif!');
          },
          bluetoothPromptAllowed: () async => false,
          checkBluetooth: () async {
            calls.add('bt?');
            return false;
          },
          requestBluetooth: () async {
            calls.add('bt!');
            return true;
          },
          pollInterval: Duration.zero,
        );

        expect(calls, ['loc', 'notif?', 'notif!']);
      },
    );

    test(
      'Bluetooth is not requested when location is still undecided after the wait',
      () async {
        final calls = <String>[];

        await runStartPermissions(
          checkLocation: () async {
            calls.add('loc');
            return LocationPermission.denied;
          },
          notificationsEnabled: () async {
            calls.add('notif?');
            return false;
          },
          requestNotifications: () async {
            calls.add('notif!');
          },
          bluetoothPromptAllowed: () async => true,
          checkBluetooth: () async {
            calls.add('bt?');
            return false;
          },
          requestBluetooth: () async {
            calls.add('bt!');
            return true;
          },
          pollInterval: const Duration(milliseconds: 1),
          maxWait: const Duration(milliseconds: 5),
        );

        expect(calls, contains('notif!'));
        expect(calls, isNot(contains('bt?')));
        expect(calls, isNot(contains('bt!')));
      },
    );

    testWidgets(
      'the public entry point runs once per start and swallows plugin errors',
      (tester) async {
        resetStartPermissionsForTest();
        WidgetRef? capturedRef;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Consumer(
                builder: (_, ref, _) {
                  capturedRef = ref;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        var checkCalls = 0;
        Future<LocationPermission> throwingCheck() async {
          checkCalls++;
          throw StateError('geolocator missing');
        }

        await requestStartPermissions(
          capturedRef!,
          checkLocationOverride: throwingCheck,
        );
        await requestStartPermissions(
          capturedRef!,
          checkLocationOverride: throwingCheck,
        );

        expect(checkCalls, 1);
      },
    );

    test(
      'Bluetooth power prompt runs as the very last step in the start sequence',
      () async {
        final calls = <String>[];
        await runStartPermissions(
          checkLocation: () async {
            calls.add('loc');
            return LocationPermission.whileInUse;
          },
          notificationsEnabled: () async {
            calls.add('notif?');
            return false;
          },
          requestNotifications: () async {
            calls.add('notif!');
          },
          bluetoothPromptAllowed: () async => true,
          checkBluetooth: () async {
            calls.add('bt?');
            return false;
          },
          requestBluetooth: () async {
            calls.add('bt!');
            return true;
          },
          askBluetoothPower: () async {
            calls.add('power');
          },
          pollInterval: Duration.zero,
        );
        expect(calls, ['loc', 'notif?', 'notif!', 'bt?', 'bt!', 'power']);
      },
    );

    test(
      'skips Bluetooth power prompt when bluetoothPromptAllowed is false',
      () async {
        final calls = <String>[];
        await runStartPermissions(
          checkLocation: () async {
            calls.add('loc');
            return LocationPermission.whileInUse;
          },
          notificationsEnabled: () async {
            calls.add('notif?');
            return false;
          },
          requestNotifications: () async {
            calls.add('notif!');
          },
          bluetoothPromptAllowed: () async => false,
          checkBluetooth: () async {
            calls.add('bt?');
            return false;
          },
          requestBluetooth: () async {
            calls.add('bt!');
            return true;
          },
          askBluetoothPower: () async {
            calls.add('power');
          },
          pollInterval: Duration.zero,
        );
        expect(calls, ['loc', 'notif?', 'notif!']);
      },
    );

    test(
      'swallows errors thrown by askBluetoothPower without failing start permissions',
      () async {
        final calls = <String>[];
        await runStartPermissions(
          checkLocation: () async {
            calls.add('loc');
            return LocationPermission.whileInUse;
          },
          notificationsEnabled: () async {
            calls.add('notif?');
            return true;
          },
          requestNotifications: () async {
            calls.add('notif!');
          },
          bluetoothPromptAllowed: () async => true,
          checkBluetooth: () async {
            calls.add('bt?');
            return true;
          },
          requestBluetooth: () async {
            calls.add('bt!');
            return true;
          },
          askBluetoothPower: () async {
            calls.add('power');
            throw StateError('power prompt failed');
          },
          pollInterval: Duration.zero,
        );
        expect(calls, ['loc', 'notif?', 'bt?', 'power']);
      },
    );

    testWidgets(
      'onboarding double-ask guard skips shell fallback while keeping upgraded fallback intact',
      (tester) async {
        resetStartPermissionsForTest();
        expect(isStartPermissionsHandledByOnboarding, isFalse);

        WidgetRef? capturedRef;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Consumer(
                builder: (_, ref, _) {
                  capturedRef = ref;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );

        // When onboarding marks permissions handled, shell requestStartPermissions is skipped.
        markStartPermissionsHandledByOnboarding();
        expect(isStartPermissionsHandledByOnboarding, isTrue);

        var locationCalls = 0;
        var powerCalls = 0;
        await requestStartPermissions(
          capturedRef!,
          checkLocationOverride: () async {
            locationCalls++;
            return LocationPermission.whileInUse;
          },
          notificationsEnabledOverride: () async => true,
          requestNotificationsOverride: () async {},
          fullScreenIntentAllowedOverride: () async => true,
          askFullScreenIntentOverride: () async {},
          bluetoothPromptAllowedOverride: () async => true,
          checkBluetoothOverride: () async => true,
          requestBluetoothOverride: () async => true,
          askBluetoothPowerOverride: () async {
            powerCalls++;
          },
        );
        expect(locationCalls, 0);
        expect(powerCalls, 0);

        // Upgraded users who skip onboarding still run the shell fallback (including BT power).
        resetStartPermissionsForTest();
        expect(isStartPermissionsHandledByOnboarding, isFalse);

        await requestStartPermissions(
          capturedRef!,
          checkLocationOverride: () async {
            locationCalls++;
            return LocationPermission.whileInUse;
          },
          notificationsEnabledOverride: () async => true,
          requestNotificationsOverride: () async {},
          fullScreenIntentAllowedOverride: () async => true,
          askFullScreenIntentOverride: () async {},
          bluetoothPromptAllowedOverride: () async => true,
          checkBluetoothOverride: () async => true,
          requestBluetoothOverride: () async => true,
          askBluetoothPowerOverride: () async {
            powerCalls++;
          },
        );
        expect(locationCalls, 1);
        expect(powerCalls, 1);
      },
    );
  });
}
