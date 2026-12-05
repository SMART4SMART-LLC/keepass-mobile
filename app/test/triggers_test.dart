// Tests of the trigger model, the KeePass XML format and the helpers.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/triggers/trigger_model.dart';
import 'package:keepassmobile/triggers/trigger_params.dart';
import 'package:keepassmobile/triggers/trigger_text.dart';
import 'package:keepassmobile/triggers/trigger_types.dart';

void main() {
  test('type IDs are the base64 form of the KeePass UUIDs', () {
    expect(Ev.saved.id, 's6j9/ngTSmqcXdW6hDqbjg==');
    expect(Act.synchronize.id.length, 24);
    final all = [...Ev.all, ...Cond.all, ...Act.all].map((t) => t.id).toSet();
    expect(all.length, Ev.all.length + Cond.all.length + Act.all.length);
  });

  test('reads the clipboard format of KeePass', () {
    final xml = File('test/data/KeePassTriggerCollection.xml').readAsStringSync();
    final set = parseTriggerXml(xml);
    expect(set.triggers.length, 2);
    final t = set.triggers.first;
    expect(t.name, 'Export after save');
    expect(t.turnOffAfterAction, isTrue);
    expect(t.events.single.type, Ev.saved.id);
    expect(t.events.single.params, ['1', 'Passwords.kdbx']);
    expect(t.conditions.single.negate, isTrue);
    expect(t.actions.single.params.length, 4);
    expect(set.triggers[1].enabled, isFalse);
    expect(set.triggers[1].initiallyOn, isFalse);
    expect(set.triggers[1].on, isFalse);
  });

  test('write and read again gives the same triggers', () {
    final xml = File('test/data/KeePassTriggerCollection.xml').readAsStringSync();
    final a = parseTriggerXml(xml);
    a.enabled = false;
    final b = parseTriggerXml(triggerSystemXml(a));
    expect(b.enabled, isFalse);
    expect(b.triggers.length, a.triggers.length);
    for (var i = 0; i < a.triggers.length; i++) {
      final x = a.triggers[i], y = b.triggers[i];
      expect(y.guid, x.guid);
      expect(y.name, x.name);
      expect(y.comments, x.comments);
      expect(y.enabled, x.enabled);
      expect(y.initiallyOn, x.initiallyOn);
      expect(y.turnOffAfterAction, x.turnOffAfterAction);
      for (final (p, q) in [(x.events, y.events), (x.conditions, y.conditions), (x.actions, y.actions)]) {
        expect(q.length, p.length);
        for (var j = 0; j < p.length; j++) {
          expect(q[j].type, p[j].type);
          expect(q[j].params, p[j].params);
          expect(q[j].negate, p[j].negate);
        }
      }
    }
    // The clipboard format reads back too.
    expect(parseTriggerXml(triggerCollectionXml(a.triggers)).triggers.length, 2);
  });

  test('invalid text is refused', () {
    expect(() => parseTriggerXml('not xml'), throwsA(isA<TriggerFormatException>()));
    expect(() => parseTriggerXml('<Other/>'), throwsA(isA<TriggerFormatException>()));
  });

  test('unsupported parts are named', () {
    expect(unsupportedParts([Ev.saved.id], [Cond.hostReachable.id], [Act.synchronize.id]), isEmpty);
    expect(unsupportedParts([Ev.appExit.id], [], [Act.executeCommand.id]),
        ['Application exit', 'Execute command line / URL']);
  });

  test('parameter helpers (KeePass EcasUtil)', () {
    expect(paramPath(' "C:\\a b\\c.kdbx" '), 'C:\\a b\\c.kdbx');
    expect(paramPath('plain path'), 'plain path');
    expect(paramPaths('"a b" "c"'), ['a b', 'c']);
    expect(paramPaths('sftp://h/p a.kdbx'), ['sftp://h/p a.kdbx']);
    expect(paramPaths(''), isEmpty);
    expect(paramBool('True'), isTrue);
    expect(paramBool('false'), isFalse);
    expect(paramBool(''), isFalse);
    expect(compareStrings('Passwords.KDBX', 'passwords.kdbx', 0), isTrue);
    expect(compareStrings('/x/Passwords.kdbx', 'words', 1), isTrue);
    expect(compareStrings('content://a', 'CONTENT', 2), isTrue);
    expect(compareStrings('a.kdbx', '.KDBX', 3), isTrue);
    expect(compareStrings('abc123', r'^abc\d+$', 4), isTrue);
    expect(paramEnum('9', 0), 0);
    expect(paramEnum('3', 0), 3);
  });

  test('host reachable: empty host counts as reachable', () async {
    expect(await hostReachable(''), isTrue);
    expect(await hostReachable('127.0.0.1:1'), isFalse);
  });

  test('every supported type has a default value for each parameter', () {
    for (final t in [...Ev.all, ...Cond.all, ...Act.all]) {
      expect(t.defaultParams.length, t.params.length, reason: t.name);
      for (final p in t.params) {
        if (p.kind == ParamKind.choice) expect(p.choices, isNotEmpty, reason: '${t.name}: ${p.name}');
      }
    }
    expect(Act.changeTriggerState.defaultParams, ['', '1']); // KeePass: On is the first item
    expect(Act.synchronize.defaultParams, ['', '', '', 'False', 'False']);
  });

  test('template "Synchronize with the master" makes the owner case', () {
    final t = triggerTemplates.first.build('nas.home:2222');
    expect(t.events.map((e) => e.type), [Ev.opened.id, Ev.saved.id]);
    expect(t.events.first.params, ['0', '']);
    expect(t.conditions.single.type, Cond.hostReachable.id);
    expect(t.conditions.single.params, ['nas.home:2222']);
    expect(t.actions.single.type, Act.synchronize.id);
    expect(t.actions.single.params, ['', '', '', 'True', 'False']);
    // Without a known master the condition is left out.
    expect(triggerTemplates.first.build('').conditions, isEmpty);
    // It survives the KeePass XML of the clipboard.
    final back = parseTriggerXml(triggerCollectionXml([t])).triggers.single;
    expect(back.actions.single.params, t.actions.single.params);
    expect(back.conditions.single.params, t.conditions.single.params);
  });

  test('summaries in plain language', () {
    final t = triggerTemplates.first.build('nas.home');
    expect(describe(PartKind.event, t.events[1]), 'Saved database file');
    expect(describe(PartKind.condition, t.conditions.single), 'nas.home is reachable');
    expect(describe(PartKind.action, t.actions.single), 'Synchronize with the stored target, silent on error');
    final p = newObject(Ev.periodic)..params[0] = '900';
    expect(describe(PartKind.event, p), 'Every 15 min');
    final neg = newObject(Cond.unsavedChanges)..negate = true;
    expect(describe(PartKind.condition, neg), 'NOT: Database has unsaved changes');
    expect(describe(PartKind.action, TriggerObject(Act.executeCommand.id)),
        'Execute command line / URL (not on the phone)');
  });

  test('a copy of a trigger is independent', () {
    final a = triggerTemplates.first.build('h');
    final b = a.copy();
    b.actions.single.params[3] = 'False';
    b.events.removeAt(0);
    expect(a.actions.single.params[3], 'True');
    expect(a.events.length, 2);
    expect(b.guid, a.guid);
  });
}
