import 'early_press.dart';

/// Only browsers hold presses back.
void Function() listenEarly(void Function(EarlyPress) heard) => () {};
