// A subset of the KeePass placeholders, for the values that the app copies,
// shows and fills: field references {REF:...} and the entry fields.
import 'package:kpasslib/kpasslib.dart';

import 'kdbx_util.dart';

const _maxDepth = 12;

/// Resolves the placeholders in [text] for [entry].
String resolvePlaceholders(KdbxDatabase db, KdbxEntry entry, String text, [int depth = 0]) {
  if (!text.contains('{') || depth > _maxDepth) return text;
  var r = text;
  r = r.replaceAllMapped(RegExp(r'\{REF:([TUPANIO])@([TUPANIO]):([^}]*)\}', caseSensitive: false), (m) {
    final wanted = m.group(1)!.toUpperCase();
    final searchIn = m.group(2)!.toUpperCase();
    final value = m.group(3)!;
    final target = findReference(db, searchIn, value);
    if (target == null) return m.group(0)!;
    final raw = switch (wanted) {
      'T' => fieldText(target, fTitle),
      'U' => fieldText(target, fUserName),
      'P' => fieldText(target, fPassword),
      'A' => fieldText(target, fUrl),
      'N' => fieldText(target, fNotes),
      'I' => uuidHex(target.uuid),
      _ => m.group(0)!,
    };
    return resolvePlaceholders(db, target, raw, depth + 1);
  });
  String field(String key) => resolvePlaceholders(db, entry, fieldText(entry, key), depth + 1);
  r = r.replaceAllMapped(RegExp(r'\{(TITLE|USERNAME|PASSWORD|URL|NOTES)\}', caseSensitive: false), (m) {
    return switch (m.group(1)!.toUpperCase()) {
      'TITLE' => field(fTitle),
      'USERNAME' => field(fUserName),
      'PASSWORD' => field(fPassword),
      'URL' => field(fUrl),
      _ => field(fNotes),
    };
  });
  r = r.replaceAllMapped(RegExp(r'\{S:([^}]+)\}'), (m) {
    final key = m.group(1)!;
    return entry.fields.containsKey(key) ? field(key) : m.group(0)!;
  });
  return r;
}

/// The UUID as KeePass writes it in a field reference (32 hex digits).
String uuidHex(KdbxUuid u) => u.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

/// KeePass field reference search: I is the UUID in hex, the others search
/// the field text (ignoring case). The first match counts.
KdbxEntry? findReference(KdbxDatabase db, String searchIn, String value) {
  final v = value.toLowerCase();
  for (final e in db.root.allEntries) {
    final match = switch (searchIn) {
      'I' => uuidHex(e.uuid).toLowerCase() == v,
      'T' => fieldText(e, fTitle).toLowerCase().contains(v),
      'U' => fieldText(e, fUserName).toLowerCase().contains(v),
      'P' => fieldText(e, fPassword).toLowerCase().contains(v),
      'A' => fieldText(e, fUrl).toLowerCase().contains(v),
      'N' => fieldText(e, fNotes).toLowerCase().contains(v),
      'O' => e.fields.entries
          .where((f) => !standardFields.contains(f.key))
          .any((f) => f.value.text.toLowerCase().contains(v)),
      _ => false,
    };
    if (match) return e;
  }
  return null;
}
