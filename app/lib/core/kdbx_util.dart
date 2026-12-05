// Helpers on the KDBX object model. They follow the rules of KeePass 2.x
// (KeePassLib) where the library has no function or a different one.
import 'package:kpasslib/kpasslib.dart';

const fTitle = 'Title';
const fUserName = 'UserName';
const fPassword = 'Password';
const fUrl = 'URL';
const fNotes = 'Notes';
const standardFields = [fTitle, fUserName, fPassword, fUrl, fNotes];

/// The current time in UTC, trimmed to seconds (the precision of the file).
KdbxTime nowUtc() {
  final n = DateTime.now().toUtc();
  return KdbxTime(DateTime.utc(n.year, n.month, n.day, n.hour, n.minute, n.second));
}

String fieldText(KdbxEntry e, String key) => e.fields[key]?.text ?? '';

bool isProtected(KdbxEntry e, String key) => e.fields[key] is ProtectedTextField;

void setField(KdbxEntry e, String key, String value, {required bool protected}) {
  e.fields[key] = KdbxTextField.fromText(text: value, protected: protected);
}

/// True when the field should be stored protected, by the database setting
/// for standard fields.
bool protectByDefault(KdbxDatabase db, String key) {
  final mp = db.meta.memoryProtection;
  return switch (key) {
    fTitle => mp.title ?? false,
    fUserName => mp.userName ?? false,
    fPassword => mp.password ?? true,
    fUrl => mp.url ?? false,
    fNotes => mp.notes ?? false,
    _ => false,
  };
}

KdbxCustomData? cloneCustomData(KdbxCustomData? c) {
  if (c == null) return null;
  final r = KdbxCustomData();
  for (final e in c.map.entries) {
    r.map[e.key] = KdbxCustomItem(value: e.value.value, modification: e.value.modification);
  }
  return r;
}

KdbxTimes cloneTimes(KdbxTimes t) => KdbxTimes.copyFrom(t);

/// A full copy of an entry with the same UUID. The library copy leaves out
/// custom data, the quality check flag and the previous parent group, so
/// they are copied here. [withHistory] copies the history entries too.
KdbxEntry cloneEntry(KdbxEntry e, {bool withHistory = false}) {
  final c = KdbxEntry.copyFrom(e, e.uuid);
  c.customData = cloneCustomData(e.customData);
  c.qualityCheck = e.qualityCheck;
  c.previousParent = e.previousParent;
  c.parent = e.parent;
  c.times = cloneTimes(e.times);
  if (withHistory) {
    c.history = e.history.map((h) => cloneEntry(h)).toList();
  } else {
    c.history = [];
  }
  return c;
}

/// KeePass PwEntry.CreateBackup and PwDatabase.MaintainBackups: adds a copy
/// of the current state to the history, then removes the oldest history
/// entries beyond the limits of the database.
void createBackup(KdbxDatabase db, KdbxEntry e) {
  e.history.add(cloneEntry(e));
  maintainHistory(db, e);
}

void maintainHistory(KdbxDatabase db, KdbxEntry e) {
  final maxItems = db.meta.historyMaxItems ?? -1;
  if (maxItems >= 0) {
    while (e.history.length > maxItems) {
      _removeOldestBackup(e);
    }
  }
  final maxSize = db.meta.historyMaxSize ?? -1;
  if (maxSize >= 0) {
    while (e.history.isNotEmpty && e.history.fold<int>(0, (s, h) => s + entrySize(db, h)) > maxSize) {
      _removeOldestBackup(e);
    }
  }
}

/// PwEntry.RemoveOldestBackup: the history entry with the oldest
/// modification time.
void _removeOldestBackup(KdbxEntry e) {
  if (e.history.isEmpty) return;
  // A missing time counts as the oldest (DateTime.MinValue in KeePass).
  int t(KdbxEntry h) => h.times.modification.time?.millisecondsSinceEpoch ?? -0x7fffffffffffffff;
  var idx = 0;
  for (var i = 1; i < e.history.length; i++) {
    if (t(e.history[i]) < t(e.history[idx])) idx = i;
  }
  e.history.removeAt(idx);
}

/// PwEntry.GetSize: the approximate memory size that KeePass uses for the
/// history size limit (64-bit references, 2 bytes per character).
int entrySize(KdbxDatabase db, KdbxEntry e) {
  var cb = 276;
  var cc = 0;
  cb += e.fields.length * 40;
  for (final f in e.fields.entries) {
    cc += f.key.length + f.value.text.length;
  }
  cb += e.binaries.length * 65;
  for (final b in e.binaries.entries) {
    cc += b.key.length;
    cb += db.binaries.getByRef(b.value)?.data.length ?? 0;
  }
  cc += (e.autoType.defaultSequence ?? '').length;
  cb += e.autoType.items.length * 24;
  for (final a in e.autoType.items) {
    cc += a.window.length + a.keystrokeSequence.length;
  }
  cb += e.history.length * 8;
  for (final h in e.history) {
    cb += entrySize(db, h);
  }
  cc += (e.overrideUrl ?? '').length;
  final tags = e.tags ?? const <String>[];
  cb += tags.length * 8;
  for (final t in tags) {
    cc += t.length;
  }
  final cd = e.customData?.map ?? const <String, KdbxCustomItem>{};
  cb += cd.length * 16;
  for (final c in cd.entries) {
    cc += c.key.length + c.value.value.length;
  }
  return cb + (cc << 1);
}

/// Sets the modification and access time to now.
void touch(KdbxItem item, {bool modified = true}) {
  final now = nowUtc();
  if (modified) item.times.modification = now;
  item.times.access = now;
}

