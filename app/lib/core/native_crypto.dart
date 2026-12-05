// Native key derivation for KDBX files (Argon2 and the AES-KDF rounds).
//
// The KDBX library computes these in Dart by default. A phone needs the
// native library for files with strong key derivation settings. All other
// cipher work stays in Dart.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:kpasslib/kpasslib.dart';
// The engine interfaces are not exported by the package.
// ignore: implementation_imports
import 'package:kpasslib/src/crypto/aes.dart';
// ignore: implementation_imports
import 'package:kpasslib/src/crypto/argon2.dart';
// ignore: implementation_imports
import 'package:kpasslib/src/crypto/chacha20.dart';
// ignore: implementation_imports
import 'package:kpasslib/src/crypto/salsa20.dart';

typedef _Argon2C = Int32 Function(Uint32, Uint32, Uint32, Pointer<Uint8>, Size,
    Pointer<Uint8>, Size, Pointer<Uint8>, Size, Int32, Uint32);
typedef _Argon2D = int Function(
    int, int, int, Pointer<Uint8>, int, Pointer<Uint8>, int, Pointer<Uint8>, int, int, int);
typedef _AesRoundsC = Void Function(Pointer<Uint8>, Pointer<Uint8>, Uint64);
typedef _AesRoundsD = void Function(Pointer<Uint8>, Pointer<Uint8>, int);

/// Lookups are lazy and per isolate: each isolate opens the library itself.
class _Native {
  static final DynamicLibrary _lib = DynamicLibrary.open('libkpmcrypto.so');
  static final _Argon2D argon2 = _lib.lookupFunction<_Argon2C, _Argon2D>('kpm_argon2_hash');
  static final _AesRoundsD aesRounds =
      _lib.lookupFunction<_AesRoundsC, _AesRoundsD>('kpm_aes256_ecb_rounds');
}

/// Installs the native engine in the current isolate. It must be called in
/// every isolate that opens or saves a database. Off Android it does nothing.
void installNativeCrypto() {
  if (!Platform.isAndroid) return;
  final current = Crypto.engine;
  if (current is NativeCryptoEngine) return;
  Crypto.engine = NativeCryptoEngine(current);
}

class NativeCryptoEngine extends CryptoEngine {
  NativeCryptoEngine(this._dart);

  final CryptoEngine _dart;

  @override
  Aes256 createAes256({required Uint8List key}) =>
      _NativeAes256(Uint8List.fromList(key), _dart.createAes256(key: key));

  @override
  ChaCha20 createChaCha20({required Uint8List key}) => _dart.createChaCha20(key: key);

  @override
  Salsa20 createSalsa20({required Uint8List key}) => _dart.createSalsa20(key: key);

  @override
  Argon2 createArgon2({
    Argon2Type type = Argon2Type.argon2id,
    Argon2Version version = Argon2Version.v13,
    required int parallelism,
    required int memorySizeKB,
    required int iterations,
    required List<int> salt,
  }) =>
      _NativeArgon2(type, version, parallelism, memorySizeKB, iterations, Uint8List.fromList(salt));
}

class _NativeAes256 extends Aes256 {
  _NativeAes256(this._key, this._dart);

  final Uint8List _key;
  final Aes256 _dart;

  @override
  void transformBlock({required Uint8List data, required int rounds}) {
    if (data.length != 16) {
      _dart.transformBlock(data: data, rounds: rounds);
      return;
    }
    final k = calloc<Uint8>(32);
    final b = calloc<Uint8>(16);
    try {
      k.asTypedList(32).setAll(0, _key);
      b.asTypedList(16).setAll(0, data);
      _Native.aesRounds(k, b, rounds);
      data.setAll(0, b.asTypedList(16));
    } finally {
      k.asTypedList(32).fillRange(0, 32, 0);
      b.asTypedList(16).fillRange(0, 16, 0);
      calloc.free(k);
      calloc.free(b);
    }
  }

  @override
  Uint8List encryptCbc({required Uint8List data, required Uint8List iv, bool padding = true}) =>
      _dart.encryptCbc(data: data, iv: iv, padding: padding);

  @override
  Uint8List decryptCbc({required Uint8List data, required Uint8List iv, bool padding = true}) =>
      _dart.decryptCbc(data: data, iv: iv, padding: padding);
}

class _NativeArgon2 extends Argon2 {
  _NativeArgon2(this.type, this.version, this.parallelism, this.memoryKib, this.iterations, this.salt);

  final Argon2Type type;
  final Argon2Version version;
  final int parallelism;
  final int memoryKib;
  final int iterations;
  final Uint8List salt;

  @override
  Uint8List convert(List<int> password) {
    final pw = calloc<Uint8>(password.isEmpty ? 1 : password.length);
    final sa = calloc<Uint8>(salt.isEmpty ? 1 : salt.length);
    final out = calloc<Uint8>(32);
    try {
      pw.asTypedList(password.length).setAll(0, password);
      sa.asTypedList(salt.length).setAll(0, salt);
      final rc = _Native.argon2(iterations, memoryKib, parallelism, pw, password.length, sa,
          salt.length, out, 32, type.value, version.value);
      if (rc != 0) {
        throw StateError('Argon2 failed with code $rc');
      }
      return Uint8List.fromList(out.asTypedList(32));
    } finally {
      pw.asTypedList(password.length).fillRange(0, password.length, 0);
      out.asTypedList(32).fillRange(0, 32, 0);
      calloc.free(pw);
      calloc.free(sa);
      calloc.free(out);
    }
  }
}
