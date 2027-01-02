import 'dart:async';
import 'dart:io';

import 'package:clashmi/app/modules/update_download.dart';
import 'package:clashmi/app/runtime/return_result.dart';
import 'package:clashmi/app/utils/http_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  const bytes = [1, 2, 3, 4];
  final target = (
    version: '2.0.0.1',
    url: 'https://example.org/new.apk',
    sha256: sha256.convert(bytes).toString(),
    extension: '.apk',
  );
  late File file;
  var calls = 0;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cm-update-');
    file = File('${dir.path}/${target.fileName}');
    calls = 0;
  });
  tearDown(() => dir.delete(recursive: true));

  Future<ReturnResult<HttpHeaders>> success(
    Uri uri,
    String staging, {
    DownloadTransfer? transfer,
  }) async {
    calls++;
    await File(staging).writeAsBytes(bytes);
    return ReturnResult();
  }

  test(
    'joining a running download preserves progress and gates install on verification',
    () async {
      final started = Completer<DownloadTransfer>();
      final finish = Completer<void>();
      final verifying = Completer<void>();
      final digest = Completer<String?>();
      final updates = UpdateDownload(
        cacheDir: () async => dir.path,
        fetch: (uri, staging, {transfer}) async {
          started.complete(transfer);
          await finish.future;
          return success(uri, staging);
        },
        hash: (path) async {
          verifying.complete();
          return digest.future;
        },
      );
      final run = updates.ensure(target, allowDownload: true);
      expect(updates.ensure(target, allowDownload: true), same(run));
      final transfer = await started.future;
      transfer.onProgress(2, 4);
      expect(updates.value.received, 2);
      expect(updates.value.total, 4);
      expect(updates.ensure(target, allowDownload: false), same(run));
      transfer.onProgress(0, null);
      expect(updates.value.total, isNull);
      transfer.onProgress(4, 4);
      finish.complete();
      await verifying.future;
      expect(updates.value.phase, UpdatePhase.verifying);
      expect(file.existsSync(), isFalse);
      expect(await updates.installer(target), isNull);
      digest.complete(target.sha256);
      await run;
      expect(updates.value.phase, UpdatePhase.ready);
      expect(await updates.installer(target), file.path);
      await updates.ensure(target, allowDownload: false);
      expect(calls, 1);
      await file.delete();
      expect(await updates.installer(target), isNull);
      expect(updates.value.phase, UpdatePhase.failed);
    },
  );

  test(
    'manual download checks cache first and replaces corrupt data only on request',
    () async {
      final updates = UpdateDownload(
        cacheDir: () async => dir.path,
        fetch: success,
      );
      await file.writeAsBytes([0]);
      await updates.ensure(target, allowDownload: false);
      expect(updates.value.phase, UpdatePhase.idle);
      expect(calls, 0);
      expect(file.existsSync(), isFalse);
      await updates.ensure(target, allowDownload: true, manual: true);
      expect(await updates.installer(target), file.path);
      final fresh = UpdateDownload(
        cacheDir: () async => dir.path,
        fetch: success,
      );
      await fresh.ensure(target, allowDownload: false);
      expect(await fresh.installer(target), file.path);
      expect(calls, 1);
    },
  );

  for (final digest in [null, 'wrong']) {
    test('invalid hash result ($digest) never publishes the file', () async {
      final updates = UpdateDownload(
        cacheDir: () async => dir.path,
        fetch: success,
        hash: (_) async => digest,
      );
      await updates.ensure(target, allowDownload: true);
      expect(updates.value.phase, UpdatePhase.failed);
      expect(dir.listSync(), isEmpty);
    });
  }

  test(
    'switching target cancels the old job before a replacement can start',
    () async {
      final started = Completer<DownloadTransfer>();
      final release = Completer<void>();
      final next = (
        version: target.version,
        url: 'https://example.org/b.apk',
        sha256: '',
        extension: '.apk',
      );
      final updates = UpdateDownload(
        cacheDir: () async => dir.path,
        fetch: (uri, staging, {transfer}) async {
          if (uri.toString() == target.url) {
            started.complete(transfer);
            await release.future;
            return ReturnResult(
              error: ReturnResultError('http statusCode: 404'),
            );
          }
          return success(uri, staging);
        },
      );
      final first = updates.ensure(target, allowDownload: true);
      final old = await started.future;
      final second = updates.ensure(next, allowDownload: true);
      expect(old.cancelled, isTrue);
      old.onProgress(91, 100);
      expect(updates.value.target, next);
      expect(updates.value.received, 0);
      release.complete();
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(await updates.installer(target), isNull);
      expect(await updates.installer(next), '${dir.path}/${next.fileName}');
      expect(next.fileName, isNot(target.fileName));
      expect(file.existsSync(), isFalse);
    },
  );

  test(
    '404 holds automatic retries until manual refresh, unrelated errors cool down',
    () async {
      var now = DateTime.utc(2026);
      var missing = 0;
      final updates = UpdateDownload(
        cacheDir: () async => dir.path,
        now: () => now,
        onNotFound: () => missing++,
        fetch: (uri, staging, {transfer}) async {
          calls++;
          return ReturnResult(
            error: ReturnResultError(
              calls == 1 ? 'port 4040' : 'http statusCode: 404',
            ),
          );
        },
      );
      await updates.ensure(target, allowDownload: true);
      await updates.ensure(target, allowDownload: true);
      expect(calls, 1);
      expect(missing, 0);
      now = now.add(const Duration(minutes: 11));
      await updates.ensure(target, allowDownload: true);
      expect(missing, 1);
      expect(updates.value.notFound, isTrue);
      now = now.add(const Duration(days: 1));
      await updates.ensure(target, allowDownload: true);
      expect(calls, 2);
      await updates.ensure(target, allowDownload: true, manual: true);
      expect(calls, 3);
    },
  );
}
