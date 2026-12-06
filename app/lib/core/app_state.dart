// State of the app: settings, recent files, the open database and the lock.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_store.dart';
import 'autofill.dart';
import 'autotype_bridge.dart';
import 'events.dart';
import 'log.dart';
import 'platform.dart';
import 'pw_profiles.dart';
import 'session.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  AppState({this.autofillMode = false, PwProfiles? pwProfiles}) : pwProfiles = pwProfiles ?? PwProfiles();

  /// True in the activity that the autofill service opens.
  final bool autofillMode;

  /// The form to fill (autofill mode only).
  AutofillRequest? autofillRequest;

  final settings = Settings();
  final recent = RecentFiles();
  final PwProfiles pwProfiles;

  /// A login that Android asked to save, until the user saved or dropped
  /// it. In memory only, and dropped after [_pendingLifetime].
  PendingLogin? get pendingLogin => _pendingLogin;
  PendingLogin? _pendingLogin;
  Timer? _pendingTimer;
  static const _pendingLifetime = Duration(minutes: 5);

  DatabaseSession? _session;
  DatabaseSession? get session => _session;

  /// The file of the last locked session, so the unlock screen can offer it.
  RecentFile? lockedFile;

  Timer? _lockTimer;
  Timer? _clipTimer;
  DateTime? _pausedAt;

  final _lockListeners = <VoidCallback>[];

  Future<void> init() async {
    await Future.wait([settings.load(), recent.load(), pwProfiles.load()]);
    await _applyWindow();
    settings.addListener(_applyWindow);
    WidgetsBinding.instance.addObserver(this);
    AppEvents.listen(_republishIndex);
    if (autofillMode) {
      try {
        autofillRequest = await AutofillBridge.request();
      } catch (e) {
        AppLog.error('autofill request', e);
      }
    } else {
      await AutofillBridge.setSaveOffer(settings.offerSave);
      await checkPendingSave();
    }
  }

  /// Takes the login of a save request from the autofill service. The app
  /// calls this at the start and each time it comes to the front.
  Future<void> checkPendingSave() async {
    if (autofillMode) return;
    final l = await AutofillBridge.takePendingSave();
    if (l == null) return;
    AppLog.add('autofill: login to save for ${l.isWeb ? l.domain : l.packageName}');
    _pendingLogin = l;
    _pendingTimer?.cancel();
    _pendingTimer = Timer(_pendingLifetime, clearPendingLogin);
    notifyListeners();
  }

  void clearPendingLogin() {
    _pendingTimer?.cancel();
    if (_pendingLogin == null) return;
    _pendingLogin = null;
    notifyListeners();
  }

  /// After a save or a synchronization the entries can have changed.
  Future<void> _republishIndex(AppEvent e) async {
    final s = _session;
    if (s == null || s.closed) return;
    if (e.kind == AppEventKind.saved || e.kind == AppEventKind.synchronized) {
      await AutofillBridge.publish(s, settings.lockTimeoutSeconds);
    }
  }

  /// Raises the start events once the first screen is up.
  Future<void> started() async {
    await AppEvents.raise(AppEvent(AppEventKind.appInitialized));
    await AppEvents.raise(AppEvent(AppEventKind.appStarted));
  }

  Future<void> _applyWindow() async {
    try {
      await AppWindow.setSecure(settings.secureWindow);
    } catch (e) {
      AppLog.error('window flag', e);
    }
    // The keyboard reads these settings without the Dart part.
    await AutoTypeBridge.setOptions(switchBack: settings.keyboardSwitchBack, secure: settings.secureWindow);
  }

  void addLockListener(VoidCallback l) => _lockListeners.add(l);
  void removeLockListener(VoidCallback l) => _lockListeners.remove(l);

  Future<void> openSession(DatabaseSession s) async {
    _session?.close();
    _session = s;
    lockedFile = null;
    userActivity();
    notifyListeners();
    await AutofillBridge.publish(s, settings.lockTimeoutSeconds);
    await AppEvents.raise(AppEvent(AppEventKind.opened, path: s.file.uri));
  }

  /// Locks the open database: the object model and the key are dropped.
  /// Unsaved changes are lost; the callers save before they lock.
  void lock({String reason = 'lock'}) {
    final s = _session;
    if (s == null) return;
    AppLog.add('lock ($reason)');
    lockedFile = s.file;
    s.close();
    _session = null;
    _lockTimer?.cancel();
    AutofillBridge.clear(timerOnly: reason == 'timeout');
    for (final l in List.of(_lockListeners)) {
      l();
    }
    notifyListeners();
  }

  /// Lock started by a timer or by leaving the app. Unsaved changes are
  /// saved first. If that save fails, the database stays open (as the
  /// desktop does), so that no change is lost.
  Future<void> requestLock(String reason) async {
    final s = _session;
    if (s == null || _locking) return;
    _locking = true;
    try {
      await AppEvents.raise(AppEvent(AppEventKind.closingBeforeSave, path: s.file.uri));
      if (!identical(_session, s)) return;
      if (s.dirty || s.saving) {
        try {
          await s.save();
        } catch (e) {
          AppLog.error('save before $reason lock, database stays open', e);
          return;
        }
      }
      await AppEvents.raise(AppEvent(AppEventKind.closingAfterSave, path: s.file.uri));
      if (identical(_session, s)) lock(reason: reason);
    } finally {
      _locking = false;
    }
  }

  /// A lock sequence runs (Android reports "hidden" and "paused" in a row).
  bool _locking = false;

  /// Closes the database without keeping it as "locked".
  void closeSession() {
    lock(reason: 'close');
    lockedFile = null;
    notifyListeners();
  }

  /// Called on each touch: restarts the inactivity timer.
  void userActivity() {
    _lockTimer?.cancel();
    final secs = settings.lockTimeoutSeconds;
    if (_session == null || secs <= 0) return;
    _lockTimer = Timer(Duration(seconds: secs), () => requestLock('timeout'));
    AutofillBridge.touch(secs);
  }

  /// Copies a secret to the clipboard and clears it after the set time.
  Future<void> copySecret(String text) async {
    await NativeClipboard.copy(text, sensitive: true);
    await AppEvents.raise(AppEvent(AppEventKind.copied, path: _session?.file.uri ?? '', value: text));
    _clipTimer?.cancel();
    final secs = settings.clipboardSeconds;
    if (secs > 0) {
      _clipTimer = Timer(Duration(seconds: secs), () {
        NativeClipboard.clear().catchError((Object e) => AppLog.error('clipboard clear', e));
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _pausedAt ??= DateTime.now();
        if (settings.lockOnLeave && _session != null) {
          requestLock('leave');
        }
      case AppLifecycleState.resumed:
        final p = _pausedAt;
        _pausedAt = null;
        final secs = settings.lockTimeoutSeconds;
        if (p != null && secs > 0 && DateTime.now().difference(p).inSeconds >= secs) {
          requestLock('timeout');
        } else {
          userActivity();
        }
        checkPendingSave();
      default:
        break;
    }
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
