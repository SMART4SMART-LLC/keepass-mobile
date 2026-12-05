// Trigger wizard: makes a new trigger (from a template or blank) or edits an
// existing one, step by step: When (events), If (conditions), Do (actions),
// Name and options. The result goes back with Navigator.pop; the caller
// stores it.
import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/placeholders.dart';
import '../core/platform.dart';
import '../core/log.dart';
import '../triggers/trigger_model.dart';
import '../triggers/trigger_text.dart';
import '../triggers/trigger_types.dart';
import 'entry_picker.dart';
import 'theme.dart';

class TriggerWizardScreen extends StatefulWidget {
  const TriggerWizardScreen({
    super.key,
    this.trigger,
    this.db,
    this.masterHost = '',
    this.triggerNames = const [],
  });

  /// The trigger to edit (a copy is edited), or null for a new trigger.
  final Trigger? trigger;

  /// The open database, for references to entries ({REF:...}). Can be null.
  final KdbxDatabase? db;

  /// Host and port of the synchronization target of the open database,
  /// for the templates and the reachability condition. Empty when unknown.
  final String masterHost;

  /// Names of the other triggers (for "Change trigger on/off state").
  final List<String> triggerNames;

  @override
  State<TriggerWizardScreen> createState() => _TriggerWizardScreenState();
}

const _steps = ['When', 'If', 'Do', 'Name'];

class _TriggerWizardScreenState extends State<TriggerWizardScreen> {
  Trigger? _t;

  /// -1: template step (new trigger only), 0 to 3: the steps of [_steps].
  late int _step;
  bool _changed = false;
  final _name = TextEditingController();
  final _comments = TextEditingController();

