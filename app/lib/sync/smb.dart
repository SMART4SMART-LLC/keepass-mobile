// Access to the master file on a Windows share (SMB 2 and 3).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';

import '../core/log.dart';
import 'sftp.dart' show SftpFailure, socketFailure;

/// Reason of a failed operation on a Windows share. The text of the
/// exception goes to the debug log only.
enum SmbFailure {
  /// The app may not use the network (no Internet permission).
  noPermission,

  /// The server name cannot be resolved.
  hostNotFound,

  /// The server does not answer (timeout, connection refused, no route).
  notReachable,
  authFailed,

  /// The share or the file does not exist.
  notFound,

  /// The account has no permission for the share or the file.
  accessDenied,

  /// Another program holds the file open.
  inUse,
  io,
}

class SmbException implements Exception {
  SmbException(this.failure, this.detail);

  final SmbFailure failure;
  final String detail;

  @override
  String toString() => 'SmbException(${failure.name}): $detail';
}

/// The reason of a failed call of the SMB library.
SmbFailure smbFailureOf(Smb2Exception e) => switch (e.type) {
      Smb2ErrorType.connection || Smb2ErrorType.timeout => SmbFailure.notReachable,
      Smb2ErrorType.auth => SmbFailure.authFailed,
      Smb2ErrorType.notFound => SmbFailure.notFound,
      Smb2ErrorType.accessDenied => SmbFailure.accessDenied,
      Smb2ErrorType.inUse => SmbFailure.inUse,
      _ => SmbFailure.io,
    };

SmbFailure _socketReason(Object e) => switch (socketFailure(e)) {
      SftpFailure.noPermission => SmbFailure.noPermission,
      SftpFailure.hostNotFound => SmbFailure.hostNotFound,
      _ => SmbFailure.notReachable,
    };

/// Splits "DOMAIN\user" into the domain and the user name. An explicit
/// [domain] wins.
(String?, String) splitDomainUser(String user, String? domain) {
  final d = domain?.trim() ?? '';
  final i = user.indexOf('\\');
  if (i > 0 && i < user.length - 1) {
    return (d.isNotEmpty ? d : user.substring(0, i), user.substring(i + 1));
  }
  return (d.isEmpty ? null : d, user);
}

class SmbConnection {
  SmbConnection._(this._pool);

  final Smb2Pool _pool;

  /// The SMB library has no port setting.
  static const port = 445;
  static const connectTimeout = Duration(seconds: 8);

  /// Time limit of each request to the server after the connection.
  static const requestTimeout = Duration(seconds: 15);

  static Future<SmbConnection> open({
    required String host,
    required String share,
    required String user,
    required String password,
    String? domain,
  }) async {
    // A plain connection first: it tells "no network permission" and "name
    // not found" from "does not answer", which the SMB library does not.
    try {
      final socket = await Socket.connect(host, port, timeout: connectTimeout);
      socket.destroy();
    } catch (e) {
      throw SmbException(_socketReason(e), e.toString());
    }
    final (dom, name) = splitDomainUser(user, domain);
    try {
      final pool = await Smb2Pool.connect(
        host: host,
        share: share,
        user: name,
        password: password,
        domain: dom,
        workers: 1,
        timeout: requestTimeout,
      );
      return SmbConnection._(pool);
    } on Smb2Exception catch (e) {
      throw SmbException(smbFailureOf(e), e.toString());
    } catch (e) {
      throw SmbException(SmbFailure.io, e.toString());
    }
  }

  Future<Uint8List> read(String path) async {
    try {
      return await _pool.readFile(path);
    } on Smb2Exception catch (e) {
      throw SmbException(smbFailureOf(e), e.toString());
    } catch (e) {
      throw SmbException(SmbFailure.io, e.toString());
    }
  }

  /// Writes a temporary file in the target folder and renames it over the
  /// target in one request. The target is never written directly: a reader
  /// finds the old file or the new file.
  Future<void> write(String path, Uint8List data) async {
    final tmp = '$path.kpm-${DateTime.now().millisecondsSinceEpoch}.tmp';
    try {
      await _pool.writeFile(tmp, data);
      await _pool.rename(tmp, path, overwrite: true);
    } catch (e) {
      try {
        await _pool.deleteFile(tmp);
      } catch (e2) {
        AppLog.add('smb: temporary file $tmp not removed: $e2');
      }
      throw SmbException(e is Smb2Exception ? smbFailureOf(e) : SmbFailure.io, e.toString());
    }
  }

  Future<void> close() async {
    try {
      await _pool.disconnect();
    } catch (e) {
      AppLog.add('smb: disconnect: $e');
    }
  }
}
