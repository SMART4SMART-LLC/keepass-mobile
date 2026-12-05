import 'dart:math';

import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/kdbx_util.dart';
import '../core/session.dart';
import 'database_menu.dart';
import 'group_dialogs.dart';
import 'kp_icons.dart';
import 'theme.dart';

class _CustomField {
  _CustomField(String name, String value, this.protected)
      : name = TextEditingController(text: name),
        value = TextEditingController(text: value);

  final TextEditingController name;
  final TextEditingController value;
  bool protected;
  bool shown = false;
}

/// Edits an existing entry ([entry]) or makes a new one in [parent].
class EntryEditScreen extends StatefulWidget {
  const EntryEditScreen({super.key, required this.session, this.entry, this.parent})
      : assert(entry != null || parent != null);

  final DatabaseSession session;
  final KdbxEntry? entry;
  final KdbxGroup? parent;

  @override
  State<EntryEditScreen> createState() => _EntryEditScreenState();
}

class _EntryEditScreenState extends State<EntryEditScreen> {
  final _title = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _url = TextEditingController();
  final _notes = TextEditingController();
  final _tags = TextEditingController();
  final _custom = <_CustomField>[];
  bool _showPassword = false;
  bool _expires = false;
  DateTime? _expiry;
  late KdbxIcon _icon;
  bool _busy = false;

