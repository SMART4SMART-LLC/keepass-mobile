import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/autofill.dart';
import '../triggers/trigger_engine.dart';
import 'autofill_screen.dart';
import 'group_screen.dart';
import 'start_screen.dart';
import 'theme.dart';

class KpApp extends StatelessWidget {
  const KpApp({super.key, required this.state, required this.navigatorKey, required this.messengerKey});

  final AppState state;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'KeePass Mobile',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        home: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            state.userActivity();
            TriggerEngine.instance.userActivity();
          },
          child: const _Root(),
        ),
      ),
    );
  }
}

/// Shows the start screen without an open database, and the database
/// screens (with their own navigator) while one is open. A lock removes the
/// whole database navigator at once.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.session;
    if (app.autofillMode) {
      if (s == null) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) AutofillBridge.cancel();
          },
          child: const StartScreen(),
        );
      }
      return AutofillPickScreen(key: ObjectKey(s), session: s, request: app.autofillRequest);
    }
    if (s == null) return const StartScreen();
    return _DatabaseNavigator(key: ObjectKey(s));
  }
}

class _DatabaseNavigator extends StatefulWidget {
  const _DatabaseNavigator({super.key});

  @override
  State<_DatabaseNavigator> createState() => _DatabaseNavigatorState();
}

class _DatabaseNavigatorState extends State<_DatabaseNavigator> {
  final _nav = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.read(context);
    final s = app.session!;
    return NavigatorPopHandler(
      onPopWithResult: (_) {
        final nav = _nav.currentState;
        if (nav != null && nav.canPop()) {
          nav.maybePop();
        } else {
          // Back on the top group: lock and return to the start screen.
          app.requestLock('back');
        }
      },
      child: Navigator(
        key: _nav,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => GroupScreen(session: s, group: s.db.root),
        ),
      ),
    );
  }
}
