import 'dart:async';
import 'dart:io';

import 'package:clashmi/app/local_services/vpn_service.dart';
import 'package:clashmi/app/runtime/return_result.dart';
import 'package:clashmi/app/utils/file_utils.dart';
import 'package:clashmi/app/utils/http_utils.dart';
import 'package:clashmi/app/utils/log.dart';

abstract final class DownloadUtils {
  static Future<ReturnResult<HttpHeaders>> download(
    Uri uri,
    String downloadPath, {
    DownloadTransfer? transfer,
  }) async {
    List<int?> ports = await VPNService.getPortsByPrefer(true);
    var result = ReturnResult<HttpHeaders>(
      error: ReturnResultError("No download route"),
    );
    for (var port in ports) {
      if (transfer?.cancelled == true) break;
      if (transfer?.resumeSha256 == null) transfer?.onProgress(0, null);
      result = await downloadWithPort(
        uri,
        downloadPath,
        null,
        false,
        port,
        transfer: transfer,
      );
      if (result.error == null) {
        return result;
      }
      if (result.error!.message == "${HttpUtils.kStatusError} 404") {
        return result;
      }
    }
    return result;
  }

  static Future<ReturnResult<HttpHeaders>> downloadWithPort(
    Uri uri,
    String downloadPath,
    String? useAgent,
    bool xhwid,
    int? port, {
    Duration? timeout,
    DownloadTransfer? transfer,
  }) async {
    String downloadPathTemp = "$downloadPath.tmp";
    final resumable = transfer?.resumeSha256 != null;
    final metadata = '$downloadPathTemp.json';
    if (!resumable && !await FileUtils.deletePath(downloadPathTemp)) {
      return ReturnResult(
        error: ReturnResultError("delete $downloadPathTemp failed"),
      );
    }

    ReturnResult<HttpHeaders> result = await HttpUtils.httpDownload(
      uri,
      downloadPathTemp,
      port,
      useAgent,
      xhwid,
      timeout,
      transfer: transfer,
    );

    if (result.error != null) {
      if (!resumable || !await File(metadata).exists()) {
        await FileUtils.deletePath(downloadPathTemp);
      }
      return result;
    }
    try {
      var file = File(downloadPathTemp);
      if (await file.exists()) {
        await FileUtils.deletePath(downloadPath);
        await file.rename(downloadPath);
        if (resumable) await FileUtils.deletePath(metadata);
      }
    } catch (err) {
      Log.w(
        "DownloadUtils.download exception ${uri.toString()} ${err.toString()} ",
      );
      return ReturnResult(error: ReturnResultError(err.toString()));
    }
    return result;
  }
}
