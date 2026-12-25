import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../core/config/build_profile.dart';
import '../windows/windows_runtime.dart';
import 'update_download.dart';
import 'update_release.dart';

ClientUpdates? createClientUpdates() {
  if (!kReleaseMode || localTestBuild) return null;
  if (Platform.isWindows) return NativeUpdates(UpdateTarget.windows);
  if (Platform.isAndroid) return NativeUpdates(UpdateTarget.android);
  return null;
}

final class NativeUpdates implements ClientUpdates {
  NativeUpdates(this.target);
  final UpdateTarget target;
  static const _android = MethodChannel('com.flowtrace/updates');
  late final _runtime = _readRuntime();
  UpdateDownload? _transfer;
  File? _ready;
  bool _handedOff = false;

  Future<Map<String, Object?>> _readRuntime() async {
    final value = target == UpdateTarget.windows
        ? await WindowsRuntime.channel.invokeMapMethod<String, Object?>(
            'dataDirectory',
          )
        : await _android.invokeMapMethod<String, Object?>('runtime');
    if (value == null ||
        value['version'] is! String ||
        (target == UpdateTarget.windows && value['leaseHeld'] != true)) {
      throw const UpdateFailure('没能读取当前版本，请重新打开流迹。');
    }
    return value;
  }

  @override
  Future<ClientVersion> current() async =>
      ClientVersion.parse((await _runtime)['version']! as String);

  Future<T> _run<T>(Future<T> Function(UpdateDownload transfer) action) async {
    if (_transfer != null) throw const UpdateFailure('正在检查更新，请稍候。');
    final transfer = _transfer = UpdateDownload(http.Client());
    try {
      return await action(transfer);
    } on FormatException {
      throw const UpdateFailure('更新文件未通过验证，已保留当前版本。请稍后重试。');
    } on FileSystemException {
      throw const UpdateFailure('无法保存更新，请检查剩余空间和应用目录的写入权限。');
    } finally {
      transfer.close();
      _transfer = null;
    }
  }

  @override
  Future<UpdateRelease?> check() => _run((transfer) async {
    final installed = await current();
    final key = await rootBundle.loadString('assets/updates/ed25519.pub');
    final value = await transfer
        .latest(target, base64Decode(key.trim()))
        .timeout(const Duration(seconds: 20));
    return value.version.newerThan(installed) ? value : null;
  });

  @override
  Future<void> download(
    UpdateRelease release,
    void Function(int) progress,
  ) => _run((transfer) async {
    if (release.target != target ||
        !release.version.newerThan(await current())) {
      throw const FormatException('target');
    }
    final android = target == UpdateTarget.android;
    final dir = android
        ? await Directory(
            (await _runtime)['cache']! as String,
          ).create(recursive: true)
        : await File(
            Platform.resolvedExecutable,
          ).parent.parent.createTemp('FlowTrace-update-');
    final file = File(
      p.join(dir.path, android ? 'package.apk' : 'package.zip'),
    );
    try {
      // Some folders, including desktops, pass on a low integrity label. The
      // helper and the new version would then run without the rights they need.
      if (!android &&
          await WindowsRuntime.channel.invokeMethod<bool>(
                'prepareUpdateDirectory',
                dir.path,
              ) !=
              true) {
        throw const UpdateFailure(
          '流迹所在的文件夹被 Windows 限制了权限，无法自动更新。'
          '请下载流迹安装程序，双击安装新版，账本不受影响。',
        );
      }
      if (android && await file.exists()) {
        // Android may restart the app after the user changes install access.
        // Reuse private cache bytes only after verifying them again.
        if (await file.length() == release.bytes &&
            (await sha256.bind(file.openRead()).single).toString() ==
                release.sha256) {
          progress(release.bytes);
          _ready = file;
          return;
        }
        await file.delete();
      }
      await transfer.fetch(release, file, progress);
      _ready = file;
    } finally {
      if (!android && _ready != file) await _discardWindows(file);
    }
  });

  @override
  Future<void> install(UpdateRelease release) async {
    final file = _ready;
    if (file == null ||
        release.target != target ||
        !release.version.newerThan(await current())) {
      throw const UpdateFailure('请重新下载更新。');
    }
    if (target == UpdateTarget.windows) {
      try {
        await _replaceWindows(file, release);
      } on FileSystemException {
        throw const UpdateFailure('请把流迹完整解压到可写入的独立文件夹后重试。');
      }
      return;
    }
    try {
      await _android.invokeMethod<void>('install', {
        'name': release.version.name,
        'build': release.version.build,
        'sha256': release.sha256,
      });
    } on PlatformException catch (error) {
      throw UpdateFailure(switch (error.code) {
        'permission' => '请在系统设置中允许流迹安装更新，然后重试。',
        'cancelled' => '安装已取消，仍可继续使用当前版本。',
        'invalid' => '安装包与当前应用不匹配，已保留当前版本。',
        _ => '没能开始安装，请检查系统设置后重试。',
      });
    }
  }

  Future<void> _replaceWindows(File file, UpdateRelease release) async {
    final install = File(Platform.resolvedExecutable).parent;
    final work = file.parent;
    const helperName = 'FlowTrace.Update.exe';
    final helper = File(p.join(install.path, helperName));
    final runtime = await _runtime;
    if (!await helper.exists() ||
        !await File(p.join(install.path, 'release-manifest.json')).exists()) {
      throw const UpdateFailure('请先从官网完整解压 Windows 安装包，再试一次。');
    }
    final copy = await helper.copy(p.join(work.path, helperName));
    final ready = File(p.join(work.path, 'ready'));
    final failed = File(p.join(work.path, 'failed'));
    await Process.start(
      copy.path,
      [
        '$pid',
        release.version.toString(),
        release.sha256,
        if (runtime['isolated'] == true) runtime['path']! as String,
      ],
      workingDirectory: work.path,
      mode: ProcessStartMode.detached,
    );
    final watch = Stopwatch()..start();
    while (!await ready.exists()) {
      if (await failed.exists() ||
          watch.elapsed > const Duration(seconds: 45)) {
        throw const UpdateFailure(
          '没能准备好更新，当前版本仍可使用。'
          '如果重试无效，请下载流迹安装程序，双击安装新版。',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // The helper will never replace anything unless both the ready handshake
    // and a clean handoff from this exact parent process have completed.
    await File(p.join(work.path, 'commit')).create(exclusive: true);
    _handedOff = true;
    exit(0);
  }

  Future<void> _discardWindows(File file) async {
    try {
      if (await file.exists()) await file.delete();
      // Only remove our own empty staging folder. Failed installations retain
      // their evidence / recovery copy, never recursively delete an install.
      await file.parent.delete();
    } on FileSystemException {
      // A helper may still hold this directory or the previous version.
    }
  }

  @override
  void cancel() {
    _transfer?.close();
    final file = _ready;
    _ready = null;
    if (!_handedOff && file != null && target == UpdateTarget.windows) {
      unawaited(_discardWindows(file));
    }
  }
}
