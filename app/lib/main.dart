import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/licenses.dart';
import 'triggers/trigger_engine.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  // The autofill service opens the app with this route.
  final autofill = WidgetsBinding.instance.platformDispatcher.defaultRouteName == '/autofill';
  final state = AppState(autofillMode: autofill);
  await state.init();
  final nav = GlobalKey<NavigatorState>();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  // The autofill activity is short-lived: triggers run only in the app.
  if (!autofill) await TriggerEngine.instance.attach(state, nav, messenger);
  runApp(KpApp(state: state, navigatorKey: nav, messengerKey: messenger));
  WidgetsBinding.instance.addPostFrameCallback((_) => state.started());
}
