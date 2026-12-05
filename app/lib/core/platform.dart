// Calls into the Android part of the app.
import 'package:flutter/services.dart';

/// A document that the user selected with the system file picker.
class PickedDocument {
  const PickedDocument(this.uri, this.name);

  final String uri;
  final String name;
}

/// Error of a document operation. [kind] is a short code, [message] the
/// platform text (for the debug log only).
class DocumentException implements Exception {
  const DocumentException(this.kind, this.message);

  /// notFound, noPermission, io
  final String kind;
  final String message;

  @override
  String toString() => 'DocumentException($kind): $message';
}

/// Files through the Android storage access framework (`content` locations).
class Documents {
  static const _ch = MethodChannel('kpm/documents');

  /// Opens the system file picker. Returns null when the user cancels.
  /// [writable] asks for a persistable write right in addition to read.
  static Future<PickedDocument?> open({bool writable = true}) async {
    final r = await _ch.invokeMapMethod<String, Object?>('open', {'writable': writable});
    if (r == null) return null;
    return PickedDocument(r['uri']! as String, r['name']! as String);
  }

  /// Opens the system "create document" picker with a proposed [name].
  static Future<PickedDocument?> create(String name) async {
    final r = await _ch.invokeMapMethod<String, Object?>('create', {'name': name});
    if (r == null) return null;
    return PickedDocument(r['uri']! as String, r['name']! as String);
  }

  static Future<Uint8List> read(String uri) async {
    try {
      final r = await _ch.invokeMethod<Uint8List>('read', {'uri': uri});
      return r!;
    } on PlatformException catch (e) {
      throw DocumentException(e.code, e.message ?? '');
    }
  }

  /// Writes the complete content (the old content is truncated).
  static Future<void> write(String uri, Uint8List data) async {
    try {
      await _ch.invokeMethod<void>('write', {'uri': uri, 'data': data});
    } on PlatformException catch (e) {
      throw DocumentException(e.code, e.message ?? '');
    }
  }

  /// True when the app still holds a persisted right for [uri].
  static Future<bool> hasPermission(String uri) async =>
      await _ch.invokeMethod<bool>('hasPermission', {'uri': uri}) ?? false;

  static Future<void> release(String uri) => _ch.invokeMethod<void>('release', {'uri': uri});
}

/// Clipboard with the Android "sensitive content" flag.
class NativeClipboard {
  static const _ch = MethodChannel('kpm/clipboard');

  static Future<void> copy(String text, {required bool sensitive}) =>
      _ch.invokeMethod<void>('copy', {'text': text, 'sensitive': sensitive});

  /// Clears the clipboard if it still holds a value that this app put there.
  static Future<void> clear() => _ch.invokeMethod<void>('clear');
}

/// Window flags.
class AppWindow {
  static const _ch = MethodChannel('kpm/window');

  /// Blocks screenshots and the preview in the recent apps list.
  static Future<void> setSecure(bool secure) => _ch.invokeMethod<void>('setSecure', {'secure': secure});

  /// Puts the app in the background: the user is back in the app that was
  /// in front before.
  static Future<void> moveToBack() => _ch.invokeMethod<void>('moveToBack');
}
