import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flowtrace/platform/updates/update_release.dart';

const package = [7, 0, 1, 3, 5];

Future<({List<int> bytes, List<int> key})> example({
  Map<String, Object?> overrides = const {},
}) async {
  final algorithm = Ed25519();
  final pair = await algorithm.newKeyPair();
  final file = {
    'bytes': package.length,
    'sha256': sha256.convert(package).toString(),
  };
  final payload = jsonEncode({
    'product': 'FlowTrace',
    'schema': 1,
    'version': '0.1.4+5',
    'notes': '可以在设置里检查更新。',
    'android': file,
    'windows': file,
    ...overrides,
  });
  final sig = await algorithm.sign(utf8.encode(payload), keyPair: pair);
  return (
    bytes: utf8.encode(
      jsonEncode({'payload': payload, 'signature': base64Encode(sig.bytes)}),
    ),
    key: (await pair.extractPublicKey()).bytes,
  );
}

Future<UpdateRelease> offer([
  UpdateTarget target = UpdateTarget.windows,
]) async {
  final fixture = await example();
  return UpdateRelease.verify(
    fixture.bytes,
    publicKey: fixture.key,
    target: target,
  );
}
