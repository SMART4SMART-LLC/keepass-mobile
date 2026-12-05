import 'dart:typed_data';

import 'package:kpasslib/kpasslib.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/app_store.dart';
import '../core/biometric.dart';
import '../core/log.dart';
import '../core/platform.dart';
import '../core/session.dart';
import 'theme.dart';

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.file});

  final RecentFile file;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _password = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;
  String? _keyUri;
  String? _keyName;
  bool _bioAvailable = false;
  bool _bioEnable = false;

  bool get _hasBio => _bioAvailable && widget.file.biometricBlob != null;

  @override
  void initState() {
    super.initState();
    _keyUri = widget.file.keyFileUri;
    _keyName = widget.file.keyFileName;
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    final st = await Biometric.status();
    if (!mounted) return;
    setState(() => _bioAvailable = st == 'available');
    if (_hasBio) _unlockWithBiometric();
  }

  Future<void> _forgetBiometric(String why) async {
    final app = AppScope.read(context);
    for (final f in app.recent.items) {
      if (why == 'invalidated' || f.uri == widget.file.uri) f.biometricBlob = null;
    }
    widget.file.biometricBlob = null;
    await app.recent.save();
  }

  Future<void> _unlockWithBiometric() async {
    final blob = widget.file.biometricBlob;
    if (blob == null || _busy) return;
    try {
      final pw = await Biometric.reveal(blob, title: 'Unlock ${widget.file.name}');
      await _unlock(password: pw, fromBiometric: true);
    } on BiometricException catch (e) {
      AppLog.add('biometric: $e');
      if (e.kind == 'invalidated') {
        await _forgetBiometric('invalidated');
        if (mounted) {
          setState(() => _error = 'The fingerprints on this phone have changed. Enter the master password.');
        }
      } else if (e.kind != 'canceled' && mounted) {
        setState(() => _error = 'Fingerprint unlock failed. Enter the master password.');
      }
    }
  }

  @override
  void dispose() {
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  Future<void> _pickKeyFile() async {
    try {
      final d = await Documents.open(writable: false);
      if (d == null) return;
      setState(() {
        _keyUri = d.uri;
        _keyName = d.name;
      });
    } catch (e) {
      AppLog.error('key file picker', e);
    }
  }

  Future<void> _unlock({String? password, bool fromBiometric = false}) async {
    final app = AppScope.read(context);
    final pw = password ?? _password.text;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Uint8List data;
      try {
        data = await Documents.read(widget.file.uri);
      } on DocumentException catch (e) {
        AppLog.add('read database: $e');
        throw _UnlockError(e.kind == 'noPermission'
            ? 'The app has lost the right to open this file. Open it again from the start screen.'
            : 'File not found. Select it again from the start screen.');
      }
      Uint8List? keyData;
      final keyUri = _keyUri;
      if (keyUri != null) {
        try {
          keyData = await Documents.read(keyUri);
        } on DocumentException catch (e) {
          AppLog.add('read key file: $e');
          throw _UnlockError('The key file cannot be read. Select it again.');
        }
      }
      final creds = makeCredentials(pw, keyData);
      KdbxDatabase db;
      try {
        db = await decodeDatabase(data, creds);
      } on InvalidCredentialsError {
        if (fromBiometric) {
          // The master password was changed on another device.
          await _forgetBiometric('wrong');
          throw _UnlockError('The stored password no longer opens the database. Enter the master password.');
        }
        throw _UnlockError('The password or the key file is wrong.');
      } on UnsupportedValueError catch (e) {
        AppLog.add('open: $e');
        throw _UnlockError('This database format is not supported.');
      } on KdbxError catch (e) {
        AppLog.add('open: $e');
        throw _UnlockError('The file is damaged or is not a KeePass database.');
      }
      final f = await app.recent.touch(widget.file.uri, widget.file.name);
      if (app.settings.rememberKeyFile) {
        f.keyFileUri = _keyUri;
        f.keyFileName = _keyName;
      } else {
        f.keyFileUri = null;
        f.keyFileName = null;
      }
      if (!fromBiometric && _bioEnable && _bioAvailable) {
        try {
          f.biometricBlob = await Biometric.protect(pw, title: 'Turn on fingerprint unlock');
        } on BiometricException catch (e) {
          AppLog.add('biometric enable: $e');
        }
      }
      await app.recent.save();
      _password.clear();
      AppLog.add('opened ${f.name}');
      final open = app.openSession(DatabaseSession(file: f, db: db, credentials: creds, fileBytes: data));
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      await open;
    } on _UnlockError catch (e) {
      if (mounted) setState(() => _error = e.text);
    } catch (e, st) {
      AppLog.error('unlock', e, st);
      if (mounted) setState(() => _error = 'The database could not be opened.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Unlock')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(children: [
            const Icon(Icons.lock_outline, size: 36, color: KpColors.blue),
            const SizedBox(width: 12),
            Expanded(
              child: Text(widget.file.name,
                  style: Theme.of(context).textTheme.titleLarge, overflow: TextOverflow.ellipsis),
            ),
          ]),
          const SizedBox(height: 24),
          TextField(
            controller: _password,
            obscureText: !_show,
            autofocus: true,
            enabled: !_busy,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'Master password',
              suffixIcon: IconButton(
                icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
            onSubmitted: (_) => _busy ? null : _unlock(),
          ),
          const SizedBox(height: 16),
          Row(children: [
            const Icon(Icons.key_outlined, color: KpColors.grayText),
            const SizedBox(width: 12),
            Expanded(
              child: Text(_keyName == null ? 'No key file' : 'Key file: $_keyName',
                  style: const TextStyle(color: KpColors.grayText)),
            ),
            if (_keyUri != null)
              IconButton(
                tooltip: 'Remove key file',
                icon: const Icon(Icons.close),
                onPressed: _busy ? null : () => setState(() => _keyUri = _keyName = null),
              ),
            TextButton(onPressed: _busy ? null : _pickKeyFile, child: const Text('Select')),
          ]),
          if (_bioAvailable && widget.file.biometricBlob == null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use fingerprint next time'),
              value: _bioEnable,
              onChanged: _busy ? null : (v) => setState(() => _bioEnable = v),
            ),
          const SizedBox(height: 20),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(_error!, style: const TextStyle(color: KpColors.warn)),
            ),
          FilledButton(
            onPressed: _busy ? null : _unlock,
            child: _busy
                ? const SizedBox(
                    width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                : const Text('Unlock'),
          ),
          if (_hasBio) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: const Icon(Icons.fingerprint),
              label: const Text('Unlock with fingerprint'),
              onPressed: _busy ? null : _unlockWithBiometric,
            ),
          ],
        ],
      ),
    );
  }
}

class _UnlockError implements Exception {
  _UnlockError(this.text);

  final String text;
}
