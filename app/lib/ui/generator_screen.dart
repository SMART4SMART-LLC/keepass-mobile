// The password generator screen, with the options of the KeePass dialog
// "Password Generator": Settings, Advanced and Preview.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/pw_generator.dart';
import '../core/pw_profiles.dart';
import 'database_menu.dart';
import 'theme.dart';

const _customMeta = '(Custom)';
const _deriveMeta = '(Derive from previous password)';
const _autoMeta = '(Automatically generated passwords for new entries)';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 15);

/// With [accept] the screen returns the generated password (String) to the
/// caller. Without it the password can be copied.
class GeneratorScreen extends StatefulWidget {
  const GeneratorScreen({super.key, this.previous, this.accept = true});

  /// The current password of the entry: source of the profile "Derive from
  /// previous password".
  final String? previous;
  final bool accept;

  @override
  State<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends State<GeneratorScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late final PwProfiles _profiles = AppScope.read(context).pwProfiles;
  PwProfile? _derived;

  String _profile = _customMeta;
  PwGeneratorType _type = PwGeneratorType.charSet;
  final _length = TextEditingController();
  bool _upper = false;
  bool _lower = false;
  bool _digits = false;
  bool _minus = false;
  bool _underline = false;
  bool _space = false;
  bool _special = false;
  bool _brackets = false;
  bool _latin1 = false;
  final _customChars = TextEditingController();
  final _pattern = TextEditingController();
  bool _permute = false;
  bool _entropy = false;
  bool _noRepeat = false;
  bool _noLookAlike = false;
  final _exclude = TextEditingController();

  /// Additional entropy of the user for this screen, or null.
  List<int>? _userEntropy;
  bool _entropyAsked = false;

