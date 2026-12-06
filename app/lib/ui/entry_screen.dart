import 'dart:typed_data';

import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/autofill.dart';
import '../core/autotype_bridge.dart';
import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/placeholders.dart';
import '../core/platform.dart';
import '../core/session.dart';
import 'database_menu.dart';
import 'entry_edit_screen.dart';
import 'kp_icons.dart';
import 'theme.dart';

String formatTime(KdbxTime t) {
  final v = t.time;
  if (v == null) return '-';
  final l = v.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

class EntryScreen extends StatefulWidget {
  const EntryScreen({super.key, required this.session, required this.entry, this.historyOf});

  final DatabaseSession session;
  final KdbxEntry entry;

  /// Set when [entry] is a history version of this entry (read only).
  final KdbxEntry? historyOf;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  final _shown = <String>{};

  KdbxDatabase get db => widget.session.db;
  KdbxEntry get e => widget.entry;
  bool get readOnly => widget.historyOf != null;

  Future<void> _copy(String key, String label) async {
    final app = AppScope.read(context);
    final value = resolvePlaceholders(db, e, fieldText(e, key));
    if (value.isEmpty) return;
    try {
      await app.copySecret(value);
      if (!mounted) return;
      final secs = app.settings.clipboardSeconds;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(secs > 0 ? '$label copied. The clipboard clears in $secs s.' : '$label copied.'),
      ));
    } catch (err) {
      AppLog.error('copy', err);
    }
  }

  /// Auto-type: makes this entry the one that the app keyboard and the
  /// accessibility service type into the next app.
  Future<void> _typeInto() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final st = await AutoTypeBridge.status();
      if (!st.keyboardEnabled && !st.accessibilityEnabled) {
        messenger.showSnackBar(SnackBar(
          content: const Text('Switch on the app keyboard or the accessibility service first.'),
          action: SnackBarAction(label: 'Keyboards', onPressed: AutoTypeBridge.openKeyboardSettings),
        ));
        return;
      }
      await AutoTypeBridge.typeEntry(AutofillBridge.itemOf(db, e));
      AppLog.add('auto-type: entry selected on the entry screen');
      if (st.keyboardEnabled && !st.keyboardSelected) await AutoTypeBridge.showKeyboardPicker();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(st.keyboardEnabled
            ? 'Open the other app and tap the input field. The entry stays ready for 5 minutes.'
            : 'Open the other app, tap the input field and press the accessibility button. The entry stays '
                'ready for 5 minutes.'),
      ));
    } catch (err) {
      AppLog.error('type into another app', err);
    }
  }

  Future<void> _saveAttachment(String name, BinaryReference ref) async {
    final bin = db.binaries.getByRef(ref);
    if (bin == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final d = await Documents.create(name);
      if (d == null) return;
      await Documents.write(d.uri, Uint8List.fromList(bin.data));
      messenger.showSnackBar(SnackBar(content: Text('Saved as ${d.name}.')));
    } catch (err) {
      AppLog.error('save attachment', err);
      messenger.showSnackBar(const SnackBar(content: Text('The attachment could not be saved.')));
    }
  }

  Future<void> _delete() async {
    final bin = recycleBin(db);
    final permanent = bin == null || isInGroup(e, bin);
    final ok = await confirm(context, permanent ? 'Delete for good?' : 'Move to the recycle bin?',
        permanent ? 'The entry cannot be restored.' : 'You can restore it from the recycle bin.',
        action: 'Delete');
    if (!ok || !mounted) return;
    deleteItem(db, e);
    widget.session.markDirty();
    await saveWithMessage(context, widget.session);
    if (mounted) Navigator.pop(context);
  }

  Widget _field(String key, String label, {bool multiline = false}) {
    final raw = fieldText(e, key);
    if (raw.isEmpty) return const SizedBox.shrink();
    final secret = isProtected(e, key) || key == fPassword;
    final visible = !secret || _shown.contains(key);
    final value = resolvePlaceholders(db, e, raw);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () => _copy(key, label),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontSize: 12.5, color: KpColors.grayText)),
                const SizedBox(height: 3),
                Text(
                  visible ? value : '\u2022' * 10,
                  maxLines: multiline ? null : 3,
                  style: TextStyle(
                    fontSize: 16,
                    fontFamily: secret && visible ? 'monospace' : null,
                    letterSpacing: secret && !visible ? 2 : null,
                  ),
                ),
              ]),
            ),
            if (secret)
              IconButton(
                tooltip: visible ? 'Hide' : 'Show',
                icon: Icon(visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    color: KpColors.grayText),
                onPressed: () => setState(() => visible ? _shown.remove(key) : _shown.add(key)),
              ),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.content_copy_outlined, color: KpColors.blue),
              onPressed: () => _copy(key, label),
            ),
          ]),
        ),
      ),
      const Divider(indent: 16),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final title = fieldText(e, fTitle);
    final custom = e.fields.keys.where((k) => !standardFields.contains(k)).toList()..sort();
    final tags = e.tags ?? const <String>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(readOnly ? 'History version' : (title.isEmpty ? '(no title)' : title)),
        actions: readOnly
            ? null
            : [
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => EntryEditScreen(session: widget.session, entry: e)));
                    if (mounted) setState(() {});
                  },
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'type') _typeInto();
                    if (v == 'delete') _delete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'type', child: Text('Type into another app')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
      ),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Row(children: [
            ItemIcon(db: db, item: e, size: 34),
            const SizedBox(width: 14),
            Expanded(
              child: Text(title.isEmpty ? '(no title)' : title,
                  style: Theme.of(context).textTheme.titleLarge),
            ),
          ]),
        ),
        if (isExpired(e))
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('This entry has expired.', style: TextStyle(color: KpColors.warn)),
          ),
        const Divider(),
        _field(fUserName, 'User name'),
        _field(fPassword, 'Password'),
        _field(fUrl, 'URL'),
        _field(fNotes, 'Notes', multiline: true),
        for (final k in custom) _field(k, k, multiline: true),
        if (e.binaries.isNotEmpty) ...[
          _Label('Attachments'),
          for (final b in e.binaries.entries)
            ListTile(
              leading: const Icon(Icons.attach_file),
              title: Text(b.key),
              subtitle: Text('${db.binaries.getByRef(b.value)?.data.length ?? 0} bytes'),
              trailing: IconButton(
                tooltip: 'Save to a file',
                icon: const Icon(Icons.download_outlined),
                onPressed: () => _saveAttachment(b.key, b.value),
              ),
            ),
        ],
        if (tags.isNotEmpty) ...[
          _Label('Tags'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in tags)
                Chip(label: Text(t), visualDensity: VisualDensity.compact, side: BorderSide.none,
                    backgroundColor: KpColors.blueLight),
            ]),
          ),
        ],
        _Label('Times'),
        _InfoRow('Created', formatTime(e.times.creation)),
        _InfoRow('Modified', formatTime(e.times.modification)),
        if (e.times.expires) _InfoRow('Expires', formatTime(e.times.expiry)),
        if (!readOnly && e.history.isNotEmpty) ...[
          _Label('History (${e.history.length})'),
          for (final h in e.history.reversed)
            ListTile(
              dense: true,
              leading: const Icon(Icons.history, color: KpColors.grayText),
              title: Text(formatTime(h.times.modification)),
              subtitle: Text(fieldText(h, fTitle)),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => EntryScreen(session: widget.session, entry: h, historyOf: e))),
            ),
        ],
        const SizedBox(height: 32),
      ]),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: KpColors.blue)),
      );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          SizedBox(width: 90, child: Text(label, style: const TextStyle(color: KpColors.grayText))),
          Text(value),
        ]),
      );
}
