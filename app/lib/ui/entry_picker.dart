import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/kdbx_util.dart';
import 'kp_icons.dart';

/// Selects an entry of [db] (search over the text fields). Returns null on
/// cancel.
Future<KdbxEntry?> pickEntryDialog(BuildContext context, KdbxDatabase db, {String title = 'Select an entry'}) =>
    showDialog<KdbxEntry>(context: context, builder: (_) => _EntryPicker(db: db, title: title));

class _EntryPicker extends StatefulWidget {
  const _EntryPicker({required this.db, required this.title});

  final KdbxDatabase db;
  final String title;

  @override
  State<_EntryPicker> createState() => _EntryPickerState();
}

class _EntryPickerState extends State<_EntryPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final all = _q.trim().isEmpty ? widget.db.root.allEntries : searchEntries(widget.db.root, _q);
    final list = [...all]
      ..sort((a, b) => fieldText(a, fTitle).toLowerCase().compareTo(fieldText(b, fTitle).toLowerCase()));
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: 340,
        height: 440,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Search', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final e in list)
                ListTile(
                  dense: true,
                  leading: ItemIcon(db: widget.db, item: e, size: 22),
                  title: Text(fieldText(e, fTitle)),
                  subtitle: Text(fieldText(e, fUserName)),
                  onTap: () => Navigator.pop(context, e),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
