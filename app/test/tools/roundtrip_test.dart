// Library check: opens each test database, saves it again, and writes the
// result next to it as <name>.out.kdbx. The folder comes from the
// environment variable LIBTEST_DIR. Without it the test is skipped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kpasslib/kpasslib.dart';

const _passwords = ['a', 't', '', 'masterpw', 'test', '\u0394\u00f6\u0636'];

void main() {
  final dir = Platform.environment['LIBTEST_DIR'];
  test('round trip of the test databases', () async {
    final files = Directory(dir!)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.kdbx') && !f.path.endsWith('.out.kdbx'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final base = f.path.substring(0, f.path.length - 5);
      Uint8ListLike? keyData;
      for (final ext in ['.key', '.keyx']) {
        final k = File('$base$ext');
        if (k.existsSync()) keyData = k.readAsBytesSync();
      }
      final data = f.readAsBytesSync();
      KdbxDatabase? db;
      String? used;
      final sw = Stopwatch()..start();
      for (final withKey in {keyData != null, false}) {
        for (final pw in [..._passwords, null]) {
          if (pw == null && !withKey) continue;
          try {
            final creds = KdbxCredentials(
              password: pw == null ? null : ProtectedData.fromString(pw),
              keyData: withKey ? keyData : null,
            );
            db = await KdbxDatabase.fromBytes(data: data, credentials: creds);
            used = 'password=${pw == null ? '(none)' : '"$pw"'} keyfile=$withKey';
            break;
          } on InvalidCredentialsError {
            continue;
          } catch (e) {
            used = 'error $e';
            break;
          }
        }
        if (db != null) break;
      }
      final openMs = sw.elapsedMilliseconds;
      if (db == null) {
        // ignore: avoid_print
        print('FAIL open ${f.uri.pathSegments.last} $used');
        continue;
      }
      sw.reset();
      final out = await db.save();
      final saveMs = sw.elapsedMilliseconds;
      File('$base.out.kdbx').writeAsBytesSync(out);
      // ignore: avoid_print
      print('OK ${f.uri.pathSegments.last} v${db.header.version.$1}.${db.header.version.$2} '
          '$used open=${openMs}ms save=${saveMs}ms');
    }
  }, skip: dir == null ? 'LIBTEST_DIR not set' : false, timeout: const Timeout(Duration(minutes: 10)));
}

typedef Uint8ListLike = List<int>;
