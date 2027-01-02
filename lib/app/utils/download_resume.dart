import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class DownloadResume {
  DownloadResume(String path, Uri uri, String digest)
    : file = File(path),
      metadata = File('$path.json'),
      _identity = sha256
          .convert(utf8.encode(jsonEncode([uri.toString(), digest])))
          .toString(),
      _hasDigest = digest.isNotEmpty;

  final File file;
  final File metadata;
  final String _identity;
  final bool _hasDigest;
  int offset = 0;
  int? total;
  String? _etag;

  static final _strongTag = RegExp(r'^"[\x21\x23-\x7e\x80-\xff]*"$');
  static final _range = RegExp(
    r'^bytes (\d+)-(\d+)/(\d+)$',
    caseSensitive: false,
  );

  Future<void> restore() async {
    if (await metadata.exists() && await file.exists()) {
      try {
        final saved = jsonDecode(await metadata.readAsString());
        if (saved is Map && saved['id'] == _identity) {
          final length = await file.length();
          final size = saved['total'];
          final tag = saved['etag'];
          if (length > 0 &&
              (size == null || size is int && size > length) &&
              (tag == null
                  ? _hasDigest
                  : tag is String && _strongTag.hasMatch(tag))) {
            offset = length;
            total = size;
            _etag = tag;
            return;
          }
        }
      } on FormatException {
        // An interrupted metadata write cannot identify a safe prefix.
      }
    }
    await discard();
  }

  Future<void> discard() async {
    offset = 0;
    total = null;
    _etag = null;
    if (await metadata.exists()) await metadata.delete();
    if (await file.exists()) await file.delete();
  }

  void setHeaders(HttpHeaders headers) {
    headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (offset == 0) return;
    headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
    if (_etag != null) headers.set(HttpHeaders.ifRangeHeader, _etag!);
  }

  bool _identityEncoding(HttpClientResponse response) {
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    return encoding == null || encoding.toLowerCase() == 'identity';
  }

  bool acceptsRange(HttpClientResponse response) {
    if (offset == 0 || !_identityEncoding(response)) return false;
    final match = _range.firstMatch(
      response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
    );
    if (match == null || int.tryParse(match[1]!) != offset) return false;
    final end = int.tryParse(match[2]!);
    final size = int.tryParse(match[3]!);
    final tag = response.headers.value(HttpHeaders.etagHeader);
    if (size == null ||
        size <= offset ||
        end != size - 1 ||
        (total != null && total != size) ||
        (response.contentLength >= 0 &&
            response.contentLength != size - offset) ||
        (_etag != null && tag != _etag && (tag != null || !_hasDigest))) {
      return false;
    }
    total = size;
    return true;
  }

  Future<void> startFull(HttpClientResponse response, int? length) async {
    // Invalidate the old prefix before binding this path to a new representation.
    await discard();
    if (!_identityEncoding(response)) return;
    final tag = response.headers.value(HttpHeaders.etagHeader);
    if (tag != null && _strongTag.hasMatch(tag)) _etag = tag;
    if (!_hasDigest && _etag == null) return;
    total = length;
    await metadata.writeAsString(
      jsonEncode({'id': _identity, 'etag': _etag, 'total': total}),
      flush: true,
    );
  }
}
