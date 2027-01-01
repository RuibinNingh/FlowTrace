import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import 'app/app_controller.dart';
import 'app/flowtrace_app.dart';
import 'data/local/app_database.dart';
import 'data/local/local_repository.dart';
import 'core/network/api_client.dart';
import 'core/network/platform_client.dart';
import 'core/security/platform_vault.dart';
import 'features/identity/identity_controller.dart';
import 'core/config/bundled_licenses.dart';
import 'platform/updates/client_updates.dart';
import 'platform/web/web_binding.dart';

/// How this device is called in the list of signed-in devices.
final _deviceName = kIsWeb
    ? '浏览器'
    : switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'Windows 电脑',
        TargetPlatform.android => 'Android 手机',
        _ => 'FlowTrace',
      };

void main() {
  if (!kIsWeb) {
    WidgetsFlutterBinding.ensureInitialized();
    final controller = _start();
    PlatformDispatcher.instance.onError = (error, stack) {
      controller.reportCrash(error, stack, rendering: false);
      return false; // Printed as before.
    };
    return;
  }
  // The Web engine keeps PlatformDispatcher.onError but never calls it.
  AppController? controller;
  runZonedGuarded(
    () {
      FlowTraceWebBinding();
      controller = _start();
    },
    (error, stack) {
      controller?.reportCrash(error, stack, rendering: false);
      Zone.root.handleUncaughtError(error, stack); // Printed as before.
    },
  );
}

AppController _start() {
  registerBundledLicenses();
  final database = AppDatabase();
  final controller = AppController(
    database,
    identity: IdentityController(
      repository: LocalRepository(database),
      api: ApiClient(createPlatformClient()),
      vault: createSessionVault(),
      deviceName: _deviceName,
    ),
  );
  final shown = FlutterError.onError;
  FlutterError.onError = (details) {
    shown?.call(details);
    if (!details.silent) {
      controller.reportCrash(details.exception, details.stack, rendering: true);
    }
  };
  runApp(FlowTraceApp(controller: controller, updates: createClientUpdates()));
  controller.initialize();
  controller.autoSync.start();
  return controller;
}
