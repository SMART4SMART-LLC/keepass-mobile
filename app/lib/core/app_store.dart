// Small JSON files in the private folder of the app: the recent files list
// and the settings. Database content is never stored here.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'log.dart';

class JsonFile {
  JsonFile(this.name);

  final String name;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$name');
  }

  Future<Object?> read() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return null;
      return jsonDecode(await f.readAsString());
    } catch (e) {
      AppLog.error('read $name', e);
      return null;
    }
  }

  Future<void> write(Object? value) async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(value), flush: true);
    await tmp.rename(f.path);
  }
}

/// A database file in the recent files list.
class RecentFile {
  RecentFile({
    required this.uri,
    required this.name,
    this.keyFileUri,
    this.keyFileName,
    this.syncTarget,
    this.biometricBlob,
    this.saveGroup,
    DateTime? lastOpened,
  }) : lastOpened = lastOpened ?? DateTime.now();

  final String uri;
  String name;
  String? keyFileUri;
  String? keyFileName;

  /// Synchronization target as a JSON map (see sync/sync_target.dart).
  Map<String, Object?>? syncTarget;

  /// Master password, encrypted with the biometric key (base64), or null.
  String? biometricBlob;

  /// UUID (base64, as in the file) of the group of the last login that was
  /// saved from a form of another app.
  String? saveGroup;
  DateTime lastOpened;

  Map<String, Object?> toJson() => {
        'uri': uri,
        'name': name,
        'keyFileUri': keyFileUri,
        'keyFileName': keyFileName,
        'syncTarget': syncTarget,
        'biometricBlob': biometricBlob,
        'saveGroup': saveGroup,
        'lastOpened': lastOpened.toIso8601String(),
      };

  factory RecentFile.fromJson(Map<String, Object?> j) => RecentFile(
        uri: j['uri']! as String,
        name: j['name'] as String? ?? '',
        keyFileUri: j['keyFileUri'] as String?,
        keyFileName: j['keyFileName'] as String?,
        syncTarget: (j['syncTarget'] as Map?)?.cast<String, Object?>(),
        biometricBlob: j['biometricBlob'] as String?,
        saveGroup: j['saveGroup'] as String?,
        lastOpened: DateTime.tryParse(j['lastOpened'] as String? ?? ''),
      );
}

class RecentFiles extends ChangeNotifier {
  final _store = JsonFile('recent_files.json');
  final List<RecentFile> items = [];
  bool loaded = false;

  Future<void> load() async {
    final j = await _store.read();
    items.clear();
    if (j is List) {
      for (final e in j) {
        if (e is Map) {
          try {
            items.add(RecentFile.fromJson(e.cast<String, Object?>()));
          } catch (err) {
            AppLog.error('recent file entry', err);
          }
        }
      }
    }
    items.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    loaded = true;
    notifyListeners();
  }

  RecentFile? byUri(String uri) {
    for (final f in items) {
      if (f.uri == uri) return f;
    }
    return null;
  }

  /// Adds the file or moves it to the top.
  Future<RecentFile> touch(String uri, String name) async {
    var f = byUri(uri);
    if (f == null) {
      f = RecentFile(uri: uri, name: name);
      items.add(f);
    } else {
      f.name = name;
      f.lastOpened = DateTime.now();
    }
    items.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    await save();
    return f;
  }

  Future<void> remove(RecentFile f) async {
    items.remove(f);
    await save();
  }

  Future<void> save() async {
    await _store.write(items.map((e) => e.toJson()).toList());
    notifyListeners();
  }
}

class Settings extends ChangeNotifier {
  final _store = JsonFile('settings.json');

  /// Lock after this many seconds without use. 0: never.
  int lockTimeoutSeconds = 300;

  /// Lock when the app goes to the background.
  bool lockOnLeave = false;

  /// Clear the clipboard after this many seconds. 0: never.
  int clipboardSeconds = 12;

  /// Block screenshots and the preview in the recent apps list. On by
  /// default; off by default in debug builds, so that test screenshots work.
  bool secureWindow = !kDebugMode;

  /// Remember the key file of each database.
  bool rememberKeyFile = true;

  /// The autofill service offers to save a login that the user typed into
  /// a form of another app.
  bool offerSave = true;

  /// The app keyboard changes back to the previous keyboard after it typed
  /// a login.
  bool keyboardSwitchBack = true;

  Future<void> load() async {
    final j = await _store.read();
    if (j is Map) {
      lockTimeoutSeconds = (j['lockTimeoutSeconds'] as num?)?.toInt() ?? lockTimeoutSeconds;
      lockOnLeave = j['lockOnLeave'] as bool? ?? lockOnLeave;
      clipboardSeconds = (j['clipboardSeconds'] as num?)?.toInt() ?? clipboardSeconds;
      secureWindow = j['secureWindow'] as bool? ?? secureWindow;
      rememberKeyFile = j['rememberKeyFile'] as bool? ?? rememberKeyFile;
      offerSave = j['offerSave'] as bool? ?? offerSave;
      keyboardSwitchBack = j['keyboardSwitchBack'] as bool? ?? keyboardSwitchBack;
    }
    notifyListeners();
  }

  Future<void> save() async {
    await _store.write({
      'lockTimeoutSeconds': lockTimeoutSeconds,
      'lockOnLeave': lockOnLeave,
      'clipboardSeconds': clipboardSeconds,
      'secureWindow': secureWindow,
      'rememberKeyFile': rememberKeyFile,
      'offerSave': offerSave,
      'keyboardSwitchBack': keyboardSwitchBack,
    });
    notifyListeners();
  }
}
