import 'dart:io';

import 'package:clashmi/app/modules/update_download.dart';
import 'package:clashmi/app/utils/download_utils.dart';
import 'package:clashmi/app/utils/http_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final overrides = HttpOverrides.current;
  HttpOverrides.global = null;
  tearDownAll(() => HttpOverrides.global = overrides);
  late HttpServer server;
  late Directory directory;
  late File output;
  late Uri url;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    directory = await Directory.systemTemp.createTemp('clashmi-http-');
    output = File('${directory.path}/installer.part');
    url = Uri.parse('http://127.0.0.1:${server.port}/update.apk');
  });
  tearDown(() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  for (final mode in ['fixed', 'chunked', 'gzip']) {
    test('streams $mode data and reports only reliable lengths', () async {
      final data = List.generate(4096, (i) => i % 256);
      server.listen((request) async {
        final response = request.response;
        final body = mode == 'gzip' ? gzip.encode(data) : data;
        if (mode == 'gzip') {
          response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
        }
        if (mode != 'chunked') response.contentLength = body.length;
        response.add(body);
        await response.close();
      });
      final progress = <(int, int?)>[];
      final result = await DownloadUtils.downloadWithPort(
        url,
        output.path,
        'test',
        false,
        null,
        transfer: DownloadTransfer(
          (count, total) => progress.add((count, total)),
        ),
      );
      expect(result.error, isNull);
      expect(await output.readAsBytes(), data);
      final total = mode == 'fixed' ? data.length : null;
      expect(progress.first, (0, total));
      expect(progress.last, (data.length, total));
    });
  }

  test(
    'cancelling during a response leaves no partially published file',
    () async {
      server.listen((request) async {
        request.response.bufferOutput = false;
        request.response.contentLength = 1024 * 1024;
        request.response.add(List.filled(128 * 1024, 1));
        await request.response.flush();
      });
      late final DownloadTransfer transfer;
      transfer = DownloadTransfer((count, total) {
        if (count > 0) transfer.cancel();
      });
      final result = await DownloadUtils.downloadWithPort(
        url,
        output.path,
        'test',
        false,
        null,
        transfer: transfer,
        timeout: const Duration(seconds: 3),
      );
      expect(transfer.cancelled, isTrue);
      expect(result.error, isNotNull);
      expect(directory.listSync(), isEmpty);
    },
  );

  UpdateDownload updater() => UpdateDownload(
    cacheDir: () async => directory.path,
    fetch: (uri, path, {transfer}) => DownloadUtils.downloadWithPort(
      uri,
      path,
      'test',
      false,
      null,
      transfer: transfer,
    ),
  );

  Future<void> interrupt(
    HttpRequest request,
    List<int> bytes, {
    String? tag = '"rev1"',
  }) async {
    final socket = await request.response.detachSocket(writeHeaders: false);
    socket.write('HTTP/1.1 200 OK\r\nContent-Length: ${bytes.length}\r\n');
    if (tag != null) socket.write('ETag: $tag\r\n');
    socket.write('Connection: close\r\n\r\n');
    socket.add(bytes.sublist(0, 3072));
    await socket.close();
  }

  final bytes = List.generate(8192, (index) => index % 256);
  UpdateTarget apk({String? digest}) => (
    version: '2.0.0.1',
    url: url.toString(),
    sha256: digest ?? sha256.convert(bytes).toString(),
    extension: '.apk',
  );

  test(
    'a fresh updater resumes a disconnected APK at the stored byte count',
    () async {
      final target = apk();
      final requests = <(String?, String?)>[];
      server.listen((request) async {
        final range = request.headers.value('range');
        requests.add((range, request.headers.value('if-range')));
        if (requests.length == 1) {
          await interrupt(request, bytes);
          return;
        }
        final response = request.response;
        response.headers.set('etag', '"rev1"');
        if (range == 'bytes=3072-') {
          response.statusCode = 206;
          response.headers.set('content-range', 'bytes 3072-8191/8192');
          response.add(bytes.sublist(3072));
        } else {
          response.add(bytes);
        }
        await response.close();
      });
      final first = updater();
      await first.ensure(target, allowDownload: true);
      expect(first.value.phase, UpdatePhase.failed);
      expect(await first.installer(target), isNull);
      expect(first.value.received, 3072);
      expect(first.value.total, 8192);
      final paused = updater();
      await paused.ensure(target, allowDownload: false);
      expect(paused.value.phase, UpdatePhase.idle);
      expect(paused.value.received, 3072);
      expect(requests, hasLength(1));
      final second = updater();
      final progress = <(int, int?)>[];
      second.addListener(() {
        final value = second.value;
        if (value.phase == UpdatePhase.downloading) {
          progress.add((value.received, value.total));
        }
      });
      await second.ensure(target, allowDownload: true);
      expect(requests, [(null, null), ('bytes=3072-', '"rev1"')]);
      expect(progress, contains((3072, 8192)));
      expect(second.value.phase, UpdatePhase.ready);
      expect(
        await File((await second.installer(target))!).readAsBytes(),
        bytes,
      );
      expect(directory.listSync(), hasLength(1));
    },
  );

  for (final scenario in [
    'ignored',
    '416',
    'wrong offset',
    'changed ETag',
    'missing validator',
    'wrong total',
  ]) {
    test('$scenario causes a clean full download without splicing', () async {
      final requests = <String?>[];
      server.listen((request) async {
        final range = request.headers.value('range');
        requests.add(range);
        if (requests.length == 1) {
          await interrupt(request, List.filled(8192, 42));
          return;
        }
        final response = request.response;
        if (range == null || scenario == 'ignored') {
          response.add(bytes);
        } else if (scenario == '416') {
          response.statusCode = 416;
        } else {
          response.statusCode = 206;
          if (scenario != 'missing validator') {
            response.headers.set(
              'etag',
              scenario == 'changed ETag' ? '"rev2"' : '"rev1"',
            );
          }
          response.headers.set('content-range', switch (scenario) {
            'wrong offset' => 'bytes 0-8191/8192',
            'wrong total' => 'bytes 3072-8192/8193',
            _ => 'bytes 3072-8191/8192',
          });
          response.add(bytes.sublist(3072));
        }
        await response.close();
      });
      final updates = updater();
      final target = apk(digest: '');
      await updates.ensure(target, allowDownload: true);
      await updates.ensure(target, allowDownload: true, manual: true);
      expect(requests, [null, 'bytes=3072-', if (scenario != 'ignored') null]);
      expect(updates.value.phase, UpdatePhase.ready);
      expect(
        await File((await updates.installer(target))!).readAsBytes(),
        bytes,
      );
      expect(directory.listSync(), hasLength(1));
    });
  }

  for (final scenario in [
    'no ETag',
    'weak ETag only',
    'new digest',
    'corrupt prefix',
  ]) {
    test(
      'validates update identity and final content with $scenario',
      () async {
        final requests = <String?>[];
        server.listen((request) async {
          final range = request.headers.value('range');
          requests.add(range);
          if (requests.length == 1) {
            await interrupt(
              request,
              scenario == 'corrupt prefix' ? List.filled(8192, 42) : bytes,
              tag: scenario == 'weak ETag only' ? 'W/"old"' : null,
            );
            return;
          }
          final response = request.response;
          if (range == null) {
            response.add(bytes);
          } else {
            response.statusCode = 206;
            response.headers.set('content-range', 'bytes 3072-8191/8192');
            response.add(bytes.sublist(3072));
          }
          await response.close();
        });
        final updates = updater();
        final target = apk(digest: scenario == 'weak ETag only' ? '' : null);
        final original = scenario == 'new digest'
            ? apk(digest: sha256.convert([0]).toString())
            : target;
        await updates.ensure(original, allowDownload: true);
        await updates.ensure(target, allowDownload: true, manual: true);
        final resumable = scenario == 'no ETag' || scenario == 'corrupt prefix';
        expect(requests, [null, resumable ? 'bytes=3072-' : null]);
        if (scenario == 'corrupt prefix') {
          expect(updates.value.phase, UpdatePhase.failed);
          expect(await updates.installer(target), isNull);
          expect(directory.listSync(), isEmpty);
        } else {
          expect(updates.value.phase, UpdatePhase.ready);
          expect(
            await File((await updates.installer(target))!).readAsBytes(),
            bytes,
          );
        }
      },
    );
  }
}
