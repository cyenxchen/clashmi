// ignore_for_file: empty_catches

import 'dart:convert';
import 'dart:io';

import 'package:clashmi/app/modules/setting_manager.dart';
import 'package:clashmi/app/runtime/return_result.dart';
//import 'package:http/http.dart' as http;
import 'package:clashmi/app/utils/app_utils.dart';
import 'package:clashmi/app/utils/download_resume.dart';
import 'package:clashmi/app/utils/hwid_utils.dart';
import 'package:clashmi/app/utils/log.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:punycode_converter/punycode_converter.dart';
import 'package:tuple/tuple.dart';

typedef DecodeCallback = String Function(String);

class DownloadTransfer {
  DownloadTransfer(this.onProgress, {this.resumeSha256});

  // Null disables resume. An empty digest requires a strong ETag.
  final String? resumeSha256;

  final void Function(int received, int? total) onProgress;
  HttpClient? _client;
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }
}

abstract final class HttpUtils {
  static const String kStatusError = "http statusCode:";
  static bool isStatusError(ReturnResultError error) {
    return error.message.contains(kStatusError);
  }

  static Future<String> getUserAgent() async {
    String version = AppUtils.getBuildinVersion();
    final coreVersion = AppUtils.getCoreVersion();
    return "ClashMi/$version platform/${Platform.operatingSystem} ClashMeta/$coreVersion; mihomo/$coreVersion";
  }

  static Future<ReturnResult<Tuple2<int, HttpHeaders>>> httpHeadRequest(
    Uri uri,
    int? proxyPort,
    String? userAgent,
    bool xhwid,
    Duration? timeout,
  ) async {
    timeout ??= const Duration(seconds: 20);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.headUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, "*/*");
      if (xhwid) {
        final hwidHeaders = await HwidUtils.getHwidHeaders();
        hwidHeaders.forEach((key, value) => request.headers.set(key, value));
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }

