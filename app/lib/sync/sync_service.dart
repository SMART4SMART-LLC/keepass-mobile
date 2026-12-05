// Synchronization with a second database file, as KeePass "File >
// Synchronize" in the form of the desktop fork: read the other file with the
// key of the open database, merge it with the KeePass rules, save the open
// database, write the saved bytes over the other file.
import 'dart:typed_data';

import 'package:kpasslib/kpasslib.dart';

import '../core/events.dart';
import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/merge.dart';
import '../core/placeholders.dart';
import '../core/platform.dart';
import '../core/session.dart';
import 'sftp.dart';
import 'smb.dart';
import 'sync_target.dart';

enum SyncFailure {
  busy,
  noCredentials,
  noPermission,
  hostNotFound,
  notReachable,
  authFailed,
  unknownHostKey,
  hostKeyChanged,
  notFound,
  accessDenied,
  inUse,
  readError,
  differentKey,
  notKdbx,
  saveError,
  writeError,
}

class SyncResult {
  const SyncResult.ok() : failure = null, reason = '';
  const SyncResult.failed(SyncFailure this.failure, this.reason);

  final SyncFailure? failure;

  /// One line for the user, without exception text.
  final String reason;

  bool get ok => failure == null;

  String get message => ok ? 'Synchronization completed.' : 'Synchronization failed. $reason';
}

String _sftpReason(SftpFailure f) => switch (f) {
      SftpFailure.noPermission => 'The app has no network permission. Not synchronized.',
      SftpFailure.hostNotFound => 'The server name of the master is not found. Not synchronized.',
      SftpFailure.notReachable => 'The master does not answer. Not synchronized.',
      SftpFailure.authFailed => 'The SFTP server refused the user name or the password.',
      SftpFailure.unknownHostKey => 'The SFTP server has an unknown host key. Synchronize once from the menu to accept it.',
      SftpFailure.hostKeyChanged => 'The host key of the SFTP server has changed. Not synchronized.',
      SftpFailure.notFound => 'The target file does not exist.',
      SftpFailure.io => 'The target file could not be read or written.',
    };

SyncFailure _sftpFailure(SftpFailure f) => switch (f) {
      SftpFailure.noPermission => SyncFailure.noPermission,
      SftpFailure.hostNotFound => SyncFailure.hostNotFound,
      SftpFailure.notReachable => SyncFailure.notReachable,
      SftpFailure.authFailed => SyncFailure.authFailed,
      SftpFailure.unknownHostKey => SyncFailure.unknownHostKey,
      SftpFailure.hostKeyChanged => SyncFailure.hostKeyChanged,
      SftpFailure.notFound => SyncFailure.notFound,
      SftpFailure.io => SyncFailure.readError,
    };

String _smbReason(SmbFailure f) => switch (f) {
      SmbFailure.noPermission => 'The app has no network permission. Not synchronized.',
      SmbFailure.hostNotFound => 'The server name of the master is not found. Not synchronized.',
      SmbFailure.notReachable => 'The master does not answer. Not synchronized.',
      SmbFailure.authFailed => 'The server refused the user name or the password.',
      SmbFailure.notFound => 'The share or the target file does not exist.',
      SmbFailure.accessDenied => 'The account has no permission for the target file.',
      SmbFailure.inUse => 'The target file is in use by another program.',
      SmbFailure.io => 'The target file could not be read or written.',
    };

SyncFailure _smbFailure(SmbFailure f) => switch (f) {
      SmbFailure.noPermission => SyncFailure.noPermission,
      SmbFailure.hostNotFound => SyncFailure.hostNotFound,
      SmbFailure.notReachable => SyncFailure.notReachable,
      SmbFailure.authFailed => SyncFailure.authFailed,
      SmbFailure.notFound => SyncFailure.notFound,
      SmbFailure.accessDenied => SyncFailure.accessDenied,
      SmbFailure.inUse => SyncFailure.inUse,
      SmbFailure.io => SyncFailure.readError,
    };

/// One line for a failed write to a Windows share.
String smbWriteReason(SmbFailure f) => switch (f) {
      SmbFailure.noPermission || SmbFailure.hostNotFound || SmbFailure.notReachable => 'Master not reachable while writing.',
      SmbFailure.accessDenied => 'The account has no permission to write the target file.',
      SmbFailure.inUse => 'The target file is in use by another program. It was not written.',
      _ => 'The target file could not be written.',
    };

class SyncService {
  SyncService._();

  static bool _running = false;
  static bool get running => _running;

  /// The user name and password of the server of [t]: the parameters of a trigger
  /// when given, else the entry that the target names.
  static (String, String)? credentials(DatabaseSession s, SyncTarget t, {String? user, String? password}) {
    String? u = user, p = password;
    final id = t.credentialEntry;
    if ((u == null || p == null) && id != null) {
      for (final e in s.db.root.allEntries) {
        if (e.uuid.string == id) {
          u ??= t.userName ?? resolvePlaceholders(s.db, e, fieldText(e, fUserName));
          p ??= resolvePlaceholders(s.db, e, fieldText(e, fPassword));
          break;
        }
      }
    }
    u ??= t.userName;
    if (u == null || u.isEmpty || p == null) return null;
    return (u, p);
  }

