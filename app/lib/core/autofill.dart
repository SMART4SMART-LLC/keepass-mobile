// Bridge to the Android autofill service: the search index (filled while a
// database is unlocked, cleared at lock) and the autofill mode of the app.
import 'package:flutter/services.dart';
import 'package:kpasslib/kpasslib.dart';

import 'kdbx_util.dart';
import 'log.dart';
import 'placeholders.dart';
import 'session.dart';

class AutofillRequest {
  AutofillRequest(this.domain, this.packageName, this.trusted);

  final String? domain;
  final String? packageName;

  /// False when the web domain comes from an app that is not a known browser.
  final bool trusted;
}

class AutofillBridge {
  AutofillBridge._();

  static const _ch = MethodChannel('kpm/autofill');
  static DateTime _lastTouch = DateTime.fromMillisecondsSinceEpoch(0);

  static String? _host(String url) {
    final t = url.trim();
    if (t.isEmpty || t.toLowerCase().startsWith('androidapp://')) return null;
    final u = Uri.tryParse(t.contains('://') ? t : 'https://$t');
    final h = u?.host.toLowerCase();
    if (h == null || h.isEmpty) return null;
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  static String? _package(String v) {
    var t = v.trim().toLowerCase();
    if (t.startsWith('androidapp://')) t = t.substring('androidapp://'.length);
    t = t.replaceAll('/', '');
    return RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)+$').hasMatch(t) ? t : null;
  }

  /// Address fields of an entry: the URL and the additional URL fields of
  /// Keepass2Android (KP2A_URL...).
  static List<String> _urls(KdbxDatabase db, KdbxEntry e) => [
        resolvePlaceholders(db, e, fieldText(e, fUrl)),
        for (final k in e.fields.keys)
          if (k.startsWith('KP2A_URL')) fieldText(e, k),
      ];

  static List<Map<String, Object?>> buildIndex(KdbxDatabase db) {
    final bin = recycleBin(db);
    final items = <Map<String, Object?>>[];
    for (final e in db.root.allEntries) {
      final g = e.parent;
      if (g == null || !searchEnabled(g)) continue;
      if (bin != null && isInGroup(e, bin)) continue;
      final urls = _urls(db, e);
      final hosts = urls.map(_host).whereType<String>().toSet().toList();
      final packages = <String>{
        for (final u in urls)
          if (u.trim().toLowerCase().startsWith('androidapp://')) ?_package(u),
        for (final k in e.fields.keys)
          if (k.startsWith('AndroidApp')) ?_package(fieldText(e, k)),
      }.toList();
      if (hosts.isEmpty && packages.isEmpty) continue;
      items.add({
        'uuid': e.uuid.string,
        'title': resolvePlaceholders(db, e, fieldText(e, fTitle)),
        'userName': resolvePlaceholders(db, e, fieldText(e, fUserName)),
        'password': resolvePlaceholders(db, e, fieldText(e, fPassword)),
        'hosts': hosts,
        'packages': packages,
      });
    }
    return items;
  }

  static int deadline(int lockSeconds) =>
      lockSeconds > 0 ? DateTime.now().millisecondsSinceEpoch + lockSeconds * 1000 : 0;

  static Future<void> publish(DatabaseSession s, int lockSeconds) async {
    try {
      final items = buildIndex(s.db);
      final name = s.db.meta.name.isNotEmpty ? s.db.meta.name : s.file.name;
      await _ch.invokeMethod<void>('setIndex', {'items': items, 'deadline': deadline(lockSeconds), 'name': name});
    } catch (e) {
      AppLog.error('autofill index', e);
    }
  }

  static Future<void> touch(int lockSeconds) async {
    final now = DateTime.now();
    if (now.difference(_lastTouch).inSeconds < 5) return;
    _lastTouch = now;
    try {
      await _ch.invokeMethod<void>('touch', {'deadline': deadline(lockSeconds)});
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _ch.invokeMethod<void>('clear');
    } catch (_) {}
  }

  static Future<(bool, bool)> status() async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('status');
      return ((r?['supported'] as bool?) ?? false, (r?['enabled'] as bool?) ?? false);
    } catch (_) {
      return (false, false);
    }
  }

  static Future<void> openSettings() => _ch.invokeMethod<void>('openSettings');

  static Future<AutofillRequest?> request() async {
    final r = await _ch.invokeMapMethod<String, Object?>('request');
    if (r == null) return null;
    return AutofillRequest(r['domain'] as String?, r['package'] as String?, (r['trusted'] as bool?) ?? true);
  }

  static Future<void> choose(String title, String userName, String password) =>
      _ch.invokeMethod<void>('choose', {'title': title, 'userName': userName, 'password': password});

  static Future<void> cancel() => _ch.invokeMethod<void>('cancel');
}
