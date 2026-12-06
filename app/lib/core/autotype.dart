// KeePass auto-type on the phone: the key sequence of an entry, compiled to
// steps that the app keyboard and the accessibility service run. The rules
// follow KeePass 2.x (PwEntry.GetAutoTypeEnabled, PwEntry.GetAutoTypeSequence
// and the sequence syntax of KeePass/Util/SendInputEx.cs).
import 'package:kpasslib/kpasslib.dart';

import 'kdbx_util.dart';
import 'placeholders.dart';

/// PwDefs.DefaultAutoTypeSequence.
const defaultAutoTypeSequence = '{USERNAME}{TAB}{PASSWORD}{ENTER}';

/// PwDefs.DefaultAutoTypeSequenceTan, for an entry with the title `<TAN>`.
const defaultAutoTypeSequenceTan = '{PASSWORD}';
const _tanTitle = '<TAN>';

/// The longest wait of one {DELAY} item and the most repeats of one key.
const _maxDelayMs = 60000;
const _maxRepeat = 100;

/// Auto-type states of an entry for the Android part.
const seqOk = 'ok';
const seqOff = 'off';
const seqUnsupported = 'unsupported';

/// True when auto-type is on for the entry: its own switch, and the switch
/// of the first parent group that does not inherit.
bool autoTypeEnabled(KdbxEntry e) {
  if (e.autoType.enabled == false) return false;
  for (KdbxGroup? g = e.parent; g != null; g = g.parent) {
    final v = g.isAutoTypeEnabled;
    if (v != null) return v;
  }
  return true;
}

/// The sequence of the entry, else the first sequence of a parent group,
/// else the default of KeePass.
String autoTypeSequence(KdbxEntry e) {
  var seq = e.autoType.defaultSequence ?? '';
  for (KdbxGroup? g = e.parent; g != null && seq.isEmpty; g = g.parent) {
    seq = g.defaultAutoTypeSeq ?? '';
  }
  if (seq.isNotEmpty) return seq;
  return fieldText(e, fTitle) == _tanTitle ? defaultAutoTypeSequenceTan : defaultAutoTypeSequence;
}

/// Compiles [sequence] (default: the sequence of [e]) to steps. A step is a
/// map with the kind `t`:
/// `text` (`v`: the text to type), `key` (`k`: tab, enter, backspace or
/// clear), `delay` (`ms`: wait once) and `gap` (`ms`: wait between all
/// following steps).
///
/// Returns null when the sequence has an item that the phone does not
/// support (modifier keys, function and cursor keys, {VKEY}, placeholders
/// that the app does not have). Such a sequence is not run at all.
List<Map<String, Object?>>? compileSequence(KdbxDatabase db, KdbxEntry e, [String? sequence]) {
  final seq = sequence ?? autoTypeSequence(e);
  final steps = <Map<String, Object?>>[];
  final text = StringBuffer();

  void flush() {
    if (text.isEmpty) return;
    steps.add({'t': 'text', 'v': text.toString()});
    text.clear();
  }

  void key(String k, int count) {
    flush();
    for (var n = 0; n < count; n++) {
      steps.add({'t': 'key', 'k': k});
    }
  }

  var i = 0;
  while (i < seq.length) {
    final ch = seq[i];
    if (ch == '~') {
      key('enter', 1);
      i++;
      continue;
    }
    // Modifier keys (Shift, Ctrl, Alt) and key groups.
    if ('+^%()'.contains(ch)) return null;
    if (ch != '{') {
      text.write(ch);
      i++;
      continue;
    }
    // "{{}" and "{}}" are the characters { and }.
    if (seq.startsWith('{{}', i) || seq.startsWith('{}}', i)) {
      text.write(seq[i + 1]);
      i += 3;
      continue;
    }
    final end = seq.indexOf('}', i + 1);
    if (end < 0) return null;
    final token = seq.substring(i + 1, end);
    i = end + 1;
    // An empty item, or a placeholder inside a placeholder.
    if (token.isEmpty || token.contains('{')) return null;
    final upper = token.toUpperCase();
    if (upper.startsWith('C:')) continue; // comment
    if (upper.startsWith('DELAY=')) {
      final ms = int.tryParse(token.substring(6).trim());
      if (ms == null || ms < 0) return null;
      flush();
      steps.add({'t': 'gap', 'ms': ms > _maxDelayMs ? _maxDelayMs : ms});
      continue;
    }
    // "{NAME}" or "{NAME count}".
    final sp = token.indexOf(' ');
    final name = sp < 0 ? upper : upper.substring(0, sp);
    final arg = sp < 0 ? '' : token.substring(sp + 1).trim();
    final count = arg.isEmpty ? 1 : int.tryParse(arg);
    final repeat = count == null || count < 0 ? null : (count > _maxRepeat ? _maxRepeat : count);
    if (repeat != null) {
      final k = switch (name) {
        'TAB' => 'tab',
        'ENTER' => 'enter',
        'BACKSPACE' || 'BS' || 'BKSP' => 'backspace',
        _ => null,
      };
      if (k != null) {
        key(k, repeat);
        continue;
      }
      if (name == 'SPACE') {
        text.write(' ' * repeat);
        continue;
      }
      if (name == 'DELAY' && arg.isNotEmpty) {
        flush();
        steps.add({'t': 'delay', 'ms': count! > _maxDelayMs ? _maxDelayMs : count});
        continue;
      }
      if (name == 'CLEARFIELD' && arg.isEmpty) {
        key('clear', 1);
        continue;
      }
      // An escaped character, for example "{+}" or "{x 3}".
      if (sp < 0 ? token.length == 1 : sp == 1) {
        text.write(token[0] * repeat);
        continue;
      }
    }
    // A placeholder of the entry. One that the app does not know stays as
    // it is, and the sequence is not supported.
    final placeholder = '{$token}';
    final value = resolvePlaceholders(db, e, placeholder);
    if (value == placeholder) return null;
    text.write(value);
  }
  flush();
  return steps;
}

/// The auto-type state of the entry and its compiled sequence (null when
/// the state is not [seqOk]).
(String, List<Map<String, Object?>>?) autoTypeOf(KdbxDatabase db, KdbxEntry e) {
  if (!autoTypeEnabled(e)) return (seqOff, null);
  final steps = compileSequence(db, e);
  return steps == null ? (seqUnsupported, null) : (seqOk, steps);
}

/// The text fields of the entry next to title, user name, password and
/// notes, for the key "Fields" of the app keyboard: the URL and the custom
/// fields. The address fields that only the autofill match uses are left
/// out.
List<Map<String, String>> otherFields(KdbxDatabase db, KdbxEntry e) {
  final out = <Map<String, String>>[];
  void add(String name, String key) {
    final v = resolvePlaceholders(db, e, fieldText(e, key));
    if (v.isNotEmpty) out.add({'name': name, 'value': v});
  }

  // An app address in the URL field is for the match only.
  if (!fieldText(e, fUrl).trim().toLowerCase().startsWith('androidapp://')) add('URL', fUrl);
  final custom = e.fields.keys
      .where((k) => !standardFields.contains(k) && !k.startsWith('KP2A_URL') && !k.startsWith('AndroidApp'))
      .toList()
    ..sort();
  for (final k in custom) {
    add(k, k);
  }
  return out;
}
