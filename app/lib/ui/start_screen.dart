import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/app_store.dart';
import '../core/log.dart';
import '../core/platform.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'unlock_screen.dart';

class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  Future<void> _openNew(BuildContext context) async {
    PickedDocument? d;
    try {
      d = await Documents.open(writable: true);
    } catch (e) {
      AppLog.error('file picker', e);
    }
    if (d == null || !context.mounted) return;
    final app = AppScope.read(context);
    final f = app.recent.byUri(d.uri) ?? RecentFile(uri: d.uri, name: d.name);
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => UnlockScreen(file: f)));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final recent = app.recent;
    return ListenableBuilder(
      listenable: recent,
      builder: (context, _) {
        final locked = app.lockedFile;
        return Scaffold(
          appBar: AppBar(
            title: const Text('KeePass Mobile'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
          body: ListView(
            children: [
              if (app.pendingLogin != null)
                Material(
                  color: KpColors.blueLight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                    child: Row(children: [
                      Expanded(
                        child: Text('Unlock a database to save the login for ${app.pendingLogin!.title}.'),
                      ),
                      IconButton(
                        tooltip: 'Do not save',
                        icon: const Icon(Icons.close, color: KpColors.grayText),
                        onPressed: app.clearPendingLogin,
                      ),
                    ]),
                  ),
                ),
              if (locked != null) ...[
                _SectionLabel('Locked'),
                ListTile(
                  leading: const Icon(Icons.lock_outline, size: 28),
                  title: Text(locked.name),
                  subtitle: const Text('Tap to unlock'),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => UnlockScreen(file: locked))),
                ),
                const Divider(),
              ],
              _SectionLabel('Recent databases'),
              if (recent.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Text('No database yet. Open a KeePass database file (.kdbx) on this phone.',
                      style: TextStyle(color: KpColors.grayText)),
                ),
              for (final f in recent.items) ...[
                ListTile(
                  leading: const Icon(Icons.description_outlined, size: 28),
                  title: Text(f.name),
                  subtitle: f.keyFileName == null ? null : Text('Key file: ${f.keyFileName}'),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => UnlockScreen(file: f))),
                  trailing: PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: KpColors.grayText),
                    onSelected: (v) async {
                      if (v == 'remove') {
                        await recent.remove(f);
                      } else if (v == 'nobio') {
                        f.biometricBlob = null;
                        await recent.save();
                      }
                    },
                    itemBuilder: (_) => [
                      if (f.biometricBlob != null)
                        const PopupMenuItem(value: 'nobio', child: Text('Turn off fingerprint unlock')),
                      const PopupMenuItem(value: 'remove', child: Text('Remove from list')),
                    ],
                  ),
                ),
                const Divider(indent: 72),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: FilledButton.icon(
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('Open database file'),
                  onPressed: () => _openNew(context),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: KpColors.blue)),
      );
}
