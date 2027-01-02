import 'dart:io';

import 'package:clashmi/app/utils/download_utils.dart';
import 'package:clashmi/app/utils/http_utils.dart';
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
}
