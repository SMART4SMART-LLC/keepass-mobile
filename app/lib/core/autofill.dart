// Bridge to the Android autofill service: the search index (filled while a
// database is unlocked, cleared at lock) and the autofill mode of the app.
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:kpasslib/kpasslib.dart';

import 'autotype.dart';
import 'kdbx_util.dart';
import 'log.dart';
import 'placeholders.dart';
import 'session.dart';

class AutofillRequest {
  AutofillRequest(this.domain, this.packageName, this.trusted, {this.typeMode = false});

  final String? domain;
  final String? packageName;

  /// False when the web domain comes from an app that is not a known browser.
  final bool trusted;

  /// True when the app keyboard or the accessibility service opened the
  /// window: the selected entry is typed, not filled in by Android.
  final bool typeMode;
}

/// A login that the user typed into a form of another app and that Android
/// asked to save. It exists in memory only.
class PendingLogin {
  PendingLogin({
    required this.userName,
    required this.password,
    this.domain,
    this.scheme,
    this.packageName,
    this.appLabel,
  });

  final String userName;
  final String password;

  /// Web domain of the form, null for a form of an app.
  final String? domain;
  final String? scheme;
  final String? packageName;
  final String? appLabel;

  bool get isWeb => domain != null && domain!.isNotEmpty;

  String get _host {
    final d = domain!.toLowerCase();
    return d.startsWith('www.') ? d.substring(4) : d;
  }

  /// Name of the site or the app, for the title of the entry.
  String get title {
    if (isWeb) return _host;
    final l = appLabel;
    if (l != null && l.isNotEmpty) return l;
    return packageName ?? '';
  }

  /// The address of the entry. For an app it is the address form that the
  /// autofill index reads, so the next fill finds the entry directly.
  String get url {
    if (isWeb) return '${scheme == 'http' ? 'http' : 'https'}://$domain';
    final p = packageName;
    return (p == null || p.isEmpty) ? '' : 'androidapp://$p';
  }
}

class AutofillBridge {
  AutofillBridge._();

  static const _ch = MethodChannel('kpm/autofill');
  static DateTime _lastTouch = DateTime.fromMillisecondsSinceEpoch(0);

  /// Names this window of the app to the Android part. The app and the
  /// window that the autofill service opens each have their own Dart part
  /// and their own lock timer; a lock erases only the index that the same
  /// window published.
  static final int _owner = 1 + Random().nextInt(0x7ffffffe);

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

  /// The entries for the site or the app of [login], without the recycle
  /// bin: the same host or a parent domain of it, or the same app package.
  static List<KdbxEntry> entriesFor(KdbxDatabase db, PendingLogin login) {
    final bin = recycleBin(db);
    final domain = login.isWeb ? _host(login.domain!) : null;
    final pkg = login.packageName?.toLowerCase();
    final found = <KdbxEntry>[];
    for (final e in db.root.allEntries) {
      if (e.parent == null || (bin != null && isInGroup(e, bin))) continue;
      final urls = _urls(db, e);
      final bool match;
      if (login.isWeb) {
        // A web login never counts for the package of its browser.
        match = domain != null &&
            urls.map(_host).whereType<String>().any((h) => domain == h || domain.endsWith('.$h'));
      } else if (pkg != null && pkg.isNotEmpty) {
        match = [
          for (final u in urls)
            if (u.trim().toLowerCase().startsWith('androidapp://')) _package(u),
          for (final k in e.fields.keys)
            if (k.startsWith('AndroidApp')) _package(fieldText(e, k)),
        ].contains(pkg);
      } else {
        match = false;
      }
      if (match) found.add(e);
    }
    return found;
  }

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
      items.add(itemOf(db, e, hosts: hosts, packages: packages));
    }
    return items;
  }

  /// One entry for the Android part: the values to fill in, the auto-type
  /// state with the compiled sequence, and the other text fields.
  static Map<String, Object?> itemOf(KdbxDatabase db, KdbxEntry e,
      {List<String> hosts = const [], List<String> packages = const []}) {
    final (seq, steps) = autoTypeOf(db, e);
    return {
      'uuid': e.uuid.string,
      'title': resolvePlaceholders(db, e, fieldText(e, fTitle)),
      'userName': resolvePlaceholders(db, e, fieldText(e, fUserName)),
      'password': resolvePlaceholders(db, e, fieldText(e, fPassword)),
      'hosts': hosts,
      'packages': packages,
      'seq': seq,
      'steps': steps,
      'fields': otherFields(db, e),
    };
  }

  static int deadline(int lockSeconds) =>
      lockSeconds > 0 ? DateTime.now().millisecondsSinceEpoch + lockSeconds * 1000 : 0;

  static Future<void> publish(DatabaseSession s, int lockSeconds) async {
    try {
      final items = buildIndex(s.db);
      final name = s.db.meta.name.isNotEmpty ? s.db.meta.name : s.file.name;
      await _ch.invokeMethod<void>(
          'setIndex', {'items': items, 'deadline': deadline(lockSeconds), 'name': name, 'owner': _owner});
    } catch (e) {
      AppLog.error('autofill index', e);
    }
  }

  static Future<void> touch(int lockSeconds) async {
    final now = DateTime.now();
    if (now.difference(_lastTouch).inSeconds < 5) return;
    _lastTouch = now;
    try {
      await _ch.invokeMethod<void>('touch', {'deadline': deadline(lockSeconds), 'owner': _owner});
    } catch (_) {}
  }

  /// Erases the index at a lock. [timerOnly] is true for the lock timer of
  /// this window: it erases the index only when this window published it.
  static Future<void> clear({bool timerOnly = false}) async {
    try {
      await _ch.invokeMethod<void>('clear', {'owner': timerOnly ? _owner : 0});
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
    return AutofillRequest(r['domain'] as String?, r['package'] as String?, (r['trusted'] as bool?) ?? true,
        typeMode: r['mode'] == 'type');
  }

  /// Type mode of the selection window: [item] (see [itemOf]) becomes the
  /// entry that the keyboard and the accessibility service type, and the
  /// window closes.
  static Future<void> chooseType(Map<String, Object?> item) =>
      _ch.invokeMethod<void>('chooseType', {'item': item});

  static Future<void> choose(String title, String userName, String password) =>
      _ch.invokeMethod<void>('choose', {'title': title, 'userName': userName, 'password': password});

  static Future<void> cancel() => _ch.invokeMethod<void>('cancel');

  /// The login of the last save request of Android, or null. The Android
  /// part forgets it with this call.
  static Future<PendingLogin?> takePendingSave() async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('takePendingSave');
      if (r == null) return null;
      final password = r['password'] as String? ?? '';
      if (password.isEmpty) return null;
      return PendingLogin(
        userName: r['userName'] as String? ?? '',
        password: password,
        domain: r['domain'] as String?,
        scheme: r['scheme'] as String?,
        packageName: r['package'] as String?,
        appLabel: r['label'] as String?,
      );
    } catch (e) {
      AppLog.error('autofill save request', e);
      return null;
    }
  }

  /// Tells the autofill service if it offers to save new logins.
  static Future<void> setSaveOffer(bool on) async {
    try {
      await _ch.invokeMethod<void>('setSaveOffer', {'on': on});
    } catch (e) {
      AppLog.error('autofill save setting', e);
    }
  }
}
