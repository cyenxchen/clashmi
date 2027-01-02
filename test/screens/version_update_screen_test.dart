import 'dart:async';

import 'package:clashmi/app/modules/auto_update_manager.dart';
import 'package:clashmi/app/modules/update_download.dart';
import 'package:flutter/services.dart';
import 'package:clashmi/app/modules/setting_manager.dart';
import 'package:clashmi/i18n/strings.g.dart';
import 'package:clashmi/screens/group_helper.dart';
import 'package:clashmi/screens/version_update_screen.dart';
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
