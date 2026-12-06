// Bridge to the Android part of auto-type: the app keyboard and the
// accessibility service.
import 'package:flutter/services.dart';

import 'log.dart';

class AutoTypeStatus {
  const AutoTypeStatus({
    this.keyboardEnabled = false,
    this.keyboardSelected = false,
    this.accessibilitySupported = false,
    this.accessibilityEnabled = false,
  });

  /// The user switched on the app keyboard in the Android settings.
  final bool keyboardEnabled;

  /// The app keyboard is the keyboard in use.
  final bool keyboardSelected;

  /// The accessibility service needs Android 13.
  final bool accessibilitySupported;
  final bool accessibilityEnabled;
}

class AutoTypeBridge {
  AutoTypeBridge._();

  static const _ch = MethodChannel('kpm/autotype');

  static Future<AutoTypeStatus> status() async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('status');
      bool b(String k) => (r?[k] as bool?) ?? false;
      return AutoTypeStatus(
        keyboardEnabled: b('keyboardEnabled'),
        keyboardSelected: b('keyboardSelected'),
        accessibilitySupported: b('accessibilitySupported'),
        accessibilityEnabled: b('accessibilityEnabled'),
      );
    } catch (e) {
      AppLog.error('auto-type status', e);
      return const AutoTypeStatus();
    }
  }

  static Future<void> openKeyboardSettings() => _ch.invokeMethod<void>('openKeyboardSettings');

  static Future<void> openAccessibilitySettings() => _ch.invokeMethod<void>('openAccessibilitySettings');

  /// Shows the keyboard selection of Android.
  static Future<void> showKeyboardPicker() => _ch.invokeMethod<void>('showKeyboardPicker');

  /// Makes [item] (see AutofillBridge.itemOf) the entry to type into the
  /// first other app in which the keyboard or the accessibility service
  /// runs. The Android part keeps it in memory for 5 minutes at most.
  static Future<void> typeEntry(Map<String, Object?> item) => _ch.invokeMethod<void>('typeEntry', {'item': item});

  /// Passes the settings that the keyboard reads without the Dart part.
  static Future<void> setOptions({required bool switchBack, required bool secure}) async {
    try {
      await _ch.invokeMethod<void>('setOptions', {'switchBack': switchBack, 'secure': secure});
    } catch (e) {
      AppLog.error('auto-type settings', e);
    }
  }
}