  String _password = '';
  String? _error;
  bool _placeholder = false;
  List<String> _samples = const [];
  String? _sampleError;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final prev = widget.previous;
    if (prev != null && prev.isNotEmpty) _derived = PwProfile.deriveFromPassword(prev);
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && _tabs.index == 2) setState(_makeSamples);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // KeePass starts with the derived profile when a password exists, else
    // with the profile for new entries.
    final d = _derived;
    if (d != null) {
      _profile = _deriveMeta;
      _setOptions(d);
    } else {
      _profile = _autoMeta;
      _setOptions(_profiles.auto);
    }
    _generate();
    if (_entropy) WidgetsBinding.instance.addPostFrameCallback((_) => _askEntropyOnce());
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in [_length, _customChars, _pattern, _exclude]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _lengthValue => (int.tryParse(_length.text.trim()) ?? 0).clamp(0, PwProfile.maxLength);

  /// The settings of the screen as a profile.
  PwProfile _options() {
    final p = PwProfile()
      ..name = _profile
      ..type = _type
      ..length = _lengthValue
      ..pattern = _pattern.text
      ..patternPermutePassword = _permute
      ..collectUserEntropy = _entropy
      ..noRepeatingCharacters = _noRepeat
      ..excludeLookAlike = _noLookAlike
      ..excludeCharacters = _exclude.text;
    final cs = PwCharSet();
    if (_upper) cs.add(PwCharSet.upperCase);
    if (_lower) cs.add(PwCharSet.lowerCase);
    if (_digits) cs.add(PwCharSet.digits);
    if (_special) cs.add(PwCharSet.special);
    if (_latin1) cs.add(PwCharSet.latin1S);
    if (_minus) cs.add('-');
    if (_underline) cs.add('_');
    if (_space) cs.add(' ');
    if (_brackets) cs.add(PwCharSet.brackets);
    cs.add(_customChars.text);
    p.charSet = cs;
    return p;
  }

  /// Shows the settings of a profile. A profile of a custom algorithm
  /// (plugin) is shown as a character set profile.
  void _setOptions(PwProfile p) {
    _type = p.type == PwGeneratorType.pattern ? PwGeneratorType.pattern : PwGeneratorType.charSet;
    _length.text = '${p.length}';
    final pcs = PwCharSet(p.charSet.toString());
    _upper = pcs.removeIfAllExist(PwCharSet.upperCase);
    _lower = pcs.removeIfAllExist(PwCharSet.lowerCase);
    _digits = pcs.removeIfAllExist(PwCharSet.digits);
    _special = pcs.removeIfAllExist(PwCharSet.special);
    _latin1 = pcs.removeIfAllExist(PwCharSet.latin1S);
    _minus = pcs.removeIfAllExist('-');
    _underline = pcs.removeIfAllExist('_');
    _space = pcs.removeIfAllExist(' ');
    _brackets = pcs.removeIfAllExist(PwCharSet.brackets);
    _customChars.text = pcs.toString();
    _pattern.text = p.pattern;
    _permute = p.patternPermutePassword;
    _entropy = p.collectUserEntropy;
    _noRepeat = p.noRepeatingCharacters;
    _noLookAlike = p.excludeLookAlike;
    _exclude.text = p.excludeCharacters;
  }

  /// Makes the password of the header and, on the preview tab, the samples.
  void _generate() {
    final p = _options();
    final r = pwGenerateAcceptable(p, userEntropy: _entropy ? _userEntropy : null);
    _password = r.result.ok ? r.result.password : '';
    _error = r.result.ok ? null : pwgErrorText(r.result.error);
    _placeholder = r.placeholder;
    if (_tabs.index == 2) _makeSamples();
  }

  void _makeSamples() {
    final p = _options();
    final list = <String>[];
    _sampleError = null;
    var chars = 0;
    for (var i = 0; i < 30; i++) {
      final r = pwGenerateAcceptable(p, userEntropy: _entropy ? _userEntropy : null).result;
      if (!r.ok) {
        _sampleError = pwgErrorText(r.error);
        list.clear();
        break;
      }
      list.add(r.password);
      chars += r.password.length;
      // Long passwords: a few samples are enough.
      if (chars > 20000 && list.length >= 2) break;
    }
    _samples = list;
  }

  /// The user changed a setting: the profile is "(Custom)" from now on.
  void _changed(VoidCallback change) {
    setState(() {
      change();
      _profile = _customMeta;
      _generate();
    });
  }

  Future<void> _askEntropyOnce() async {
    if (_entropyAsked || !mounted) return;
    _entropyAsked = true;
    final e = await showDialog<List<int>>(context: context, builder: (_) => const _EntropyDialog());
    if (!mounted) return;
    setState(() {
      _userEntropy = e;
      _generate();
    });
  }

  Future<void> _selectProfile(String name) async {
    PwProfile? p;
    if (name == _deriveMeta) {
      p = _derived;
    } else if (name == _autoMeta) {
      p = _profiles.auto;
    } else if (name != _customMeta) {
      p = _profiles.byName(name);
    }
    setState(() {
      _profile = name;
      if (p != null) _setOptions(p);
      _generate();
    });
    if (_entropy) await _askEntropyOnce();
  }

  List<String> get _profileNames => [
        _customMeta,
        if (_derived != null) _deriveMeta,
        _autoMeta,
        for (final p in _profiles.all()) p.name,
      ];

  bool get _canDelete =>
      _profile != _customMeta && _profile != _deriveMeta && _profile != _autoMeta && !isBuiltInProfile(_profile);

  Future<void> _saveProfile() async {
    final existing = [_autoMeta, for (final p in _profiles.user) p.name];
    final name = await showDialog<String>(context: context, builder: (_) => _ProfileNameDialog(existing: existing));
    if (name == null || !mounted) return;
    final n = name.trim();
    final lower = n.toLowerCase();
    if (n.isEmpty || lower == _customMeta.toLowerCase() || lower == _deriveMeta.toLowerCase() || isBuiltInProfile(n)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('The entered name is invalid and cannot be used.')));
      return;
    }
    final p = _options();
    if (lower == _autoMeta.toLowerCase()) {
      await _profiles.setAuto(p);
      if (mounted) setState(() => _profile = _autoMeta);
    } else {
      p.name = n;
      await _profiles.saveUser(p);
      // The stored name can differ in case from the typed name.
      final stored = _profiles.user.firstWhere((u) => u.name.toLowerCase() == lower).name;
      if (mounted) setState(() => _profile = stored);
    }
  }

  Future<void> _deleteProfile() async {
    final name = _profile;
    if (!_canDelete) return;
    if (!await confirm(context, 'Delete profile?', name, action: 'Delete')) return;
    await _profiles.removeUser(name);
    if (mounted) setState(() => _profile = _customMeta);
  }

  Future<void> _copy() async {
    if (_password.isEmpty) return;
    await AppScope.read(context).copySecret(_password);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Password copied.')));
  }

  Widget _check(String label, bool value, ValueChanged<bool> set, {bool enabled = true}) => CheckboxListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.only(left: 28, right: 16),
        title: Text(label, style: const TextStyle(fontSize: 14.5)),
        value: value,
        enabled: enabled,
        onChanged: (v) => _changed(() => set(v ?? false)),
      );

  Widget _settingsTab() {
    final cs = _type == PwGeneratorType.charSet;
    final pt = _type == PwGeneratorType.pattern;
    final names = _profileNames;
    return ListView(padding: const EdgeInsets.only(top: 12, bottom: 32), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 4, 4),
        child: Row(children: [
          Expanded(
            child: InputDecorator(
              decoration: const InputDecoration(
                  labelText: 'Profile', contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: names.contains(_profile) ? _profile : _customMeta,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    for (final n in names)
                      DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) {
                    if (v != null) _selectProfile(v);
                  },
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Save as profile',
            icon: const Icon(Icons.save_outlined, color: KpColors.blue),
            onPressed: _saveProfile,
          ),
          IconButton(
            tooltip: 'Delete profile',
            icon: const Icon(Icons.delete_outline),
            onPressed: _canDelete ? _deleteProfile : null,
          ),
        ]),
      ),
      RadioGroup<PwGeneratorType>(
        groupValue: _type,
        onChanged: (v) {
          if (v != null) _changed(() => _type = v);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const RadioListTile<PwGeneratorType>(
            value: PwGeneratorType.charSet,
            title: Text('Generate using character set', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 0, 4, 4),
            child: Row(children: [
              Expanded(
                child: Text('Length of generated password',
                    style: TextStyle(fontSize: 14.5, color: cs ? null : KpColors.grayText)),
              ),
              IconButton(
                tooltip: 'Shorter',
                icon: const Icon(Icons.remove),
                onPressed: cs && _lengthValue > 0 ? () => _changed(() => _length.text = '${_lengthValue - 1}') : null,
              ),
              SizedBox(
                width: 76,
                child: TextField(
                  controller: _length,
                  enabled: cs,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                  onChanged: (_) => _changed(() {}),
                ),
              ),
              IconButton(
                tooltip: 'Longer',
                icon: const Icon(Icons.add),
                onPressed: cs && _lengthValue < PwProfile.maxLength
                    ? () => _changed(() => _length.text = '${_lengthValue + 1}')
                    : null,
              ),
            ]),
          ),
          _check('Upper-case (A, B, C, ...)', _upper, (v) => _upper = v, enabled: cs),
          _check('Lower-case (a, b, c, ...)', _lower, (v) => _lower = v, enabled: cs),
          _check('Digits (0, 1, 2, ...)', _digits, (v) => _digits = v, enabled: cs),
          _check('Minus (-)', _minus, (v) => _minus = v, enabled: cs),
          _check('Underline (_)', _underline, (v) => _underline = v, enabled: cs),
          _check('Space ( )', _space, (v) => _space = v, enabled: cs),
          _check('Special (!, \$, %, &, ...)', _special, (v) => _special = v, enabled: cs),
          _check('Brackets ([, ], {, }, (, ), <, >)', _brackets, (v) => _brackets = v, enabled: cs),
          _check('Latin-1 Supplement (\u00C4, \u00B5, \u00B6, ...)', _latin1, (v) => _latin1 = v, enabled: cs),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 8, 16, 8),
            child: TextField(
              controller: _customChars,
              enabled: cs,
              autocorrect: false,
              enableSuggestions: false,
              style: _mono,
              decoration: const InputDecoration(labelText: 'Also include the following characters'),
              onChanged: (_) => _changed(() {}),
            ),
          ),
          const RadioListTile<PwGeneratorType>(
            value: PwGeneratorType.pattern,
            title: Text('Generate using pattern', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(40, 0, 16, 4),
            child: TextField(
              controller: _pattern,
              enabled: pt,
              autocorrect: false,
              enableSuggestions: false,
              style: _mono,
              decoration: InputDecoration(
                labelText: 'Pattern',
                suffixIcon: IconButton(
                  tooltip: 'Pattern help',
                  icon: const Icon(Icons.help_outline),
                  onPressed: () => showDialog<void>(context: context, builder: (_) => const _PatternHelp()),
                ),
              ),
              onChanged: (_) => _changed(() {}),
            ),
          ),
          _check('Randomly permute characters of password', _permute, (v) => _permute = v, enabled: pt),
        ]),
      ),
      const Divider(height: 24),
      CheckboxListTile(
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Show dialog for collecting user input as additional entropy',
            style: TextStyle(fontSize: 14.5)),
        value: _entropy,
        onChanged: (v) async {
          final on = v ?? false;
          _changed(() {
            _entropy = on;
            if (on) _entropyAsked = false;
          });
          if (on) await _askEntropyOnce();
        },
      ),
    ]);
  }

  Widget _advancedTab() => ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Each character must occur at most once *'),
          value: _noRepeat,
          onChanged: (v) => _changed(() => _noRepeat = v ?? false),
        ),
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Exclude look-alike characters (O0, Il1|) *'),
          value: _noLookAlike,
          onChanged: (v) => _changed(() => _noLookAlike = v ?? false),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: TextField(
            controller: _exclude,
            autocorrect: false,
            enableSuggestions: false,
            style: _mono,
            decoration: const InputDecoration(labelText: 'Exclude the following characters *'),
            onChanged: (_) => _changed(() {}),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            '* Options/rules marked with an asterisk reduce the security of generated passwords. Only enable them '
            'if you are forced to follow such rules by the website, application or password policy.',
            style: TextStyle(color: KpColors.grayText),
          ),
        ),
      ]);

  Widget _previewTab() => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
        const Text('Here you see a few sample passwords matching the rules specified on the first tab pages.',
            style: TextStyle(color: KpColors.grayText)),
        const SizedBox(height: 12),
        if (_sampleError != null)
          Text('Failed to generate a password.\n\n$_sampleError', style: const TextStyle(color: KpColors.warn))
        else
          SelectableText(_samples.join('\n'), style: _mono),
      ]);

  @override
  Widget build(BuildContext context) {
    final reduced = _noRepeat || _noLookAlike || _exclude.text.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Password generator'),
        actions: [
          if (widget.accept)
            IconButton(
              tooltip: 'Use this password',
              icon: const Icon(Icons.check),
              onPressed: _error == null ? () => Navigator.pop(context, _password) : null,
            )
          else
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy),
              onPressed: _password.isEmpty ? null : _copy,
            ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            const Tab(text: 'Settings'),
            Tab(text: reduced ? 'Advanced (!)' : 'Advanced'),
            const Tab(text: 'Preview'),
          ],
        ),
      ),
      body: Column(children: [
        Material(
          color: KpColors.gray,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(children: [
              Expanded(
                child: _error != null
                    ? Text(_error!, style: const TextStyle(color: KpColors.warn))
                    : SelectableText(_password, maxLines: 3, minLines: 1, style: _mono.copyWith(fontSize: 16)),
              ),
              IconButton(
                tooltip: 'New password',
                icon: const Icon(Icons.refresh, color: KpColors.blue),
                onPressed: () => setState(_generate),
              ),
            ]),
          ),
        ),
        if (_placeholder)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Text(
              'The generated password contains a placeholder. When the password is used, the placeholder is '
              'replaced, so a different password can be used.',
              style: TextStyle(color: KpColors.warn, fontSize: 13),
            ),
          ),
        const Divider(),
        Expanded(
          child: TabBarView(controller: _tabs, children: [_settingsTab(), _advancedTab(), _previewTab()]),
        ),
      ]),
    );
  }
}

