// The trigger engine: the execution model of KeePass 2.61.1
// (EcasTriggerSystem, EcasTrigger.RunIfMatching) for the types that the
// phone supports.
//
// Differences from KeePass:
// - A trigger does not start again while its own actions run. (A save done
//   by a synchronization would else start the same "after save" trigger
//   again, without end.)
// - "Remote host is reachable" tests a TCP connection (port of "host:port",
//   else 22) instead of an ICMP echo.
// - "Synchronize active database with a file/URL" with an empty File/URL
//   uses the stored synchronization target of the database. In KeePass it
//   does nothing.
// - Triggers run only while the app process runs; "Time - Periodic" only
//   while the app is in the foreground.
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';
import '../core/events.dart';
import '../core/log.dart';
import '../core/platform.dart';
import '../core/session.dart';
import '../sync/sync_service.dart';
import '../sync/sync_target.dart';
import 'trigger_model.dart';
import 'trigger_params.dart';
import 'trigger_types.dart';

class TriggerException implements Exception {
  TriggerException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _Context {
  _Context(this.trigger, this.event);

  final Trigger trigger;
  final AppEvent event;
  bool cancel = false;
}

class TriggerEngine extends ChangeNotifier with WidgetsBindingObserver {
  TriggerEngine._();

  static final instance = TriggerEngine._();

  AppState? _app;
  GlobalKey<NavigatorState>? _nav;
  GlobalKey<ScaffoldMessengerState>? _messenger;

  TriggerSet set = TriggerSet();
  bool loaded = false;
  String? loadError;

  final _running = <Trigger>{};
  final _periodicDue = <TriggerObject, DateTime>{};
  Timer? _tick;
  bool _foreground = true;

  Future<void> attach(AppState app, GlobalKey<NavigatorState> nav, GlobalKey<ScaffoldMessengerState> messenger) async {
    _app = app;
    _nav = nav;
    _messenger = messenger;
    await load();
    AppEvents.listen(_onEvent);
    WidgetsBinding.instance.addObserver(this);
    _updateTimer();
  }

  // ------------------------------------------------------------ storage

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/triggers.xml');

