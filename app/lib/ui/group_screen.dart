import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/kdbx_util.dart';
import '../core/session.dart';
import 'database_menu.dart';
import 'entry_edit_screen.dart';
import 'entry_screen.dart';
import 'group_dialogs.dart';
import 'kp_icons.dart';
import 'theme.dart';

int _byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

class GroupScreen extends StatefulWidget {
  const GroupScreen({super.key, required this.session, required this.group});

  final DatabaseSession session;
  final KdbxGroup group;

  @override
  State<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends State<GroupScreen> {
  final _query = TextEditingController();
  bool _searching = false;

  DatabaseSession get s => widget.session;
  KdbxDatabase get db => s.db;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String get _title {
    if (widget.group == db.root) {
      final n = db.meta.name;
      return n.isNotEmpty ? n : s.file.name;
    }
    return widget.group.name;
  }

  Future<void> _changed() async {
    s.markDirty();
    setState(() {});
    await saveWithMessage(context, s);
  }

  Future<void> _itemMenu(KdbxItem item) async {
    final isGroup = item is KdbxGroup;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(isGroup ? item.name : fieldText(item as KdbxEntry, fTitle),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          const Divider(),
          ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () => Navigator.pop(ctx, 'edit')),
          ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Move'),
              onTap: () => Navigator.pop(ctx, 'move')),
          ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete'),
              onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!mounted || v == null) return;
    switch (v) {
      case 'edit':
        if (item is KdbxGroup) {
          if (await editGroupDialog(context, db, item)) await _changed();
        } else if (item is KdbxEntry) {
          await Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => EntryEditScreen(session: s, entry: item)));
          setState(() {});
        }
      case 'move':
        final target = await pickGroupDialog(context, db, exclude: item is KdbxGroup ? item : null);
        if (target == null || target == item.parent) return;
        moveItem(item, target);
        await _changed();
      case 'delete':
        final bin = recycleBin(db);
        final permanent = bin == null || isInGroup(item, bin) || item == bin;
        final ok = await confirm(
          context,
          permanent ? 'Delete for good?' : 'Move to the recycle bin?',
          permanent
              ? 'The ${isGroup ? 'group and all its content' : 'entry'} cannot be restored.'
              : 'You can restore it from the recycle bin.',
          action: 'Delete',
        );
        if (ok) {
          deleteItem(db, item);
          await _changed();
        }
    }
  }

  Future<void> _add() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              leading: const Icon(Icons.key_outlined),
              title: const Text('New entry'),
              onTap: () => Navigator.pop(ctx, 'entry')),
          ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('New group'),
              onTap: () => Navigator.pop(ctx, 'group')),
        ]),
      ),
    );
    if (!mounted || v == null) return;
    if (v == 'entry') {
      await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => EntryEditScreen(session: s, parent: widget.group)));
      setState(() {});
    } else {
      final g = await newGroupDialog(context, db, widget.group);
      if (g != null) await _changed();
    }
  }

  void _openItem(KdbxItem item) async {
    if (item is KdbxGroup) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => GroupScreen(session: s, group: item)));
    } else if (item is KdbxEntry) {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => EntryScreen(session: s, entry: item)));
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final List<Widget> rows;
        if (_searching && _query.text.trim().isNotEmpty) {
          final found = searchEntries(db.root, _query.text)
            ..sort((a, b) => _byName(fieldText(a, fTitle), fieldText(b, fTitle)));
          rows = [
            if (found.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No entries found.', style: TextStyle(color: KpColors.grayText)),
              ),
            for (final e in found) _EntryRow(db: db, entry: e, showPath: true, onTap: () => _openItem(e)),
          ];
        } else {
          final bin = recycleBin(db);
          final groups = [...widget.group.groups]..sort((a, b) {
              if (a == bin) return 1;
              if (b == bin) return -1;
              return _byName(a.name, b.name);
            });
          final entries = [...widget.group.entries]
            ..sort((a, b) => _byName(fieldText(a, fTitle), fieldText(b, fTitle)));
          rows = [
            for (final g in groups)
              _GroupRow(db: db, group: g, dim: g == bin, onTap: () => _openItem(g), onLong: () => _itemMenu(g)),
            for (final e in entries)
              _EntryRow(db: db, entry: e, onTap: () => _openItem(e), onLong: () => _itemMenu(e)),
            if (groups.isEmpty && entries.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('This group is empty.', style: TextStyle(color: KpColors.grayText)),
              ),
            const SizedBox(height: 88),
          ];
        }
        return Scaffold(
          appBar: AppBar(
            title: _searching
                ? TextField(
                    controller: _query,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white, fontSize: 18),
                    cursorColor: Colors.white,
                    decoration: const InputDecoration(
                      hintText: 'Search',
                      hintStyle: TextStyle(color: Colors.white70),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                : Text(_title),
            actions: [
              IconButton(
                tooltip: _searching ? 'Close search' : 'Search',
                icon: Icon(_searching ? Icons.close : Icons.search),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  _query.clear();
                }),
              ),
              DatabaseMenu(session: s),
            ],
          ),
          body: Column(children: [
            if (s.dirty && !s.saving) UnsavedBanner(session: s),
            if (s.saving) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, i) => i < rows.length - 2 ? const Divider(indent: 64) : const SizedBox(),
                itemBuilder: (_, i) => rows[i],
              ),
            ),
          ]),
          floatingActionButton: _searching
              ? null
              : FloatingActionButton(tooltip: 'Add', onPressed: _add, child: const Icon(Icons.add)),
        );
      },
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.db, required this.group, required this.onTap, this.onLong, this.dim = false});

  final KdbxDatabase db;
  final KdbxGroup group;
  final VoidCallback onTap;
  final VoidCallback? onLong;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final n = group.entries.length + group.groups.length;
    return ListTile(
      leading: ItemIcon(db: db, item: group),
      title: Text(group.name, style: TextStyle(color: dim ? KpColors.grayText : null)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$n', style: const TextStyle(color: KpColors.grayText)),
        const Icon(Icons.chevron_right, color: KpColors.grayText),
      ]),
      onTap: onTap,
      onLongPress: onLong,
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.db, required this.entry, required this.onTap, this.onLong, this.showPath = false});

  final KdbxDatabase db;
  final KdbxEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onLong;
  final bool showPath;

  @override
  Widget build(BuildContext context) {
    final title = fieldText(entry, fTitle);
    final user = fieldText(entry, fUserName);
    final expired = isExpired(entry);
    final sub = <String>[
      if (user.isNotEmpty) user,
      if (showPath && entry.parent != null && entry.parent != db.root) entry.parent!.name,
    ].join('  -  ');
    return ListTile(
      leading: expired
          ? const Icon(Icons.cancel_outlined, color: KpColors.warn, size: 26)
          : ItemIcon(db: db, item: entry),
      title: Text(title.isEmpty ? '(no title)' : title,
          style: TextStyle(decoration: expired ? TextDecoration.lineThrough : null)),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
      onLongPress: onLong,
    );
  }
}
