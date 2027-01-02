import 'dart:async';

import 'package:clashmi/app/modules/auto_update_manager.dart';
import 'package:clashmi/app/modules/remote_config.dart';
import 'package:clashmi/app/modules/setting_manager.dart';
import 'package:clashmi/app/modules/update_download.dart';
import 'package:clashmi/i18n/strings.g.dart';
import 'package:clashmi/screens/group_helper.dart';
import 'package:clashmi/screens/version_update_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Android opens the update screen before the installer is cached',
    (tester) async {
      final version = AutoUpdateManager.getVersionCheck()
        ..newVersion = true
        ..version = '9.0.0.0'
        ..url = 'https://example.org/update.apk';
      final settings = SettingManager.getConfig();
      final auto = settings.autoDownloadUpdatePkg;
      settings.autoDownloadUpdatePkg = false;
      addTearDown(() {
        version.clear();
        settings.autoDownloadUpdatePkg = auto;
      });

      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => GroupHelper.newVersionUpdate(context),
                child: const Text('9.0.0.0'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('9.0.0.0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VersionUpdateScreen), findsOneWidget);
      expect(find.text(t.VersionUpdateScreen.update), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  const target = (
    version: '2.0.0.1',
    url: 'https://example.org/new.apk',
    sha256: '',
    extension: '.apk',
  );

  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  Future<_Updates> openUpdate(
    WidgetTester tester,
    UpdateStatus status,
    Future<bool> Function(MethodCall call) launch,
  ) async {
    final updates = _Updates()..value = status;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, launch);
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          home: VersionUpdateScreen(
            updates: updates,
            retry: () async => fail('Unexpected in-app retry'),
          ),
        ),
      ),
    );
    return updates;
  }

  Future<void> closeUpdate(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 2));
  }

  testWidgets(
    'browser download opens the current APK without interrupting progress',
    (tester) async {
      final calls = <MethodCall>[];
      const status = UpdateStatus(
        target,
        UpdatePhase.downloading,
        received: 1,
        total: 4,
      );
      final updates = await openUpdate(tester, status, (call) async {
        calls.add(call);
        return true;
      });
      final button = find.text('Download in browser');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pump();
      expect(calls.single.method, 'launch');
      expect(calls.single.arguments['url'], target.url);
      expect(calls.single.arguments['useWebView'], isFalse);
      expect(updates.value, same(status));
      expect(find.textContaining('25%'), findsOneWidget);
      await closeUpdate(tester);
    },
  );

  testWidgets('browser action follows the APK and recovers from a 404', (
    tester,
  ) async {
    final launched = <String>[];
    final labels = t.VersionUpdateScreen;
    final updates = await openUpdate(
      tester,
      const UpdateStatus(target, UpdatePhase.idle),
      (call) async {
        launched.add(call.arguments['url'] as String);
        return true;
      },
    );
    for (final phase in UpdatePhase.values) {
      updates.value = UpdateStatus(target, phase);
      await tester.pump();
      expect(find.text(labels.browserDownload), findsOneWidget);
      expect(
        find.text(labels.parallelDownloadHint),
        phase == UpdatePhase.downloading ? findsOneWidget : findsNothing,
      );
    }
    updates.value = const UpdateStatus(
      target,
      UpdatePhase.failed,
      received: 2,
      total: 4,
      notFound: true,
    );
    await tester.pump();
    expect(find.text(labels.resumeDownload), findsOneWidget);
    await tester.tap(find.text(labels.openReleases));
    await tester.pump();
    expect(launched.single, RemoteConfig.kDefaultDownload);
    const next = (
      version: '2.0.0.2',
      url: 'https://example.org/next.apk',
      sha256: '',
      extension: '.apk',
    );
    updates.value = const UpdateStatus(next, UpdatePhase.ready);
    await tester.pump();
    await tester.tap(find.text(labels.browserDownload));
    await tester.pump();
    expect(launched.last, next.url);
    await closeUpdate(tester);
  });

  testWidgets(
    'invalid APK links use the release page and desktop UI is unchanged',
    (tester) async {
      final launched = <String>[];
      final labels = t.VersionUpdateScreen;
      final updates = await openUpdate(
        tester,
        const UpdateStatus(target, UpdatePhase.idle),
        (call) async {
          launched.add(call.arguments['url'] as String);
          return true;
        },
      );
      for (final url in [
        '',
        'file:///data/local.apk',
        'https:///missing-host',
      ]) {
        updates.value = UpdateStatus((
          version: target.version,
          url: url,
          sha256: '',
          extension: '.apk',
        ), UpdatePhase.failed);
        await tester.pump();
        await tester.tap(find.text(labels.openReleases));
        await tester.pump();
      }
      expect(launched, List.filled(3, RemoteConfig.kDefaultDownload));
      updates.value = UpdateStatus((
        version: target.version,
        url: target.url,
        sha256: '',
        extension: '.exe',
      ), UpdatePhase.ready);
      await tester.pump();
      expect(find.text(labels.openReleases), findsNothing);
      expect(find.text(labels.browserDownload), findsNothing);
      await closeUpdate(tester);
    },
  );

  testWidgets(
    'launch failure offers a complete copyable URL and guards repeated taps',
    (tester) async {
      final launch = Completer<bool>();
      var attempts = 0;
      final url = 'https://example.org/app.apk?token=${'x' * 1200}';
      final longTarget = (
        version: target.version,
        url: url,
        sha256: '',
        extension: '.apk',
      );
      await openUpdate(tester, UpdateStatus(longTarget, UpdatePhase.failed), (
        call,
      ) {
        attempts++;
        return launch.future;
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final labels = t.VersionUpdateScreen;
      final button = find.text(labels.browserDownload);
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      expect(attempts, 1);
      launch.complete(false);
      await tester.pumpAndSettle();
      expect(find.text(labels.openLinkFailed), findsOneWidget);
      expect(copied, isNull);
      await tester.tap(find.text(t.meta.copyUrl));
      await tester.pumpAndSettle();
      expect(copied, url);
      expect(find.text(labels.openLinkFailed), findsNothing);
      await closeUpdate(tester);
    },
  );

  testWidgets(
    'progress, retry, verification, and installer launch follow the same update',
    (tester) async {
      final updates = _Updates();
      var retries = 0;
      final calls = <MethodCall>[];
      const installer = MethodChannel('app_installer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(installer, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(installer, null));
      updates.value = const UpdateStatus(target, UpdatePhase.idle);
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: VersionUpdateScreen(
              updates: updates,
              retry: () async {
                retries++;
              },
            ),
          ),
        ),
      );
      final labels = t.VersionUpdateScreen;
      await tester.tap(find.text(t.meta.download));
      await tester.pump();
      expect(retries, 1);
      updates.value = const UpdateStatus(
        target,
        UpdatePhase.downloading,
        received: 1024,
      );
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      expect(find.text('1.0 KiB'), findsOneWidget);
      updates.value = const UpdateStatus(
        target,
        UpdatePhase.downloading,
        received: 1024,
        total: 4096,
      );
      await tester.pump();
      expect(find.textContaining('25%'), findsOneWidget);
      expect(find.text(labels.update), findsNothing);
      updates.value = const UpdateStatus(target, UpdatePhase.failed);
      await tester.pump();
      await tester.tap(find.text(labels.retry));
      await tester.pump();
      expect(retries, 2);
      updates.value = const UpdateStatus(
        target,
        UpdatePhase.failed,
        received: 1024,
        total: 4096,
      );
      await tester.pump();
      expect(find.text(labels.interrupted), findsOneWidget);
      expect(find.textContaining('25%'), findsOneWidget);
      expect(find.text(labels.update), findsNothing);
      await tester.tap(find.text(labels.resumeDownload));
      await tester.pump();
      expect(retries, 3);
      updates.value = const UpdateStatus(target, UpdatePhase.verifying);
      await tester.pump();
      expect(find.text(labels.verifying), findsOneWidget);
      expect(find.text(labels.update), findsNothing);
      updates.value = const UpdateStatus(target, UpdatePhase.ready);
      await tester.pump();
      expect(calls, isEmpty);
      await tester.tap(find.text(labels.update));
      await tester.tap(find.text(labels.update));
      updates.path.complete('/cache/update.apk');
      await tester.pump();
      expect(calls.single.method, 'installApk');
      expect(calls.single.arguments, {'apkPath': '/cache/update.apk'});
      await tester.pump(const Duration(seconds: 3));
      expect(
        tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 2));
    },
  );
}

class _Updates extends UpdateDownload {
  final path = Completer<String?>();
  @override
  Future<String?> installer(UpdateTarget target) => path.future;
}
