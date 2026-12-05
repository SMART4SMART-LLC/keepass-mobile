// Parameter helpers of the trigger system (KeePass EcasUtil).
import 'dart:async';
import 'dart:io';

import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/placeholders.dart';
import '../core/session.dart';

/// EcasUtil.GetParamString with placeholder compile. Without a selected
/// entry: field references {REF:...} against the open database and the
/// database placeholders {DB_PATH}, {DB_NAME}, {DB_BASENAME}, {DB_EXT}.
String compileParam(DatabaseSession? s, String text) {
  if (text.isEmpty || !text.contains('{') || s == null || s.closed) return text;
  var r = text;
  final path = s.file.uri;
  final name = s.file.name;
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot + 1) : '';
  r = r.replaceAllMapped(RegExp(r'\{(DB_PATH|DB_NAME|DB_BASENAME|DB_EXT)\}', caseSensitive: false), (m) {
    return switch (m.group(1)!.toUpperCase()) {
      'DB_PATH' => path,
      'DB_NAME' => name,
      'DB_BASENAME' => base,
      _ => ext,
    };
  });
  r = r.replaceAllMapped(RegExp(r'\{REF:([TUPANI])@([TUPANIO]):([^}]*)\}', caseSensitive: false), (m) {
    final target = findReference(s.db, m.group(2)!.toUpperCase(), m.group(3)!);
    if (target == null) return m.group(0)!;
    final raw = switch (m.group(1)!.toUpperCase()) {
      'T' => fieldText(target, fTitle),
      'U' => fieldText(target, fUserName),
      'P' => fieldText(target, fPassword),
      'A' => fieldText(target, fUrl),
      'N' => fieldText(target, fNotes),
      _ => m.group(0)!,
    };
    return resolvePlaceholders(s.db, target, raw);
  });
  return r;
}

/// EcasUtil.GetParamPath: one pair of quotes around the whole text is removed.
String paramPath(String s) {
  final t = s.trim();
  if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
    final v = t.substring(1, t.length - 1);
    if (!v.contains('"')) return v;
  }
  return s;
}

/// EcasUtil.GetParamPaths: several paths, each in quotes; an unquoted
/// path may contain spaces.
List<String> paramPaths(String s) {
  if (s.isEmpty) return const [];
  final v = s.split('"');
  if (v.length == 1) return [s.trim()].where((x) => x.isNotEmpty).toList();
  if (v.length.isEven) return [s];
  final l = <String>[];
  for (var i = 0; i < v.length; i++) {
    var p = v[i];
    if (i.isEven) p = p.trim();
    if (p.isNotEmpty) l.add(p);
  }
  return l;
}

int paramUInt(String s, int def) {
  final v = int.tryParse(s.trim());
  return (v == null || v < 0) ? def : v;
}

/// EcasUtil.GetParamEnum for the string compare enumeration (0 to 4).
int paramEnum(String s, int def) {
  final v = int.tryParse(s.trim());
  return (v == null || v < 0 || v > 4) ? def : v;
}

/// StrUtil.StringToBool.
bool paramBool(String s) {
  final v = s.trim().toLowerCase();
  return v == 'true' || v == 'yes' || v == '1' || v == 'on';
}

/// EcasUtil.CompareStrings (all comparisons ignore case).
bool compareStrings(String x, String y, int type) {
  final a = x.toLowerCase();
  final b = y.toLowerCase();
  switch (type) {
    case 0:
      return a == b;
    case 1:
      return a.contains(b);
    case 2:
      return a.startsWith(b);
    case 3:
      return a.endsWith(b);
    case 4:
      try {
        return RegExp(y, caseSensitive: false).hasMatch(x);
      } catch (_) {
        return false;
      }
  }
  return false;
}

/// "Remote host is reachable": a TCP connection to the port of "host:port"
/// (port 22, the SFTP port, when no port is given). An empty host counts as
/// reachable, as in KeePass.
Future<bool> hostReachable(String hostText) async {
  var host = hostText.trim();
  if (host.isEmpty) return true;
  var port = 22;
  final m = RegExp(r'^\[?([^\]]+?)\]?:(\d+)$').firstMatch(host);
  if (m != null && !host.contains('::')) {
    host = m.group(1)!;
    port = int.parse(m.group(2)!);
  }
  try {
    final s = await Socket.connect(host, port, timeout: const Duration(milliseconds: 1500));
    s.destroy();
    return true;
  } catch (e) {
    // The reason goes to the debug log, for a trigger that stays quiet.
    AppLog.add('reachability test $host:$port failed: $e');
    return false;
  }
}
