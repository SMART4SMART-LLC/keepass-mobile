// Synchronize merge: the rules of KeePass 2.61.1, PwDatabase.MergeIn with
// the method Synchronize (KeePassLib/PwDatabase.cs), translated to Dart for
// the object model of the KDBX library. The structure and the names follow
// the original, so that the two can be compared function by function.
//
// One difference from KeePass, as in the desktop fork: the public custom
// data item KPXC_PUBLIC_UUID is never taken from the other database.
import 'dart:convert';
import 'dart:typed_data';

import 'package:kpasslib/kpasslib.dart';
// The public custom data type is not exported by the package.
// ignore: implementation_imports
import 'package:kpasslib/src/utils/parameters_map.dart';
// ignore: implementation_imports
import 'package:kpasslib/src/kdbx/kdbx_autotype.dart';

import 'kdbx_util.dart';

const publicUuidKey = 'KPXC_PUBLIC_UUID';

// ---------------------------------------------------------------- times

/// Seconds since 0001-01-01 (the precision of the file). A missing time is
/// the smallest value, as DateTime.MinValue in KeePass.
int _secs(KdbxTime t) {
  final v = t.time;
  if (v == null) return 0;
  return (v.toUtc().millisecondsSinceEpoch / 1000).floor() + 62135596800;
}

/// KeePass 1.x stores 2999-12-28 23:59:59 for "unknown" (TimeUtil.Compare).
bool _isUnknown(KdbxTime t) {
  final v = t.time?.toUtc();
  if (v == null) return false;
  return v.year == 2999 && v.month == 12 && v.day >= 27 && v.day <= 29 && v.minute == 59 && v.second == 59;
}

/// TimeUtil.Compare(a, b, bUnkIsPast: true).
int compareTime(KdbxTime a, KdbxTime b) {
  final ua = _isUnknown(a), ub = _isUnknown(b);
  if (ua) return ub ? 0 : -1;
  if (ub) return 1;
  return _secs(a).compareTo(_secs(b));
}

/// Plain comparison (DateTime operators in KeePass).
int _rawCompare(KdbxTime a, KdbxTime b) => _secs(a).compareTo(_secs(b));

// ---------------------------------------------------------------- pool

/// PwObjectPoolEx: IDs in tree order, with holes between blocks, so that
/// consecutive objects of one group have consecutive IDs.
class _Pool {
  _Pool(KdbxGroup root) {
    var free = 2; // 0 = "not found", 1 is a hole
    _ids[root.uuid] = free;
    _items[free] = root;
    free += 2;
    _addGroupRec(root, free);
  }

  final _ids = <KdbxUuid, int>{};
  final _items = <int, KdbxItem>{};

  int _addGroupRec(KdbxGroup g, int free) {
    var id = free;
    for (final e in g.entries) {
      _ids[e.uuid] = id;
      _items[id] = e;
      id++;
    }
    id++;
    for (final s in g.groups) {
      _ids[s.uuid] = id;
      _items[id] = s;
      id++;
    }
    id++;
    for (final s in g.groups) {
      id = _addGroupRec(s, id);
    }
    return id;
  }

  int idOf(KdbxUuid u) => _ids[u] ?? 0;
  KdbxItem? byUuid(KdbxUuid u) {
    final id = _ids[u];
    return id == null ? null : _items[id];
  }

  KdbxItem? byId(int id) => _items[id];
}

class _Block<T extends KdbxItem> {
  final items = <T>[];
  KdbxTime location = KdbxTime();
  _Pool? pool;

  T? get primary => items.isEmpty ? null : items.first;

  void add(T t, KdbxTime loc, _Pool? p) {
    items.add(t);
    if (_rawCompare(loc, location) > 0) {
      location = loc;
      pool = p;
    }
  }
}

// ---------------------------------------------------------------- tree helpers

KdbxGroup? findGroup(KdbxGroup g, KdbxUuid u) {
  if (g.uuid == u) return g;
  for (final s in g.groups) {
    final r = findGroup(s, u);
    if (r != null) return r;
  }
  return null;
}

/// PwGroup.IsContainedIn: true when [container] is an ancestor of [g].
bool _isContainedIn(KdbxGroup g, KdbxGroup container) {
  for (var p = g.parent; p != null; p = p.parent) {
    if (p == container) return true;
  }
  return false;
}

/// PwGroup.GetGroups(true): direct subgroups first, then the subgroups of
/// each of them.
List<KdbxGroup> _getGroupsRecursive(KdbxGroup g) {
  final l = [...g.groups];
  for (final s in g.groups) {
    l.addAll(_getGroupsRecursive(s));
  }
  return l;
}

/// PwGroup.GetEntries(true).
List<KdbxEntry> _getEntriesRecursive(KdbxGroup g) {
  final l = <KdbxEntry>[...g.entries];
  void walk(KdbxGroup x) {
    for (final s in x.groups) {
      l.addAll(s.entries);
      walk(s);
    }
  }

  walk(g);
  return l;
}

