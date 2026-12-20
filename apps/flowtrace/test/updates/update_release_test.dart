import 'dart:convert';
import 'dart:io';

import 'package:flowtrace/platform/updates/update_download.dart';
import 'package:flowtrace/platform/updates/update_release.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

import 'fixture.dart';

void main() {
  test('compare integer builds without downgrading the product version', () {
    final installed = ClientVersion.parse('0.10.2+9');
    for (final name in ['0.10.2+10', '0.11.1+10', '1.0.0+12']) {
      expect(ClientVersion.parse(name).newerThan(installed), isTrue);
    }
    for (final name in ['0.10.2+9', '0.10.2+3', '0.9.9+11', '1.0.0+8']) {
      expect(ClientVersion.parse(name).newerThan(installed), isFalse);
    }
    for (final name in ['+9', '0.1.2', '0.1.2+0', '0.1.2+1/..', '0.1.2+09']) {
      expect(() => ClientVersion.parse(name), throwsFormatException);
    }
  });

  test(
    'only anonymous non-redirecting requests to official, derived URLs',
    () async {
      final data = await example(
        overrides: {'url': 'https://elsewhere.invalid/test'},
      );
      for (final target in UpdateTarget.values) {
        final transfer = UpdateDownload(
          MockClient((request) async {
            expect(
              request.url,
              Uri.parse(
                'https://home.ruibin-ningh.top:18473/downloads/latest.json',
              ),
            );
            expect(request.followRedirects, isFalse);
            expect(request.headers['Authorization'], isNull);
            expect(request.headers['Cookie'], isNull);
            return Response.bytes(data.bytes, 200);
          }),
        );
        final release = await transfer.latest(target, data.key);
        expect(
          release.url.toString(),
          'https://home.ruibin-ningh.top:18473/downloads/0.1.4-5/FlowTrace-0.1.4-5-${target.fileSuffix}',
        );
        transfer.close();
      }
    },
  );

  test(
    'reject forged, altered, oversized and malformed signed descriptions',
    () async {
      final original = await example();
      Future<UpdateRelease> verify(List<int> bytes, List<int> key) =>
          UpdateRelease.verify(
            bytes,
            publicKey: key,
            target: UpdateTarget.windows,
          );
      final altered = utf8.encode(
        utf8.decode(original.bytes).replaceFirst('0.1.4', '1.1.4'),
      );
      await expectLater(verify(altered, original.key), throwsFormatException);
      await expectLater(
        verify(original.bytes, (await example()).key),
        throwsFormatException,
      );
      await expectLater(
        verify(List.filled(16385, 1), original.key),
        throwsFormatException,
      );
      for (final overrides in <Map<String, Object?>>[
        {'product': 'other'},
        {'schema': 3},
        {'windows': null},
        {'version': '../../../test'},
        {'notes': ''},
        {
          'windows': {'bytes': 536870913, 'sha256': 'a' * 64},
        },
        {
          'windows': {'bytes': 1, 'sha256': 'abc'},
        },
      ]) {
        final data = await example(overrides: overrides);
        await expectLater(verify(data.bytes, data.key), throwsFormatException);
      }
    },
  );

  test('verified bytes promoted only after full transfer', () async {
    final root = await Directory.systemTemp.createTemp('ft-download-');
    addTearDown(() => root.delete(recursive: true));
    final release = await offer();
    final file = File('${root.path}/update.zip');
    final transfer = UpdateDownload(
      MockClient((request) async {
        expect(request.url, release.url);
        expect(request.followRedirects, isFalse);
        return Response.bytes(package, 200);
      }),
    );
    final progress = <int>[];
    await transfer.fetch(release, file, progress.add);
    expect(await file.readAsBytes(), package);
    expect(progress.last, package.length);
    await expectLater(
      transfer.fetch(release, file, progress.add),
      throwsA(isA<FileSystemException>()),
    );
    expect(root.listSync().length, 1);
    transfer.close();
  });

  test(
    'truncation, corruption, redirect, overflow or cancel leaves no package',
    () async {
      final root = await Directory.systemTemp.createTemp('ft-invalid-');
      addTearDown(() => root.delete(recursive: true));
      final release = await offer();
      final file = File('${root.path}/update.zip');
      for (final failure in ['short', 'hash', 'redirect', 'large', 'cancel']) {
        final data = switch (failure) {
          'short' => [1],
          'hash' => package.reversed.toList(),
          'large' => [...package, 8],
          _ => package,
        };
        final transfer = UpdateDownload(
          MockClient.streaming(
            (request, _) async => StreamedResponse(
              Stream.value(data),
              failure == 'redirect' ? 302 : 200,
            ),
          ),
        );
        await expectLater(
          transfer.fetch(release, file, (_) {
            if (failure == 'cancel') transfer.close();
          }),
          throwsA(anything),
        );
        expect(root.listSync(), isEmpty, reason: failure);
        transfer.close();
      }
    },
  );
}
