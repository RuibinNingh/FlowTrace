void Function() registerShellUpdateBarrier({
  required Future<bool> Function() prepare,
  required void Function() resume,
}) => () {};

Future<String?> shellVersion() async => null;
Future<String?> checkShellUpdate() async => null;
void checkShellAfterSync() {}