  /// Loads the trigger file. Each trigger starts with On = Initially on.
  Future<void> load() async {
    loadError = null;
    final f = await _file();
    try {
      set = f.existsSync() ? parseTriggerXml(await f.readAsString()) : TriggerSet();
    } catch (e) {
      AppLog.error('trigger file', e);
      // Keep the unreadable file, so that the next save does not destroy it.
      final backup = '${f.path}.unreadable-${DateTime.now().millisecondsSinceEpoch}';
      try {
        await f.rename(backup);
      } catch (e2) {
        AppLog.error('trigger file backup', e2);
      }
      loadError = 'The trigger file could not be read. It was kept as a copy; the list starts empty.';
      set = TriggerSet();
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> save() async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(triggerSystemXml(set), flush: true);
    await tmp.rename(f.path);
    _periodicDue.clear();
    _updateTimer();
    notifyListeners();
  }

  /// Adds [t], or replaces the trigger with the same UUID (its place in the
  /// list stays), and saves the file.
  Future<void> upsert(Trigger t) async {
    final i = set.triggers.indexWhere((x) => x.guid == t.guid);
    if (i >= 0) {
      set.triggers[i] = t;
    } else {
      set.triggers.add(t);
    }
    await save();
  }

  Future<void> remove(Trigger t) async {
    set.triggers.remove(t);
    await save();
  }

  /// Moves [t] by [delta] places (the list order is the run order).
  Future<void> move(Trigger t, int delta) async {
    final i = set.triggers.indexOf(t);
    final j = i + delta;
    if (i < 0 || j < 0 || j >= set.triggers.length) return;
    set.triggers
      ..removeAt(i)
      ..insert(j, t);
    await save();
  }

  /// Adds triggers (a trigger with the same UUID is replaced). Returns the
  /// number of triggers added or replaced.
  Future<int> import(String xml) async {
    final incoming = parseTriggerXml(xml);
    for (final t in incoming.triggers) {
      final i = set.triggers.indexWhere((x) => x.guid == t.guid);
      if (i >= 0) {
        set.triggers[i] = t;
      } else {
        set.triggers.add(t);
      }
    }
    await save();
    return incoming.triggers.length;
  }

  // ------------------------------------------------------------ events

  static const _eventTypes = {
    AppEventKind.appInitialized: Ev.appInitialized,
    AppEventKind.appStarted: Ev.appStarted,
    AppEventKind.opened: Ev.opened,
    AppEventKind.saving: Ev.saving,
    AppEventKind.saved: Ev.saved,
    AppEventKind.synchronizing: Ev.synchronizing,
    AppEventKind.synchronized: Ev.synchronized,
    AppEventKind.closingBeforeSave: Ev.closingPre,
    AppEventKind.closingAfterSave: Ev.closingPost,
    AppEventKind.copied: Ev.copied,
  };

  Future<void> _onEvent(AppEvent e) async {
    final type = _eventTypes[e.kind];
    if (type == null) return;
    // Events that do not gate an operation run without blocking it.
    const blocking = {AppEventKind.saving, AppEventKind.closingBeforeSave, AppEventKind.closingAfterSave};
    final f = raise(type.id, e);
    if (blocking.contains(e.kind)) {
      await f;
    } else {
      unawaited(f);
    }
  }

  /// EcasTriggerSystem.RaiseEvent: each trigger in list order. An error
  /// stops the remaining triggers of this event.
  Future<void> raise(String eventType, AppEvent e) async {
    if (!set.enabled || !loaded) return;
    for (final t in List.of(set.triggers)) {
      if (_running.contains(t)) continue;
      try {
        await _runIfMatching(t, eventType, e);
      } catch (err) {
        AppLog.add('trigger "${t.name}" failed: $err');
        _showMessage('Trigger execution failed: ${t.name.isEmpty ? '(no name)' : t.name}. $err');
        break;
      }
    }
  }

  Future<void> _runIfMatching(Trigger t, String eventType, AppEvent e) async {
    if (!t.enabled || !t.on) return;
    var matches = false;
    for (final ev in t.events) {
      if (ev.type == eventType && _eventMatches(ev, e)) {
        matches = true;
        break;
      }
    }
    if (!matches) return;
    final ctx = _Context(t, e);
    _running.add(t);
    try {
      for (final c in t.conditions) {
        if (!await _evaluate(c, ctx)) return;
      }
      AppLog.add('trigger "${t.name}" runs');
      for (final a in t.actions) {
        if (ctx.cancel) break;
        await _execute(a, ctx);
      }
      if (t.turnOffAfterAction) {
        t.on = false;
        notifyListeners();
      }
    } finally {
      _running.remove(t);
    }
  }

  bool _eventMatches(TriggerObject ev, AppEvent e) {
    final type = findType(Ev.all, ev.type);
    if (type == null || !type.supported) return false;
    if (type == Ev.copied) {
      final filter = compileParam(_app?.session, ev.param(1));
      if (filter.isEmpty) return true;
      return compareStrings(e.value, filter, paramEnum(ev.param(0), StringCompare.equals));
    }
    if (type.params == Ev.fileFilter) {
      final filter = paramPath(compileParam(_app?.session, ev.param(1)));
      if (filter.isEmpty) return true;
      if (e.path.isEmpty) return false;
      return compareStrings(e.path, filter, paramEnum(ev.param(0), StringCompare.equals));
    }
    return true;
  }

  // ------------------------------------------------------------ conditions

  Future<bool> _evaluate(TriggerObject c, _Context ctx) async {
    final type = findType(Cond.all, c.type);
    if (type == null || !type.supported) {
      throw TriggerException('The condition type "${type?.name ?? 'unknown'}" is not supported on the phone.');
    }
    final s = _app?.session;
    bool r;
    if (type == Cond.string) {
      final str = compileParam(s, c.param(0));
      final cmp = paramEnum(c.param(1), StringCompare.equals);
      final value = compileParam(s, c.param(2));
      r = compareStrings(str, value, cmp);
    } else if (type == Cond.fileExists) {
      r = await _fileExists(paramPath(compileParam(s, c.param(0))));
    } else if (type == Cond.hostReachable) {
      r = await hostReachable(compileParam(s, c.param(0)));
    } else if (type == Cond.unsavedChanges) {
      r = s != null && !s.closed && s.dirty;
    } else {
      r = false;
    }
    return c.negate ? !r : r;
  }

  Future<bool> _fileExists(String path) async {
    if (path.isEmpty) return false;
    if (path.startsWith('content:')) {
      try {
        await Documents.read(path);
        return true;
      } catch (_) {
        return false;
      }
    }
    return File(path).existsSync();
  }

  // ------------------------------------------------------------ actions

  Future<void> _execute(TriggerObject a, _Context ctx) async {
    final type = findType(Act.all, a.type);
    if (type == null || !type.supported) {
      throw TriggerException('The action "${type?.name ?? 'unknown'}" is not supported on the phone.');
    }
    final s = _app?.session;
    if (type == Act.changeTriggerState) {
      final name = compileParam(s, a.param(0));
      Trigger? t;
      if (name.isEmpty) {
        t = ctx.trigger;
      } else {
        for (final x in set.triggers) {
          if (x.name == name) {
            t = x;
            break;
          }
        }
      }
      if (t == null) throw TriggerException('Trigger not found: $name.');
      final state = paramUInt(a.param(1), 0);
      if (state == 1) {
        t.on = true;
      } else if (state == 0) {
        t.on = false;
      } else if (state == 2) {
        t.on = !t.on;
      }
      notifyListeners();
    } else if (type == Act.save) {
      if (s == null || s.closed) return;
      try {
        await s.save();
      } on SaveException catch (e) {
        _showMessage('Not saved. ${e.reason}');
      }
    } else if (type == Act.synchronize) {
      await _synchronize(a, s);
    } else if (type == Act.close) {
      await _app?.requestLock('trigger');
    } else if (type == Act.wait) {
      final ms = paramUInt(a.param(0), 0);
      if (ms > 0 && ms <= 0x7fffffff) await Future<void>.delayed(Duration(milliseconds: ms));
    } else if (type == Act.messageBox) {
      await _messageBox(a, ctx);
    }
  }

  Future<void> _synchronize(TriggerObject a, DatabaseSession? s) async {
    if (s == null || s.closed) return;
    final silent = paramBool(a.param(3));
    final paths = paramPaths(compileParam(s, a.param(0)));
    final user = compileParam(s, a.param(1));
    final password = compileParam(s, a.param(2));
    final continueOnError = paramBool(a.param(4));
    final targets = <SyncTarget?>[];
    if (paths.isEmpty) {
      final stored = SyncTarget.fromJson(s.file.syncTarget);
      if (stored == null) {
        if (!silent) _showMessage('Synchronization failed. This database has no synchronization target.');
        return;
      }
      targets.add(stored);
    } else {
      for (final p in paths) {
        targets.add(SyncTarget.fromUrl(p, userName: user.isEmpty ? null : user));
      }
    }
    for (final t in targets) {
      if (t == null) {
        if (!silent) _showMessage('Synchronization failed. The target is not an SFTP location, a Windows share or a file of this phone.');
        if (!continueOnError) return;
        continue;
      }
      final r = await SyncService.run(s, t,
          user: user.isEmpty ? null : user, password: password.isEmpty ? null : password);
      if (r.ok) {
        _showMessage(r.message);
      } else if (!silent && r.failure != SyncFailure.busy) {
        _showMessage(r.message);
      }
      if (!r.ok && !continueOnError) return;
    }
  }

  Future<void> _messageBox(TriggerObject a, _Context ctx) async {
    final nav = _nav?.currentState;
    if (nav == null) return;
    final s = _app?.session;
    final main = compileParam(s, a.param(0));
    final text = compileParam(s, a.param(1));
    final buttons = paramUInt(a.param(3), 0);
    // MessageBoxButtons: OK = 0, OKCancel = 1, YesNo = 4.
    final labels = switch (buttons) {
      1 => ['OK', 'Cancel'],
      4 => ['Yes', 'No'],
      _ => ['OK'],
    };
    final r = await showDialog<int>(
      context: nav.context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: main.isEmpty ? null : Text(main),
        content: Text([if (text.isNotEmpty) text, if (ctx.trigger.name.isNotEmpty) "Trigger: '${ctx.trigger.name}'."]
            .join('\n\n')),
        actions: [
          for (var i = labels.length - 1; i >= 0; i--)
            TextButton(onPressed: () => Navigator.pop(c, i), child: Text(labels[i])),
        ],
      ),
    );
    final yes = r == 0;
    final no = r == 1;
    final cond = paramUInt(a.param(5), 0);
    final perform = (cond == 0 && yes) || (cond == 1 && no);
    if (!perform) return;
    final act = paramUInt(a.param(6), 0);
    if (act == 1) {
      ctx.cancel = true;
    } else if (act == 2) {
      throw TriggerException('The message box action "Execute command line / URL" is not supported on the phone.');
    }
  }

