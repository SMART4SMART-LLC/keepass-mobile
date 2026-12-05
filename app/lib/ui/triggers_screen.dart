import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/log.dart';
import '../core/platform.dart';
import '../sync/sync_target.dart';
import '../triggers/trigger_engine.dart';
import '../triggers/trigger_model.dart';
import '../triggers/trigger_text.dart';
import '../triggers/trigger_types.dart';
import 'theme.dart';
import 'trigger_wizard.dart';

/// Host (and port, when it is not 22) of the synchronization target on a
/// server: of the open database, else of the most recent database that has
/// one. A Windows share gives port 445, for the reachability test.
String masterHostFor(AppState app) {
  String? fromJson(Map<String, Object?>? j) {
    final t = SyncTarget.fromJson(j);
    if (t == null || !(t.isSftp || t.isSmb)) return null;
    return t.port == 22 ? t.host : '${t.host}:${t.port}';
  }

  final s = app.session;
  if (s != null) {
    final h = fromJson(s.file.syncTarget);
    if (h != null) return h;
  }
  for (final f in app.recent.items) {
    final h = fromJson(f.syncTarget);
    if (h != null) return h;
  }
  return '';
}

/// Opens the wizard for a new trigger ([t] null) or for [t], and stores the
/// result.
Future<void> openTriggerWizard(BuildContext context, [Trigger? t]) async {
  final app = AppScope.read(context);
  final engine = TriggerEngine.instance;
  final s = app.session;
  final result = await Navigator.of(context).push<Trigger>(MaterialPageRoute(
    builder: (_) => TriggerWizardScreen(
      trigger: t,
      db: (s == null || s.closed) ? null : s.db,
      masterHost: masterHostFor(app),
      triggerNames: [
        for (final x in engine.set.triggers)
          if (x.guid != t?.guid && x.name.isNotEmpty) x.name,
      ],
    ),
  ));
  if (result == null) return;
  try {
    await engine.upsert(result);
  } catch (e) {
    AppLog.error('save triggers', e);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('The trigger could not be saved.')));
    }
  }
}

class TriggersScreen extends StatelessWidget {
  const TriggersScreen({super.key});

  Future<void> _import(BuildContext context, String? xml) async {
    final messenger = ScaffoldMessenger.of(context);
    if (xml == null || xml.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('There is no text to import.')));
      return;
    }
    try {
      final n = await TriggerEngine.instance.import(xml);
      messenger.showSnackBar(SnackBar(content: Text(n == 1 ? '1 trigger imported.' : '$n triggers imported.')));
    } on TriggerFormatException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      AppLog.error('import triggers', e);
      messenger.showSnackBar(const SnackBar(content: Text('The triggers could not be imported.')));
    }
  }

  Future<void> _fromClipboard(BuildContext context) async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (context.mounted) await _import(context, d?.text);
  }

  Future<void> _fromFile(BuildContext context) async {
    try {
      final f = await Documents.open(writable: false);
      if (f == null) return;
      final bytes = await Documents.read(f.uri);
      if (context.mounted) await _import(context, utf8.decode(bytes, allowMalformed: true));
    } catch (e) {
      AppLog.error('trigger file import', e);
    }
  }

  Future<void> _copy(BuildContext context, Iterable<Trigger> triggers) async {
    await Clipboard.setData(ClipboardData(text: triggerCollectionXml(triggers)));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Copied. Paste it in the trigger list of KeePass or KeePassXC.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = TriggerEngine.instance;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final set = engine.set;
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('New trigger'),
            onPressed: () => openTriggerWizard(context),
          ),
          appBar: AppBar(
            title: const Text('Triggers'),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'clip':
                      _fromClipboard(context);
                    case 'file':
                      _fromFile(context);
                    case 'copy':
                      _copy(context, set.triggers);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'clip', child: Text('Import from the clipboard')),
                  const PopupMenuItem(value: 'file', child: Text('Import from a file')),
                  if (set.triggers.isNotEmpty) const PopupMenuItem(value: 'copy', child: Text('Copy all to the clipboard')),
                ],
              ),
            ],
          ),
          body: ListView(children: [
            if (engine.loadError != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(engine.loadError!, style: const TextStyle(color: KpColors.warn)),
              ),
            SwitchListTile(
              title: const Text('Run triggers'),
              subtitle: const Text('Triggers run while the app runs.'),
              value: set.enabled,
              onChanged: (v) async {
                set.enabled = v;
                await engine.save();
              },
            ),
            const Divider(),
            if (set.triggers.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No triggers. Tap "New trigger" and start from a template, for example "Synchronize with the '
                  'master". Triggers from KeePass or KeePassXC can be imported from the clipboard or a file '
                  '(menu).',
                  style: TextStyle(color: KpColors.grayText),
                ),
              ),
            for (final t in set.triggers) _TriggerRow(trigger: t, onCopy: () => _copy(context, [t])),
            const SizedBox(height: 88),
          ]),
        );
      },
    );
  }
}

class _TriggerRow extends StatelessWidget {
  const _TriggerRow({required this.trigger, required this.onCopy});

  final Trigger trigger;
  final VoidCallback onCopy;

  String _names(List<TriggerObject> objs, PartKind kind) => objs.map((o) => describe(kind, o)).join('; ');

  @override
  Widget build(BuildContext context) {
    final engine = TriggerEngine.instance;
    final t = trigger;
    final unsupported = unsupportedParts(
      t.events.map((e) => e.type).toList(),
      t.conditions.map((e) => e.type).toList(),
      t.actions.map((e) => e.type).toList(),
    );
    final lines = <String>[
      if (t.events.isNotEmpty) 'When: ${_names(t.events, PartKind.event)}',
      if (t.conditions.isNotEmpty) 'If: ${_names(t.conditions, PartKind.condition)}',
      if (t.actions.isNotEmpty) 'Do: ${_names(t.actions, PartKind.action)}',
    ];
    final index = engine.set.triggers.indexOf(t);
    final last = engine.set.triggers.length - 1;
    return Column(children: [
      ListTile(
        onTap: () => openTriggerWizard(context, t),
        isThreeLine: lines.length > 1,
        title: Text(t.name.isEmpty ? '(no name)' : t.name,
            style: TextStyle(color: t.enabled ? null : KpColors.grayText)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final l in lines) Text(l, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (unsupported.isNotEmpty)
            Text('Not on the phone: ${unsupported.join(', ')}', style: const TextStyle(color: KpColors.warn)),
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(
            value: t.enabled && t.on,
            onChanged: (v) async {
              t.enabled = v;
              t.on = v;
              await engine.save();
            },
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  await openTriggerWizard(context, t);
                case 'up':
                  await engine.move(t, -1);
                case 'down':
                  await engine.move(t, 1);
                case 'copy':
                  onCopy();
                case 'delete':
                  await engine.remove(t);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              if (index > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
              if (index < last) const PopupMenuItem(value: 'down', child: Text('Move down')),
              const PopupMenuItem(value: 'copy', child: Text('Copy to the clipboard')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ]),
      ),
      const Divider(indent: 16),
    ]);
  }
}
