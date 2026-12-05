// A login from a form of another app: what the database has for it.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/core/autofill.dart';
import 'package:keepassmobile/core/kdbx_util.dart';
import 'package:keepassmobile/ui/save_login.dart';
import 'package:kpasslib/kpasslib.dart';

KdbxEntry _entry(KdbxDatabase db, String title, String user, String password, String url) {
  final e = db.createEntry(parent: db.root);
  setField(e, fTitle, title, protected: false);
  setField(e, fUserName, user, protected: false);
  setField(e, fPassword, password, protected: true);
  setField(e, fUrl, url, protected: false);
  return e;
}

PendingLogin _web(String domain, String user, String password) =>
    PendingLogin(userName: user, password: password, domain: domain, scheme: 'https', packageName: 'com.android.chrome');

void main() {
  late KdbxDatabase db;

  setUp(() {
    db = KdbxDatabase.create(
        credentials: KdbxCredentials(password: ProtectedData.fromString('x')), name: 'db');
  });

  test('title and address of a login', () {
    final w = _web('www.Example.com', 'anna', 'p');
    expect(w.title, 'example.com');
    expect(w.url, 'https://www.Example.com');
    expect(PendingLogin(userName: '', password: 'p', domain: 'a.b', scheme: 'http').url, 'http://a.b');
    final a = PendingLogin(userName: 'u', password: 'p', packageName: 'com.x.app', appLabel: 'X App');
    expect(a.title, 'X App');
    expect(a.url, 'androidapp://com.x.app');
    expect(PendingLogin(userName: 'u', password: 'p', packageName: 'com.x.app').title, 'com.x.app');
  });

  test('same login, other password, other user', () {
    final e = _entry(db, 'Example', 'anna', 'p1', 'https://example.com/login');
    expect(findLogin(db, _web('www.example.com', 'Anna', 'p1')).same, e);
    final m = findLogin(db, _web('login.example.com', 'anna', 'p2'));
    expect(m.same, isNull);
    expect(m.other, e);
    final n = findLogin(db, _web('example.com', 'bob', 'p1'));
    expect(n.same, isNull);
    expect(n.other, isNull);
    expect(findLogin(db, _web('example.org', 'anna', 'p1')).same, isNull);
    // A parent domain of the entry host is another site.
    final sub = _entry(db, 'Sub', 'anna', 'p1', 'https://login.site.net');
    expect(findLogin(db, _web('site.net', 'anna', 'p1')).same, isNull);
    expect(findLogin(db, _web('login.site.net', 'anna', 'p1')).same, sub);
  });

  test('a login without user name counts only for a single entry of the site', () {
    final e = _entry(db, 'Example', 'anna', 'p1', 'example.com');
    expect(findLogin(db, _web('example.com', '', 'p2')).other, e);
    expect(findLogin(db, _web('example.com', '', 'p1')).same, e);
    _entry(db, 'Example 2', 'bob', 'p3', 'https://example.com');
    final m = findLogin(db, _web('example.com', '', 'p2'));
    expect(m.same, isNull);
    expect(m.other, isNull);
  });

  test('an app is found by its package', () {
    final e = _entry(db, 'App', 'anna', 'p1', 'androidapp://com.x.app');
    final f = _entry(db, 'App 2', 'carl', 'p9', 'https://x.example');
    setField(f, 'KP2A_URL_1', 'androidapp://com.y.app', protected: false);
    final x = PendingLogin(userName: 'anna', password: 'p1', packageName: 'com.x.app');
    expect(findLogin(db, x).same, e);
    final y = PendingLogin(userName: 'carl', password: 'new', packageName: 'com.y.app');
    expect(findLogin(db, y).other, f);
    final z = PendingLogin(userName: 'anna', password: 'p1', packageName: 'com.z.app');
    expect(findLogin(db, z).same, isNull);
  });

  test('entries in the recycle bin do not count', () {
    final e = _entry(db, 'Example', 'anna', 'p1', 'https://example.com');
    db.meta.recycleBinEnabled = true;
    deleteItem(db, e);
    if (recycleBin(db) != null) {
      expect(findLogin(db, _web('example.com', 'anna', 'p1')).same, isNull);
    }
  });
}