  void _showMessage(String text) {
    _messenger?.currentState?.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 4)));
  }

  // ------------------------------------------------------------ periodic

  bool get _hasPeriodic =>
      set.enabled && set.triggers.any((t) => t.enabled && t.events.any((e) => e.type == Ev.periodic.id));

  void _updateTimer() {
    final want = _foreground && _hasPeriodic;
    if (want && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _periodicTick());
    } else if (!want && _tick != null) {
      _tick!.cancel();
      _tick = null;
    }
  }

  /// EcasDefaultEventProvider.IsMatchTimePeriodicEvent: the timer arms at
  /// the first check and fires each interval.
  void _periodicTick() {
    final now = DateTime.now();
    final due = <Trigger>[];
    for (final t in set.triggers) {
      if (!t.enabled || !t.on) continue;
      for (final ev in t.events.where((e) => e.type == Ev.periodic.id)) {
        final secs = paramUInt(ev.param(0), 0);
        if (secs <= 0) continue;
        final at = _periodicDue[ev];
        if (at == null) {
          _periodicDue[ev] = now.add(Duration(milliseconds: secs * 1000 - 450));
        } else if (!now.isBefore(at)) {
          _periodicDue[ev] = now.add(Duration(milliseconds: secs * 1000 - 450));
          due.add(t);
        }
      }
    }
    if (due.isEmpty) return;
    unawaited(() async {
      for (final t in due) {
        if (_running.contains(t)) continue;
        try {
          await _runIfMatching(t, Ev.periodic.id, AppEvent(AppEventKind.appStarted));
        } catch (err) {
          AppLog.add('trigger "${t.name}" failed: $err');
          _showMessage('Trigger execution failed: ${t.name}. $err');
        }
      }
    }());
  }

  /// "Restart timer on activity" (parameter 2 of the periodic event).
  void userActivity() {
    for (final t in set.triggers) {
      for (final ev in t.events.where((e) => e.type == Ev.periodic.id)) {
        if (paramBool(ev.param(1))) _periodicDue.remove(ev);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateTimer();
  }
}