  @override
  void initState() {
    super.initState();
    final t = widget.trigger;
    if (t != null) {
      _t = t.copy();
      _step = 0;
      _name.text = t.name;
      _comments.text = t.comments;
    } else {
      _step = -1;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _comments.dispose();
    super.dispose();
  }

  bool get _isNew => widget.trigger == null;

  void _useTemplate(TriggerTemplate tpl) {
    final t = tpl.build(widget.masterHost);
    setState(() {
      _t = t;
      _name.text = t.name;
      _comments.text = t.comments;
      _step = 0;
      _changed = true;
    });
  }

  Future<bool> _confirmDiscard() async {
    if (!_changed) return true;
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Discard the changes?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
        ],
      ),
    );
    return r ?? false;
  }

  Future<void> _close() async {
    if (await _confirmDiscard() && mounted) Navigator.pop(context);
  }

  void _save() {
    final t = _t!;
    t.name = _name.text.trim();
    t.comments = _comments.text.trim();
    if (t.name.isEmpty) {
      setState(() => _step = 3);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Give the trigger a name.')));
      return;
    }
    if (_isNew) t.on = t.initiallyOn;
    Navigator.pop(context, t);
  }

  List<TriggerObject> _list(PartKind k) => switch (k) {
        PartKind.event => _t!.events,
        PartKind.condition => _t!.conditions,
        PartKind.action => _t!.actions,
      };

  Future<void> _add(PartKind kind) async {
    final type = await showModalBottomSheet<TriggerType>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _TypePicker(kind: kind),
    );
    if (type == null || !mounted) return;
    var o = newObject(type);
    if (type.params.isNotEmpty || kind == PartKind.condition) {
      final edited = await _edit(kind, o);
      if (edited == null) return;
      o = edited;
    }
    setState(() {
      _list(kind).add(o);
      _changed = true;
    });
  }

  Future<TriggerObject?> _edit(PartKind kind, TriggerObject o) => Navigator.of(context).push<TriggerObject>(
        MaterialPageRoute(
          builder: (_) => TriggerObjectEditor(
            kind: kind,
            object: o.copy(),
            db: widget.db,
            masterHost: widget.masterHost,
            triggerNames: widget.triggerNames,
          ),
        ),
      );

  Future<void> _editAt(PartKind kind, int i) async {
    final r = await _edit(kind, _list(kind)[i]);
    if (r == null) return;
    setState(() {
      _list(kind)[i] = r;
      _changed = true;
    });
  }

  // ------------------------------------------------------------ steps

  Widget _templateStep() {
    return ListView(children: [
      const _Intro('Start from a template, or from a blank trigger. You can change everything in the next steps.'),
      if (widget.masterHost.isEmpty)
        const _Intro('This database has no synchronization target yet, so the templates do not check if the master can '
            'be reached. Set the target in the database menu first, or add the check in step "If".',
            warn: true),
      for (final tpl in triggerTemplates) ...[
        ListTile(
          leading: Icon(tpl.title == 'Blank trigger' ? Icons.add : Icons.sync, color: KpColors.blue),
          title: Text(tpl.title),
          subtitle: Text(tpl.help),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _useTemplate(tpl),
        ),
        const Divider(indent: 72),
      ],
    ]);
  }

  Widget _partStep(PartKind kind) {
    final list = _list(kind);
    final intro = switch (kind) {
      PartKind.event => 'The trigger runs when one of these events happens.',
      PartKind.condition => 'All of these conditions must be true. Without conditions the trigger always runs.',
      PartKind.action => 'These actions run in this order. Hold an action and drag it to change the order.',
    };
    final empty = switch (kind) {
      PartKind.event => 'No event yet. Without an event the trigger never runs.',
      PartKind.condition => 'No condition.',
      PartKind.action => 'No action yet. Without an action the trigger does nothing.',
    };
    final addLabel = switch (kind) {
      PartKind.event => 'Add event',
      PartKind.condition => 'Add condition',
      PartKind.action => 'Add action',
    };
    Widget row(int i) {
      final o = list[i];
      final type = findType(typesOf(kind), o.type);
      final supported = type?.supported ?? false;
      return ListTile(
        key: ObjectKey(o),
        leading: Icon(
            switch (kind) {
              PartKind.event => Icons.bolt_outlined,
              PartKind.condition => Icons.rule,
              PartKind.action => Icons.play_arrow_outlined,
            },
            color: supported ? KpColors.blue : KpColors.warn),
        title: Text(describe(kind, o)),
        subtitle: supported ? null : const Text('Kept in the file; the phone does not run it.'),
        onTap: () => _editAt(kind, i),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline, color: KpColors.grayText),
            onPressed: () => setState(() {
              list.removeAt(i);
              _changed = true;
            }),
          ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Intro(intro),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(empty, style: const TextStyle(color: KpColors.grayText)),
        ),
      Flexible(
        child: kind == PartKind.action
            ? ReorderableListView(
                shrinkWrap: true,
                // The new index is already adjusted for the removed item.
                onReorderItem: (a, b) => setState(() {
                  list.insert(b, list.removeAt(a));
                  _changed = true;
                }),
                children: [for (var i = 0; i < list.length; i++) row(i)],
              )
            : ListView(shrinkWrap: true, children: [for (var i = 0; i < list.length; i++) row(i)]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          icon: const Icon(Icons.add),
          label: Text(addLabel),
          onPressed: () => _add(kind),
        ),
      ),
    ]);
  }

  Widget _nameStep() {
    final t = _t!;
    final warnings = <String>[
      if (t.events.isEmpty) 'The trigger has no event, so it never runs.',
      if (t.actions.isEmpty) 'The trigger has no action, so it does nothing.',
    ];
    String lines(PartKind k) {
      final l = _list(k);
      return l.isEmpty ? '-' : l.map((o) => describe(k, o)).join('\n');
    }

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (_) => _changed = true,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: _comments,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Comments (optional)'),
          onChanged: (_) => _changed = true,
        ),
      ),
      SwitchListTile(
        title: const Text('Enabled'),
        value: t.enabled,
        onChanged: (v) => setState(() {
          t.enabled = v;
          _changed = true;
        }),
      ),
      SwitchListTile(
        title: const Text('Initially on'),
        subtitle: const Text('The trigger is on when the app starts.'),
        value: t.initiallyOn,
        onChanged: (v) => setState(() {
          t.initiallyOn = v;
          _changed = true;
        }),
      ),
      SwitchListTile(
        title: const Text('Turn off after executing actions'),
        subtitle: const Text('The trigger runs once, until the app starts again.'),
        value: t.turnOffAfterAction,
        onChanged: (v) => setState(() {
          t.turnOffAfterAction = v;
          _changed = true;
        }),
      ),
      const Divider(),
      for (final w in warnings) _Intro(w, warn: true),
      _Summary('When', lines(PartKind.event)),
      _Summary('If', lines(PartKind.condition)),
      _Summary('Do', lines(PartKind.action)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_step) {
      -1 => _templateStep(),
      0 => _partStep(PartKind.event),
      1 => _partStep(PartKind.condition),
      2 => _partStep(PartKind.action),
      _ => _nameStep(),
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_step > 0 || (_step == 0 && _isNew)) {
          setState(() => _step--);
        } else {
          _close();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _close),
          title: Text(_isNew ? 'New trigger' : 'Edit trigger'),
          actions: [
            if (_t != null) TextButton(onPressed: _save, child: const Text('SAVE', style: TextStyle(color: Colors.white))),
          ],
        ),
        body: Column(children: [
          if (_step >= 0) _StepBar(step: _step, onTap: (i) => setState(() => _step = i)),
          if (_step >= 0) const Divider(),
          Expanded(child: body),
        ]),
        bottomNavigationBar: _step < 0
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: Row(children: [
                    if (_step > 0 || _isNew)
                      TextButton.icon(
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Back'),
                        onPressed: () => setState(() => _step--),
                      ),
                    const Spacer(),
                    if (_step < 3)
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
                        onPressed: () => setState(() => _step++),
                        child: const Text('Next'),
                      )
                    else
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
                        onPressed: _save,
                        child: const Text('Save'),
                      ),
                  ]),
                ),
              ),
      ),
    );
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.onTap});

  final int step;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(children: [
        for (var i = 0; i < _steps.length; i++)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => onTap(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: i == step ? KpColors.blue : (i < step ? KpColors.blueLight : KpColors.gray),
                    child: Text('${i + 1}',
                        style: TextStyle(
                            fontSize: 13,
                            color: i == step ? Colors.white : (i < step ? KpColors.blueDark : KpColors.grayText))),
                  ),
                  const SizedBox(height: 4),
                  Text(_steps[i],
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: i == step ? FontWeight.w600 : FontWeight.normal,
                          color: i == step ? KpColors.blue : KpColors.grayText)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro(this.text, {this.warn = false});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Text(text, style: TextStyle(color: warn ? KpColors.warn : KpColors.grayText)),
      );
}