  /// Runs the synchronization. [askHostKey] is null for a run without user
  /// interaction (a trigger): then a new host key is refused.
  static Future<SyncResult> run(
    DatabaseSession s,
    SyncTarget t, {
    HostKeyPrompt? askHostKey,
    String? user,
    String? password,
  }) async {
    if (_running || s.saving) {
      return const SyncResult.failed(SyncFailure.busy, 'A save or another synchronization is running.');
    }
    if (s.closed) return const SyncResult.failed(SyncFailure.busy, 'The database is locked.');
    _running = true;
    AppLog.add('synchronize ${s.file.name} with ${t.label}');
    await AppEvents.raise(AppEvent(AppEventKind.synchronizing, path: s.file.uri));
    SyncResult r;
    try {
      r = await _run(s, t, askHostKey, user, password);
    } catch (e, st) {
      AppLog.error('synchronize', e, st);
      r = const SyncResult.failed(SyncFailure.readError, 'An unexpected error occurred.');
    } finally {
      _running = false;
    }
    AppLog.add(r.ok ? 'synchronized' : 'synchronize failed: ${r.failure!.name}');
    await AppEvents.raise(AppEvent(AppEventKind.synchronized, path: s.file.uri, success: r.ok));
    return r;
  }

  static Future<SyncResult> _run(
      DatabaseSession s, SyncTarget t, HostKeyPrompt? ask, String? user, String? password) async {
    SftpConnection? conn;
    SmbConnection? smb;
    try {
      // Step 3: read the other file.
      Uint8List data;
      if (t.isSftp) {
        final c = credentials(s, t, user: user, password: password);
        if (c == null) {
          return const SyncResult.failed(
              SyncFailure.noCredentials, 'No user name or password for the SFTP server. Select an entry in the target.');
        }
        try {
          conn = await SftpConnection.open(host: t.host!, port: t.port, user: c.$1, password: c.$2, askHostKey: ask);
          data = await conn.read(t.path!);
        } on SftpException catch (e) {
          AppLog.add('sftp: $e');
          return SyncResult.failed(_sftpFailure(e.failure), _sftpReason(e.failure));
        }
      } else if (t.isSmb) {
        final c = credentials(s, t, user: user, password: password);
        if (c == null) {
          return const SyncResult.failed(SyncFailure.noCredentials,
              'No user name or password for the Windows share. Select an entry in the target.');
        }
        try {
          smb = await SmbConnection.open(
              host: t.host!, share: t.share!, user: c.$1, password: c.$2, domain: t.domain);
          data = await smb.read(t.path!);
        } on SmbException catch (e) {
          AppLog.add('smb: $e');
          return SyncResult.failed(_smbFailure(e.failure), _smbReason(e.failure));
        }
      } else {
        try {
          data = await Documents.read(t.uri!);
        } on DocumentException catch (e) {
          AppLog.add('read target: $e');
          return SyncResult.failed(
              e.kind == 'notFound' ? SyncFailure.notFound : SyncFailure.readError,
              e.kind == 'notFound' ? 'The target file does not exist.' : 'The target file could not be read.');
        }
      }

      // Step 5: open it with the key of the open database.
      KdbxDatabase other;
      try {
        other = await decodeDatabase(data, s.credentials);
      } on InvalidCredentialsError {
        return const SyncResult.failed(
            SyncFailure.differentKey, 'The target file opens with a different key. Both files must use the same key.');
      } on KdbxError catch (e) {
        AppLog.add('decode target: $e');
        return const SyncResult.failed(SyncFailure.notKdbx, 'The target file is not a KeePass database or is damaged.');
      }
      if (s.closed) return const SyncResult.failed(SyncFailure.busy, 'The database is locked.');

      // Step 6: merge.
      Merger(s.db, other).synchronize();
      s.markDirty();

      // Step 7: save, also when nothing changed.
      try {
        await s.save();
      } on SaveException catch (e) {
        return SyncResult.failed(SyncFailure.saveError, 'The database was not saved: ${e.reason}');
      }

      // Step 8: write the saved bytes over the other file.
      final bytes = s.fileBytes;
      try {
        if (conn != null) {
          await conn.write(t.path!, bytes);
        } else if (smb != null) {
          await smb.write(t.path!, bytes);
        } else {
          await writeVerified(t.uri!, bytes, data);
        }
      } on SftpException catch (e) {
        AppLog.add('sftp write: $e');
        return SyncResult.failed(SyncFailure.writeError,
            e.failure == SftpFailure.notReachable ? 'Master not reachable while writing.' : 'The target file could not be written.');
      } on SmbException catch (e) {
        AppLog.add('smb write: $e');
        return SyncResult.failed(SyncFailure.writeError, smbWriteReason(e.failure));
      } on SaveException catch (e) {
        return SyncResult.failed(SyncFailure.writeError, e.reason);
      }
      return const SyncResult.ok();
    } finally {
      conn?.close();
      await smb?.close();
    }
  }
}
