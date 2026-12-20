import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../core/config/server_address.dart';

enum UpdateTarget {
  windows('windows-x64.zip'),
  android('android.apk');

  const UpdateTarget(this.fileSuffix);
  final String fileSuffix;
}

final class ClientVersion {
  ClientVersion._(this.name, this.build);

  factory ClientVersion.parse(String value) {
    final match = RegExp(
      r'^((?:0|[1-9]\d{0,4})\.(?:0|[1-9]\d{0,4})\.(?:0|[1-9]\d{0,4}))\+([1-9]\d{0,8})$',
    ).firstMatch(value);
    if (match == null) throw const FormatException('version');
    return ClientVersion._(match[1]!, int.parse(match[2]!));
  }

  final String name;
  final int build;
  String get slug => '$name-$build';
  @override
  String toString() => '$name+$build';

  bool newerThan(ClientVersion installed) {
    if (build <= installed.build) return false;
    final next = name.split('.').map(int.parse).toList();
    final old = installed.name.split('.').map(int.parse).toList();
    for (var i = 0; i < next.length; i++) {
      if (next[i] != old[i]) return next[i] > old[i];
    }
    return true;
  }
}

/// Only the publisher may choose executable bytes. Neither a ledger server nor
/// the manifest supplies a URL, filename, launch argument or executable path.
final class UpdateRelease {
  const UpdateRelease._(
    this.version,
    this.target,
    this.notes,
    this.bytes,
    this.sha256,
  );
  static final _origin = Uri.parse(ServerAddress.officialUrl);
  static final latest = _origin.resolve('/downloads/latest.json');
  static const maxManifestBytes = 16 * 1024;
  final ClientVersion version;
  final UpdateTarget target;
  final String notes;
  final int bytes;
  final String sha256;
  Uri get url => _origin.resolve(
    '/downloads/${version.slug}/FlowTrace-${version.slug}-${target.fileSuffix}',
  );

  static Future<UpdateRelease> verify(
    List<int> envelope, {
    required List<int> publicKey,
    required UpdateTarget target,
  }) async {
    if (envelope.length > maxManifestBytes || publicKey.length != 32) {
      throw const FormatException('manifest');
    }
    final outer = jsonDecode(utf8.decode(envelope));
    if (outer is! Map<String, dynamic> ||
        outer['payload'] is! String ||
        outer['signature'] is! String) {
      throw const FormatException('envelope');
    }
    final payload = outer['payload'] as String;
    final signature = base64Decode(outer['signature'] as String);
    if (signature.length != 64 ||
        !await Ed25519().verify(
          utf8.encode(payload),
          signature: Signature(
            signature,
            publicKey: SimplePublicKey(publicKey, type: KeyPairType.ed25519),
          ),
        )) {
      throw const FormatException('signature');
    }
    final data = jsonDecode(payload);
    if (data is! Map<String, dynamic> ||
        data['schema'] != 1 ||
        data['product'] != 'FlowTrace' ||
        data['version'] is! String ||
        data['notes'] is! String) {
      throw const FormatException('release');
    }
    final version = ClientVersion.parse(data['version'] as String);
    final notes = (data['notes'] as String).trim();
    final file = data[target.name];
    if (notes.length > 600 ||
        notes.isEmpty ||
        file is! Map<String, dynamic> ||
        file['bytes'] is! int ||
        file['sha256'] is! String) {
      throw const FormatException('package');
    }
    final size = file['bytes'] as int;
    final hash = file['sha256'] as String;
    if (size < 1 ||
        size > 512 * 1024 * 1024 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException('package metadata');
    }
    return UpdateRelease._(version, target, notes, size, hash);
  }
}

abstract interface class ClientUpdates {
  Future<ClientVersion> current();
  Future<UpdateRelease?> check();
  Future<void> download(
    UpdateRelease release,
    void Function(int bytes) progress,
  );

  /// Called only once the app has flushed its drafts and drained its writers.
  Future<void> install(UpdateRelease release);
  void cancel();
}

class UpdateFailure implements Exception {
  const UpdateFailure(this.message);
  final String message;
}