class _Summary extends StatelessWidget {
  const _Summary(this.label, this.text);

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 48,
            child: Text(label.toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: KpColors.blue, height: 1.6)),
          ),
          Expanded(child: Text(text)),
        ]),
      );
}

/// Bottom sheet with the types that the phone supports.
class _TypePicker extends StatelessWidget {
  const _TypePicker({required this.kind});

  final PartKind kind;

  @override
  Widget build(BuildContext context) {
    final types = typesOf(kind).where((t) => t.supported).toList();
    final title = switch (kind) {
      PartKind.event => 'Event',
      PartKind.condition => 'Condition',
      PartKind.action => 'Action',
    };
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final t in types)
            ListTile(
              title: Text(t.name),
              subtitle: t.help == null ? null : Text(t.help!),
              onTap: () => Navigator.pop(context, t),
            ),
        ]),
      ),
    );
  }
}

/// Edits the parameters of one event, condition or action.
class TriggerObjectEditor extends StatefulWidget {
  const TriggerObjectEditor({
    super.key,
    required this.kind,
    required this.object,
    this.db,
    this.masterHost = '',
    this.triggerNames = const [],
  });

  final PartKind kind;
  final TriggerObject object;
  final KdbxDatabase? db;
  final String masterHost;
  final List<String> triggerNames;

  @override
  State<TriggerObjectEditor> createState() => _TriggerObjectEditorState();
}

class _TriggerObjectEditorState extends State<TriggerObjectEditor> {
  late final TriggerType? _type = findType(typesOf(widget.kind), widget.object.type);
  final _ctrl = <int, TextEditingController>{};
  final _shown = <int>{};

  TriggerObject get o => widget.object;

