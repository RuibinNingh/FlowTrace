import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'update_release.dart';

/// A short-lived anonymous connection, independent of the API client and its
/// login state. A dismissed download closes its own connection immediately.
final class UpdateDownload {
  UpdateDownload(this.client);
  final http.Client client;
  bool _closed = false;

  void close() {
    _closed = true;
    client.close();
  }

  Future<http.StreamedResponse> _get(Uri url) async {
    final request = http.Request('GET', url)
      ..followRedirects = false
      ..headers['Cache-Control'] = 'no-cache'
      ..headers['Accept-Encoding'] = 'identity';
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200 ||
        _closed ||
        (response.headers['content-encoding'] ?? 'identity') != 'identity') {
      await response.stream.listen(null).cancel();
      throw const HttpException('Update unavailable');
    }
    return response;
  }

  Future<UpdateRelease> latest(UpdateTarget target, List<int> publicKey) async {
    final response = await _get(UpdateRelease.latest);
    final data = <int>[];
    await for (final chunk in response.stream.timeout(
      const Duration(seconds: 10),
    )) {
      if (_closed ||
          data.length + chunk.length > UpdateRelease.maxManifestBytes) {
        throw const FormatException('manifest size');
      }
      data.addAll(chunk);
    }
    return UpdateRelease.verify(data, publicKey: publicKey, target: target);
  }

  Future<void> fetch(
    UpdateRelease release,
    File output,
    void Function(int) progress,
  ) async {
    if (await output.exists()) throw const FileSystemException('File exists');
    final response = await _get(release.url);
    if (response.contentLength != null &&
        response.contentLength != release.bytes) {
      throw const FormatException('package length');
    }
    final partial = File('${output.path}.part');
    late final Digest hash;
    var count = 0;
    try {
      final file = await partial.open(mode: FileMode.writeOnly);
      try {
        final stream = response.stream.timeout(const Duration(seconds: 30));
        hash = await sha256
            .bind(
              stream.asyncMap((chunk) async {
                count += chunk.length;
                if (_closed || count > release.bytes) {
                  throw const FormatException('package size');
                }
                await file.writeFrom(chunk);
                progress(count);
                return chunk;
              }),
            )
            .single;
        await file.flush();
      } finally {
        await file.close();
      }
      if (_closed ||
          count != release.bytes ||
          hash.toString() != release.sha256) {
        throw const FormatException('package integrity');
      }
      await partial.rename(output.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }
}
