// Tests of the synchronize merge (KeePass 2.61.1 rules).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kpasslib/kpasslib.dart';
import 'package:keepassmobile/core/kdbx_util.dart';
import 'package:keepassmobile/core/merge.dart';

final _creds = KdbxCredentials(password: ProtectedData.fromString('t'));

KdbxTime at(int year, [int month = 1, int day = 1, int second = 0]) =>
    KdbxTime(DateTime.utc(year, month, day, 0, 0, second));

void setTimes(KdbxItem i, KdbxTime t) {
  i.times = KdbxTimes()
    ..creation = t
    ..modification = t
    ..access = t
    ..locationChange = t;
}

/// root: group1 (entry1, entry2), group2, recycle bin. All times 2010.
KdbxDatabase makeDb() {
  final db = KdbxDatabase.create(credentials: _creds, name: 'db');
  final g1 = db.createGroup(parent: db.root, name: 'group1');
  db.createGroup(parent: db.root, name: 'group2');
  for (final n in ['entry1', 'entry2']) {
    final e = db.createEntry(parent: g1);
    setField(e, fTitle, n, protected: false);
    setField(e, fUserName, 'user', protected: false);
    setField(e, fPassword, 'pw-$n', protected: true);
  }
  for (final i in db.root.allItems) {
    setTimes(i, at(2010));
  }
  db.meta.settingsChanged = at(2010);
  db.meta.nameChanged = at(2010);
  db.meta.descriptionChanged = at(2010);
  db.meta.defaultUserChanged = at(2010);
  db.meta.recycleBinChanged = at(2010);
  db.meta.entryTemplatesGroupChanged = at(2010);
  return db;
}

KdbxDatabase cloneDb(KdbxDatabase db) =>
    KdbxDatabase.fromXmlString(xmlString: db.exportToXmlString(), credentials: _creds);

KdbxGroup grp(KdbxDatabase db, String name) => db.root.allGroups.firstWhere((g) => g.name == name);

KdbxEntry? entry(KdbxDatabase db, String title) {
  for (final e in db.root.allEntries) {
    if (fieldText(e, fTitle) == title) return e;
  }
  return null;
}

KdbxEntry? entryById(KdbxDatabase db, KdbxUuid id) {
  for (final e in db.root.allEntries) {
    if (e.uuid == id) return e;
  }
  return null;
}

void sync(KdbxDatabase local, KdbxDatabase src) => Merger(local, src).synchronize();

