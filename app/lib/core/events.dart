// Events of the app, in the terms of the KeePass trigger system. The trigger
// engine listens to them.
import 'dart:async';

enum AppEventKind {
  appInitialized,
  appStarted,
  opened,
  saving,
  saved,
  synchronizing,
  synchronized,
  closingBeforeSave,
  closingAfterSave,
  copied,
}

class AppEvent {
  AppEvent(this.kind, {this.path = '', this.value = '', this.success = true});

  final AppEventKind kind;

  /// The database file of the event (its location as text).
  final String path;

  /// The copied value (event "Copied entry data to clipboard").
  final String value;

  final bool success;
}

typedef AppEventHandler = Future<void> Function(AppEvent e);

class AppEvents {
  AppEvents._();

  static final _handlers = <AppEventHandler>[];

  static void listen(AppEventHandler h) => _handlers.add(h);
  static void unlisten(AppEventHandler h) => _handlers.remove(h);

  /// Raises an event and waits until all handlers are done.
  static Future<void> raise(AppEvent e) async {
    for (final h in List.of(_handlers)) {
      await h(e);
    }
  }
}