/// Asks for the name of a profile to save. An existing name can be tapped
/// to replace that profile.
class _ProfileNameDialog extends StatefulWidget {
  const _ProfileNameDialog({required this.existing});

  final List<String> existing;

  @override
  State<_ProfileNameDialog> createState() => _ProfileNameDialogState();
}

class _ProfileNameDialogState extends State<_ProfileNameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save as profile'),
      scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        const Text('Enter a name for the new profile or select an existing profile to overwrite it:'),
        const SizedBox(height: 12),
        TextField(controller: _name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 8),
        for (final n in widget.existing)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(n),
            onTap: () => setState(() => _name.text = n),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _name.text), child: const Text('OK')),
      ],
    );
  }
}

class _PatternHelp extends StatelessWidget {
  const _PatternHelp();

  static const _rows = <(String, String)>[
    ('a', 'Lower-case letter or digit'),
    ('A', 'Letter (both cases) or digit'),
    ('U', 'Upper-case letter or digit'),
    ('d', 'Digit'),
    ('h', 'Lower-case hex character'),
    ('H', 'Upper-case hex character'),
    ('l', 'Lower-case letter'),
    ('L', 'Letter (both cases)'),
    ('u', 'Upper-case letter'),
    ('v', 'Lower-case vowel'),
    ('V', 'Vowel (both cases)'),
    ('Z', 'Upper-case vowel'),
    ('c', 'Lower-case consonant'),
    ('C', 'Consonant (both cases)'),
    ('z', 'Upper-case consonant'),
    ('p', 'Punctuation: , . ; :'),
    ('b', 'Bracket: ( ) [ ] { } < >'),
    ('s', 'Special character of ASCII'),
    ('S', 'Letter, digit or special character of ASCII'),
    ('x', 'Character of Latin-1 Supplement'),
    (r'\', 'The next character as it is'),
    ('{n}', 'Repeat the item before n times'),
    ('[...]', 'One character of an own set'),
    ('[..^..]', 'Own set: the characters after ^ are removed'),
  ];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pattern'),
      scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final (k, v) in _rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 72, child: Text(k, style: _mono)),
              Expanded(child: Text(v)),
            ]),
          ),
        const SizedBox(height: 10),
        const Text(r'Examples: dddd is four digits. H{8} is eight hex characters. [dp]{6} is six digits or '
            r'punctuation characters. [A^\0\O]{12} is twelve letters or digits without 0 and O.'),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Collects random input of the user (KeePass "Entropy Collection"): finger
