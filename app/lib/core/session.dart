// An open database: the object model in memory, its key and its file.
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:kpasslib/kpasslib.dart';

import 'app_store.dart';
import 'events.dart';
import 'kdbx_util.dart';
import 'log.dart';
import 'merge.dart';
import 'native_crypto.dart';
import 'platform.dart';

/// The composite key as KeePassXC builds it: a password part when a
/// password is typed or when there is no key file, and a key file part.
KdbxCredentials makeCredentials(String password, List<int>? keyFile) => KdbxCredentials(
      password: (password.isNotEmpty || keyFile == null) ? ProtectedData.fromString(password) : null,
      keyData: keyFile,
    );

/// Opens database bytes in a background isolate (the key derivation can
/// take seconds).
Future<KdbxDatabase> decodeDatabase(Uint8List data, KdbxCredentials credentials) =>
    Isolate.run(() async {
      installNativeCrypto();
      return KdbxDatabase.fromBytes(data: data, credentials: credentials);
    });

/// Serializes a database in a background isolate. The isolate works on a
/// copy, so the database in memory does not change.
Future<Uint8List> encodeDatabase(KdbxDatabase db) => Isolate.run(() async {
      installNativeCrypto();
      return Uint8List.fromList(await db.save());
    });

class SaveException implements Exception {
  SaveException(this.reason);

  /// One line for the user, without exception text.
  final String reason;

  @override
  String toString() => reason;
}

class DatabaseSession extends ChangeNotifier {
  DatabaseSession({
    required this.file,
    required this.db,
    required this.credentials,
    required Uint8List fileBytes,
  }) : _fileBytes = fileBytes; // ignore: prefer_initializing_formals

  final RecentFile file;
  final KdbxDatabase db;
  final KdbxCredentials credentials;

  /// The bytes of the file as last read or written by this session.
  Uint8List _fileBytes;
  Uint8List get fileBytes => _fileBytes;

  bool _dirty = false;
  bool get dirty => _dirty;

  Future<void>? _saving;
  bool get saving => _saving != null;

  bool _closed = false;
  bool get closed => _closed;

  void markDirty() {
    _dirty = true;
    notifyListeners();
  }

  /// Saves the database to its file. Only one save runs at a time; a second
  /// call waits for the first one and then saves again.
  ///
  /// The trigger events "Saving database file" and "Saved database file"
  /// are raised outside of the save itself, so that a trigger action that
  /// saves again does not wait for the save that raised it.
  Future<void> save() async {
    while (_saving != null) {
      try {
        await _saving;
      } catch (_) {}
    }
    await AppEvents.raise(AppEvent(AppEventKind.saving, path: file.uri));
    while (_saving != null) {
      try {
        await _saving;
      } catch (_) {}
    }
    final f = _save();
    _saving = f;
    notifyListeners();
    try {
      await f;
    } finally {
      _saving = null;
      notifyListeners();
    }
    await AppEvents.raise(AppEvent(AppEventKind.saved, path: file.uri));
  }

  Future<void> _save() async {
    if (_closed) throw SaveException('The database is closed.');
    // Save conflict: another program (the autofill window of this app, or a
    // file sync app) changed the file since this session read or wrote it.
    // Its changes are merged first (the desktop answers the save conflict
    // question with "Synchronize" by default).
    var previous = _fileBytes;
    Uint8List? current;
    try {
      current = await Documents.read(file.uri);
    } on DocumentException catch (e) {
      AppLog.add('read before save: $e');
    }
    if (current != null && sha256.convert(current) != sha256.convert(_fileBytes)) {
      AppLog.add('${file.name} was changed by another program: merging before the save');
      try {
        final other = await decodeDatabase(current, credentials);
        Merger(db, other).synchronize();
      } catch (e) {
        AppLog.error('merge of the changed file', e);
        throw SaveException('The file was changed by another program and cannot be merged.');
      }
      previous = current;
    }
    normalizeTimes(db);
    // Attachments that no entry uses any more are not written (KeePass
    // builds its attachment pool from the entries on each save).
    db.cleanup(binaries: true);
    final Uint8List bytes;
    try {
      bytes = await encodeDatabase(db);
    } catch (e, st) {
      AppLog.error('encode', e, st);
      throw SaveException('The database could not be encoded.');
    }
    await writeVerified(file.uri, bytes, previous);
    _fileBytes = bytes;
    _dirty = false;
    AppLog.add('saved ${file.name} (${bytes.length} bytes)');
  }

  /// Marks the session as closed. The object model stays for the garbage
  /// collector; nothing in it is used after this call.
  void close() {
    _closed = true;
    notifyListeners();
  }
}

/// Writes [bytes] to [uri], reads them back and compares the hash. On a
/// failed compare it writes [previous] back.
Future<void> writeVerified(String uri, Uint8List bytes, Uint8List? previous) async {
  try {
    await Documents.write(uri, bytes);
  } on DocumentException catch (e) {
    AppLog.add('write $uri: $e');
    throw SaveException(e.kind == 'noPermission'
        ? 'The app has no right to write the file. Open it again.'
        : 'The file could not be written.');
  }
  Uint8List back;
  try {
    back = await Documents.read(uri);
  } on DocumentException catch (e) {
    AppLog.add('read back $uri: $e');
    back = Uint8List(0);
  }
  if (sha256.convert(back) != sha256.convert(bytes)) {
    AppLog.add('verify failed for $uri (${back.length} of ${bytes.length} bytes)');
    if (previous != null) {
      try {
        await Documents.write(uri, previous);
      } catch (e) {
        AppLog.error('restore previous content', e);
      }
    }
    throw SaveException('The file did not verify after the write. The old content was restored.');
  }
}
