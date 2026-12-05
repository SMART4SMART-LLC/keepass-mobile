// The reason of a failed Windows share operation, and its messages.
import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/sync/smb.dart';
import 'package:keepassmobile/sync/sync_service.dart';

void main() {
  SmbFailure of(Smb2ErrorType t) => smbFailureOf(Smb2Exception('x', type: t));

  test('library error types give the failure reasons', () {
    expect(of(Smb2ErrorType.connection), SmbFailure.notReachable);
    expect(of(Smb2ErrorType.timeout), SmbFailure.notReachable);
    expect(of(Smb2ErrorType.auth), SmbFailure.authFailed);
    expect(of(Smb2ErrorType.notFound), SmbFailure.notFound);
    expect(of(Smb2ErrorType.accessDenied), SmbFailure.accessDenied);
    expect(of(Smb2ErrorType.inUse), SmbFailure.inUse);
    expect(of(Smb2ErrorType.diskFull), SmbFailure.io);
    expect(of(Smb2ErrorType.notSupported), SmbFailure.io);
    expect(of(Smb2ErrorType.unknown), SmbFailure.io);
  });

  test('DOMAIN\\user is split, an explicit domain wins', () {
    expect(splitDomainUser(r'HOME\anna', null), ('HOME', 'anna'));
    expect(splitDomainUser(r'HOME\anna', 'WORK'), ('WORK', 'anna'));
    expect(splitDomainUser('anna', null), (null, 'anna'));
    expect(splitDomainUser('anna', ' HOME '), ('HOME', 'anna'));
    expect(splitDomainUser('anna@example.com', ''), (null, 'anna@example.com'));
  });

  test('write failure messages have no exception text', () {
    expect(smbWriteReason(SmbFailure.notReachable), 'Master not reachable while writing.');
    expect(smbWriteReason(SmbFailure.inUse), contains('in use'));
    expect(smbWriteReason(SmbFailure.accessDenied), contains('no permission'));
    expect(smbWriteReason(SmbFailure.io), 'The target file could not be written.');
  });
}
