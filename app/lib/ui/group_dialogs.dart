import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/kdbx_util.dart';
import 'kp_icons.dart';
import 'theme.dart';

/// Grid of the standard icons. Returns the selected icon or null.
Future<KdbxIcon?> pickIconDialog(BuildContext context, KdbxIcon current) => showDialog<KdbxIcon>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Icon'),
        content: SizedBox(
          width: 320,
          height: 360,
          child: GridView.count(
            crossAxisCount: 6,
            children: [
              for (final ic in KdbxIcon.values)
                InkWell(
                  onTap: () => Navigator.pop(ctx, ic),
                  child: Container(
                    decoration: BoxDecoration(
                      color: ic == current ? KpColors.blueLight : null,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(standardIcon(ic), color: KpColors.blue),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

Future<KdbxGroup?> newGroupDialog(BuildContext context, KdbxDatabase db, KdbxGroup parent) async {
  final name = await _nameDialog(context, 'New group', '');
  if (name == null || name.trim().isEmpty) return null;
  final g = db.createGroup(parent: parent, name: name.trim());
  g.times = KdbxTimes.fromTime(nowUtc().time);
  return g;
}

/// Edits name and icon. Returns true when something changed.
Future<bool> editGroupDialog(BuildContext context, KdbxDatabase db, KdbxGroup group) async {
  final ctrl = TextEditingController(text: group.name);
  var icon = group.icon;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Edit group'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Name'), autofocus: true),
          const SizedBox(height: 12),
          Row(children: [
            const Text('Icon'),
            const Spacer(),
            IconButton(
              icon: Icon(standardIcon(icon), color: KpColors.blue),
              onPressed: () async {
                final r = await pickIconDialog(ctx, icon);
                if (r != null) setState(() => icon = r);
              },
            ),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('OK')),
        ],
      ),
    ),
  );
  final name = ctrl.text.trim();
  ctrl.dispose();
  if (ok != true || name.isEmpty) return false;
  if (name == group.name && icon == group.icon) return false;
  if (icon != group.icon) group.customIcon = null;
  group.name = name;
  group.icon = icon;
  touch(group);
  return true;
}

Future<String?> _nameDialog(BuildContext context, String title, String initial) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('OK')),
      ],
    ),
  );
  ctrl.dispose();
  return r;
}

/// Selects a target group. [exclude] and its subgroups are not offered.
Future<KdbxGroup?> pickGroupDialog(BuildContext context, KdbxDatabase db,
    {KdbxGroup? exclude, String title = 'Move to'}) {
  final rows = <(KdbxGroup, int)>[];
  void walk(KdbxGroup g, int depth) {
    if (exclude != null && (g == exclude || isInGroup(g, exclude))) return;
    rows.add((g, depth));
    final kids = [...g.groups]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final c in kids) {
      walk(c, depth + 1);
    }
  }

  walk(db.root, 0);
  return showDialog<KdbxGroup>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 320,
        height: 400,
        child: ListView(children: [
          for (final (g, d) in rows)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.only(left: 16.0 + 18 * d, right: 16),
              leading: ItemIcon(db: db, item: g, size: 22),
              title: Text(g == db.root ? (db.meta.name.isEmpty ? 'Top group' : db.meta.name) : g.name),
              onTap: () => Navigator.pop(ctx, g),
            ),
        ]),
      ),
    ),
  );
}
