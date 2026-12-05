// Saves a login that the user typed into a form of another app (save
// request of the Android autofill framework).
import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/autofill.dart';
import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/placeholders.dart';
import '../core/platform.dart';
import '../core/session.dart';
import 'database_menu.dart';
import 'entry_edit_screen.dart';

/// What the database has for a login.
class LoginMatch {
  const LoginMatch({this.same, this.other});

  /// An entry with the same user name and the same password.
  final KdbxEntry? same;

  /// An entry for the same account with another password.
  final KdbxEntry? other;
}

/// Looks for entries of the site or the app of [login]. With a user name,
/// only entries with that user name count (the compare ignores case).
/// Without one (a login in two steps), an entry counts only when it is the
/// only one for the site or the app.
LoginMatch findLogin(KdbxDatabase db, PendingLogin login) {
  var list = AutofillBridge.entriesFor(db, login);
  String user(KdbxEntry e) => resolvePlaceholders(db, e, fieldText(e, fUserName));
  String pass(KdbxEntry e) => resolvePlaceholders(db, e, fieldText(e, fPassword));
  if (login.userName.isNotEmpty) {
    final u = login.userName.toLowerCase();
    list = list.where((e) => user(e).toLowerCase() == u).toList();
  } else if (list.length != 1) {
    list = [];
  }
  for (final e in list) {
    if (pass(e) == login.password) return LoginMatch(same: e);
  }
  return LoginMatch(other: list.isEmpty ? null : list.first);
}

/// The group for a new login: the group of the last saved login of this
/// database, else the top group.
KdbxGroup saveGroupOf(DatabaseSession s) {
  final id = s.file.saveGroup;
  final bin = recycleBin(s.db);
  if (id != null) {
    for (final g in s.db.root.allGroups) {
      if (g.uuid.string == id && g != bin && (bin == null || !isInGroup(g, bin))) return g;
    }
  }
  return s.db.root;
}

Future<void> _leave() async {
  try {
    await AppWindow.moveToBack();
  } catch (e) {
    AppLog.error('move to back', e);
  }
}

/// Runs the save of [login] in the open database [s]. After a successful
/// save the app goes to the background.
Future<void> saveLoginFlow(BuildContext context, DatabaseSession s, PendingLogin login) async {
  final db = s.db;
  final app = AppScope.read(context);
  final m = findLogin(db, login);
  final where = login.title;

  final same = m.same;
  if (same != null) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Login is saved already'),
        content: Text('The database has this login for $where: ${fieldText(same, fTitle)}.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    await _leave();
    return;
  }

  final other = m.other;
  if (other != null) {
    if (!context.mounted) return;
    final user = fieldText(other, fUserName);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save login'),
        content: Text('The database has an entry for $where: ${fieldText(other, fTitle)}'
            '${user.isEmpty ? '' : ' ($user)'}. Its password is different.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'new'), child: const Text('New entry')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'update'), child: const Text('Update password')),
        ],
      ),
    );
    if (v == null || !context.mounted || s.closed) return;
    if (v == 'update') {
      createBackup(db, other);
      setField(other, fPassword, login.password,
          protected: isProtected(other, fPassword) || protectByDefault(db, fPassword));
      touch(other);
      s.markDirty();
      AppLog.add('autofill: password of an entry updated for $where');
      if (await saveWithMessage(context, s)) await _leave();
      return;
    }
  }

  if (!context.mounted || s.closed) return;
  final group = saveGroupOf(s);
  final before = {for (final e in db.root.allEntries) e.uuid.string};
  final saved = await Navigator.of(context).push(MaterialPageRoute<bool>(
    builder: (_) => EntryEditScreen(
      session: s,
      parent: group,
      prefill: EntryPrefill(title: where, userName: login.userName, password: login.password, url: login.url),
    ),
  ));
  if (saved != true) return;
  // Remember the group that the user selected in the form.
  for (final e in db.root.allEntries) {
    if (!before.contains(e.uuid.string)) {
      final id = e.parent?.uuid.string;
      if (id != null && id != s.file.saveGroup) {
        s.file.saveGroup = id;
        await app.recent.save();
      }
      break;
    }
  }
  AppLog.add('autofill: new entry saved for $where');
  await _leave();
}
