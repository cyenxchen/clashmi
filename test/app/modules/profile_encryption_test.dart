import 'dart:io';

import 'package:clashmi/app/modules/profile_manager.dart';
import 'package:clashmi/i18n/strings.g.dart';
import 'package:flutter_test/flutter_test.dart';

class _EncryptedHeaders extends Fake implements HttpHeaders {
  @override
  List<String>? operator [](String name) =>
      name == 'subscription-encryption' ? ['true'] : null;
}

void main() {
  const header = '-----BEGIN AGE ENCRYPTED FILE-----';
  const footer = '-----END AGE ENCRYPTED FILE-----';
  final headers = _EncryptedHeaders();
  late File file;

  setUp(() async {
    final dir = await Directory.systemTemp.createTemp('profile-encryption-');
    addTearDown(() => dir.delete(recursive: true));
    file = File('${dir.path}/profile.yaml');
  });

  test('AGE armor skips AES but fails fork format validation', () async {
    const content = '$header\nYWdl\n$footer\n';
    await file.writeAsString(content);
    for (final password in ['', 'unused']) {
      final error = await ProfileManager.decryptProfile(
        headers,
        file.path,
        password,
      );
      expect(error?.message, isNull);
      expect(await file.readAsString(), content);
    }
    final error = await ProfileManager.validFileContentFormat(file.path);
    expect(error?.message, 'AGE encrypted profiles are not supported');
  });

  test('incomplete armor and ordinary content still require AES', () async {
    for (final content in ['$header\nYWdl', 'YWdl\n$footer', 'proxies: []']) {
      await file.writeAsString(content);
      final missing = await ProfileManager.decryptProfile(
        headers,
        file.path,
        '',
      );
      expect(missing?.message, t.meta.profileEncryptedNoPassword);
      final invalid = await ProfileManager.decryptProfile(
        headers,
        file.path,
        'x',
      );
      expect(invalid?.message, t.meta.profileDecryptFailed);
      expect(await file.readAsString(), content);
    }
  });
}
