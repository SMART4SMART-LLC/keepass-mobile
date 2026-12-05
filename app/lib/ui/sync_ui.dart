import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/kdbx_util.dart';
import '../core/log.dart';
import '../core/platform.dart';
import '../core/session.dart';
import '../sync/sftp.dart';
import '../sync/smb.dart';
import '../sync/sync_service.dart';
import '../sync/sync_target.dart';
import 'entry_picker.dart';
import 'kp_icons.dart';
import 'theme.dart';

/// Asks the user to accept a new SSH host key.
Future<bool> askHostKeyDialog(BuildContext context, String host, String fingerprint) async {
  final r = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('New SFTP server'),
      content: Text('The app has not connected to $host before. Accept its host key only if it is your server.\n\n'
          '$fingerprint'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Accept')),
      ],
    ),
  );
  return r ?? false;
}

/// "Synchronize" from the menu: with the stored target, or after the user
/// set one.
Future<void> synchronizeFromMenu(BuildContext context, DatabaseSession s) async {
  var target = SyncTarget.fromJson(s.file.syncTarget);
  if (target == null) {
    target = await Navigator.of(context).push<SyncTarget>(
        MaterialPageRoute(builder: (_) => SyncTargetScreen(session: s)));
    if (target == null || !context.mounted) return;
  }
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 20),
          Expanded(child: Text('Synchronizing...')),
        ]),
      ),
    ),
  );
  SyncResult r;
  try {
    r = await SyncService.run(s, target, askHostKey: (host, fp) => askHostKeyDialog(context, host, fp));
  } finally {
    nav.pop();
  }
  messenger.showSnackBar(SnackBar(content: Text(r.message), duration: const Duration(seconds: 4)));
}

class SyncTargetScreen extends StatefulWidget {
  const SyncTargetScreen({super.key, required this.session});

  final DatabaseSession session;

  @override
  State<SyncTargetScreen> createState() => _SyncTargetScreenState();
}

class _SyncTargetScreenState extends State<SyncTargetScreen> {
  String _kind = 'sftp';
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _path = TextEditingController();
  final _user = TextEditingController();
  final _share = TextEditingController();
  final _domain = TextEditingController();
  String? _entryId;
  String? _fileUri;
  String? _fileName;
  bool _busy = false;
  String? _status;

  DatabaseSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    final t = SyncTarget.fromJson(s.file.syncTarget);
    if (t != null) {
      _kind = t.kind;
      if (t.isSftp) {
        _host.text = t.host!;
        _port.text = '${t.port}';
        _path.text = t.path!;
        _user.text = t.userName ?? '';
        _entryId = t.credentialEntry;
      } else if (t.isSmb) {
        _host.text = t.host!;
        _share.text = t.share!;
        _path.text = t.path!;
        _user.text = t.userName ?? '';
        _domain.text = t.domain ?? '';
        _entryId = t.credentialEntry;
      } else {
        _fileUri = t.uri;
        _fileName = t.name;
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _path, _user, _share, _domain]) {
      c.dispose();
    }
    super.dispose();
  }

  KdbxEntry? get _entry {
    if (_entryId == null) return null;
    for (final e in s.db.root.allEntries) {
      if (e.uuid.string == _entryId) return e;
    }
    return null;
  }

  SyncTarget? _build() {
    if (_kind == 'sftp') {
      final host = _host.text.trim();
      var path = _path.text.trim();
      if (host.isEmpty || path.isEmpty) return null;
      if (!path.startsWith('/')) path = '/$path';
      return SyncTarget.sftp(
        host: host,
        port: int.tryParse(_port.text.trim()) ?? 22,
        path: path,
        credentialEntry: _entryId,
        userName: _user.text.trim().isEmpty ? null : _user.text.trim(),
      );
    }
    if (_kind == 'smb') {
      // "\\server" and "server" are both accepted.
      final host = _host.text.trim().replaceAll(RegExp(r'^[\\/]+|[\\/]+$'), '');
      final share = SyncTarget.cleanSharePath(_share.text);
      final path = SyncTarget.cleanSharePath(_path.text);
      if (host.isEmpty || share.isEmpty || share.contains('/') || path.isEmpty) return null;
      return SyncTarget.smb(
        host: host,
        share: share,
        path: path,
        credentialEntry: _entryId,
        userName: _user.text.trim().isEmpty ? null : _user.text.trim(),
        domain: _domain.text.trim().isEmpty ? null : _domain.text.trim(),
      );
    }
    if (_fileUri == null) return null;
    return SyncTarget.file(uri: _fileUri!, name: _fileName ?? 'file');
  }

  Future<void> _test() async {
    final t = _build();
    if (t == null) {
      setState(() => _status = _kind == 'file'
          ? 'Select a file.'
          : _kind == 'smb'
              ? 'Fill in the server, the share (one name) and the file path.'
              : 'Fill in the server, the path and the credentials.');
      return;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    String msg;
    try {
      if (t.isSftp) {
        final c = SyncService.credentials(s, t);
        if (c == null) {
          msg = 'Select the entry with the user name and the password.';
        } else {
          final conn = await SftpConnection.open(
              host: t.host!, port: t.port, user: c.$1, password: c.$2,
              askHostKey: (h, fp) => askHostKeyDialog(context, h, fp));
          try {
            final data = await conn.read(t.path!);
            msg = 'Connected. The target file has ${data.length} bytes.';
          } finally {
            conn.close();
          }
        }
      } else if (t.isSmb) {
        final c = SyncService.credentials(s, t);
        if (c == null) {
          msg = 'Select the entry with the user name and the password.';
        } else {
          final conn = await SmbConnection.open(
              host: t.host!, share: t.share!, user: c.$1, password: c.$2, domain: t.domain);
          try {
            final data = await conn.read(t.path!);
            msg = 'Connected. The target file has ${data.length} bytes.';
          } finally {
            await conn.close();
          }
        }
      } else {
        final data = await Documents.read(t.uri!);
        msg = 'The target file has ${data.length} bytes.';
      }
    } on SftpException catch (e) {
      AppLog.add('test: $e');
      msg = switch (e.failure) {
        SftpFailure.noPermission => 'The app has no network permission.',
        SftpFailure.hostNotFound => 'The server name is not found.',
        SftpFailure.notReachable => 'The server does not answer.',
        SftpFailure.authFailed => 'The server refused the user name or the password.',
        SftpFailure.unknownHostKey => 'The host key was not accepted.',
        SftpFailure.hostKeyChanged => 'The host key of the server has changed.',
        SftpFailure.notFound => 'Connected, but the target file does not exist.',
        SftpFailure.io => 'The connection to the server failed.',
      };
    } on SmbException catch (e) {
      AppLog.add('test: $e');
      msg = switch (e.failure) {
        SmbFailure.noPermission => 'The app has no network permission.',
        SmbFailure.hostNotFound => 'The server name is not found.',
        SmbFailure.notReachable => 'The server does not answer.',
        SmbFailure.authFailed => 'The server refused the user name or the password.',
        SmbFailure.notFound => 'Connected, but the share or the target file does not exist.',
        SmbFailure.accessDenied => 'Connected, but the account has no permission for the target file.',
        SmbFailure.inUse => 'Connected, but the target file is in use by another program.',
        SmbFailure.io => 'The connection to the server failed.',
      };
    } catch (e) {
      AppLog.error('test target', e);
      msg = 'The target could not be read.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = msg;
      });
    }
  }

  Future<void> _save() async {
    final t = _build();
    if (t == null) {
      setState(() => _status = 'The target is not complete.');
      return;
    }
    final app = AppScope.read(context);
    s.file.syncTarget = t.toJson();
    final f = app.recent.byUri(s.file.uri);
    if (f != null && !identical(f, s.file)) f.syncTarget = t.toJson();
    await app.recent.save();
    if (mounted) Navigator.pop(context, t);
  }

  Future<void> _pickEntry() async {
    final e = await pickEntryDialog(context, s.db, title: 'Credentials entry');
    if (e != null) setState(() => _entryId = e.uuid.string);
  }

  Future<void> _pickFile() async {
    final d = await Documents.open(writable: true);
    if (d != null) {
      setState(() {
        _fileUri = d.uri;
        _fileName = d.name;
      });
    }
  }

  Widget _credentialsTile(KdbxEntry? entry) => ListTile(
        leading: entry == null ? const Icon(Icons.key_outlined) : ItemIcon(db: s.db, item: entry),
        title: Text(entry == null ? 'Credentials: select an entry' : fieldText(entry, fTitle)),
        subtitle: Text(entry == null
            ? 'The user name and the password come from an entry of this database.'
            : 'User name: ${fieldText(entry, fUserName)}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _pickEntry,
      );

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Synchronization target'),
        actions: [IconButton(tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _busy ? null : _save)],
      ),
      body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
        RadioGroup<String>(
          groupValue: _kind,
          onChanged: (v) => setState(() => _kind = v ?? _kind),
          child: const Column(children: [
            RadioListTile<String>(value: 'sftp', title: Text('SFTP server')),
            RadioListTile<String>(value: 'smb', title: Text('Windows share')),
            RadioListTile<String>(value: 'file', title: Text('Another file on this phone')),
          ]),
        ),
        const Divider(),
        if (_kind == 'sftp') ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                    controller: _host,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Server (name or address)')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port')),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
                controller: _path,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Path of the file', hintText: '/home/me/passwords.kdbx')),
          ),
          _credentialsTile(entry),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
                controller: _user,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Other user name (optional)')),
          ),
        ] else if (_kind == 'smb') ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                    controller: _host,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Server (name or address)')),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                    controller: _share,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Share')),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
                controller: _path,
                autocorrect: false,
                decoration: const InputDecoration(
                    labelText: 'Path of the file in the share', hintText: 'KeePass/passwords.kdbx')),
          ),
          _credentialsTile(entry),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                    controller: _user,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Other user name (optional)')),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                    controller: _domain,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Domain (optional)')),
              ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text('The connection uses port 445. A Windows share has no server key: the app cannot check '
                'that the server is your server.',
                style: TextStyle(color: KpColors.grayText, fontSize: 13)),
          ),
        ] else
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(_fileName ?? 'Select a file'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickFile,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_tethering),
            label: const Text('Test'),
            onPressed: _busy ? null : _test,
          ),
        ),
        if (_status != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(_status!, style: const TextStyle(color: KpColors.grayText)),
          ),
      ]),
    );
  }
}
