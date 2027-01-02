import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:clashmi/app/runtime/return_result.dart';
import 'package:clashmi/app/utils/crypto_utils.dart';
import 'package:clashmi/app/utils/download_resume.dart';
import 'package:clashmi/app/utils/download_utils.dart';
import 'package:clashmi/app/utils/file_utils.dart';
import 'package:clashmi/app/utils/http_utils.dart';
import 'package:clashmi/app/utils/log.dart';
import 'package:clashmi/app/utils/path_utils.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

typedef UpdateTarget = ({
  String version,
  String url,
  String sha256,
  String extension,
});

extension InstallerName on UpdateTarget {
  String get fileName {
    final suffix = sha256.isEmpty
        ? '-${crypto.sha256.convert(utf8.encode(url)).toString().substring(0, 16)}'
        : '';
    return '$version$suffix$extension';
  }
}

enum UpdatePhase { idle, downloading, verifying, ready, failed }

class UpdateStatus {
  const UpdateStatus(
    this.target,
    this.phase, {
    this.received = 0,
    this.total,
    this.notFound = false,
  });
  final UpdateTarget? target;
  final UpdatePhase phase;
  final int received;
  final int? total;
  final bool notFound;
}

typedef _Stamp = ({String path, int size, DateTime modified});

Future<String?> _hashInstaller(String file) =>
    Isolate.run(() => CryptoUtils.getFileSha256(file));

class UpdateDownload extends ValueNotifier<UpdateStatus> {
  UpdateDownload({
    this.cacheDir = PathUtils.cacheDir,
    this.fetch = DownloadUtils.download,
    this.hash = _hashInstaller,
    this.now = DateTime.now,
    this.prepare,
    this.onNotFound,
  }) : super(const UpdateStatus(null, UpdatePhase.idle));

  final Future<String> Function() cacheDir;
  final Future<ReturnResult<HttpHeaders>> Function(
    Uri,
    String, {
    DownloadTransfer? transfer,
  })
  fetch;
  final Future<String?> Function(String) hash;
  final DateTime Function() now;
  final Future<void> Function(String)? prepare;
  final VoidCallback? onNotFound;
  DownloadTransfer? _active;
  Future<void> _tail = Future.value();
  DateTime? _failedAt;
  _Stamp? _verified;
  bool _allowDownload = false;

  void clear() {
    _active?.cancel();
    _active = null;
    _verified = null;
    _failedAt = null;
    value = const UpdateStatus(null, UpdatePhase.idle);
  }

  Future<void> ensure(
    UpdateTarget target, {
    required bool allowDownload,
    bool manual = false,
  }) {
    if (target != value.target) {
      _active?.cancel();
      _verified = null;
      _failedAt = null;
    } else {
      if (_active != null) {
        _allowDownload |= allowDownload;
        return _tail;
      }
      if (!manual &&
          _failedAt != null &&
          (value.notFound ||
              now().difference(_failedAt!) < const Duration(minutes: 10))) {
        return _tail;
      }
    }

    _allowDownload = allowDownload;
    DateTime? last;
    late final DownloadTransfer transfer;
    transfer = DownloadTransfer((received, total) {
      if (transfer.cancelled || _active != transfer) return;
      final time = now();
      if (received != 0 &&
          received != total &&
          last != null &&
          time.difference(last!) < const Duration(milliseconds: 120)) {
        return;
      }
      last = received == 0 ? null : time;
      value = UpdateStatus(
        target,
        UpdatePhase.downloading,
        received: received,
        total: total,
      );
    }, resumeSha256: target.sha256);
    _active = transfer;
    _tail = _tail.then((_) => _run(target, transfer));
    if (value.target != target || value.phase != UpdatePhase.ready) {
      value = UpdateStatus(target, UpdatePhase.verifying);
    }
    return _tail;
  }

