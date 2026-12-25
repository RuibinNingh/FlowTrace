import 'dart:js_interop';

@JS('FlowTraceShell')
external JSObject? get _flowTraceShell;

extension type _Shell._(JSObject _) implements JSObject {
  external JSFunction registerUpdateBarrier(_Barrier barrier);
  external JSString? get clientVersion;
  external JSPromise<JSString> checkFromSettings();
  external void checkAfterSync();
}

Future<String?> shellVersion() async {
  final shell = _flowTraceShell;
  return shell == null ? null : _Shell._(shell).clientVersion?.toDart;
}

Future<String?> checkShellUpdate() async {
  final shell = _flowTraceShell;
  if (shell == null) return '请联网后重新打开流迹。';
  final result = await _Shell._(shell).checkFromSettings().toDart;
  return switch (result.toDart) {
    'ready' => null,
    'downloading' => '正在下载新版，准备好后会提醒你。',
    'current' => '已是最新版本',
    _ => '暂时无法检查更新，请联网后再试。',
  };
}

/// The shell limits how often this reaches the network.
void checkShellAfterSync() {
  final shell = _flowTraceShell;
  if (shell != null) _Shell._(shell).checkAfterSync();
}

extension type _Barrier._(JSObject _) implements JSObject {
  external factory _Barrier({JSFunction prepare, JSFunction resume});
}

void Function() registerShellUpdateBarrier({
  required Future<bool> Function() prepare,
  required void Function() resume,
}) {
  final shell = _flowTraceShell;
  if (shell == null) return () {};
  final barrier = _Barrier(
    prepare: (() => prepare().then((value) => value.toJS).toJS).toJS,
    resume: resume.toJS,
  );
  final unregister = _Shell._(shell).registerUpdateBarrier(barrier);
  return () {
    unregister.callAsFunction();
  };
}