  KdbxDatabase get db => widget.session.db;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    if (e != null) {
      _title.text = fieldText(e, fTitle);
      _user.text = fieldText(e, fUserName);
      _password.text = fieldText(e, fPassword);
      _url.text = fieldText(e, fUrl);
      _notes.text = fieldText(e, fNotes);
      _tags.text = (e.tags ?? const []).join(', ');
      for (final k in e.fields.keys.where((k) => !standardFields.contains(k))) {
        _custom.add(_CustomField(k, fieldText(e, k), isProtected(e, k)));
      }
      _expires = e.times.expires;
      _expiry = e.times.expiry.time?.toLocal();
      _icon = e.icon;
    } else {
      _user.text = db.meta.defaultUser ?? '';
      _password.text = generatePassword(const PasswordOptions());
      _icon = KdbxIcon.key;
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _user, _password, _url, _notes, _tags]) {
      c.dispose();
    }
    for (final f in _custom) {
      f.name.dispose();
      f.value.dispose();
    }
    super.dispose();
  }

  List<String>? _parsedTags() {
    final t = _tags.text.split(RegExp(r'[,;]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    return t.isEmpty ? null : t;
  }

  /// The edited values as field name -> (value, protected).
  Map<String, (String, bool)> _values() {
    final m = <String, (String, bool)>{
      fTitle: (_title.text, protectByDefault(db, fTitle)),
      fUserName: (_user.text, protectByDefault(db, fUserName)),
      fPassword: (_password.text, protectByDefault(db, fPassword)),
      fUrl: (_url.text, protectByDefault(db, fUrl)),
      fNotes: (_notes.text, protectByDefault(db, fNotes)),
    };
    for (final f in _custom) {
      final n = f.name.text.trim();
      if (n.isEmpty || standardFields.contains(n)) continue;
      m[n] = (f.value.text, f.protected);
    }
    return m;
  }

  bool _differs(KdbxEntry e, Map<String, (String, bool)> v) {
    final keys = {...e.fields.keys, ...v.keys};
    for (final k in keys) {
      final nv = v[k];
      if (nv == null) return true;
      if (!e.fields.containsKey(k)) {
        if (nv.$1.isNotEmpty) return true;
        continue;
      }
      if (fieldText(e, k) != nv.$1 || isProtected(e, k) != nv.$2) return true;
    }
    final oldTags = (e.tags ?? const []).join(',');
    if (oldTags != (_parsedTags() ?? const []).join(',')) return true;
    if (e.icon != _icon || e.times.expires != _expires) return true;
    if (_expires && e.times.expiry.time?.toLocal() != _expiry) return true;
    return false;
  }

  void _apply(KdbxEntry e, Map<String, (String, bool)> v) {
    // Standard fields stay in the entry, also when empty (as KeePass does).
    e.fields.removeWhere((k, _) => !standardFields.contains(k) && !v.containsKey(k));
    for (final f in v.entries) {
      setField(e, f.key, f.value.$1, protected: f.value.$2);
    }
    e.tags = _parsedTags();
    if (e.icon != _icon) e.customIcon = null;
    e.icon = _icon;
    e.times.expires = _expires;
    if (_expires && _expiry != null) e.times.expiry = KdbxTime(_expiry!.toUtc());
  }

  Future<void> _save() async {
    final v = _values();
    final s = widget.session;
    final existing = widget.entry;
    if (existing != null) {
      if (!_differs(existing, v)) {
        Navigator.pop(context);
        return;
      }
      createBackup(db, existing);
      _apply(existing, v);
      touch(existing);
    } else {
      final e = db.createEntry(parent: widget.parent!);
      e.times = KdbxTimes.fromTime(nowUtc().time);
      e.fields.clear();
      _apply(e, v);
    }
    setState(() => _busy = true);
    s.markDirty();
    final ok = await saveWithMessage(context, s);
    if (!mounted) return;
    setState(() => _busy = false);
    // On a failed save the change stays in memory and the group screen shows
    // the "not saved" line with a retry.
    if (ok || s.dirty) Navigator.pop(context);
  }

  Future<void> _generate() async {
    final r = await showDialog<String>(context: context, builder: (_) => const GeneratorDialog());
    if (r != null) {
      setState(() {
        _password.text = r;
        _showPassword = true;
      });
    }
  }

  Widget _text(TextEditingController c, String label,
      {bool obscure = false, Widget? suffix, int? lines = 1, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: TextField(
        controller: c,
        obscureText: obscure,
        maxLines: obscure ? 1 : lines,
        minLines: 1,
        keyboardType: type,
        autocorrect: false,
        enableSuggestions: !obscure,
        style: obscure || (suffix != null) ? const TextStyle(fontFamily: 'monospace') : null,
        decoration: InputDecoration(labelText: label, suffixIcon: suffix),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry == null ? 'New entry' : 'Edit entry'),
        actions: [
          IconButton(
            tooltip: 'Save',
            icon: const Icon(Icons.check),
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(children: [
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () async {
                final r = await pickIconDialog(context, _icon);
                if (r != null) setState(() => _icon = r);
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(standardIcon(_icon), size: 32, color: KpColors.blue),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _title,
                autofocus: widget.entry == null,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
            ),
          ]),
        ),
        _text(_user, 'User name'),
        _text(
          _password,
          'Password',
          obscure: !_showPassword,
          suffix: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
            IconButton(tooltip: 'Generate', icon: const Icon(Icons.casino_outlined), onPressed: _generate),
          ]),
        ),
        _text(_url, 'URL', type: TextInputType.url),
        _text(_notes, 'Notes', lines: null, type: TextInputType.multiline),
        _text(_tags, 'Tags (separated by commas)'),
        SwitchListTile(
          title: const Text('Expires'),
          subtitle: _expires && _expiry != null
              ? Text('${_expiry!.year}-${_expiry!.month.toString().padLeft(2, '0')}-'
                  '${_expiry!.day.toString().padLeft(2, '0')}')
              : null,
          value: _expires,
          onChanged: (v) async {
            if (!v) {
              setState(() => _expires = false);
              return;
            }
            final d = await showDatePicker(
              context: context,
              initialDate: _expiry ?? DateTime.now().add(const Duration(days: 90)),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (d != null) {
              setState(() {
                _expires = true;
                _expiry = d;
              });
            }
          },
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
          child: Row(children: [
            const Expanded(
              child: Text('OTHER FIELDS',
                  style: TextStyle(fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: KpColors.blue)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Add field'),
              onPressed: () => setState(() => _custom.add(_CustomField('', '', false))),
            ),
          ]),
        ),
        for (final f in _custom)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
            child: Column(children: [
              Row(children: [
                Expanded(child: TextField(controller: f.name, decoration: const InputDecoration(labelText: 'Name'))),
                IconButton(
                  tooltip: f.protected ? 'Protected' : 'Not protected',
                  icon: Icon(f.protected ? Icons.lock_outline : Icons.lock_open_outlined,
                      color: f.protected ? KpColors.blue : KpColors.grayText),
                  onPressed: () => setState(() => f.protected = !f.protected),
                ),
                IconButton(
                  tooltip: 'Remove field',
                  icon: const Icon(Icons.delete_outline, color: KpColors.grayText),
                  onPressed: () => setState(() => _custom.remove(f)),
                ),
              ]),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextField(
                  controller: f.value,
                  obscureText: f.protected && !f.shown,
                  maxLines: f.protected && !f.shown ? 1 : null,
                  decoration: InputDecoration(
                    labelText: 'Value',
                    suffixIcon: f.protected
                        ? IconButton(
                            icon: Icon(f.shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                            onPressed: () => setState(() => f.shown = !f.shown),
                          )
                        : null,
                  ),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 40),
      ]),
    );
  }
}

class PasswordOptions {
  const PasswordOptions({
    this.length = 20,
    this.upper = true,
    this.lower = true,
    this.digits = true,
    this.special = false,
  });

  final int length;
  final bool upper;
  final bool lower;
  final bool digits;
  final bool special;
}

/// Random password with at least one character of each selected set.
String generatePassword(PasswordOptions o) {
  const up = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  const lo = 'abcdefghijklmnopqrstuvwxyz';
  const di = '0123456789';
  const sp = '!"#\$%&\'()*+,-./:;<=>?@[\\]^_`{|}~';
  final sets = [if (o.upper) up, if (o.lower) lo, if (o.digits) di, if (o.special) sp];
  if (sets.isEmpty || o.length < 1) return '';
  final rnd = Random.secure();
  final all = sets.join();
  final chars = <String>[
    for (final s in sets.take(o.length)) s[rnd.nextInt(s.length)],
  ];
  while (chars.length < o.length) {
    chars.add(all[rnd.nextInt(all.length)]);
  }
  for (var i = chars.length - 1; i > 0; i--) {
    final j = rnd.nextInt(i + 1);
    final t = chars[i];
    chars[i] = chars[j];
    chars[j] = t;
  }
  return chars.join();
}

class GeneratorDialog extends StatefulWidget {
  const GeneratorDialog({super.key});

  @override
  State<GeneratorDialog> createState() => _GeneratorDialogState();
}

class _GeneratorDialogState extends State<GeneratorDialog> {
  var _o = const PasswordOptions();
  late String _pw = generatePassword(_o);

  void _set(PasswordOptions o) => setState(() {
        _o = o;
        _pw = generatePassword(o);
      });

  @override
  Widget build(BuildContext context) {
    PasswordOptions copy({int? length, bool? upper, bool? lower, bool? digits, bool? special}) => PasswordOptions(
          length: length ?? _o.length,
          upper: upper ?? _o.upper,
          lower: lower ?? _o.lower,
          digits: digits ?? _o.digits,
          special: special ?? _o.special,
        );
    return AlertDialog(
      title: const Text('Generate password'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SelectableText(_pw, style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
        const SizedBox(height: 8),
        Row(children: [
          Text('Length ${_o.length}'),
          Expanded(
            child: Slider(
              value: _o.length.toDouble(),
              min: 4,
              max: 64,
              divisions: 60,
              onChanged: (v) => _set(copy(length: v.round())),
            ),
          ),
        ]),
        CheckboxListTile(
            dense: true, title: const Text('A-Z'), value: _o.upper, onChanged: (v) => _set(copy(upper: v))),
        CheckboxListTile(
            dense: true, title: const Text('a-z'), value: _o.lower, onChanged: (v) => _set(copy(lower: v))),
        CheckboxListTile(
            dense: true, title: const Text('0-9'), value: _o.digits, onChanged: (v) => _set(copy(digits: v))),
        CheckboxListTile(
            dense: true, title: const Text('Special'), value: _o.special, onChanged: (v) => _set(copy(special: v))),
      ]),
      actions: [
        TextButton(onPressed: () => _set(_o), child: const Text('New')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _pw), child: const Text('Use')),
      ],
    );
  }
}