  Future<void> _run(UpdateTarget target, DownloadTransfer transfer) async {
    if (transfer.cancelled) return;
    String? staging;
    bool notFound = false;
    DownloadResume? partial;
    try {
      final dir = await cacheDir();
      if (transfer.cancelled) return;
      final file = File(path.join(dir, target.fileName));
      staging = '${file.path}.part';
      if (await file.exists()) {
        final verified = await _validate(file, target);
        if (verified != null) {
          if (!transfer.cancelled) {
            await _ready(file, target, transfer, verified);
          }
          return;
        }
        if (transfer.cancelled) return;
        await file.delete();
      }
      if (transfer.cancelled) return;
      final uri = Uri.parse(target.url);
      final saved = DownloadResume('$staging.tmp', uri, target.sha256);
      if (!_allowDownload) {
        await saved.restore();
        if (transfer.cancelled) return;
        value = UpdateStatus(
          target,
          UpdatePhase.idle,
          received: saved.offset,
          total: saved.total,
        );
        return;
      }

      await _cleanCache(dir, target);
      if (transfer.cancelled) return;
      if (!uri.isScheme('https') && !uri.isScheme('http')) {
        throw const FormatException('Invalid installer URL');
      }
      transfer.onProgress(0, null);
      final result = await fetch(uri, staging, transfer: transfer);
      if (transfer.cancelled) return;
      if (result.error != null) {
        notFound = result.error!.message == '${HttpUtils.kStatusError} 404';
        await saved.restore();
        partial = saved;
        throw HttpException(result.error!.message);
      }
      value = UpdateStatus(target, UpdatePhase.verifying);
      final pending = File(staging);
      final verified = await _validate(pending, target);
      if (verified == null) {
        throw const FormatException('Invalid installer');
      }
      if (transfer.cancelled) return;
      await pending.rename(file.path);
      if (!transfer.cancelled) {
        await _ready(file, target, transfer, verified);
      }
    } catch (error) {
      if (transfer.cancelled) return;
      Log.w('Update ${target.version} failed: $error');
      _failedAt = now();
      value = UpdateStatus(
        target,
        UpdatePhase.failed,
        notFound: notFound,
        received: partial?.offset ?? 0,
        total: partial?.total,
      );
      if (notFound) onNotFound?.call();
    } finally {
      if (_active == transfer) _active = null;
      if (staging != null) {
        await FileUtils.deletePath(staging);
      }
    }
  }

  Future<void> _cleanCache(String dir, UpdateTarget target) async {
    final pattern = RegExp(
      r'^\d+(?:\.\d+)*(?:-[0-9a-f]{16})?' +
          RegExp.escape(target.extension) +
          r'(?:\.part)?(?:\.tmp(?:\.json)?)?$',
    );
    await for (final entry in Directory(dir).list(followLinks: false)) {
      final name = path.basename(entry.path);
      if (name == '${target.fileName}.part.tmp' ||
          name == '${target.fileName}.part.tmp.json') {
        continue;
      }
      if (entry is File && name != target.fileName && pattern.hasMatch(name)) {
        await FileUtils.deletePath(entry.path);
      }
    }
  }

  Future<_Stamp> _stamp(File file) async {
    final stat = await file.stat();
    return (path: file.path, size: stat.size, modified: stat.modified);
  }

  Future<_Stamp?> _validate(File file, UpdateTarget target) async {
    final stamp = await _stamp(file);
    if (stamp.size <= 0) return null;
    if (_verified != stamp &&
        target.sha256.isNotEmpty &&
        await hash(file.path) != target.sha256) {
      return null;
    }
    return stamp;
  }

  Future<void> _ready(
    File file,
    UpdateTarget target,
    DownloadTransfer transfer,
    _Stamp verified,
  ) async {
    if (_verified != verified) await prepare?.call(file.path);
    final stamp = await _stamp(file);
    if (transfer.cancelled) return;
    if (stamp.size != verified.size || stamp.modified != verified.modified) {
      throw const FormatException('Installer changed during verification');
    }
    _verified = stamp;
    _failedAt = null;
    value = UpdateStatus(target, UpdatePhase.ready);
  }

  Future<String?> installer(UpdateTarget target) async {
    final stamp = _verified;
    if (stamp == null ||
        value.target != target ||
        value.phase != UpdatePhase.ready) {
      return null;
    }
    final current = await _stamp(File(stamp.path));
    if (value.target != target ||
        value.phase != UpdatePhase.ready ||
        _verified != stamp) {
      return null;
    }
    if (current == stamp) return stamp.path;
    invalidate(target);
    return null;
  }

  void invalidate(UpdateTarget target) {
    if (value.target != target) return;
    _verified = null;
    value = UpdateStatus(target, UpdatePhase.failed);
  }
}
