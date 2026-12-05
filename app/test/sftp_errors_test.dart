// The reason of a failed connection, from the socket error.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/sync/sftp.dart';

void main() {
  test('no Internet permission (EACCES)', () {
    final e = SocketException('Connection failed', osError: const OSError('Permission denied', 13));
    expect(socketFailure(e), SftpFailure.noPermission);
  });

  test('server name not found', () {
    final e = SocketException("Failed host lookup: 'nas.local'",
        osError: const OSError('No address associated with hostname', 7));
    expect(socketFailure(e), SftpFailure.hostNotFound);
  });

  test('no answer: timeout, refused, other errors', () {
    expect(socketFailure(const SocketException('Connection timed out')), SftpFailure.notReachable);
    expect(socketFailure(SocketException('Connection refused', osError: const OSError('Connection refused', 111))),
        SftpFailure.notReachable);
    expect(socketFailure(TimeoutException('x')), SftpFailure.notReachable);
  });
}