/// movement and typed characters. Returns the SHA-256 of the input.
class _EntropyDialog extends StatefulWidget {
  const _EntropyDialog();

  @override
  State<_EntropyDialog> createState() => _EntropyDialogState();
}

class _EntropyDialogState extends State<_EntropyDialog> {
  final _text = TextEditingController();
  final _out = _DigestSink();
  late final ByteConversionSink _hash = sha256.startChunkedConversion(_out);
  double _bits = 0;

  @override
  void initState() {
    super.initState();
    final rnd = Random.secure();
    _hash.add([for (var i = 0; i < 16; i++) rnd.nextInt(256)]);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _move(PointerEvent e) {
    final b = ByteData(16)
      ..setInt64(0, DateTime.now().microsecondsSinceEpoch)
      ..setInt32(8, e.localPosition.dx.round())
      ..setInt32(12, e.localPosition.dy.round());
    _hash.add(b.buffer.asUint8List());
    setState(() => _bits += 0.125);
  }

  void _ok() {
    if (_text.text.isNotEmpty) _hash.add(_text.text.codeUnits.expand((u) => [u & 0xFF, u >> 8]).toList());
    _hash.close();
    Navigator.pop(context, _out.value?.bytes);
  }

  @override
  Widget build(BuildContext context) {
    final bits = min(_bits.floor(), 256);
    return AlertDialog(
      title: const Text('Entropy collection'),
      scrollable: true,
      content: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        const Text('Move a finger randomly in the following field to generate random bits:'),
        const SizedBox(height: 8),
        // The drag callbacks keep the dialog from scrolling under the finger.
        GestureDetector(
          onVerticalDragUpdate: (_) {},
          onHorizontalDragUpdate: (_) {},
          child: Listener(
            onPointerMove: _move,
            onPointerDown: _move,
            child: Container(
              height: 150,
              decoration: BoxDecoration(
                color: KpColors.gray,
                border: Border.all(color: KpColors.grayLine),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: LinearProgressIndicator(value: bits / 256, minHeight: 6)),
          const SizedBox(width: 10),
          Text('$bits bits'),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autocorrect: false,
          enableSuggestions: false,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Type random characters'),
        ),
        const SizedBox(height: 6),
        const Text('You do not need to remember them.', style: TextStyle(color: KpColors.grayText, fontSize: 13)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: _ok, child: const Text('OK')),
      ],
    );
  }
}