KdbxGroup? recycleBin(KdbxDatabase db) {
  if (!db.meta.recycleBinEnabled) return null;
  final id = db.meta.recycleBinUuid;
  if (id == null || id == KdbxUuid.zero) return null;
  return db.getGroup(uuid: id);
}

bool isInGroup(KdbxItem item, KdbxGroup group) {
  for (KdbxGroup? g = item is KdbxGroup ? item : item.parent; g != null; g = g.parent) {
    if (g == group) return true;
  }
  return false;
}

/// KeePass: delete moves the item to the recycle bin. An item that is in
/// the recycle bin already, or a database without recycle bin, deletes the
/// item for good and adds deletion records for it and all items in it.
void deleteItem(KdbxDatabase db, KdbxItem item) {
  var bin = recycleBin(db);
  if (db.meta.recycleBinEnabled && bin == null) {
    bin = db.createGroup(parent: db.root, name: 'Recycle Bin', icon: KdbxIcon.trashBin);
    bin.isAutoTypeEnabled = false;
    bin.isSearchingEnabled = false;
    bin.times = KdbxTimes.fromTime(nowUtc().time);
    db.meta.recycleBinUuid = bin.uuid;
    db.meta.recycleBinChanged = nowUtc();
  }
  if (bin != null && !isInGroup(item, bin) && item != bin) {
    moveItem(item, bin);
    return;
  }
  final parent = item.parent;
  if (parent == null) return; // root
  final now = nowUtc();
  if (item is KdbxEntry) {
    parent.entries.remove(item);
    db.deletedObjects[item.uuid] = now;
  } else if (item is KdbxGroup) {
    parent.groups.remove(item);
    for (final i in item.allItems) {
      db.deletedObjects[i.uuid] = now;
    }
    if (item.uuid == db.meta.recycleBinUuid) {
      db.meta.recycleBinUuid = KdbxUuid.zero;
      db.meta.recycleBinChanged = now;
    }
  }
}

/// Moves an item to another group (KeePass: location changed time and the
/// previous parent group are set).
void moveItem(KdbxItem item, KdbxGroup target) {
  final parent = item.parent;
  if (item is KdbxGroup && (item == target || isInGroup(target, item))) {
    throw StateError('A group cannot move into itself.');
  }
  if (parent != null) {
    if (item is KdbxEntry) {
      parent.entries.remove(item);
    } else if (item is KdbxGroup) {
      parent.groups.remove(item);
    }
    item.previousParent = parent.uuid;
  }
  if (item is KdbxEntry) {
    target.entries.add(item);
  } else if (item is KdbxGroup) {
    target.groups.add(item);
  }
  item.parent = target;
  item.times.locationChange = nowUtc();
}

/// Effective "searching enabled" of a group (null inherits from the parent).
bool searchEnabled(KdbxGroup g) {
  for (KdbxGroup? x = g; x != null; x = x.parent) {
    final v = x.isSearchingEnabled;
    if (v != null) return v;
  }
  return true;
}

bool isExpired(KdbxItem item) {
  if (!item.times.expires) return false;
  final t = item.times.expiry.time;
  return t != null && t.isBefore(DateTime.now());
}

/// KeePass quick search: every word of [query] must occur (ignoring case)
/// in the title, user name, URL, notes, tags or another text field.
/// Passwords are not searched. Groups with searching off (the recycle bin)
/// are left out.
List<KdbxEntry> searchEntries(KdbxGroup root, String query) {
  final terms = query.toLowerCase().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (terms.isEmpty) return [];
  final result = <KdbxEntry>[];
  void walk(KdbxGroup g) {
    if (!searchEnabled(g)) return;
    for (final e in g.entries) {
      final hay = StringBuffer();
      for (final f in e.fields.entries) {
        if (f.key == fPassword) continue;
        hay
          ..write(f.value.text.toLowerCase())
          ..write('\n');
      }
      for (final t in e.tags ?? const <String>[]) {
        hay
          ..write(t.toLowerCase())
          ..write('\n');
      }
      final s = hay.toString();
      if (terms.every(s.contains)) result.add(e);
    }
    for (final c in g.groups) {
      walk(c);
    }
  }

  walk(root);
  return result;
}

/// The library creates some times in local time. KDBX 3.1 files store
/// times as text, and KeePass reads a time without zone as UTC, so every
/// time is converted to UTC before a save.
void normalizeTimes(KdbxDatabase db) {
  KdbxTime u(KdbxTime t) {
    final v = t.time;
    return (v == null || v.isUtc) ? t : KdbxTime(v.toUtc());
  }

  void cd(KdbxCustomData? c) {
    if (c == null) return;
    for (final i in c.map.values) {
      i.modification = u(i.modification);
    }
  }

  void times(KdbxItem i) {
    final t = i.times;
    t.creation = u(t.creation);
    t.modification = u(t.modification);
    t.access = u(t.access);
    t.expiry = u(t.expiry);
    t.locationChange = u(t.locationChange);
    cd(i.customData);
  }

  final m = db.meta;
  m.settingsChanged = u(m.settingsChanged);
  m.nameChanged = u(m.nameChanged);
  m.descriptionChanged = u(m.descriptionChanged);
  m.defaultUserChanged = u(m.defaultUserChanged);
  m.keyChanged = u(m.keyChanged);
  m.entryTemplatesGroupChanged = u(m.entryTemplatesGroupChanged);
  m.recycleBinChanged = u(m.recycleBinChanged);
  cd(m.customData);
  for (final ic in m.customIcons.values) {
    ic.modified = u(ic.modified);
  }
  for (final k in db.deletedObjects.keys.toList()) {
    db.deletedObjects[k] = u(db.deletedObjects[k]!);
  }
  for (final item in db.root.allItems) {
    times(item);
    if (item is KdbxEntry) {
      for (final h in item.history) {
        times(h);
      }
    }
  }
}