  @override
  void initState() {
    super.initState();
    final t = _type;
    if (t == null) return;
    // Objects from other programs can have fewer parameters than KeePass
    // defines; the missing ones get their default value.
    while (o.params.length < t.params.length) {
      o.params.add(t.params[o.params.length].defaultValue);
    }
    for (var i = 0; i < t.params.length; i++) {
      final k = t.params[i].kind;
      if (k == ParamKind.text || k == ParamKind.secret || k == ParamKind.path || k == ParamKind.uint) {
        _ctrl[i] = TextEditingController(text: o.params[i]);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _ctrl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final t = _type;
    if (t != null) {
      for (final e in _ctrl.entries) {
        var v = e.value.text;
        if (t.params[e.key].kind == ParamKind.uint) {
          v = '${int.tryParse(v.trim()) ?? 0}';
          if (v.startsWith('-')) v = '0';
        }
        o.params[e.key] = v;
      }
    }
    Navigator.pop(context, o);
  }

  Future<void> _insertReference(int i, String field) async {
    final db = widget.db;
    if (db == null) return;
    final e = await pickEntryDialog(context, db);
    if (e == null) return;
    setState(() => _ctrl[i]!.text = '{REF:$field@I:${uuidHex(e.uuid)}}');
  }

  Future<void> _pickFile(int i) async {
    try {
      final d = await Documents.open(writable: false);
      if (d != null) setState(() => _ctrl[i]!.text = d.uri);
    } catch (e) {
      AppLog.error('trigger file picker', e);
    }
  }

  /// Help buttons under some parameters.
  List<Widget> _assist(int i) {
    final t = _type!;
    final hasDb = widget.db != null;
    if (t == Act.synchronize && i == 1 && hasDb) {
      return [_AssistButton('User name from an entry', () => _insertReference(i, 'U'))];
    }
    if (t == Act.synchronize && i == 2 && hasDb) {
      return [_AssistButton('Password from an entry', () => _insertReference(i, 'P'))];
    }
    if (t == Act.synchronize && i == 0) {
      return [_AssistButton('Use the stored target', () => setState(() => _ctrl[i]!.text = ''))];
    }
    if (t == Cond.hostReachable && widget.masterHost.isNotEmpty) {
      return [_AssistButton('Use the master: ${widget.masterHost}', () => setState(() => _ctrl[i]!.text = widget.masterHost))];
    }
    if (t == Cond.fileExists) {
      return [_AssistButton('Select a file', () => _pickFile(i))];
    }
    if (t == Act.changeTriggerState && i == 0 && widget.triggerNames.isNotEmpty) {
      return [
        for (final n in widget.triggerNames.take(6)) _AssistButton(n, () => setState(() => _ctrl[i]!.text = n)),
      ];
    }
    return const [];
  }

  Widget _field(int i) {
    final spec = _type!.params[i];
    switch (spec.kind) {
      case ParamKind.bool:
        return SwitchListTile(
          title: Text(spec.name),
          subtitle: spec.help == null ? null : Text(spec.help!),
          value: o.params[i].trim().toLowerCase() == 'true',
          onChanged: (v) => setState(() => o.params[i] = v ? 'True' : 'False'),
        );
      case ParamKind.compare:
      case ParamKind.choice:
        final choices = spec.kind == ParamKind.compare ? StringCompare.names : spec.choices;
        final current = int.tryParse(o.params[i].trim()) ?? choices.keys.first;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: DropdownButtonFormField<int>(
            initialValue: current,
            decoration: InputDecoration(labelText: spec.name),
            items: [
              for (final c in choices.entries) DropdownMenuItem(value: c.key, child: Text(c.value)),
              if (!choices.containsKey(current))
                DropdownMenuItem(value: current, child: Text('Value $current (not on the phone)')),
            ],
            onChanged: (v) => setState(() => o.params[i] = '${v ?? current}'),
          ),
        );
      case ParamKind.text:
      case ParamKind.secret:
      case ParamKind.path:
      case ParamKind.uint:
        final secret = spec.kind == ParamKind.secret;
        final assist = _assist(i);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _ctrl[i],
              obscureText: secret && !_shown.contains(i),
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: switch (spec.kind) {
                ParamKind.uint => TextInputType.number,
                ParamKind.path => TextInputType.url,
                _ => TextInputType.text,
              },
              decoration: InputDecoration(
                labelText: spec.name,
                helperText: spec.help,
                helperMaxLines: 3,
                suffixIcon: secret
                    ? IconButton(
                        icon: Icon(_shown.contains(i) ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        onPressed: () => setState(() => _shown.contains(i) ? _shown.remove(i) : _shown.add(i)),
                      )
                    : null,
              ),
            ),
            if (assist.isNotEmpty) Wrap(spacing: 8, children: assist),
          ]),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _type;
    return Scaffold(
      appBar: AppBar(
        title: Text(t?.name ?? 'Unknown type'),
        actions: [IconButton(tooltip: 'Done', icon: const Icon(Icons.check), onPressed: _done)],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (t?.help != null) _Intro(t!.help!),
        if (t == null || !t.supported) ...[
          const _Intro('The phone does not run this type. It stays in the trigger file unchanged.', warn: true),
          for (var i = 0; i < o.params.length; i++)
            ListTile(dense: true, title: Text('Parameter ${i + 1}'), subtitle: Text(o.params[i].isEmpty ? '(empty)' : o.params[i])),
        ] else ...[
          for (var i = 0; i < t.params.length; i++) _field(i),
          if (t.params.isEmpty && widget.kind != PartKind.condition)
            const _Intro('This type has no parameters.'),
        ],
        if (widget.kind == PartKind.condition)
          SwitchListTile(
            title: const Text('Negate'),
            subtitle: const Text('The condition is true when the test is false.'),
            value: o.negate,
            onChanged: (v) => setState(() => o.negate = v),
          ),
      ]),
    );
  }
}

class _AssistButton extends StatelessWidget {
  const _AssistButton(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
        onPressed: onPressed,
        child: Text(label),
      );
}
