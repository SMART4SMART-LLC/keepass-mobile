import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/autofill.dart';
import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/placeholders.dart';
import '../core/session.dart';
import 'database_menu.dart';
import 'kp_icons.dart';
import 'theme.dart';

/// Autofill mode: select the entry to fill into the form of another app.
class AutofillPickScreen extends StatefulWidget {
  const AutofillPickScreen({super.key, required this.session, required this.request});

  final DatabaseSession session;
  final AutofillRequest? request;

  @override
  State<AutofillPickScreen> createState() => _AutofillPickScreenState();
}

class _AutofillPickScreenState extends State<AutofillPickScreen> {
  late final TextEditingController _q;
  bool _remember = true;

  DatabaseSession get s => widget.session;
  KdbxDatabase get db => s.db;
  AutofillRequest? get req => widget.request;

  @override
  void initState() {
    super.initState();
    _q = TextEditingController(text: _initialQuery());
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _initialQuery() {
    final d = req?.domain;
    if (d != null && d.isNotEmpty) {
      final parts = d.split('.');
      return parts.length >= 2 ? parts[parts.length - 2] : d;
    }
    final p = req?.packageName;
    if (p != null && p.isNotEmpty) {
      final parts = p.split('.').where((x) => !['com', 'org', 'net', 'android', 'app', 'mobile'].contains(x));
      return parts.isEmpty ? '' : parts.first;
    }
    return '';
  }

  String get _target => req?.domain ?? req?.packageName ?? 'the form';

  Future<void> _choose(KdbxEntry e) async {
    final user = resolvePlaceholders(db, e, fieldText(e, fUserName));
    final pw = resolvePlaceholders(db, e, fieldText(e, fPassword));
    final pkg = req?.packageName;
    // Keepass2Android convention: an additional URL field with the app.
    if (_remember && req?.domain == null && pkg != null && pkg.isNotEmpty) {
      final value = 'androidapp://$pkg';
      final has = e.fields.values.any((v) => v.text.toLowerCase() == value);
      if (!has) {
        var n = 1;
        while (e.fields.containsKey('KP2A_URL_$n')) {
          n++;
        }
        createBackup(db, e);
        setField(e, 'KP2A_URL_$n', value, protected: false);
        touch(e);
        s.markDirty();
        await saveWithMessage(context, s);
      }
    }
    if (req?.typeMode ?? false) {
      AppLog.add('auto-type: entry selected for $_target');
      await AutofillBridge.chooseType(AutofillBridge.itemOf(db, e));
      return;
    }
    AppLog.add('autofill: entry selected for $_target');
    await AutofillBridge.choose(fieldText(e, fTitle), user, pw);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim();
    final list = q.isEmpty ? <KdbxEntry>[] : searchEntries(db.root, q);
    list.sort((a, b) => fieldText(a, fTitle).toLowerCase().compareTo(fieldText(b, fTitle).toLowerCase()));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) AutofillBridge.cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text((req?.typeMode ?? false) ? 'Type into' : 'Fill in'),
          leading: IconButton(icon: const Icon(Icons.close), onPressed: () => AutofillBridge.cancel()),
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(children: [
              const Icon(Icons.input, color: KpColors.grayText),
              const SizedBox(width: 10),
              Expanded(child: Text(_target, style: const TextStyle(fontWeight: FontWeight.w500))),
            ]),
          ),
          if (req != null && !req!.trusted)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'This app is not a known browser. The web address comes from the app itself. Fill in only when you '
                'trust the app.',
                style: TextStyle(color: KpColors.warn),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _q,
              autofocus: q.isEmpty,
              decoration: const InputDecoration(labelText: 'Search', prefixIcon: Icon(Icons.search)),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (req?.domain == null && (req?.packageName ?? '').isNotEmpty)
            CheckboxListTile(
              dense: true,
              title: const Text('Remember this app for the selected entry'),
              value: _remember,
              onChanged: (v) => setState(() => _remember = v ?? true),
            ),
          const Divider(),
          Expanded(
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(indent: 64),
              itemBuilder: (_, i) {
                final e = list[i];
                return ListTile(
                  leading: ItemIcon(db: db, item: e),
                  title: Text(fieldText(e, fTitle)),
                  subtitle: Text(fieldText(e, fUserName)),
                  onTap: () => _choose(e),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