void main() {
  group('KeePass rules (same cases as the desktop fork)', () {
    test('deletions in both directions', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final e1 = entry(src, 'entry1')!;
      final e1Id = e1.uuid;
      grp(src, 'group1').entries.remove(e1);
      src.deletedObjects[e1Id] = at(2011);
      final e2 = entry(dst, 'entry2')!;
      final e2Id = e2.uuid;
      grp(dst, 'group1').entries.remove(e2);
      dst.deletedObjects[e2Id] = at(2011);

      sync(dst, src);

      expect(entryById(dst, e1Id), isNull);
      expect(entryById(dst, e2Id), isNull);
      expect(dst.deletedObjects.containsKey(e1Id), isTrue);
      expect(dst.deletedObjects.containsKey(e2Id), isTrue);
      expect(dst.root.allEntries, isEmpty);
    });

    test('the latest deletion time is kept', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final id = KdbxUuid.random();
      dst.deletedObjects[id] = at(2010);
      src.deletedObjects[id] = at(2011);
      sync(dst, src);
      expect(dst.deletedObjects[id], at(2011));
    });

    test('an object modified at the deletion time is kept', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final e1 = entry(dst, 'entry1')!;
      src.deletedObjects[e1.uuid] = e1.times.modification;
      sync(dst, src);
      expect(entryById(dst, e1.uuid), isNotNull);
      expect(dst.deletedObjects.containsKey(e1.uuid), isFalse);
    });

    test('database properties by their own change times', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      src.meta
        ..name = 'source name'
        ..nameChanged = at(2013)
        ..description = 'source description'
        ..descriptionChanged = at(2012)
        ..defaultUser = 'source user'
        ..defaultUserChanged = at(2013)
        ..color = '#FF0000'
        ..settingsChanged = at(2013);
      dst.meta
        ..name = 'target name'
        ..nameChanged = at(2012)
        ..description = 'target description'
        ..descriptionChanged = at(2013)
        ..defaultUser = 'target user'
        ..defaultUserChanged = at(2012)
        ..color = '#00FF00'
        ..settingsChanged = at(2012);
      sync(dst, src);
      expect(dst.meta.name, 'source name');
      expect(dst.meta.nameChanged, at(2013));
      expect(dst.meta.description, 'target description');
      expect(dst.meta.descriptionChanged, at(2013));
      expect(dst.meta.defaultUser, 'source user');
      expect(dst.meta.defaultUserChanged, at(2013));
      expect(dst.meta.color, '#FF0000');
      expect(dst.meta.settingsChanged, at(2013));
    });

    test('recycle bin and entry templates group', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final g2 = grp(src, 'group2');
      src.meta
        ..recycleBinEnabled = false
        ..recycleBinUuid = g2.uuid
        ..recycleBinChanged = at(2013)
        ..entryTemplatesGroup = g2.uuid
        ..entryTemplatesGroupChanged = at(2012);
      final g1 = grp(dst, 'group1');
      dst.meta
        ..recycleBinEnabled = true
        ..recycleBinUuid = g1.uuid
        ..recycleBinChanged = at(2012)
        ..entryTemplatesGroup = g1.uuid
        ..entryTemplatesGroupChanged = at(2013);
      sync(dst, src);
      expect(dst.meta.recycleBinUuid, g2.uuid);
      expect(dst.meta.recycleBinEnabled, isFalse);
      expect(dst.meta.recycleBinChanged, at(2013));
      expect(dst.meta.entryTemplatesGroup, g1.uuid);
      expect(dst.meta.entryTemplatesGroupChanged, at(2013));
    });

    test('database custom data item by item; the trigger key stays', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      void set(KdbxDatabase db, String k, String v, KdbxTime? t) =>
          db.meta.customData.map[k] = KdbxCustomItem(value: v, modification: t);
      set(src, 'newerInSource', 'source', at(2013));
      set(dst, 'newerInSource', 'target', at(2012));
      set(src, 'newerInTarget', 'source', at(2012));
      set(dst, 'newerInTarget', 'target', at(2013));
      set(src, 'onlyInSource', 'source', at(2012));
      set(dst, 'onlyInTarget', 'target', at(2012));
      set(dst, 'KPXC_TRIGGER_KEY', 'key', at(2012));
      set(src, 'noTimeBoth', 'source', null);
      set(dst, 'noTimeBoth', 'target', null);
      sync(dst, src);
      final m = dst.meta.customData.map;
      expect(m['newerInSource']!.value, 'source');
      expect(m['newerInSource']!.modification, at(2013));
      expect(m['newerInTarget']!.value, 'target');
      expect(m['onlyInSource']!.value, 'source');
      expect(m['onlyInTarget']!.value, 'target');
      expect(m['KPXC_TRIGGER_KEY']!.value, 'key');
      // Both without time: the source wins only when its settings are newer.
      expect(m['noTimeBoth']!.value, 'target');
      expect(m['noTimeBoth']!.modification.time, isNull);
    });

    test('public custom data; the quick unlock UUID of the target is kept', () {
      List<int> dict(Map<String, String> items) {
        final out = <int>[0x00, 0x01];
        for (final e in items.entries) {
          final k = utf8.encode(e.key);
          final v = utf8.encode(e.value);
          out.add(0x18);
          out.addAll([k.length, 0, 0, 0, ...k, v.length, 0, 0, 0, ...v]);
        }
        out.add(0);
        return out;
      }

      Map<String, String> read(List<int> b) {
        final r = <String, String>{};
        var p = 2;
        while (b[p] != 0) {
          p++;
          final kl = b[p];
          final k = utf8.decode(b.sublist(p + 4, p + 4 + kl));
          p += 4 + kl;
          final vl = b[p];
          r[k] = utf8.decode(b.sublist(p + 4, p + 4 + vl));
          p += 4 + vl;
        }
        return r;
      }

      for (final sourceNewer in [true, false]) {
        final r = mergePublicCustomData(
          dict({'KPXC_PUBLIC_UUID': 'target-id', 'shared': 'target'}),
          dict({'KPXC_PUBLIC_UUID': 'source-id', 'shared': 'source', 'onlyInSource': 'source'}),
          sourceNewer,
        )!;
        final m = read(r);
        expect(m['KPXC_PUBLIC_UUID'], 'target-id');
        expect(m['shared'], sourceNewer ? 'source' : 'target');
        expect(m['onlyInSource'], 'source');
      }
    });

    test('custom icons by modification time', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final a = KdbxUuid.random(), b = KdbxUuid.random(), c = KdbxUuid.random();
      src.meta.customIcons[a] = KdbxCustomIcon(data: utf8.encode('source A'), name: 'A', modified: at(2013));
      dst.meta.customIcons[a] = KdbxCustomIcon(data: utf8.encode('target A'), name: 'A', modified: at(2012));
      src.meta.customIcons[b] = KdbxCustomIcon(data: utf8.encode('source B'), name: 'B', modified: at(2012));
      dst.meta.customIcons[b] = KdbxCustomIcon(data: utf8.encode('target B'), name: 'B', modified: at(2013));
      src.meta.customIcons[c] = KdbxCustomIcon(data: utf8.encode('source C'), name: 'C', modified: at(2012));
      sync(dst, src);
      expect(utf8.decode(dst.meta.customIcons[a]!.data), 'source A');
      expect(dst.meta.customIcons[a]!.modified, at(2013));
      expect(utf8.decode(dst.meta.customIcons[b]!.data), 'target B');
      expect(dst.meta.customIcons.containsKey(c), isTrue);
    });

    test('custom icon deletion and the references to it', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final deleted = KdbxUuid.random(), kept = KdbxUuid.random();
      dst.meta.customIcons[deleted] = KdbxCustomIcon(data: [1], name: 'D', modified: at(2012));
      dst.meta.customIcons[kept] = KdbxCustomIcon(data: [2], name: 'K', modified: at(2014));
      final e1 = entry(dst, 'entry1')!;
      e1.customIcon = deleted;
      src.deletedObjects[deleted] = at(2013);
      src.deletedObjects[kept] = at(2013);
      sync(dst, src);
      expect(dst.meta.customIcons.containsKey(deleted), isFalse);
      expect(dst.deletedObjects.containsKey(deleted), isTrue);
      expect(dst.meta.customIcons.containsKey(kept), isTrue);
      expect(dst.deletedObjects.containsKey(kept), isFalse);
      expect(e1.customIcon, isNull);
      expect(e1.times.modification, at(2010));
    });

    test('a newer source group copies all its properties but not its location', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final tg = grp(dst, 'group1');
      final sg = grp(src, 'group1');
      sg
        ..name = 'renamed'
        ..notes = 'notes'
        ..tags = ['tag1', 'tag2']
        ..defaultAutoTypeSeq = '{USERNAME}'
        ..isAutoTypeEnabled = false
        ..isSearchingEnabled = false
        ..customData = (KdbxCustomData()..map['groupKey'] = KdbxCustomItem(value: 'groupValue'));
      sg.times.modification = at(2011);
      sg.times.locationChange = at(2011);
      sync(dst, src);
      expect(tg.name, 'renamed');
      expect(tg.notes, 'notes');
      expect(tg.tags, ['tag1', 'tag2']);
      expect(tg.defaultAutoTypeSeq, '{USERNAME}');
      expect(tg.isAutoTypeEnabled, isFalse);
      expect(tg.isSearchingEnabled, isFalse);
      expect(tg.customData!.map['groupKey']!.value, 'groupValue');
      expect(tg.times.modification, at(2011));
      // Same parent in both: the location time is the newer one of both
      // (MergeInLocationChanged), the parent stays.
      expect(tg.parent, dst.root);
    });

    test('an older source group does not change the target group', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final sg = grp(src, 'group1');
      sg.name = 'old name';
      sg.times.modification = at(2000);
      sync(dst, src);
      expect(dst.root.allGroups.any((g) => g.name == 'group1'), isTrue);
      expect(dst.root.allGroups.any((g) => g.name == 'old name'), isFalse);
    });
  });

  group('synchronize scenarios', () {
    test('entry changed on both sides: the newer wins, both states are in the history', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final d = entry(dst, 'entry1')!;
      final s = entryById(src, d.uuid)!;
      createBackup(dst, d);
      setField(d, fPassword, 'local change', protected: true);
      d.times.modification = at(2011);
      createBackup(src, s);
      setField(s, fPassword, 'remote change', protected: true);
      s.times.modification = at(2012);

      sync(dst, src);

      expect(fieldText(d, fPassword), 'remote change');
      expect(d.times.modification, at(2012));
      final hist = d.history.map((h) => fieldText(h, fPassword)).toList();
      expect(hist, ['pw-entry1', 'local change']);
      expect(d.history.map((h) => h.times.modification).toList(), [at(2010), at(2011)]);
    });

    test('an unchanged entry gets no history', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      sync(dst, src);
      for (final e in dst.root.allEntries) {
        expect(e.history, isEmpty);
      }
    });

    test('a move with a newer location time is applied, an older one is not', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final s1 = entry(src, 'entry1')!;
      moveItem(s1, grp(src, 'group2'));
      s1.times.locationChange = at(2011);
      final d2 = entry(dst, 'entry2')!;
      final s2 = entryById(src, d2.uuid)!;
      moveItem(s2, grp(src, 'group2'));
      s2.times.locationChange = at(2011);
      moveItem(d2, dst.root);
      d2.times.locationChange = at(2012);

      sync(dst, src);

      expect(entry(dst, 'entry1')!.parent!.name, 'group2');
      expect(entry(dst, 'entry2')!.parent, dst.root);
    });

    test('a new entry goes to the same position as in the source', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final g1 = grp(src, 'group1');
      final n = src.createEntry(parent: g1);
      setField(n, fTitle, 'new', protected: false);
      setTimes(n, at(2011));
      // Move the new entry between entry1 and entry2.
      g1.entries
        ..remove(n)
        ..insert(1, n);

      sync(dst, src);

      expect(grp(dst, 'group1').entries.map((e) => fieldText(e, fTitle)).toList(), ['entry1', 'new', 'entry2']);
    });

    test('a deleted group that holds a new entry is kept', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final g2 = grp(dst, 'group2');
      src.deletedObjects[g2.uuid] = at(2011);
      src.root.groups.removeWhere((g) => g.uuid == g2.uuid);
      final n = dst.createEntry(parent: g2);
      setField(n, fTitle, 'new local', protected: false);
      setTimes(n, at(2012));

      sync(dst, src);

      expect(dst.root.allGroups.any((g) => g.uuid == g2.uuid), isTrue);
      expect(dst.deletedObjects.containsKey(g2.uuid), isFalse);
    });

    test('attachments of a new entry go into the local attachment pool', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      // A different attachment at id 0 of the local pool, to catch id reuse.
      final de = entry(dst, 'entry2')!;
      de.binaries['local.txt'] = dst.binaries.add(PlainBinary(data: utf8.encode('local data'), compressed: false));
      de.times.modification = at(2011);
      final n = src.createEntry(parent: src.root);
      setField(n, fTitle, 'with file', protected: false);
      setTimes(n, at(2011));
      n.binaries['remote.txt'] = src.binaries.add(PlainBinary(data: utf8.encode('remote data'), compressed: false));

      sync(dst, src);

      final m = entry(dst, 'with file')!;
      expect(utf8.decode(dst.binaries.getByRef(m.binaries['remote.txt']!)!.data), 'remote data');
      expect(utf8.decode(dst.binaries.getByRef(de.binaries['local.txt']!)!.data), 'local data');
    });

    test('both directions give the same entries', () {
      final a = makeDb();
      final b = cloneDb(a);
      final ea = entry(a, 'entry1')!;
      createBackup(a, ea);
      setField(ea, fNotes, 'from A', protected: false);
      ea.times.modification = at(2011);
      final nb = b.createEntry(parent: grp(b, 'group2'));
      setField(nb, fTitle, 'only in B', protected: false);
      setTimes(nb, at(2012));
      final eb2 = entry(b, 'entry2')!;
      grp(b, 'group1').entries.remove(eb2);
      b.deletedObjects[eb2.uuid] = at(2013);

      final a2 = cloneDb(a), b2 = cloneDb(b);
      sync(a2, b);
      sync(b2, a);

      String snapshot(KdbxDatabase db) {
        final rows = db.root.allEntries
            .map((e) => '${e.uuid.string}|${e.parent!.name}|${fieldText(e, fTitle)}|${fieldText(e, fNotes)}'
                '|${e.history.length}')
            .toList()
          ..sort();
        return rows.join('\n');
      }

      expect(snapshot(a2), snapshot(b2));
      expect(entry(a2, 'entry2'), isNull);
      expect(fieldText(entry(a2, 'entry1')!, fNotes), 'from A');
      expect(entry(a2, 'only in B'), isNotNull);
    });

    test('a second synchronize changes nothing', () {
      final dst = makeDb();
      final src = cloneDb(dst);
      final s = entry(src, 'entry1')!;
      createBackup(src, s);
      setField(s, fUserName, 'changed', protected: false);
      s.times.modification = at(2011);
      sync(dst, src);
      final first = dst.exportToXmlString();
      sync(dst, src);
      expect(dst.exportToXmlString(), first);
    });
  });
}
