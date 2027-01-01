import 'package:clashmi/screens/wifi_pause_screen.dart';
import 'package:clashmi_vpn_service/clashmi_vpn_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const channel = MethodChannel('clashmi_vpn_service');
  late Map<String, dynamic> settings;
  late List<MethodCall> calls;
  late Map<String, bool> access;
  late Set<String> grants;

  setUp(() {
    settings = {
      'enabled': false,
      'delay': 3,
      'current': 'Home',
      'ssids': <String>[],
    };
    calls = [];
    access = {'foreground': true, 'background': true, 'locationEnabled': true};
    grants = {};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'networkLocationStatus':
              return access;
            case 'requestNetworkLocationForeground':
              access['foreground'] = grants.contains('foreground');
              return access;
            case 'requestNetworkLocationBackground':
              access['background'] = grants.contains('background');
              return access;
            case 'openSystemLocationSettings':
              access['locationEnabled'] = grants.contains('locationEnabled');
              return access;
            case 'wifiPauseSettings':
              return settings;
            case 'saveWifiPause':
              settings.addAll(Map<String, dynamic>.from(call.arguments as Map));
              return settings;
            case 'wifiPauseStatus':
              return {'state': 'paused', 'ssid': 'Home'};
            case 'resumeWifiPause':
              return call.arguments == 'Home';
            default:
              throw MissingPluginException(call.method);
          }
        });
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: WifiPauseScreen()));
    await tester.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester tester) async {
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
  }

  testWidgets('denying precise location leaves auto pause disabled', (
    tester,
  ) async {
    access['foreground'] = access['background'] = false;
    await open(tester);
    expect(
      calls.map((c) => c.method),
      isNot(contains('requestNetworkLocationForeground')),
    );
    await toggle(tester);
    expect(
      calls.map((c) => c.method),
      contains('requestNetworkLocationForeground'),
    );
    expect(settings['enabled'], false);
    expect(
      calls.map((c) => c.method),
      isNot(contains('requestNetworkLocationBackground')),
    );
    expect(calls.map((c) => c.method), isNot(contains('saveWifiPause')));
  });

  testWidgets('grant each step before saving, with no repeated requests', (
    tester,
  ) async {
    access.updateAll((_, _) => false);
    grants.addAll(access.keys);
    await open(tester);
    await toggle(tester);
    expect(find.text('Background location'), findsOneWidget);
    expect(settings['enabled'], false);
    await tester.tap(find.text('Allow background location'));
    await tester.pumpAndSettle();
    expect(find.text('Open location settings'), findsOneWidget);
    expect(settings['enabled'], false);
    await tester.tap(find.text('Open location settings'));
    await tester.pumpAndSettle();
    expect(settings['enabled'], true);
    expect(
      calls
          .map((c) => c.method)
          .where(
            (method) =>
                method.startsWith('request') ||
                method.startsWith('open') ||
                method.startsWith('save'),
          ),
      [
        'requestNetworkLocationForeground',
        'requestNetworkLocationBackground',
        'openSystemLocationSettings',
        'saveWifiPause',
      ],
    );
    calls.clear();
    await toggle(tester);
    await toggle(tester);
    expect(settings['enabled'], true);
    expect(
      calls.where(
        (c) => c.method.startsWith('request') || c.method.startsWith('open'),
      ),
      isEmpty,
    );
  });

  testWidgets('canceling the background explanation does not open settings', (
    tester,
  ) async {
    access['background'] = false;
    await open(tester);
    await toggle(tester);
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(settings['enabled'], false);
    expect(calls.where((c) => c.method.startsWith('request')), isEmpty);
  });

  testWidgets(
    'returning without granting background access keeps the switch off',
    (tester) async {
      access['background'] = false;
      await open(tester);
      await toggle(tester);
      await tester.tap(find.text('Allow background location'));
      await tester.pumpAndSettle();
      expect(settings['enabled'], false);
      expect(
        calls.where((c) => c.method == 'requestNetworkLocationBackground'),
        hasLength(1),
      );
      expect(calls.where((c) => c.method == 'saveWifiPause'), isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  testWidgets(
    'location services still off after returning from Android settings',
    (tester) async {
      access['locationEnabled'] = false;
      await open(tester);
      await toggle(tester);
      await tester.tap(find.text('Open location settings'));
      await tester.pumpAndSettle();
      expect(settings['enabled'], false);
      expect(find.textContaining('Location services are off'), findsOneWidget);
      expect(calls.where((c) => c.method.startsWith('request')), isEmpty);
      grants.add('locationEnabled');
      await tester.tap(find.text('Network identification'));
      await tester.pumpAndSettle();
      expect(find.text('Allowed'), findsOneWidget);
      expect(settings['enabled'], false);
    },
  );

  testWidgets('disabling with permissions revoked never asks for them', (
    tester,
  ) async {
    settings['enabled'] = true;
    access.updateAll((_, _) => false);
    await open(tester);
    await toggle(tester);
    expect(settings['enabled'], false);
    expect(
      calls.where(
        (c) => c.method.startsWith('request') || c.method.startsWith('open'),
      ),
      isEmpty,
    );
  });

  testWidgets(
    'enable, add current, avoid duplicates, change delay and remove',
    (tester) async {
      await open(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(settings['enabled'], true);
      await tester.tap(find.text('Add current Wi-Fi'));
      await tester.pumpAndSettle();
      expect(settings['ssids'], ['Home']);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, 'Add current Wi-Fi'),
            )
            .enabled,
        false,
      );
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
      expect(settings['delay'], 5);
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(settings['ssids'], isEmpty);
    },
  );

  testWidgets('unknown current network allows manual exact names only', (
    tester,
  ) async {
    settings['current'] = null;
    await open(tester);
    expect(
      tester
          .widget<ListTile>(find.widgetWithText(ListTile, 'Add current Wi-Fi'))
          .enabled,
      false,
    );
    await tester.ensureVisible(find.text('Add Wi-Fi manually'));
    await tester.tap(find.text('Add Wi-Fi manually'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), ' Home ');
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(settings['ssids'], [' Home ']);
  });

  testWidgets('a network change requires checking the new name before adding', (
    tester,
  ) async {
    await open(tester);
    settings['current'] = 'Cafe';
    await tester.tap(find.text('Add current Wi-Fi'));
    await tester.pumpAndSettle();
    expect(settings['ssids'], isEmpty);
    expect(find.text('Cafe'), findsOneWidget);
    expect(calls.any((call) => call.method == 'saveWifiPause'), isFalse);
  });

  testWidgets('paused status and temporary resume use no start intent', (
    tester,
  ) async {
    final state = await FlutterVpnService.wifiPauseStatus();
    expect(
      FlutterVpnServiceState.fromName(state['state']),
      FlutterVpnServiceState.paused,
    );
    expect(await FlutterVpnService.resumeWifiPause(state['ssid']!), true);
    expect(calls.map((call) => call.method), [
      'wifiPauseStatus',
      'resumeWifiPause',
    ]);
  });
}
