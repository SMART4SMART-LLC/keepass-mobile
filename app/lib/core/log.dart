// Debug log. Error details (exception text) go here and never to a message
// on the screen. The log is kept in memory only and holds no secrets.
import 'package:flutter/foundation.dart';

class LogLine {
  LogLine(this.time, this.text);

  final DateTime time;
  final String text;

  @override
  String toString() => '${time.toIso8601String().substring(11, 19)} $text';
}

class AppLog {
  static const _max = 500;
  static final List<LogLine> lines = <LogLine>[];

  static void add(String text) {
    lines.add(LogLine(DateTime.now(), text));
    if (lines.length > _max) lines.removeRange(0, lines.length - _max);
    if (kDebugMode) debugPrint('[kpm] $text');
  }

  static void error(String what, Object error, [StackTrace? stack]) {
    add('$what: $error');
    if (kDebugMode && stack != null) debugPrint(stack.toString());
  }
}
