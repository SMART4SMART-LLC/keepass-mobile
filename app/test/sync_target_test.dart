// The text forms and the stored form of a synchronization target.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/sync/sync_target.dart';

void main() {
  test('smb URL gives server, share and file path', () {
    final t = SyncTarget.fromUrl('smb://nas/Private/KeePass/passwords.kdbx')!;
    expect(t.isSmb, isTrue);
    expect(t.host, 'nas');
    expect(t.share, 'Private');
    expect(t.path, 'KeePass/passwords.kdbx');
    expect(t.port, 445);
    expect(t.userName, isNull);
    expect(t.domain, isNull);
    expect(t.label, 'smb://nas/Private/KeePass/passwords.kdbx');
  });

  test('smb URL with a space in the path and with domain;user', () {
    final t = SyncTarget.fromUrl('smb://HOME;anna@192.168.1.10/Data/My Files/db.kdbx')!;
    expect(t.host, '192.168.1.10');
    expect(t.share, 'Data');
    expect(t.path, 'My Files/db.kdbx');
    expect(t.userName, 'anna');
    expect(t.domain, 'HOME');
  });

  test('the user name of the trigger wins over the user of the URL', () {
    final t = SyncTarget.fromUrl('smb://anna@nas/Data/db.kdbx', userName: 'bob')!;
    expect(t.userName, 'bob');
  });

  test('Windows form gives the same target as the smb URL', () {
    final t = SyncTarget.fromUrl(r'\\nas\Private\KeePass\passwords.kdbx')!;
    expect(t.isSmb, isTrue);
    expect(t.host, 'nas');
    expect(t.share, 'Private');
    expect(t.path, 'KeePass/passwords.kdbx');
    final t2 = SyncTarget.fromUrl(r'  \\nas\Private\db.kdbx  ', userName: 'anna')!;
    expect(t2.path, 'db.kdbx');
    expect(t2.userName, 'anna');
  });

  test('incomplete or unsupported share locations are refused', () {
    expect(SyncTarget.fromUrl('smb://nas/Private'), isNull, reason: 'no file');
    expect(SyncTarget.fromUrl('smb://nas/'), isNull, reason: 'no share');
    expect(SyncTarget.fromUrl(r'\\nas\Private'), isNull, reason: 'no file');
    expect(SyncTarget.fromUrl(r'\\nas'), isNull, reason: 'no share');
    expect(SyncTarget.fromUrl('smb://nas:4450/Private/db.kdbx'), isNull, reason: 'the port cannot be set');
    expect(SyncTarget.fromUrl('smb://nas:445/Private/db.kdbx'), isNotNull);
    expect(SyncTarget.fromUrl('ftp://nas/db.kdbx'), isNull);
  });

  test('sftp URL is unchanged', () {
    final t = SyncTarget.fromUrl('sftp://anna@host:2222/home/anna/db.kdbx')!;
    expect(t.isSftp, isTrue);
    expect(t.host, 'host');
    expect(t.port, 2222);
    expect(t.path, '/home/anna/db.kdbx');
    expect(t.userName, 'anna');
    expect(t.label, 'sftp://host:2222/home/anna/db.kdbx');
  });

  test('stored form of a Windows share target', () {
    final t = SyncTarget.smb(
        host: 'nas', share: 'Private', path: 'KeePass/db.kdbx', credentialEntry: 'abc=', userName: 'anna', domain: 'HOME');
    final j = t.toJson();
    expect(j['kind'], 'smb');
    final r = SyncTarget.fromJson(j)!;
    expect(r.isSmb, isTrue);
    expect(r.host, 'nas');
    expect(r.share, 'Private');
    expect(r.path, 'KeePass/db.kdbx');
    expect(r.credentialEntry, 'abc=');
    expect(r.userName, 'anna');
    expect(r.domain, 'HOME');
    expect(SyncTarget.fromJson({'kind': 'smb', 'host': 'nas', 'path': 'db.kdbx'}), isNull, reason: 'no share');
  });

  test('file path typed by the user', () {
    expect(SyncTarget.cleanSharePath(r'\KeePass\db.kdbx'), 'KeePass/db.kdbx');
    expect(SyncTarget.cleanSharePath('/KeePass//db.kdbx/'), 'KeePass/db.kdbx');
    expect(SyncTarget.cleanSharePath('  '), '');
  });
}