      return ReturnResult(data: Tuple2(response.statusCode, response.headers));
    } catch (err, _) {
      Log.i('http HeadRequest ${uri.toString()} exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<ReturnResult<HttpHeaders>>> httpDownloadList(
    List<Tuple2<Uri, String>> uris,
    int? proxyPort,
    String? userAgent,
    bool xhwid,
    Duration? timeout,
  ) async {
    if (uris.isEmpty) {
      return [ReturnResult(error: ReturnResultError("uris is empty"))];
    }
    if (uris.length == 1) {
      return [
        await httpDownload(
          uris[0].item1,
          uris[0].item2,
          proxyPort,
          userAgent,
          xhwid,
          timeout,
        ),
      ];
    }
    return Future.wait(
      uris.map(
        (item) => httpDownload(
          item.item1,
          item.item2,
          proxyPort,
          userAgent,
          xhwid,
          timeout,
        ),
      ),
    );
  }

  static Future<ReturnResult<HttpHeaders>> httpDownload(
    Uri uri,
    String path,
    int? proxyPort,
    String? userAgent,
    bool xhwid,
    Duration? timeout, {
    DownloadTransfer? transfer,
  }) async {
    if (transfer?.cancelled == true) {
      return ReturnResult(error: ReturnResultError("cancelled"));
    }
    final duration = timeout ?? const Duration(seconds: 60);
    final digest = transfer?.resumeSha256;
    final resume = digest == null ? null : DownloadResume(path, uri, digest);
    var client = HttpClient();
    transfer?._client = client;
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      Future<HttpClientRequest> open() async {
        final request = await client.getUrl(uri).timeout(duration);
        request.headers.set(HttpHeaders.acceptHeader, "*/*");
        if (xhwid) {
          final hwidHeaders = await HwidUtils.getHwidHeaders();
          hwidHeaders.forEach((key, value) => request.headers.set(key, value));
        }
        return request;
      }

      HttpClientResponse? response;
      if (transfer != null) {
        response = await _downloadWithProgress(
          open,
          path,
          duration,
          transfer,
          resume,
        );
      } else {
        final request = await open();
        response = await Future.any([
          waitResponseDone(request, path),
          waitResponseTimeout(request, duration),
        ]);
      }

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${duration.inSeconds} seconds",
          ),
        );
      }
      if (response.statusCode != HttpStatus.ok &&
          !(resume != null &&
              response.statusCode == HttpStatus.partialContent)) {
        return ReturnResult(
          error: ReturnResultError("$kStatusError ${response.statusCode}"),
        );
      }
      return ReturnResult(data: response.headers);
    } catch (err, _) {
      Log.i('http Download ${uri.toString()} exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      transfer?._client = null;
      client.close(force: true);
    }
  }

  static Future<HttpClientResponse> _downloadWithProgress(
    Future<HttpClientRequest> Function() open,
    String path,
    Duration timeout,
    DownloadTransfer transfer,
    DownloadResume? resume,
  ) async {
    await resume?.restore();
    if (resume != null && resume.offset > 0) {
      transfer.onProgress(resume.offset, resume.total);
    }
    Future<HttpClientResponse> send() async {
      if (transfer.cancelled) throw const HttpException('Cancelled');
      final request = await open();
      resume?.setHeaders(request.headers);
      return request.close().timeout(timeout);
    }

    var response = await send();
    if (resume != null &&
        resume.offset > 0 &&
        (response.statusCode == HttpStatus.requestedRangeNotSatisfiable ||
            response.statusCode == HttpStatus.partialContent &&
                !resume.acceptsRange(response))) {
      await response.listen(null).cancel();
      await resume.discard();
      response = await send();
    }
    int? total;
    var received = 0;
    if (response.statusCode == HttpStatus.partialContent) {
      if (resume == null || resume.offset == 0) {
        throw const HttpException('Unexpected partial response');
      }
      received = resume.offset;
      total = resume.total;
      if (await resume.file.length() != received) {
        throw const HttpException('Download prefix changed');
      }
    } else if (response.statusCode == HttpStatus.ok) {
      if (resume != null &&
          response.headers[HttpHeaders.contentRangeHeader] != null) {
        throw const HttpException('Unexpected range in full response');
      }
      if (response.contentLength > 0 &&
          response.compressionState !=
              HttpClientResponseCompressionState.decompressed) {
        total = response.contentLength;
      }
      await resume?.startFull(response, total);
    } else {
      return response;
    }
    transfer.onProgress(received, total);
    final sink = File(
      path,
    ).openWrite(mode: received > 0 ? FileMode.append : FileMode.write);
    try {
      await sink.addStream(
        response.timeout(timeout).map((chunk) {
          received += chunk.length;
          if (total != null && received > total) {
            throw const HttpException('Excess download data');
          }
          transfer.onProgress(received, total);
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if ((total != null && received != total) ||
        (resume != null && await resume.file.length() != received)) {
      throw const HttpException('Incomplete download');
    }
    return response;
  }

  static Future<ReturnResultError?> httpUpload(
    Uri uri,
    String path,
    int? proxyPort,
    String? userAgent,
  ) async {
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }

    try {
      var request = http.MultipartRequest("POST", uri);
      request.files.add(await http.MultipartFile.fromPath('files', path));

      IOClient ioclient = IOClient(client);
      var response = await ioclient.send(request);

      if (response.statusCode != 200) {
        return ReturnResultError("$kStatusError ${response.statusCode}");
      }
    } catch (err, _) {
      Log.i('http Upload ${uri.toString()} exception: ${err.toString()}');
      return ReturnResultError("http exception: ${err.toString()}");
    } finally {
      client.close(force: true);
    }
    return null;
  }

  static Future<ReturnResult<Tuple2<int, String>>> httpGetRequest(
    String url,
    int? proxyPort,
    Map<String, String>? headers,
    Duration? timeout,
    String? userAgent,
    List<Cookie>? cookies, {
    bool? noResponseBody,
    bool checkStatuscode = true,
  }) async {
    timeout ??= const Duration(seconds: 30);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    var uri = Uri.parse(url);
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, "*/*");
      if (headers != null) {
        headers.forEach((key, value) {
          request.headers.set(key, value);
        });
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }
      if (checkStatuscode == true) {
        if (response.statusCode != 200) {
          return ReturnResult(
            error: ReturnResultError("$kStatusError ${response.statusCode}"),
          );
        }
      }
      if (noResponseBody == true) {
        return ReturnResult(data: Tuple2(response.statusCode, ""));
      }
      var stringData = await response.transform(utf8.decoder).join();
      return ReturnResult(data: Tuple2(response.statusCode, stringData));
    } catch (err, _) {
      Log.i('http GetRequest $url exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ReturnResult<Tuple2<int, String>>> httpPostRequest(
    String url,
    int? proxyPort,
    Map<String, String>? headers,
    String body,
    Duration? timeout,
    String? userAgent,
    List<Cookie>? cookies,
    List<Cookie>? responseCookies, {
    bool checkStatuscode = true,
  }) async {
    timeout ??= const Duration(seconds: 30);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    var uri = Uri.parse(url);
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.postUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, "*/*");
      if (headers != null) {
        headers.forEach((key, value) {
          request.headers.set(key, value);
        });
      }
      if (cookies != null) {
        request.cookies.addAll(cookies);
      }

      if (body.isNotEmpty) {
        var bytes = request.encoding.encode(body);
        request.headers.set(
          HttpHeaders.contentLengthHeader,
          bytes.length.toString(),
        );

        request.add(bytes);
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }
      if (checkStatuscode == true) {
        if (response.statusCode != 200) {
          String stringData = "";
          try {
            stringData = await response.transform(utf8.decoder).join();
          } catch (err) {}
          return ReturnResult(
            error: ReturnResultError("$kStatusError ${response.statusCode}"),
            data: stringData.isNotEmpty
                ? Tuple2(response.statusCode, stringData)
                : null,
          );
        }
      }
      var stringData = await response.transform(utf8.decoder).join();
      if (responseCookies != null) {
        for (var cookie in response.cookies) {
          responseCookies.add(Cookie(cookie.name, cookie.value));
        }
      }

      return ReturnResult(data: Tuple2(response.statusCode, stringData));
    } catch (err) {
      Log.i('http PostRequest $url exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ReturnResult<String>> httpPutRequest(
    String url,
    int? proxyPort,
    Map<String, String>? headers,
    String body,
    Duration? timeout,
    String? userAgent,
    List<Cookie>? cookies,
    List<Cookie>? responseCookies,
  ) async {
    timeout ??= const Duration(seconds: 20);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    var uri = Uri.parse(url);
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.putUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, "*/*");
      if (headers != null) {
        headers.forEach((key, value) {
          request.headers.set(key, value);
        });
      }
      if (cookies != null) {
        request.cookies.addAll(cookies);
      }

      if (body.isNotEmpty) {
        var bytes = request.encoding.encode(body);
        request.headers.set(
          HttpHeaders.contentLengthHeader,
          bytes.length.toString(),
        );

        request.add(bytes);
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        return ReturnResult(
          error: ReturnResultError("$kStatusError ${response.statusCode}"),
        );
      }
      var stringData = await response.transform(utf8.decoder).join();
      if (responseCookies != null) {
        for (var cookie in response.cookies) {
          responseCookies.add(Cookie(cookie.name, cookie.value));
        }
      }

      return ReturnResult(data: stringData);
    } catch (err) {
      Log.i('http PutRequest $url exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ReturnResult<String>> httpPatchRequest(
    String url,
    int? proxyPort,
    Map<String, String>? headers,
    String body,
    Duration? timeout,
    String? userAgent,
    List<Cookie>? cookies,
  ) async {
    timeout ??= const Duration(seconds: 20);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    var uri = Uri.parse(url);
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.patchUrl(uri).timeout(timeout);
      if (headers != null) {
        headers.forEach((key, value) {
          request.headers.set(key, value);
        });
      } else {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          "application/json; charset=UTF-8",
        );
        request.headers.set(HttpHeaders.acceptHeader, "*/*");
      }
      if (cookies != null) {
        request.cookies.addAll(cookies);
      }

      if (body.isNotEmpty) {
        var bytes = request.encoding.encode(body);
        request.headers.set(
          HttpHeaders.contentLengthHeader,
          bytes.length.toString(),
        );

        request.add(bytes);
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        return ReturnResult(
          error: ReturnResultError("$kStatusError ${response.statusCode}"),
        );
      }
      var stringData = await response.transform(utf8.decoder).join();
      return ReturnResult(data: stringData);
    } catch (err) {
      Log.i('http PatchRequest $url exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ReturnResult<String>> httpDeleteRequest(
    String url,
    int? proxyPort,
    Map<String, String>? headers,
    String body,
    Duration? timeout,
    String? userAgent,
    List<Cookie>? cookies,
  ) async {
    timeout ??= const Duration(seconds: 20);
    var client = HttpClient();
    client.badCertificateCallback = _certificateCheck;
    client.userAgent = userAgent == null || userAgent.isEmpty
        ? await getUserAgent()
        : userAgent;
    client.connectionTimeout = timeout;
    if ((proxyPort != null) && (proxyPort != 0)) {
      setProxy(client, proxyPort);
    }
    var uri = Uri.parse(url);
    try {
      uri = uri.punyEncoded;
    } catch (err) {}
    try {
      HttpClientRequest request = await client.deleteUrl(uri).timeout(timeout);
      if (headers != null) {
        headers.forEach((key, value) {
          request.headers.set(key, value);
        });
      } else {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          "application/json; charset=UTF-8",
        );
        request.headers.set(HttpHeaders.acceptHeader, "*/*");
      }
      if (cookies != null) {
        request.cookies.addAll(cookies);
      }
      if (body.isNotEmpty) {
        var bytes = request.encoding.encode(body);
        request.headers.set(
          HttpHeaders.contentLengthHeader,
          bytes.length.toString(),
        );

        request.add(bytes);
      }
      HttpClientResponse? response = await Future.any([
        waitResponseDone(request, null),
        waitResponseTimeout(request, timeout),
      ]);

      if (response == null) {
        return ReturnResult(
          error: ReturnResultError(
            "http response timeout after ${timeout.inSeconds} seconds",
          ),
        );
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        return ReturnResult(
          error: ReturnResultError("$kStatusError ${response.statusCode}"),
        );
      }
      var stringData = await response.transform(utf8.decoder).join();
      return ReturnResult(data: stringData);
    } catch (err) {
      Log.i('http DeletetRequest $url exception: ${err.toString()}');
      return ReturnResult(
        error: ReturnResultError("http exception: ${err.toString()}"),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<ReturnResult<String>> httpGetTitle(
    String url,
    String? userAgent,
  ) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      return ReturnResult(data: "");
    }
    Uri site = Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo,
      host: uri.host,
      port: uri.port,
    );
    final result = await HttpUtils.httpGetRequest(
      site.toString(),
      null,
      null,
      const Duration(seconds: 5),
      userAgent,
      null,
    );

    if (result.error != null) {
      return ReturnResult(error: result.error);
    }
    String body = result.data!.item2;
    int start = body.indexOf("<title>");
    int end = body.indexOf("</title>");
    String siteName = "";
    if (start < end) {
      siteName = body.substring(start + "<title>".length, end).trim();
    }
    return ReturnResult(data: siteName);
  }

  static Future<HttpClientRequest?> waitRequestDone(
    Future<HttpClientRequest?> Function() fun,
  ) async {
    return await fun();
  }

  static Future<HttpClientRequest?> waitRequestTimeout(
    Duration duration,
  ) async {
    await Future.delayed(duration);
    return null;
  }

  static Future<HttpClientResponse?> waitResponseDone(
    HttpClientRequest request,
    String? path,
  ) async {
    HttpClientResponse response = await request.close();
    if (response.statusCode == 200) {
      if (path != null && path.isNotEmpty) {
        await response.pipe(File(path).openWrite());
      }
    }
    return response;
  }

  static Future<HttpClientResponse?> waitResponseTimeout(
    HttpClientRequest request,
    Duration duration,
  ) async {
    await Future.delayed(duration);
    //request.abort();
    return null;
  }

  static bool _certificateCheck(X509Certificate cert, String host, int port) {
    return SettingManager.getConfig().ignoreBadCertificate;
  }

  static void setProxy(HttpClient client, int proxyPort) {
    client.findProxy = (Uri uri) => "PROXY 127.0.0.1:$proxyPort";
  }
}
