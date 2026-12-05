// Trigger model and the KeePass XML format (KeePass/Ecas): the file format
// <TriggerSystem> and the clipboard format <TriggerCollection>. Default values
// are not written and unknown elements are ignored, as in KeePass.
import 'dart:convert';
import 'dart:math';

import 'package:xml/xml.dart';

/// An event, a condition or an action: a type UUID (base64, as in the XML)
/// and its parameters as text.
class TriggerObject {
  TriggerObject(this.type, [List<String>? params, this.negate = false]) : params = params ?? [];

  final String type;
  final List<String> params;

  /// Conditions only.
  bool negate;

  String param(int i) => i < params.length ? params[i] : '';

  TriggerObject copy() => TriggerObject(type, List.of(params), negate);
}

class Trigger {
  Trigger({
    String? guid,
    this.name = '',
    this.comments = '',
    this.enabled = true,
    this.initiallyOn = true,
    this.turnOffAfterAction = false,
    List<TriggerObject>? events,
    List<TriggerObject>? conditions,
    List<TriggerObject>? actions,
  })  : guid = guid ?? _newGuid(),
        events = events ?? [],
        conditions = conditions ?? [],
        actions = actions ?? [] {
    on = initiallyOn;
  }

  String guid;
  String name;
  String comments;
  bool enabled;
  bool initiallyOn;
  bool turnOffAfterAction;
  final List<TriggerObject> events;
  final List<TriggerObject> conditions;
  final List<TriggerObject> actions;

  /// Runtime state, not stored (set from [initiallyOn] at load).
  bool on = true;

  /// A deep copy with the same UUID (for the editor; Cancel drops it).
  Trigger copy() => Trigger(
        guid: guid,
        name: name,
        comments: comments,
        enabled: enabled,
        initiallyOn: initiallyOn,
        turnOffAfterAction: turnOffAfterAction,
        events: events.map((o) => o.copy()).toList(),
        conditions: conditions.map((o) => o.copy()).toList(),
        actions: actions.map((o) => o.copy()).toList(),
      )..on = on;

  static String _newGuid() {
    final r = Random.secure();
    return base64.encode(List<int>.generate(16, (_) => r.nextInt(256)));
  }
}

class TriggerSet {
  TriggerSet({this.enabled = true, List<Trigger>? triggers}) : triggers = triggers ?? [];

  bool enabled;
  final List<Trigger> triggers;
}

class TriggerFormatException implements Exception {
  TriggerFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

bool _bool(String s, bool def) {
  final v = s.trim().toLowerCase();
  if (v == 'true' || v == '1') return true;
  if (v == 'false' || v == '0') return false;
  return def;
}

XmlElement? _child(XmlElement e, String name) {
  for (final c in e.childElements) {
    if (c.name.local == name) return c;
  }
  return null;
}

List<TriggerObject> _readObjects(XmlElement? list, String item) {
  final r = <TriggerObject>[];
  if (list == null) return r;
  for (final o in list.childElements.where((c) => c.name.local == item)) {
    final type = _child(o, 'TypeGuid')?.innerText.trim() ?? '';
    final params = <String>[];
    final pe = _child(o, 'Parameters');
    if (pe != null) {
      for (final p in pe.childElements.where((c) => c.name.local == 'Parameter')) {
        params.add(p.innerText);
      }
    }
    final neg = _child(o, 'Negate');
    r.add(TriggerObject(type, params, neg != null && _bool(neg.innerText, false)));
  }
  return r;
}

Trigger _readTrigger(XmlElement t) {
  String text(String n, String def) => _child(t, n)?.innerText ?? def;
  final tr = Trigger(
    guid: text('Guid', '').trim().isEmpty ? null : text('Guid', '').trim(),
    name: text('Name', ''),
    comments: text('Comments', ''),
    enabled: _bool(text('Enabled', 'true'), true),
    initiallyOn: _bool(text('InitiallyOn', 'true'), true),
    turnOffAfterAction: _bool(text('TurnOffAfterAction', 'false'), false),
    events: _readObjects(_child(t, 'Events'), 'Event'),
    conditions: _readObjects(_child(t, 'Conditions'), 'Condition'),
    actions: _readObjects(_child(t, 'Actions'), 'Action'),
  );
  return tr;
}

/// Reads `TriggerSystem` (file) or `TriggerCollection` (clipboard) XML.
TriggerSet parseTriggerXml(String xml) {
  XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml.trim());
  } on XmlException catch (e) {
    throw TriggerFormatException('The text is not valid XML: ${e.message}');
  }
  final root = doc.rootElement;
  if (root.name.local != 'TriggerSystem' && root.name.local != 'TriggerCollection') {
    throw TriggerFormatException('The XML has no KeePass triggers.');
  }
  final set = TriggerSet();
  final en = _child(root, 'Enabled');
  if (en != null) set.enabled = _bool(en.innerText, true);
  final list = _child(root, 'Triggers');
  if (list != null) {
    for (final t in list.childElements.where((c) => c.name.local == 'Trigger')) {
      set.triggers.add(_readTrigger(t));
    }
  }
  return set;
}

void _writeObjects(XmlBuilder b, String list, String item, List<TriggerObject> objs, {bool conditions = false}) {
  b.element(list, nest: () {
    for (final o in objs) {
      b.element(item, nest: () {
        b.element('TypeGuid', nest: o.type);
        b.element('Parameters', nest: () {
          for (final p in o.params) {
            b.element('Parameter', nest: p);
          }
        });
        if (conditions && o.negate) b.element('Negate', nest: 'true');
      });
    }
  });
}

void _writeTrigger(XmlBuilder b, Trigger t) {
  b.element('Trigger', nest: () {
    b.element('Guid', nest: t.guid);
    b.element('Name', nest: t.name);
    if (t.comments.isNotEmpty) b.element('Comments', nest: t.comments);
    if (!t.enabled) b.element('Enabled', nest: 'false');
    if (!t.initiallyOn) b.element('InitiallyOn', nest: 'false');
    if (t.turnOffAfterAction) b.element('TurnOffAfterAction', nest: 'true');
    _writeObjects(b, 'Events', 'Event', t.events);
    _writeObjects(b, 'Conditions', 'Condition', t.conditions, conditions: true);
    _writeObjects(b, 'Actions', 'Action', t.actions);
  });
}

String _serialize(String rootName, TriggerSet set, Iterable<Trigger> triggers, {bool withEnabled = true}) {
  final b = XmlBuilder();
  b.processing('xml', 'version="1.0" encoding="utf-8"');
  b.element(rootName, nest: () {
    b.attribute('xmlns:xsi', 'http://www.w3.org/2001/XMLSchema-instance');
    b.attribute('xmlns:xsd', 'http://www.w3.org/2001/XMLSchema');
    if (withEnabled && !set.enabled) b.element('Enabled', nest: 'false');
    b.element('Triggers', nest: () {
      for (final t in triggers) {
        _writeTrigger(b, t);
      }
    });
  });
  return b.buildDocument().toXmlString(pretty: true, indent: '\t');
}

/// The file format of KeePass (enforced configuration, element TriggerSystem).
String triggerSystemXml(TriggerSet set) => _serialize('TriggerSystem', set, set.triggers);

/// The clipboard format of KeePass ("Copy triggers").
String triggerCollectionXml(Iterable<Trigger> triggers) =>
    _serialize('TriggerCollection', TriggerSet(), triggers, withEnabled: false);
