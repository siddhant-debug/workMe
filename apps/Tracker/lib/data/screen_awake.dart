import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the phone screen on. Tests replace it with a fake.
abstract class ScreenAwake {
  Future<void> set(bool on);
}

class DeviceScreenAwake implements ScreenAwake {
  @override
  Future<void> set(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {
      // No plugin (tests, simulator quirks): the screen just locks as usual.
    }
  }
}

final screenAwakeProvider = Provider<ScreenAwake>((ref) => DeviceScreenAwake());
