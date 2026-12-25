import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/platform/updates/update_release.dart';
import 'package:flowtrace/platform/updates/updates_native.dart';
import 'package:flowtrace/platform/windows/windows_runtime.dart';

import 'fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test(
    'stops before downloading into a folder Windows restricts',
    () async {
      final release = await offer();
      String? prepared;
      messenger.setMockMethodCallHandler(WindowsRuntime.channel, (call) async {
        if (call.method == 'dataDirectory') {
          return {'version': '0.0.1+1', 'leaseHeld': true};
        }
        expect(call.method, 'prepareUpdateDirectory');
        prepared = call.arguments as String;
        expect(Directory(prepared!).existsSync(), isTrue);
        return false;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(WindowsRuntime.channel, null),
      );
      var received = 0;
      await expectLater(
        NativeUpdates(
          UpdateTarget.windows,
        ).download(release, (count) => received = count),
        throwsA(
          isA<UpdateFailure>().having(
            (e) => e.message,
            'message',
            contains('安装程序'),
          ),
        ),
      );
      expect(received, 0);
      expect(Directory(prepared!).existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );
}
