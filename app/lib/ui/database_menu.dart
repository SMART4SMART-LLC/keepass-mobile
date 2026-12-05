import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/log.dart';
import '../core/session.dart';
import 'generator_screen.dart';
import 'log_screen.dart';
import 'settings_screen.dart';
import 'sync_ui.dart';
import 'theme.dart';

/// Saves and shows one short line on failure. Returns true on success.
Future<bool> saveWithMessage(BuildContext context, DatabaseSession s) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await s.save();
    return true;
  } on SaveException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Not saved. ${e.reason}')));
  } catch (e, st) {
    AppLog.error('save', e, st);
    messenger?.showSnackBar(const SnackBar(content: Text('Not saved. The file could not be written.')));
  }
  return false;
}

Future<bool> confirm(BuildContext context, String title, String text, {String action = 'OK'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ),
  );
  return r ?? false;
}

class UnsavedBanner extends StatelessWidget {
  const UnsavedBanner({super.key, required this.session});

  final DatabaseSession session;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFF4E5),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: Row(children: [
          const Icon(Icons.warning_amber_outlined, color: KpColors.warn, size: 20),
          const SizedBox(width: 10),
          const Expanded(child: Text('Changes are not saved.')),
          TextButton(onPressed: () => saveWithMessage(context, session), child: const Text('Save')),
        ]),
      ),
    );
  }
}

class DatabaseMenu extends StatelessWidget {
  const DatabaseMenu({super.key, required this.session});

  final DatabaseSession session;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (v) async {
        switch (v) {
          case 'save':
            if (await saveWithMessage(context, session) && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved.')));
            }
          case 'sync':
            await synchronizeFromMenu(context, session);
          case 'target':
            await Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => SyncTargetScreen(session: session)));
          case 'generator':
            await Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const GeneratorScreen(accept: false)));
          case 'lock':
            await app.requestLock('menu');
          case 'settings':
            await Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
          case 'log':
            await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LogScreen()));
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'save', child: Text('Save')),
        PopupMenuItem(value: 'sync', child: Text('Synchronize')),
        PopupMenuItem(value: 'target', child: Text('Synchronization target')),
        PopupMenuItem(value: 'generator', child: Text('Password generator')),
        PopupMenuItem(value: 'lock', child: Text('Lock')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'settings', child: Text('Settings')),
        PopupMenuItem(value: 'log', child: Text('Debug log')),
      ],
    );
  }
}
