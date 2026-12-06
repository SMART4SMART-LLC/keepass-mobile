import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/autofill.dart';
import '../core/autotype_bridge.dart';
import 'theme.dart';
import 'triggers_screen.dart';

const _lockChoices = <int, String>{
  0: 'Never',
  30: '30 seconds',
  60: '1 minute',
  120: '2 minutes',
  300: '5 minutes',
  600: '10 minutes',
  1800: '30 minutes',
};

const _clipChoices = <int, String>{
  0: 'Never',
  10: '10 seconds',
  12: '12 seconds',
  30: '30 seconds',
  60: '1 minute',
  120: '2 minutes',
};

const _copyright = '(C) SMART4SMART 2026';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<int?> _choose(BuildContext context, String title, Map<int, String> choices, int current) =>
      showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            for (final c in choices.entries)
              ListTile(
                title: Text(c.value),
                trailing: c.key == current ? const Icon(Icons.check, color: KpColors.blue) : null,
                onTap: () => Navigator.pop(ctx, c.key),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final st = app.settings;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(children: [
          const _Label('Security'),
          ListTile(
            title: const Text('Lock after inactivity'),
            subtitle: Text(_lockChoices[st.lockTimeoutSeconds] ?? '${st.lockTimeoutSeconds} seconds'),
            onTap: () async {
              final v = await _choose(context, 'Lock after inactivity', _lockChoices, st.lockTimeoutSeconds);
              if (v != null) {
                st.lockTimeoutSeconds = v;
                await st.save();
                app.userActivity();
              }
            },
          ),
          SwitchListTile(
            title: const Text('Lock when leaving the app'),
            value: st.lockOnLeave,
            onChanged: (v) async {
              st.lockOnLeave = v;
              await st.save();
            },
          ),
          ListTile(
            title: const Text('Clear the clipboard after'),
            subtitle: Text(_clipChoices[st.clipboardSeconds] ?? '${st.clipboardSeconds} seconds'),
            onTap: () async {
              final v = await _choose(context, 'Clear the clipboard after', _clipChoices, st.clipboardSeconds);
              if (v != null) {
                st.clipboardSeconds = v;
                await st.save();
              }
            },
          ),
          SwitchListTile(
            title: const Text('Block screenshots'),
            subtitle: const Text('Also hides the app content in the list of recent apps.'),
            value: st.secureWindow,
            onChanged: (v) async {
              st.secureWindow = v;
              await st.save();
            },
          ),
          SwitchListTile(
            title: const Text('Remember key files'),
            value: st.rememberKeyFile,
            onChanged: (v) async {
              st.rememberKeyFile = v;
              await st.save();
            },
          ),
          const Divider(),
          const _Label('Autofill'),
          FutureBuilder<(bool, bool)>(
            future: AutofillBridge.status(),
            builder: (context, snap) {
              final enabled = snap.data?.$2 ?? false;
              return ListTile(
                title: const Text('Autofill service'),
                subtitle: Text(enabled
                    ? 'On. Other apps and web pages get user names and passwords from the open database.'
                    : 'Off. Tap to select this app as the autofill service of the phone.'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => AutofillBridge.openSettings(),
              );
            },
          ),
          SwitchListTile(
            title: const Text('Offer to save new logins'),
            subtitle: const Text('After you send a form with a new user name or password.'),
            value: st.offerSave,
            onChanged: (v) async {
              st.offerSave = v;
              await st.save();
              await AutofillBridge.setSaveOffer(v);
            },
          ),
          const Divider(),
          const _Label('Auto-type'),
          FutureBuilder<AutoTypeStatus>(
            future: AutoTypeBridge.status(),
            builder: (context, snap) {
              final s = snap.data ?? const AutoTypeStatus();
              return Column(children: [
                ListTile(
                  title: const Text('App keyboard'),
                  subtitle: Text(s.keyboardEnabled
                      ? 'On. Select "KeePass Mobile keyboard" in a text field of another app to type a login.'
                      : 'Off. Tap to switch on "KeePass Mobile keyboard" in the keyboard settings of the phone.'),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: AutoTypeBridge.openKeyboardSettings,
                ),
                ListTile(
                  title: const Text('Accessibility service'),
                  subtitle: Text(!s.accessibilitySupported
                      ? 'Needs Android 13 or later.'
                      : s.accessibilityEnabled
                          ? 'On. Press the accessibility button in a login form to type the login. The service '
                              'reads the app name, the address bar of a browser and the input fields, and only '
                              'after you press the button.'
                          : 'Off. Tap to switch on "KeePass Mobile" in the accessibility settings of the phone. '
                              'The accessibility button then types a login without a keyboard change.'),
                  trailing: s.accessibilitySupported ? const Icon(Icons.open_in_new) : null,
                  enabled: s.accessibilitySupported,
                  onTap: AutoTypeBridge.openAccessibilitySettings,
                ),
              ]);
            },
          ),
          SwitchListTile(
            title: const Text('Change back to the previous keyboard after a login'),
            value: st.keyboardSwitchBack,
            onChanged: (v) async {
              st.keyboardSwitchBack = v;
              await st.save();
            },
          ),
          const Divider(),
          const _Label('Automation'),
          ListTile(
            title: const Text('Triggers'),
            subtitle: const Text('Synchronize after open or save, as in KeePass.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TriggersScreen())),
          ),
          const Divider(),
          const _Label('About'),
          const ListTile(
            title: Text('KeePass Mobile'),
            subtitle: Text(_copyright),
          ),
          ListTile(
            title: const Text('Licenses'),
            onTap: () => showLicensePage(
                context: context, applicationName: 'KeePass Mobile', applicationLegalese: _copyright),
          ),
        ]),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600, color: KpColors.blue)),
      );
}
