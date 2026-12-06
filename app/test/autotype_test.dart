// The auto-type sequence of an entry and its compiled steps.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/core/autofill.dart';
import 'package:keepassmobile/core/autotype.dart';
import 'package:keepassmobile/core/kdbx_util.dart';
import 'package:kpasslib/kpasslib.dart';

Map<String, Object?> text(String v) => {'t': 'text', 'v': v};
Map<String, Object?> key(String k) => {'t': 'key', 'k': k};

void main() {
  late KdbxDatabase db;
  late KdbxEntry e;

  setUp(() {
    db = KdbxDatabase.create(
        credentials: KdbxCredentials(password: ProtectedData.fromString('x')), name: 'db');
    e = db.createEntry(parent: db.root);
    e.autoType.enabled = true;
    setField(e, fTitle, 'Example', protected: false);
    setField(e, fUserName, 'anna', protected: false);
    setField(e, fPassword, 'p+w^%~(1){}', protected: true);
    setField(e, fUrl, 'https://example.com', protected: false);
    setField(e, 'Customer No', '4711', protected: false);
  });

  test('default sequence', () {
    expect(autoTypeSequence(e), defaultAutoTypeSequence);
    expect(compileSequence(db, e), [text('anna'), key('tab'), text('p+w^%~(1){}'), key('enter')]);
    setField(e, fTitle, '<TAN>', protected: false);
    expect(autoTypeSequence(e), '{PASSWORD}');
  });

  test('sequence of the entry, then of the groups', () {
    final g = db.createGroup(parent: db.root, name: 'g');
    final sub = db.createGroup(parent: g, name: 'sub');
    final x = db.createEntry(parent: sub);
    expect(autoTypeSequence(x), defaultAutoTypeSequence);
    g.defaultAutoTypeSeq = '{PASSWORD}{ENTER}';
    expect(autoTypeSequence(x), '{PASSWORD}{ENTER}');
    sub.defaultAutoTypeSeq = '{USERNAME}';
    expect(autoTypeSequence(x), '{USERNAME}');
    x.autoType.defaultSequence = '{TITLE}';
    expect(autoTypeSequence(x), '{TITLE}');
  });

  test('auto-type switch of the entry and of the groups', () {
    final g = db.createGroup(parent: db.root, name: 'g');
    final sub = db.createGroup(parent: g, name: 'sub');
    final x = db.createEntry(parent: sub);
    x.autoType.enabled = true;
    expect(autoTypeEnabled(x), isTrue);
    g.isAutoTypeEnabled = false;
    expect(autoTypeEnabled(x), isFalse);
    expect(autoTypeOf(db, x), (seqOff, null));
    sub.isAutoTypeEnabled = true;
    expect(autoTypeEnabled(x), isTrue);
    x.autoType.enabled = false;
    expect(autoTypeEnabled(x), isFalse);
    // A missing switch counts as on (the default of KeePass).
    x.autoType.enabled = null;
    expect(autoTypeEnabled(x), isTrue);
  });

  test('keys, repeats and waits', () {
    expect(compileSequence(db, e, '{USERNAME}{TAB 2}{BS}{BKSP}{BACKSPACE}~'), [
      text('anna'),
      key('tab'),
      key('tab'),
      key('backspace'),
      key('backspace'),
      key('backspace'),
      key('enter'),
    ]);
    expect(compileSequence(db, e, '{DELAY=50}a{DELAY 1500}b{delay 99999999}'), [
      {'t': 'gap', 'ms': 50},
      text('a'),
      {'t': 'delay', 'ms': 1500},
      text('b'),
      {'t': 'delay', 'ms': 60000},
    ]);
    expect(compileSequence(db, e, '{CLEARFIELD}{USERNAME}'), [key('clear'), text('anna')]);
    expect(compileSequence(db, e, 'a{SPACE}b{SPACE 3}c'), [text('a b   c')]);
  });

  test('text, escaped characters and comments', () {
    expect(compileSequence(db, e, 'abc{+}{^}{%}{~}{(}{)}{{}{}}{[}{]}{x 3}'), [text('abc+^%~(){}[]xxx')]);
    expect(compileSequence(db, e, '{C:first the name}{USERNAME}{c: then the rest}'), [text('anna')]);
    expect(compileSequence(db, e, ''), isEmpty);
  });

  test('placeholders of the entry', () {
    expect(compileSequence(db, e, '{TITLE}/{username}/{URL}/{S:Customer No}'),
        [text('Example/anna/https://example.com/4711')]);
    final other = db.createEntry(parent: db.root);
    setField(other, fUserName, '{REF:U@T:Example}', protected: false);
    setField(other, fPassword, 'pw2', protected: true);
    expect(compileSequence(db, other, '{USERNAME}{TAB}{PASSWORD}'), [text('anna'), key('tab'), text('pw2')]);
    // An empty field types nothing.
    setField(e, fUserName, '', protected: false);
    expect(compileSequence(db, e, '{USERNAME}{TAB}{PASSWORD}'), [key('tab'), text('p+w^%~(1){}')]);
  });

  test('items that the phone does not support', () {
    for (final s in [
      '+{TAB}',
      '^a',
      '%{F4}',
      '{USERNAME}({TAB})',
      '{HOME}',
      '{F5}',
      '{VKEY 13}',
      '{APPACTIVATE Notepad}',
      '{BEEP 800 200}',
      '{PICKCHARS}',
      '{TIMEOTP}',
      '{S:No such field}',
      '{T-CONV:/{USERNAME}/Upper/}',
      '{USERNAME',
      '{}',
      '{TAB x}',
    ]) {
      expect(compileSequence(db, e, s), isNull, reason: s);
    }
    e.autoType.defaultSequence = '{USERNAME}{F5}';
    expect(autoTypeOf(db, e), (seqUnsupported, null));
  });

  test('other fields for the keyboard', () {
    setField(e, 'KP2A_URL_1', 'androidapp://com.x.app', protected: false);
    setField(e, 'AndroidApp1', 'com.y.app', protected: false);
    setField(e, 'Answer', '{USERNAME}!', protected: true);
    setField(e, 'Empty', '', protected: false);
    expect(otherFields(db, e), [
      {'name': 'URL', 'value': 'https://example.com'},
      {'name': 'Answer', 'value': 'anna!'},
      {'name': 'Customer No', 'value': '4711'},
    ]);
    // An app address in the URL field is not offered.
    setField(e, fUrl, 'androidapp://com.x.app', protected: false);
    expect(otherFields(db, e).map((f) => f['name']), ['Answer', 'Customer No']);
  });

  test('index item with sequence and fields', () {
    final items = AutofillBridge.buildIndex(db);
    expect(items, hasLength(1));
    final it = items.single;
    expect(it['hosts'], ['example.com']);
    expect(it['seq'], seqOk);
    expect(it['steps'], [text('anna'), key('tab'), text('p+w^%~(1){}'), key('enter')]);
    expect(it['fields'], [
      {'name': 'URL', 'value': 'https://example.com'},
      {'name': 'Customer No', 'value': '4711'},
    ]);
    // An entry without an address is not in the index, but it can be typed.
    final plain = db.createEntry(parent: db.root);
    plain.autoType.enabled = false;
    setField(plain, fTitle, 'Plain', protected: false);
    setField(plain, fUserName, 'bob', protected: false);
    setField(plain, fPassword, 'pw', protected: true);
    expect(AutofillBridge.buildIndex(db), hasLength(1));
    final t = AutofillBridge.itemOf(db, plain);
    expect(t['title'], 'Plain');
    expect(t['userName'], 'bob');
    expect(t['password'], 'pw');
    expect(t['seq'], seqOff);
    expect(t['steps'], isNull);
  });
}
