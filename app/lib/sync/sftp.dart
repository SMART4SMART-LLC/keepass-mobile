// SFTP access to the master file on the home network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../core/app_store.dart';
import '../core/log.dart';

/// Reason of a failed SFTP operation. The text of the exception goes to the
/// debug log only.
enum SftpFailure {
  /// The app may not use the network (no Internet permission).
  noPermission,

  /// The server name cannot be resolved (for example off the home network,
  /// or a ".local" name that Android does not resolve).
  hostNotFound,

  /// The server does not answer (timeout, connection refused, no route).
  notReachable,
  authFailed,
  unknownHostKey,
  hostKeyChanged,
  notFound,
  io,
}

/// The reason of a failed connection, from the socket error.
SftpFailure socketFailure(Object e) {
  if (e is SocketException) {
    final text = '${e.message} ${e.osError?.message ?? ''}'.toLowerCase();
    // EACCES: the app has no Internet permission.
    if (e.osError?.errorCode == 13 || text.contains('permission denied')) return SftpFailure.noPermission;
    if (text.contains('failed host lookup') || text.contains('no address associated with hostname')) {
      return SftpFailure.hostNotFound;
    }
  }
  return SftpFailure.notReachable;
}

class SftpException implements Exception {
  SftpException(this.failure, this.detail);

  final SftpFailure failure;
  final String detail;

  @override
  String toString() => 'SftpException(${failure.name}): $detail';
}

/// Answers the question "accept this new host key?" (null: not asked, the
/// key is refused).
typedef HostKeyPrompt = Future<bool> Function(String host, String fingerprint);

/// Pinned SSH host keys (first use), in the private folder of the app.
class HostKeys {
  HostKeys._();

  static final _store = JsonFile('ssh_host_keys.json');

  static Future<Map<String, String>> _load() async {
    final j = await _store.read();
    return j is Map ? j.map((k, v) => MapEntry(k as String, v as String)) : <String, String>{};
  }

  static Future<String?> get(String hostPort) async => (await _load())[hostPort];

  static Future<void> put(String hostPort, String fingerprint) async {
    final m = await _load();
    m[hostPort] = fingerprint;
    await _store.write(m);
  }
}

/// The library gives the OpenSSH form `SHA256:base64` as UTF-8 bytes.
String formatFingerprint(Uint8List fp) {
  final s = utf8.decode(fp, allowMalformed: true);
  return s.startsWith('SHA256:') ? s : 'SHA256:${base64.encode(fp).replaceAll('=', '')}';
}

class SftpConnection {
  SftpConnection._(this._client, this._sftp);

  final SSHClient _client;
  final SftpClient _sftp;

  static const connectTimeout = Duration(seconds: 8);

  static Future<SftpConnection> open({
    required String host,
    required int port,
    required String user,
    required String password,
    HostKeyPrompt? askHostKey,
  }) async {
    final hostPort = '$host:$port';
    final pinned = await HostKeys.get(hostPort);
    String? newKey;
    var keyProblem = SftpFailure.io;

    SSHSocket socket;
    try {
      socket = await SSHSocket.connect(host, port, timeout: connectTimeout);
    } catch (e) {
      throw SftpException(socketFailure(e), e.toString());
    }

    final client = SSHClient(
      socket,
      username: user,
      onPasswordRequest: () => password,
      // Servers with keyboard-interactive login ask for the password there.
      onUserInfoRequest: (request) => [for (final _ in request.prompts) password],
      // The handshake waits for the user when a new host key is shown.
      handshakeTimeout: Duration(seconds: (pinned == null && askHostKey != null) ? 180 : 15),
      authTimeout: const Duration(seconds: 15),
      onVerifyHostKey: (type, fingerprint) async {
        final fp = formatFingerprint(fingerprint);
        if (pinned != null) {
          if (pinned == fp) return true;
          keyProblem = SftpFailure.hostKeyChanged;
          AppLog.add('host key of $hostPort changed: $fp (pinned $pinned)');
          return false;
        }
        if (askHostKey == null) {
          keyProblem = SftpFailure.unknownHostKey;
          return false;
        }
        final ok = await askHostKey(hostPort, '$type $fp');
        if (ok) {
          newKey = fp;
        } else {
          keyProblem = SftpFailure.unknownHostKey;
        }
        return ok;
      },
    );
    try {
      await client.authenticated;
      if (newKey != null) await HostKeys.put(hostPort, newKey!);
      final sftp = await client.sftp();
      return SftpConnection._(client, sftp);
    } on SSHAuthFailError catch (e) {
      client.close();
      throw SftpException(SftpFailure.authFailed, e.toString());
    } on SSHHostkeyError catch (e) {
      client.close();
      throw SftpException(keyProblem == SftpFailure.io ? SftpFailure.hostKeyChanged : keyProblem, e.toString());
    } on SocketException catch (e) {
      client.close();
      throw SftpException(socketFailure(e), e.toString());
    } on TimeoutException catch (e) {
      client.close();
      throw SftpException(SftpFailure.notReachable, e.toString());
    } catch (e) {
      client.close();
      if (keyProblem != SftpFailure.io) throw SftpException(keyProblem, e.toString());
      throw SftpException(SftpFailure.io, e.toString());
    }
  }

  Future<Uint8List> read(String path) async {
    try {
      final f = await _sftp.open(path, mode: SftpFileOpenMode.read);
      try {
        return await f.readBytes();
      } finally {
        await f.close();
      }
    } on SftpStatusError catch (e) {
      throw SftpException(e.code == SftpStatusCode.noSuchFile ? SftpFailure.notFound : SftpFailure.io, e.toString());
    } catch (e) {
      throw SftpException(SftpFailure.io, e.toString());
    }
  }

  /// Writes a temporary file in the target folder and renames it over the
  /// target. If the server refuses the rename, it writes the target directly.
  Future<void> write(String path, Uint8List data) async {
    final tmp = '$path.kpm-${DateTime.now().millisecondsSinceEpoch}.tmp';
    try {
      final f = await _sftp.open(tmp,
          mode: SftpFileOpenMode.create | SftpFileOpenMode.write | SftpFileOpenMode.truncate);
      try {
        await f.writeBytes(data);
      } finally {
        await f.close();
      }
      try {
        await _sftp.rename(tmp, path);
        return;
      } catch (e) {
        AppLog.add('sftp rename refused, direct write: $e');
        try {
          await _sftp.remove(tmp);
        } catch (_) {}
      }
      final f2 = await _sftp.open(path,
          mode: SftpFileOpenMode.create | SftpFileOpenMode.write | SftpFileOpenMode.truncate);
      try {
        await f2.writeBytes(data);
      } finally {
        await f2.close();
      }
    } on SftpException {
      rethrow;
    } catch (e) {
      throw SftpException(SftpFailure.io, e.toString());
    }
  }

  void close() {
    try {
      _sftp.close();
    } catch (_) {}
    _client.close();
  }
}