/// PwGroup.TraverseTree(PreOrder, gh, eh) without the start group itself.
void _preOrder(KdbxGroup g, void Function(KdbxGroup)? gh, void Function(KdbxEntry)? eh) {
  if (eh != null) {
    for (final e in [...g.entries]) {
      eh(e);
    }
  }
  for (final s in [...g.groups]) {
    gh?.call(s);
    _preOrder(s, gh, eh);
  }
}

// ---------------------------------------------------------------- comparisons

List<String> _normTags(List<String>? t) {
  final s = <String>{};
  for (final x in t ?? const <String>[]) {
    final v = x.trim();
    if (v.isNotEmpty) s.add(v);
  }
  return s.toList()..sort();
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// StringDictionaryEx.Equals: same items, and the same item times (floor to
/// seconds) for the items that have one.
bool _customDataEq(KdbxCustomData? a, KdbxCustomData? b) {
  final ma = a?.map ?? const <String, KdbxCustomItem>{};
  final mb = b?.map ?? const <String, KdbxCustomItem>{};
  if (ma.length != mb.length) return false;
  for (final e in mb.entries) {
    final x = ma[e.key];
    if (x == null || x.value != e.value.value) return false;
  }
  final ta = ma.values.where((i) => i.modification.time != null).length;
  final tb = mb.values.where((i) => i.modification.time != null).length;
  if (ta != tb) return false;
  for (final e in mb.entries) {
    if (e.value.modification.time == null) continue;
    final x = ma[e.key]!;
    if (x.modification.time == null || _secs(x.modification) != _secs(e.value.modification)) return false;
  }
  return true;
}

bool _autoTypeEq(KdbxAutoType a, KdbxAutoType b) {
  if ((a.enabled ?? true) != (b.enabled ?? true)) return false;
  if (a.obfuscation != b.obfuscation) return false;
  if ((a.defaultSequence ?? '') != (b.defaultSequence ?? '')) return false;
  return _listEq(a.items, b.items);
}

class _Cmp {
  static const ignoreParentGroup = 1;
  static const ignoreLastAccess = 2;
  static const ignoreHistory = 4;
  static const nullEmptyEquivStd = 8;
  static const ignoreLastMod = 16;
}

/// PwEntry.EqualsEntry. [da] and [db] are the databases of [a] and [b] (for
/// the attachment data). String protection flags are not compared
/// (MemProtCmpMode.None).
bool equalsEntry(KdbxEntry a, KdbxDatabase da, KdbxEntry b, KdbxDatabase db, int opt) {
  final neEqStd = opt & _Cmp.nullEmptyEquivStd != 0;
  final ignoreLastAccess = opt & _Cmp.ignoreLastAccess != 0;
  final ignoreLastMod = opt & _Cmp.ignoreLastMod != 0;
  if (a.uuid != b.uuid) return false;
  if (opt & _Cmp.ignoreParentGroup == 0) {
    if (a.parent != b.parent) return false;
    if (!ignoreLastMod && _secs(a.times.locationChange) != _secs(b.times.locationChange)) return false;
    if ((a.previousParent ?? KdbxUuid.zero) != (b.previousParent ?? KdbxUuid.zero)) return false;
  }
  // Strings
  final keys = {...a.fields.keys, ...b.fields.keys};
  for (final k in keys) {
    final va = a.fields[k]?.text;
    final vb = b.fields[k]?.text;
    if (va == vb) continue;
    if (neEqStd && standardFields.contains(k) && (va ?? '') == (vb ?? '')) continue;
    return false;
  }
  // Binaries (by content)
  if (a.binaries.length != b.binaries.length) return false;
  for (final e in a.binaries.entries) {
    final rb = b.binaries[e.key];
    if (rb == null) return false;
    final xa = da.binaries.getByRef(e.value);
    final xb = db.binaries.getByRef(rb);
    if (xa == null || xb == null) {
      if (xa != xb) return false;
    } else if (xa.hash != xb.hash) {
      return false;
    }
  }
  if (!_autoTypeEq(a.autoType, b.autoType)) return false;
  if (opt & _Cmp.ignoreHistory == 0) {
    if (a.history.length != b.history.length) return false;
    var sub = _Cmp.ignoreParentGroup;
    if (neEqStd) sub |= _Cmp.nullEmptyEquivStd;
    if (ignoreLastMod) sub |= _Cmp.ignoreLastMod;
    if (ignoreLastAccess) sub |= _Cmp.ignoreLastAccess;
    for (var i = 0; i < b.history.length; i++) {
      if (!equalsEntry(a.history[i], da, b.history[i], db, sub)) return false;
    }
  }
  if (a.icon != b.icon) return false;
  if ((a.customIcon ?? KdbxUuid.zero) != (b.customIcon ?? KdbxUuid.zero)) return false;
  if ((a.foreground ?? '') != (b.foreground ?? '')) return false;
  if ((a.background ?? '') != (b.background ?? '')) return false;
  if (_secs(a.times.creation) != _secs(b.times.creation)) return false;
  if (!ignoreLastMod && _secs(a.times.modification) != _secs(b.times.modification)) return false;
  if (!ignoreLastAccess && _secs(a.times.access) != _secs(b.times.access)) return false;
  if (_secs(a.times.expiry) != _secs(b.times.expiry)) return false;
  if (a.times.expires != b.times.expires) return false;
  if (!ignoreLastAccess && a.times.usageCount != b.times.usageCount) return false;
  if ((a.overrideUrl ?? '') != (b.overrideUrl ?? '')) return false;
  if ((a.qualityCheck ?? true) != (b.qualityCheck ?? true)) return false;
  if (!_listEq(_normTags(a.tags), _normTags(b.tags))) return false;
  if (!_customDataEq(a.customData, b.customData)) return false;
  return true;
}

/// PwEntry.HasBackupOfData.
bool _hasBackupOfData(KdbxEntry e, KdbxDatabase de, KdbxEntry data, KdbxDatabase dd,
    {required bool ignoreLastMod, required bool ignoreLastAccess}) {
  var opt = _Cmp.ignoreParentGroup | _Cmp.ignoreHistory | _Cmp.nullEmptyEquivStd;
  if (ignoreLastMod) opt |= _Cmp.ignoreLastMod;
  if (ignoreLastAccess) opt |= _Cmp.ignoreLastAccess;
  for (final h in e.history) {
    if (equalsEntry(h, de, data, dd, opt)) return true;
  }
  return false;
}

// ---------------------------------------------------------------- copies

class Merger {
  Merger(this.local, this.src);

  final KdbxDatabase local;
  final KdbxDatabase src;

  /// Attachment references of [from] (in database [fromDb]) as references
  /// into the attachment pool of the local database.
  Map<String, BinaryReference> _binaries(Map<String, BinaryReference> from, KdbxDatabase fromDb) {
    final r = <String, BinaryReference>{};
    for (final e in from.entries) {
      if (identical(fromDb, local)) {
        r[e.key] = BinaryReference(e.value.id);
        continue;
      }
      final data = fromDb.binaries.getByRef(e.value);
      if (data != null) r[e.key] = local.binaries.add(data);
    }
    return r;
  }

  /// PwEntry.CloneDeep of an entry of [fromDb], for the local database.
  KdbxEntry _cloneDeep(KdbxEntry e, KdbxDatabase fromDb) {
    final c = cloneEntry(e, withHistory: false);
    c.binaries = _binaries(e.binaries, fromDb);
    c.history = e.history.map((h) => _cloneDeep(h, fromDb)).toList();
    c.parent = null;
    return c;
  }

  /// PwEntry.AssignProperties(peTemplate, bOnlyIfNewer, bIncludeHistory,
  /// bAssignLocationChanged). [t] is an entry of [tDb].
  void assignEntry(KdbxEntry e, KdbxEntry t, KdbxDatabase tDb,
      {required bool onlyIfNewer, required bool includeHistory, required bool assignLocation}) {
    if (onlyIfNewer && compareTime(t.times.modification, e.times.modification) < 0) return;
    if (assignLocation) {
      e.previousParent = t.previousParent;
      e.times.locationChange = t.times.locationChange;
    }
    e.fields = t.fields.map((k, v) => MapEntry(k, KdbxTextField.copyFrom(v)));
    e.binaries = _binaries(t.binaries, tDb);
    e.autoType = KdbxAutoType.copyFrom(t.autoType);
    if (includeHistory) e.history = t.history.map((h) => _cloneDeep(h, tDb)).toList();
    e.icon = t.icon;
    e.customIcon = t.customIcon;
    e.foreground = t.foreground;
    e.background = t.background;
    e.times.creation = t.times.creation;
    e.times.modification = t.times.modification;
    e.times.access = t.times.access;
    e.times.expiry = t.times.expiry;
    e.times.expires = t.times.expires;
    e.times.usageCount = t.times.usageCount;
    e.overrideUrl = t.overrideUrl;
    e.qualityCheck = t.qualityCheck;
    e.tags = t.tags == null ? null : List.of(t.tags!);
    e.customData = cloneCustomData(t.customData);
  }

  /// PwGroup.AssignProperties(pgTemplate, bOnlyIfNewer, bAssignLocationChanged).
  void assignGroup(KdbxGroup g, KdbxGroup t, {required bool onlyIfNewer, required bool assignLocation}) {
    if (onlyIfNewer && compareTime(t.times.modification, g.times.modification) < 0) return;
    if (assignLocation) {
      g.previousParent = t.previousParent;
      g.times.locationChange = t.times.locationChange;
    }
    g.name = t.name;
    g.notes = t.notes;
    g.icon = t.icon;
    g.customIcon = t.customIcon;
    g.times.creation = t.times.creation;
    g.times.modification = t.times.modification;
    g.times.access = t.times.access;
    g.times.expiry = t.times.expiry;
    g.times.expires = t.times.expires;
    g.times.usageCount = t.times.usageCount;
    g.defaultAutoTypeSeq = t.defaultAutoTypeSeq;
    g.isAutoTypeEnabled = t.isAutoTypeEnabled;
    g.isSearchingEnabled = t.isSearchingEnabled;
    g.lastTopVisibleEntry = t.lastTopVisibleEntry;
    g.tags = t.tags == null ? null : List.of(t.tags!);
    g.customData = cloneCustomData(t.customData);
  }

  // -------------------------------------------------------------- MergeIn

  /// PwDatabase.MergeIn(pdSource, PwMergeMethod.Synchronize).
  void synchronize() {
    final ppOrg = _Pool(local.root);
    final ppSrc = _Pool(src.root);

    void ghSrc(KdbxGroup pg) {
      final pgLocal = findGroup(local.root, pg.uuid);
      if (pgLocal == null) {
        final srcParent = pg.parent;
        KdbxGroup container;
        if (srcParent == null || srcParent == src.root) {
          container = local.root;
        } else {
          container = findGroup(local.root, srcParent.uuid) ?? local.root;
        }
        final pgNew = KdbxGroup.create(name: pg.name, icon: pg.icon, id: pg.uuid, parent: container);
        assignGroup(pgNew, pg, onlyIfNewer: false, assignLocation: true);
        _insertAtBestPos<KdbxGroup>(container.groups, pgNew, ppSrc);
        pgNew.parent = container;
      } else {
        assignGroup(pgLocal, pg, onlyIfNewer: true, assignLocation: false);
      }
    }

    void ehSrc(KdbxEntry pe) {
      final o = ppOrg.byUuid(pe.uuid);
      final peLocal = o is KdbxEntry ? o : null;
      if (peLocal == null) {
        final srcParent = pe.parent;
        final container = (srcParent == null || srcParent == src.root)
            ? local.root
            : (findGroup(local.root, srcParent.uuid) ?? local.root);
        final peNew = cloneEntry(pe);
        assignEntry(peNew, pe, src, onlyIfNewer: false, includeHistory: true, assignLocation: true);
        _insertAtBestPos<KdbxEntry>(container.entries, peNew, ppSrc);
        peNew.parent = container;
      } else {
        const cmpOpt =
            _Cmp.ignoreParentGroup | _Cmp.ignoreLastAccess | _Cmp.ignoreHistory | _Cmp.nullEmptyEquivStd;
        final equals = equalsEntry(peLocal, local, pe, src, cmpOpt);

        var orgBackup = !equals;
        orgBackup &= compareTime(pe.times.modification, peLocal.times.modification) > 0;
        orgBackup &= !_hasBackupOfData(pe, src, peLocal, local, ignoreLastMod: false, ignoreLastAccess: true);
        if (orgBackup) peLocal.history.add(_cloneDeep(peLocal, local)..history = []);

        var srcBackup = !equals;
        srcBackup &= compareTime(peLocal.times.modification, pe.times.modification) > 0;
        srcBackup &= !_hasBackupOfData(peLocal, local, pe, src, ignoreLastMod: false, ignoreLastAccess: true);
        // The backup goes into the source entry (of the source database).
        if (srcBackup) pe.history.add(cloneEntry(pe)..history = []);

        assignEntry(peLocal, pe, src, onlyIfNewer: true, includeHistory: false, assignLocation: false);
        _mergeEntryHistory(peLocal, pe);
      }
    }

    ghSrc(src.root);
    _preOrder(src.root, ghSrc, ehSrc);

    _relocateGroups(ppOrg, ppSrc);
    _relocateEntries(ppOrg, ppSrc);
    _reorderObjects(local.root, ppOrg, ppSrc);
    _mergeInLocationChanged(local.root, ppOrg, ppSrc);

    // Delete after relocating (relocating can empty groups that are marked
    // for deletion).
    final dDel = local.deletedObjects; // one record per UUID
    _mergeInDeletionInfo(src.deletedObjects, dDel);
    _applyDeletions(local.root, dDel);

    _mergeInDbProperties();
    _mergeInCustomIcons(dDel);

    for (final e in _getEntriesRecursive(local.root)) {
      maintainHistory(local, e);
    }
  }

  // -------------------------------------------------------------- history

  void _mergeEntryHistory(KdbxEntry pe, KdbxEntry peSource) {
    if (pe.history.length == peSource.history.length) {
      var equal = true;
      for (var i = 0; i < pe.history.length; i++) {
        if (_secs(pe.history[i].times.modification) != _secs(peSource.history[i].times.modification)) {
          equal = false;
          break;
        }
      }
      if (equal) return;
    }
    final dict = <int, KdbxEntry>{};
    for (final h in pe.history) {
      dict[_secs(h.times.modification)] = h;
    }
    for (final h in peSource.history) {
      final t = _secs(h.times.modification);
      if (!dict.containsKey(t)) dict[t] = _cloneDeep(h, src);
    }
    final keys = dict.keys.toList()..sort();
    pe.history = [for (final k in keys) dict[k]!];
  }

  // -------------------------------------------------------------- relocation

  void _relocateGroups(_Pool ppOrg, _Pool ppSrc) {
    for (final pg in _getGroupsRecursive(local.root)) {
      final ptOrg = ppOrg.byUuid(pg.uuid);
      if (ptOrg == null) continue;
      final ptSrc = ppSrc.byUuid(pg.uuid);
      if (ptSrc == null) continue;
      final pgOrgParent = ptOrg.parent;
      if (pgOrgParent == null) continue;
      final pgSrcParent = ptSrc.parent;
      if (pgSrcParent == null) continue;
      if (pgOrgParent.uuid == pgSrcParent.uuid) continue;
      if (_rawCompare(ptSrc.times.locationChange, ptOrg.times.locationChange) > 0) {
        final pgLocal = findGroup(local.root, pgSrcParent.uuid);
        if (pgLocal == null) continue;
        if (pgLocal == pg || _isContainedIn(pgLocal, pg)) continue;
        pg.parent!.groups.remove(pg);
        _insertAtBestPos<KdbxGroup>(pgLocal.groups, pg, ppSrc);
        pg.parent = pgLocal;
      }
    }
  }

  void _relocateEntries(_Pool ppOrg, _Pool ppSrc) {
    for (final pe in _getEntriesRecursive(local.root)) {
      final ptOrg = ppOrg.byUuid(pe.uuid);
      if (ptOrg == null) continue;
      final ptSrc = ppSrc.byUuid(pe.uuid);
      if (ptSrc == null) continue;
      final pgOrg = ptOrg.parent;
      final pgSrc = ptSrc.parent;
      if (pgOrg == null || pgSrc == null) continue;
      if (pgOrg.uuid == pgSrc.uuid) continue;
      if (_rawCompare(ptSrc.times.locationChange, ptOrg.times.locationChange) > 0) {
        final pgLocal = findGroup(local.root, pgSrc.uuid);
        if (pgLocal == null) continue;
        pe.parent!.entries.remove(pe);
        _insertAtBestPos<KdbxEntry>(pgLocal.entries, pe, ppSrc);
        pe.parent = pgLocal;
      }
    }
  }

  void _reorderObjects(KdbxGroup pg, _Pool ppOrg, _Pool ppSrc) {
    _reorderObjectList<KdbxGroup>(pg.groups, ppOrg, ppSrc);
    _reorderObjectList<KdbxEntry>(pg.entries, ppOrg, ppSrc);
    for (final s in pg.groups) {
      _reorderObjects(s, ppOrg, ppSrc);
    }
  }

  void _reorderObjectList<T extends KdbxItem>(List<T> items, _Pool ppOrg, _Pool ppSrc) {
    final blocks = _partitionConsec<T>(items, ppOrg, ppSrc);
    if (blocks.length <= 1) return;

    final toDo = <(int, int)>[(0, blocks.length - 1)];
    while (toDo.isNotEmpty) {
      final (lo, hi) = toDo.removeAt(0);
      if (lo >= hi) continue;

      final (iPivot, pool) = _findLocationChangedPivot(blocks, lo, hi);
      final bPivot = blocks[iPivot];
      final tPivot = bPivot.primary;
      final pPool = pool ?? ppSrc;
      if (tPivot == null) continue;
      final idPivot = pPool.idOf(tPivot.uuid);
      if (idPivot == 0) continue;

      final before = <_Block<T>>[];
      final after = <_Block<T>>[];
      var isBefore = true;
      for (var i = lo; i <= hi; i++) {
        if (i == iPivot) {
          isBefore = false;
          continue;
        }
        final b = blocks[i];
        final t = b.primary;
        if (t != null) {
          final idB = pPool.idOf(t.uuid);
          if (idB > 0) {
            (idB < idPivot ? before : after).add(b);
            continue;
          }
        }
        (isBefore ? before : after).add(b);
      }

      var j = lo;
      for (final b in before) {
        blocks[j++] = b;
      }
      final iNewPivot = j;
      blocks[j++] = bPivot;
      for (final b in after) {
        blocks[j++] = b;
      }

      if (iNewPivot - 1 > lo) toDo.add((lo, iNewPivot - 1));
      if (iNewPivot + 1 < hi) toDo.add((iNewPivot + 1, hi));
    }

    var u = 0;
    for (final b in blocks) {
      for (final t in b.items) {
        items[u++] = t;
      }
    }
  }

  List<_Block<T>> _partitionConsec<T extends KdbxItem>(List<T> items, _Pool ppOrg, _Pool ppSrc) {
    final blocks = <_Block<T>>[];
    final itemUuids = {for (final t in items) t.uuid};
    final n = items.length;
    for (var u = 0; u < n; u++) {
      final t = items[u];
      final b = _Block<T>();
      final (loc, _, pool) = _getBestPool(t, ppOrg, ppSrc);
      b.add(t, loc, pool);
      blocks.add(b);

      var idOrg = ppOrg.idOf(t.uuid);
      var idSrc = ppSrc.idOf(t.uuid);
      if (idOrg == 0 || idSrc == 0) continue;

      for (var x = u + 1; x < n; x++) {
        final tNext = items[x];

        var idOrgNext = idOrg + 1;
        while (true) {
          final p = ppOrg.byId(idOrgNext);
          if (p == null) {
            idOrgNext = 0;
            break;
          }
          if (p.uuid == tNext.uuid) break;
          if (itemUuids.contains(p.uuid)) {
            idOrgNext = 0;
            break;
          }
          idOrgNext++;
        }
        if (idOrgNext == 0) break;

        var idSrcNext = idSrc + 1;
        while (true) {
          final p = ppSrc.byId(idSrcNext);
          if (p == null) {
            idSrcNext = 0;
            break;
          }
          if (p.uuid == tNext.uuid) break;
          if (itemUuids.contains(p.uuid)) {
            idSrcNext = 0;
            break;
          }
          idSrcNext++;
        }
        if (idSrcNext == 0) break;

        final (locN, _, poolN) = _getBestPool(tNext, ppOrg, ppSrc);
        b.add(tNext, locN, poolN);
        u++;
        idOrg = idOrgNext;
        idSrc = idSrcNext;
      }
    }
    return blocks;
  }

  /// GetBestPool: location changed time, previous parent group and pool of
  /// the side with the newer location change.
  (KdbxTime, KdbxUuid?, _Pool?) _getBestPool(KdbxItem t, _Pool ppOrg, _Pool ppSrc) {
    _Pool? p;
    var loc = KdbxTime();
    KdbxUuid? prev;
    final ptOrg = ppOrg.byUuid(t.uuid);
    if (ptOrg != null) {
      loc = ptOrg.times.locationChange;
      prev = ptOrg.previousParent;
      p = ppOrg;
    }
    final ptSrc = ppSrc.byUuid(t.uuid);
    if (ptSrc != null && _rawCompare(ptSrc.times.locationChange, loc) > 0) {
      loc = ptSrc.times.locationChange;
      prev = ptSrc.previousParent;
      p = ppSrc;
    }
    return (loc, prev, p);
  }

  (int, _Pool?) _findLocationChangedPivot<T extends KdbxItem>(List<_Block<T>> blocks, int lo, int hi) {
    _Pool? pool;
    var iMax = lo;
    var dtMax = KdbxTime();
    for (var i = lo; i <= hi; i++) {
      final b = blocks[i];
      if (_rawCompare(b.location, dtMax) > 0) {
        iMax = i;
        dtMax = b.location;
        pool = b.pool;
      }
    }
    return (iMax, pool);
  }

  void _mergeInLocationChanged(KdbxGroup root, _Pool ppOrg, _Pool ppSrc) {
    void set(KdbxItem i) {
      final (loc, prev, pool) = _getBestPool(i, ppOrg, ppSrc);
      if (pool != null) {
        i.times.locationChange = loc;
        i.previousParent = prev;
      }
    }

    set(root);
    _preOrder(root, set, set);
  }

  /// InsertObjectAtBestPos: before the next object (in source order) that
  /// the list has, else after the previous one, else at the end.
  void _insertAtBestPos<T extends KdbxItem>(List<T> items, T tNew, _Pool ppSrc) {
    final idSrc = ppSrc.idOf(tNew.uuid);
    if (idSrc == 0) {
      items.add(tNew);
      return;
    }
    const offset = 2;
    final dOrg = <KdbxUuid, int>{};
    for (var u = 0; u < items.length; u++) {
      dOrg[items[u].uuid] = offset + u;
    }

    var idSrcNext = idSrc + 1;
    var idOrgNext = 0;
    while (true) {
      final p = ppSrc.byId(idSrcNext);
      if (p == null) break;
      final v = dOrg[p.uuid];
      if (v != null) {
        idOrgNext = v;
        break;
      }
      idSrcNext++;
    }
    if (idOrgNext != 0) {
      items.insert(idOrgNext - offset, tNew);
      return;
    }

    var idSrcPrev = idSrc - 1;
    var idOrgPrev = 0;
    while (true) {
      final p = ppSrc.byId(idSrcPrev);
      if (p == null) break;
      final v = dOrg[p.uuid];
      if (v != null) {
        idOrgPrev = v;
        break;
      }
      idSrcPrev--;
    }
    if (idOrgPrev != 0) {
      items.insert(idOrgPrev + 1 - offset, tNew);
      return;
    }
    items.add(tNew);
  }

  // -------------------------------------------------------------- deletions

  void _mergeInDeletionInfo(Map<KdbxUuid, KdbxTime> srcDel, Map<KdbxUuid, KdbxTime> dOrgDel) {
    for (final e in srcDel.entries) {
      final org = dOrgDel[e.key];
      if (org != null) {
        if (_rawCompare(e.value, org) > 0) dOrgDel[e.key] = e.value;
      } else {
        dOrgDel[e.key] = e.value;
      }
    }
  }

  void _applyDeletionsList<T extends KdbxItem>(
      List<T> l, bool Function(T) canDelete, Map<KdbxUuid, KdbxTime> dOrgDel) {
    for (var i = l.length - 1; i >= 0; i--) {
      final t = l[i];
      final del = dOrgDel[t.uuid];
      if (del == null) continue;
      var doDel = compareTime(t.times.modification, del) < 0;
      doDel &= canDelete(t);
      if (doDel) {
        l.removeAt(i);
      } else {
        // Prevent future deletion attempts.
        dOrgDel.remove(t.uuid);
      }
    }
  }

  /// Post-order: the content of each group first, then the group.
  void _applyDeletions(KdbxGroup container, Map<KdbxUuid, KdbxTime> dOrgDel) {
    for (final g in [...container.groups]) {
      _applyDeletions(g, dOrgDel);
    }
    _applyDeletionsList<KdbxGroup>(
        container.groups, (g) => g.groups.isEmpty && g.entries.isEmpty, dOrgDel);
    _applyDeletionsList<KdbxEntry>(container.entries, (_) => true, dOrgDel);
  }

  // -------------------------------------------------------------- database properties

  void _mergeInDbProperties() {
    final m = local.meta;
    final s = src.meta;
    final sourceNewer = _rawCompare(s.settingsChanged, m.settingsChanged) > 0;
    if (sourceNewer) {
      m.color = s.color;
      m.settingsChanged = s.settingsChanged;
    }
    if (_rawCompare(s.nameChanged, m.nameChanged) > 0) {
      m.name = s.name;
      m.nameChanged = s.nameChanged;
    }
    if (_rawCompare(s.descriptionChanged, m.descriptionChanged) > 0) {
      m.description = s.description;
      m.descriptionChanged = s.descriptionChanged;
    }
    if (_rawCompare(s.defaultUserChanged, m.defaultUserChanged) > 0) {
      m.defaultUser = s.defaultUser;
      m.defaultUserChanged = s.defaultUserChanged;
    }

    var prefBin = m.recycleBinUuid ?? KdbxUuid.zero;
    var altBin = s.recycleBinUuid ?? KdbxUuid.zero;
    final binChanged = m.recycleBinChanged;
    var enabled = m.recycleBinEnabled;
    var newBinChanged = binChanged;
    if (_rawCompare(s.recycleBinChanged, binChanged) > 0) {
      prefBin = s.recycleBinUuid ?? KdbxUuid.zero;
      altBin = m.recycleBinUuid ?? KdbxUuid.zero;
      enabled = s.recycleBinEnabled;
      newBinChanged = s.recycleBinChanged;
    }
    final binUuid = findGroup(local.root, prefBin) != null
        ? prefBin
        : (findGroup(local.root, altBin) != null ? altBin : KdbxUuid.zero);
    m.recycleBinEnabled = enabled;
    if (!(binUuid == KdbxUuid.zero && m.recycleBinUuid == null)) m.recycleBinUuid = binUuid;
    m.recycleBinChanged = newBinChanged;

    var prefTmp = m.entryTemplatesGroup ?? KdbxUuid.zero;
    var altTmp = s.entryTemplatesGroup ?? KdbxUuid.zero;
    var newTmpChanged = m.entryTemplatesGroupChanged;
    if (_rawCompare(s.entryTemplatesGroupChanged, m.entryTemplatesGroupChanged) > 0) {
      prefTmp = s.entryTemplatesGroup ?? KdbxUuid.zero;
      altTmp = m.entryTemplatesGroup ?? KdbxUuid.zero;
      newTmpChanged = s.entryTemplatesGroupChanged;
    }
    final tmpUuid = findGroup(local.root, prefTmp) != null
        ? prefTmp
        : (findGroup(local.root, altTmp) != null ? altTmp : KdbxUuid.zero);
    if (!(tmpUuid == KdbxUuid.zero && m.entryTemplatesGroup == null)) m.entryTemplatesGroup = tmpUuid;
    m.entryTemplatesGroupChanged = newTmpChanged;

    // Custom data items by their times.
    for (final e in s.customData.map.entries) {
      final t = m.customData.map[e.key];
      final odtT = t?.modification.time != null ? t!.modification : null;
      final odtS = e.value.modification.time != null ? e.value.modification : null;
      if (odtT != null && odtS != null) {
        if (_rawCompare(odtS, odtT) > 0) m.customData.map[e.key] = _cdItem(e.value);
      } else if (odtT != null) {
        // Assume T > S (newer KeePass version).
      } else if (odtS != null) {
        m.customData.map[e.key] = _cdItem(e.value);
      } else {
        if (sourceNewer || t == null) m.customData.map[e.key] = _cdItem(e.value);
      }
    }

    // Public custom data: union, the newer settings win.
    final pub = mergePublicCustomData(
        local.header.publicCustomData?.bytes, src.header.publicCustomData?.bytes, sourceNewer);
    if (pub != null) local.header.publicCustomData = ParametersMap.fromBytes(pub);
  }

  KdbxCustomItem _cdItem(KdbxCustomItem i) => KdbxCustomItem(value: i.value, modification: i.modification);

  // -------------------------------------------------------------- custom icons

  void _mergeInCustomIcons(Map<KdbxUuid, KdbxTime> dDel) {
    final icons = local.meta.customIcons;
    for (final e in src.meta.customIcons.entries) {
      final t = icons[e.key];
      if (t != null) {
        final odtT = t.modified.time != null;
        final odtS = e.value.modified.time != null;
        if (odtT && odtS) {
          if (_rawCompare(t.modified, e.value.modified) >= 0) continue;
        } else if (odtT) {
          continue;
        } else if (!odtS) {
          continue;
        }
      }
      icons[e.key] = KdbxCustomIcon(data: List.of(e.value.data), name: e.value.name, modified: e.value.modified);
    }
    for (final id in dDel.keys.toList()) {
      final ci = icons[id];
      if (ci == null) continue;
      if (ci.modified.time != null && _rawCompare(ci.modified, dDel[id]!) > 0) {
        dDel.remove(id);
      } else {
        icons.remove(id);
      }
    }
    _fixCustomIconRefs();
  }

  void _fixCustomIconRefs() {
    final have = local.meta.customIcons.keys.toSet();
    void fix(KdbxItem i) {
      final c = i.customIcon;
      if (c != null && c != KdbxUuid.zero && !have.contains(c)) i.customIcon = null;
      if (i is KdbxEntry) {
        for (final h in i.history) {
          fix(h);
        }
      }
    }

    fix(local.root);
    _preOrder(local.root, fix, fix);
  }
}

/// Merges two public custom data dictionaries (VariantDictionary bytes):
/// all items of both; on the same key the side with the newer settings
/// wins. KPXC_PUBLIC_UUID always keeps the local value (or stays absent).
/// Returns null when both are null.
List<int>? mergePublicCustomData(List<int>? local, List<int>? src, bool sourceNewer) {
  if (local == null && src == null) return null;
  final l = _VarDict.parse(local);
  final s = _VarDict.parse(src);
  s.items.remove(publicUuidKey);
  final r = _VarDict();
  if (sourceNewer) {
    r.items.addAll(l.items);
    r.items.addAll(s.items);
    final keep = l.items[publicUuidKey];
    r.items.remove(publicUuidKey);
    if (keep != null) r.items[publicUuidKey] = keep;
  } else {
    r.items.addAll(s.items);
    r.items.addAll(l.items);
  }
  return r.bytes();
}

/// KeePass VariantDictionary: version 0x0100, then items (type byte, key
/// length, key, value length, value), then a 0 byte.
class _VarDict {
  final items = <String, (int, Uint8List)>{};

  static _VarDict parse(List<int>? data) {
    final d = _VarDict();
    if (data == null || data.length < 3) return d;
    final b = ByteData.sublistView(Uint8List.fromList(data));
    var p = 2;
    while (p < data.length) {
      final type = data[p];
      p++;
      if (type == 0) break;
      final kl = b.getInt32(p, Endian.little);
      p += 4;
      final key = utf8.decode(data.sublist(p, p + kl));
      p += kl;
      final vl = b.getInt32(p, Endian.little);
      p += 4;
      d.items[key] = (type, Uint8List.fromList(data.sublist(p, p + vl)));
      p += vl;
    }
    return d;
  }

  List<int> bytes() {
    final out = BytesBuilder();
    out.add([0x00, 0x01]);
    for (final e in items.entries) {
      final k = utf8.encode(e.key);
      final len = ByteData(4);
      out.addByte(e.value.$1);
      len.setInt32(0, k.length, Endian.little);
      out.add(len.buffer.asUint8List());
      out.add(k);
      len.setInt32(0, e.value.$2.length, Endian.little);
      out.add(len.buffer.asUint8List());
      out.add(e.value.$2);
    }
    out.addByte(0);
    return out.toBytes();
  }
}
