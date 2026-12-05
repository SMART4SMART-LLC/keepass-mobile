// Biometric unlock through the Android key store (see BiometricHandler.kt).
import 'dart:convert';

import 'package:flutter/services.dart';

class BiometricException implements Exception {
  const BiometricException(this.kind, this.message);

  /// canceled, invalidated (new enrollment), failed, keystore, invalid
  final String kind;
  final String message;

  @override
  String toString() => 'BiometricException($kind): $message';
}

class Biometric {
  static const _ch = MethodChannel('kpm/biometric');

  /// available, notEnrolled, noHardware, unavailable
  static Future<String> status() async {
    try {
      return await _ch.invokeMethod<String>('status') ?? 'unavailable';
    } catch (_) {
      return 'unavailable';
    }
  }

  /// Encrypts [secret] after a biometric check. Returns the blob (base64).
  static Future<String> protect(String secret, {required String title}) async {
    try {
      final r = await _ch.invokeMethod<Uint8List>(
          'encrypt', {'data': Uint8List.fromList(utf8.encode(secret)), 'title': title});
      return base64.encode(r!);
    } on PlatformException catch (e) {
      throw BiometricException(e.code, e.message ?? '');
    }
  }

  /// Decrypts a blob of [protect] after a biometric check.
  static Future<String> reveal(String blob, {required String title}) async {
    try {
      final r = await _ch.invokeMethod<Uint8List>('decrypt', {'blob': base64.decode(blob), 'title': title});
      return utf8.decode(r!);
    } on PlatformException catch (e) {
      throw BiometricException(e.code, e.message ?? '');
    }
  }

  static Future<void> reset() => _ch.invokeMethod<void>('reset');
}
