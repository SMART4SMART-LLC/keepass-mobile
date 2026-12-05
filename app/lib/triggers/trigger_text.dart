// Plain-language summaries of triggers and of their events, conditions and
// actions, and the templates of the trigger wizard.
import 'trigger_model.dart';
import 'trigger_params.dart';
import 'trigger_types.dart';

enum PartKind { event, condition, action }

List<TriggerType> typesOf(PartKind k) => switch (k) {
      PartKind.event => Ev.all,
      PartKind.condition => Cond.all,
      PartKind.action => Act.all,
    };

/// A new object of [type] with the default parameter values of KeePass.
TriggerObject newObject(TriggerType type) => TriggerObject(type.id, type.defaultParams);

String _quote(String s) => "'$s'";

String _filter(TriggerObject o, String what) {
  final f = o.param(1);
  if (f.isEmpty) return '';
  final cmp = StringCompare.names[paramEnum(o.param(0), 0)]!.toLowerCase();
  return ' ($what $cmp ${_quote(f)})';
}

String _choice(TriggerType t, TriggerObject o, int i) {
  final spec = t.params[i];
  final v = paramUInt(o.param(i), -1);
  return spec.choices[v] ?? 'value $v';
}

/// One line for an event, a condition or an action.
String describe(PartKind kind, TriggerObject o) {
  final t = findType(typesOf(kind), o.type);
  if (t == null) return 'Unknown type';
  String r;
  if (kind == PartKind.event) {
    if (identical(t.params, Ev.fileFilter)) {
      r = '${t.name}${_filter(o, 'file')}';
    } else if (t == Ev.copied) {
      r = '${t.name}${_filter(o, 'value')}';
    } else if (t == Ev.periodic) {
      final s = paramUInt(o.param(0), 0);
      r = s == 0 ? 'Time - Periodic (never: interval 0)' : 'Every ${_interval(s)}';
    } else {
      r = t.name;
    }
  } else if (kind == PartKind.condition) {
    if (t == Cond.hostReachable) {
      r = o.param(0).isEmpty ? 'Remote host is reachable (no host: always true)' : '${o.param(0)} is reachable';
    } else if (t == Cond.string) {
      final cmp = StringCompare.names[paramEnum(o.param(1), 0)]!.toLowerCase();
      r = '${_quote(o.param(0))} $cmp ${_quote(o.param(2))}';
    } else if (t == Cond.fileExists) {
      r = 'File ${_quote(o.param(0))} exists';
    } else {
      r = t.name;
    }
    if (o.negate) r = 'NOT: $r';
  } else {
    if (t == Act.synchronize) {
      final target = o.param(0).isEmpty ? 'the stored target' : o.param(0);
      r = 'Synchronize with $target${paramBool(o.param(3)) ? ', silent on error' : ''}';
    } else if (t == Act.changeTriggerState) {
      final name = o.param(0).isEmpty ? 'this trigger' : _quote(o.param(0));
      r = 'Turn $name ${_choice(t, o, 1).toLowerCase()}';
    } else if (t == Act.wait) {
      r = 'Wait ${paramUInt(o.param(0), 0)} ms';
    } else if (t == Act.messageBox) {
      final m = o.param(0).isNotEmpty ? o.param(0) : o.param(1);
      r = m.isEmpty ? 'Show a message box' : 'Show message ${_quote(m)}';
    } else {
      r = t.name;
    }
  }
  if (!t.supported) r = '$r (not on the phone)';
  return r;
}

String _interval(int s) {
  if (s % 3600 == 0) return '${s ~/ 3600} h';
  if (s % 60 == 0) return '${s ~/ 60} min';
  return '$s s';
}

class TriggerTemplate {
  const TriggerTemplate(this.title, this.help, this.build);

  final String title;
  final String help;

  /// Builds the trigger. [host] is the host (and port) of the stored
  /// synchronization target of the open database, when there is one.
  final Trigger Function(String host) build;
}

TriggerObject _syncAction() => newObject(Act.synchronize)
  ..params[3] = 'True'; // On error - Silent

TriggerObject _reachable(String host) => newObject(Cond.hostReachable)..params[0] = host;

final triggerTemplates = <TriggerTemplate>[
  TriggerTemplate(
    'Synchronize with the master',
    'After a database is opened and after each save, when the master can be reached. No message on error.',
    (host) => Trigger(
      name: 'Synchronize with the master',
      events: [newObject(Ev.opened), newObject(Ev.saved)],
      conditions: [if (host.isNotEmpty) _reachable(host)],
      actions: [_syncAction()],
    ),
  ),
  TriggerTemplate(
    'Synchronize every 15 minutes',
    'While the app is in front, when the master can be reached. No message on error.',
    (host) => Trigger(
      name: 'Synchronize every 15 minutes',
      events: [newObject(Ev.periodic)..params[0] = '900'],
      conditions: [if (host.isNotEmpty) _reachable(host)],
      actions: [_syncAction()],
    ),
  ),
  TriggerTemplate(
    'Synchronize before locking',
    'When a database locks, after unsaved changes are saved, when the master can be reached.',
    (host) => Trigger(
      name: 'Synchronize before locking',
      events: [newObject(Ev.closingPost)],
      conditions: [if (host.isNotEmpty) _reachable(host)],
      actions: [_syncAction()],
    ),
  ),
  TriggerTemplate(
    'Blank trigger',
    'Start without events, conditions and actions.',
    (host) => Trigger(name: 'New trigger'),
  ),
];
