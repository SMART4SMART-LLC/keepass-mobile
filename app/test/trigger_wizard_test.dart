// Widget tests of the trigger wizard.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/triggers/trigger_model.dart';
import 'package:keepassmobile/triggers/trigger_types.dart';
import 'package:keepassmobile/ui/theme.dart';
import 'package:keepassmobile/ui/trigger_wizard.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the wizard from a host page and keeps its result.
class _Host extends StatefulWidget {
  const _Host({this.trigger, this.masterHost = ''});

  final Trigger? trigger;
  final String masterHost;

  @override
  State<_Host> createState() => _HostState();
}

Trigger? lastResult;

class _HostState extends State<_Host> {
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            child: const Text('open'),
            onPressed: () async {
              lastResult = await Navigator.of(context).push<Trigger>(MaterialPageRoute(
                builder: (_) => TriggerWizardScreen(trigger: widget.trigger, masterHost: widget.masterHost),
              ));
            },
          ),
        ),
      );
}

Future<void> openWizard(WidgetTester tester, {Trigger? trigger, String host = ''}) async {
  lastResult = null;
  await tester.binding.setSurfaceSize(const Size(420, 900));
  await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: _Host(trigger: trigger, masterHost: host)));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> next(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Next'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('template "Synchronize with the master" in four steps', (tester) async {
    await openWizard(tester, host: 'nas.home');
    await tester.tap(find.text('Synchronize with the master'));
    await tester.pumpAndSettle();
    expect(find.text('Opened database file'), findsOneWidget);
    expect(find.text('Saved database file'), findsOneWidget);
    await next(tester);
    expect(find.text('nas.home is reachable'), findsOneWidget);
    await next(tester);
    expect(find.text('Synchronize with the stored target, silent on error'), findsOneWidget);
    await next(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    final t = lastResult!;
    expect(t.name, 'Synchronize with the master');
    expect(t.events.map((e) => e.type), [Ev.opened.id, Ev.saved.id]);
    expect(t.conditions.single.params, ['nas.home']);
    expect(t.actions.single.type, Act.synchronize.id);
    expect(t.on, isTrue);
  });

  testWidgets('blank trigger: add a periodic event and an action, name it', (tester) async {
    await openWizard(tester);
    await tester.tap(find.text('Blank trigger'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add event'));
    await tester.pumpAndSettle();
    // The last event type is below the visible part of the list.
    await tester.scrollUntilVisible(find.text('Time - Periodic'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Time - Periodic'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Interval [s]'), '600');
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Every 10 min'), findsOneWidget);

    await next(tester); // If
    await next(tester); // Do
    await tester.tap(find.text('Add action'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save active database'));
    await tester.pumpAndSettle();
    expect(find.text('Save active database'), findsOneWidget);

    await next(tester); // Name
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Save often');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    final t = lastResult!;
    expect(t.name, 'Save often');
    expect(t.events.single.type, Ev.periodic.id);
    expect(t.events.single.params, ['600', 'False']);
    expect(t.actions.single.type, Act.save.id);
    expect(t.actions.single.params, isEmpty);
  });

  testWidgets('edit: negate a condition, the original stays unchanged until Save', (tester) async {
    final original = Trigger(
      name: 'Existing',
      events: [TriggerObject(Ev.saved.id, ['0', ''])],
      conditions: [TriggerObject(Cond.unsavedChanges.id, ['0'])],
      actions: [TriggerObject(Act.save.id)],
    );
    await openWizard(tester, trigger: original);
    await tester.tap(find.text('If'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Database has unsaved changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Negate'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Done'));
    await tester.pumpAndSettle();
    expect(find.text('NOT: Database has unsaved changes'), findsOneWidget);
    expect(original.conditions.single.negate, isFalse);

    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    final t = lastResult!;
    expect(t.guid, original.guid);
    expect(t.conditions.single.negate, isTrue);
  });

  testWidgets('close with changes asks before it discards', (tester) async {
    await openWizard(tester);
    await tester.tap(find.text('Blank trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard the changes?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(lastResult, isNull);
    expect(find.text('open'), findsOneWidget);
  });
}
