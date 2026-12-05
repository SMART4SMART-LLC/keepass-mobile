// The trigger types of KeePass 2.61.1 (KeePass/Ecas/EcasDefault*Provider.cs)
// with their UUIDs, their parameters, and which of them the phone supports.
import 'dart:convert';

String _id(String hex) {
  final b = <int>[];
  for (var i = 0; i < hex.length; i += 2) {
    b.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return base64.encode(b);
}

/// How a parameter is edited. All values are stored as text, as KeePass
/// stores them (bool "True"/"False", numbers in decimal, enumeration IDs).
enum ParamKind {
  /// Text; placeholders such as {REF:...} are allowed.
  text,

  /// Text that is hidden while it is edited (a password).
  secret,

  /// A file or URL.
  path,
  bool,
  uint,

  /// String comparison (EcasUtil.StdStringCompare).
  compare,

  /// One of [ParamSpec.choices].
  choice,
}

class ParamSpec {
  const ParamSpec(this.name, this.kind, {this.choices = const {}, this.help});

  final String name;
  final ParamKind kind;

  /// Enumeration ID -> label, in the order of KeePass (the first one is the
  /// default for a new object).
  final Map<int, String> choices;

  final String? help;

  String get defaultValue => switch (kind) {
        ParamKind.bool => 'False',
        ParamKind.uint => '0',
        ParamKind.compare => '0',
        ParamKind.choice => '${choices.keys.first}',
        _ => '',
      };
}

class TriggerType {
  const TriggerType(this.hex, this.name, {this.supported = true, this.params = const [], this.help});

  final String hex;
  final String name;
  final bool supported;
  final List<ParamSpec> params;

  /// One line for the type list of the wizard.
  final String? help;

  String get id => _id(hex);

  List<String> get defaultParams => [for (final p in params) p.defaultValue];
}

/// String comparison (EcasUtil.StdStringCompare*).
class StringCompare {
  static const equals = 0;
  static const contains = 1;
  static const startsWith = 2;
  static const endsWith = 3;
  static const regEx = 4;

  static const names = {
    equals: 'Equals',
    contains: 'Contains',
    startsWith: 'Starts with',
    endsWith: 'Ends with',
    regEx: 'Matches regular expression',
  };
}

class Ev {
  static const fileFilter = [
    ParamSpec('File/URL - Comparison', ParamKind.compare),
    ParamSpec('File/URL - Filter', ParamKind.text,
        help: 'Empty: every database. Else the location of the database file is compared with this text.'),
  ];
  static const appInitialized = TriggerType('D4CECDB54B984FF2A6A9E255261EC8E8', 'Application initialized',
      help: 'When the app has started.');
  static const appStarted = TriggerType('D8F31EE9CC69481B89C5FCE2EA4B6A97', 'Application started and ready',
      help: 'When the app has started and shows its first screen.');
  static const appExit = TriggerType('828AB7ABB11C4EBF8039363F91719778', 'Application exit', supported: false);
  static const opened = TriggerType('E5FF130685B84189B906F69E2B3B40A7', 'Opened database file',
      params: fileFilter, help: 'After a database is unlocked.');
  static const saving = TriggerType('95C1A6FD727C40C7A2F95B0FA099631C', 'Saving database file',
      params: fileFilter, help: 'Before a database is saved.');
  static const saved = TriggerType('B3A8FDFE78134A6A9C5DD5BA843A9B8E', 'Saved database file',
      params: fileFilter, help: 'After a database is saved.');
  static const synchronizing = TriggerType('067E27A720B047718F1468D5015C766A', 'Synchronizing database file',
      params: fileFilter, help: 'Before a synchronization.');
  static const synchronized = TriggerType('B5A1E0D5A2F644B38AA184C686C2A960', 'Synchronized database file',
      params: fileFilter, help: 'After a synchronization.');
  static const closingPre = TriggerType('8CEADE9AA8174919A32FF41E3B1DEC49', 'Closing database file (before saving)',
      params: fileFilter, help: 'When a database locks, before unsaved changes are saved.');
  static const closingPost = TriggerType('94FA70E5B13F4126A64E064FD8C36C95', 'Closing database file (after saving)',
      params: fileFilter, help: 'When a database locks, after unsaved changes are saved.');
  static const copied = TriggerType('3F7E5EC62A544C58954485FBF26F56DC', 'Copied entry data to clipboard',
      params: [
        ParamSpec('Value - Comparison', ParamKind.compare),
        ParamSpec('Value - Filter', ParamKind.text, help: 'Empty: every copied value.'),
      ],
      help: 'After a value is copied to the clipboard.');
  static const periodic = TriggerType('6C44BB5DF18B4C0D88CE65E6E9AD298A', 'Time - Periodic',
      params: [
        ParamSpec('Interval [s]', ParamKind.uint, help: 'Seconds between two runs. 0: never. Runs only while the app is in front.'),
        ParamSpec('Restart timer on activity', ParamKind.bool),
      ],
      help: 'Again and again, while the app is in front.');
  static const toolbarButton =
      TriggerType('4747599297A743A2B9681F1FC2F79B92', 'Custom toolbar button clicked', supported: false);
  static const updatedUiState =
      TriggerType('8D12D49AF2CB4FF7A8EFCFDAAC626899', 'User interface state updated', supported: false);

  static const all = [
    appInitialized, appStarted, appExit, opened, saving, saved, synchronizing, synchronized, closingPre, closingPost,
    copied, periodic, toolbarButton, updatedUiState,
  ];
}

class Cond {
  static const environmentVariable =
      TriggerType('9F11D0BDECE9453BA545261FF7A4FF1F', 'Environment variable', supported: false);
  static const string = TriggerType('B90FF80773384FEABB2EBC0BEA3B98C3', 'String',
      params: [
        ParamSpec('String', ParamKind.text, help: 'Placeholders are allowed, for example {DB_NAME}.'),
        ParamSpec('Value - Comparison', ParamKind.compare),
        ParamSpec('Value', ParamKind.text),
      ],
      help: 'A text compared with a value.');
  static const fileExists = TriggerType('CB4A9E34568C4C95AD674D1CA10419BC', 'File exists',
      params: [ParamSpec('File/URL', ParamKind.path)], help: 'A file on the phone exists.');
  static const hostReachable = TriggerType('2A2283A89D1341E899878BAC218D81F4', 'Remote host is reachable',
      params: [
        ParamSpec('Host', ParamKind.text,
            help: 'Server name or address, optionally with :port. Without a port the SFTP port 22 is tested.'),
      ],
      help: 'A server answers.');
  static const unsavedChanges = TriggerType('D3CAFAEF282A464A9990D865FCE016ED', 'Database has unsaved changes',
      params: [
        ParamSpec('Database', ParamKind.choice, choices: {0: 'Active', 1: 'Triggering'}),
      ],
      help: 'The open database has changes that are not saved.');

  static const all = [environmentVariable, string, fileExists, hostReachable, unsavedChanges];
}

class Act {
  static const executeCommand =
      TriggerType('DAE5F83B07304C139EEF2EBACB6EE4C7', 'Execute command line / URL', supported: false);
  static const changeTriggerState = TriggerType('B646A69FDE944BB99BAE3CA47ECC10EA', 'Change trigger on/off state',
      params: [
        ParamSpec('Trigger name', ParamKind.text, help: 'Empty: this trigger.'),
        ParamSpec('New state', ParamKind.choice, choices: {1: 'On', 0: 'Off', 2: 'Toggle'}),
      ],
      help: 'Turns a trigger on or off.');
  static const openDatabase = TriggerType('FD4155D5798F44FAAB89F2F870EF94B8', 'Open database file', supported: false);
  static const save = TriggerType('F557614BF84C415DA9137A39CD10F0BD', 'Save active database',
      help: 'Saves the open database.');
  static const synchronize = TriggerType('22AD77E417784EED99B4571D02B3AD4D', 'Synchronize active database with a file/URL',
      params: [
        ParamSpec('File/URL', ParamKind.path,
            help: 'Empty: the synchronization target of the open database. Else sftp://server:port/path, '
                'smb://server/share/path or \\\\server\\share\\path.'),
        ParamSpec('I/O connection - User name', ParamKind.text,
            help: 'Empty: the user name of the target. A reference to an entry is allowed.'),
        ParamSpec('I/O connection - Password', ParamKind.secret,
            help: 'Empty: the password of the target. A reference to an entry is allowed.'),
        ParamSpec('On error - Silent', ParamKind.bool),
        ParamSpec('On error - Continue', ParamKind.bool),
      ],
      help: 'Synchronizes the open database with the master.');
  static const import = TriggerType('80E67F4E72F1404591761F2C23D8ECBE', 'Import into active database', supported: false);
  static const export = TriggerType('0F9A6B5BCED546BEB934EDB13F944822', 'Export active database', supported: false);
  static const close = TriggerType('5BBF459D54BF49BD97FB2CEE5F990A67', 'Close active database',
      help: 'Locks the open database.');
  static const activateTab =
      TriggerType('3FB8332DD6164E87990564DB164CD626', 'Activate database (select tab)', supported: false);
  static const wait = TriggerType('3B3D3E31E4B342A6BACCD5C03BACA969', 'Wait',
      params: [ParamSpec('Time span [ms]', ParamKind.uint)], help: 'Waits before the next action.');
  static const messageBox = TriggerType('09F78F7324EC4FEC88B625D530F4346E', 'Show message box',
      params: [
        ParamSpec('Main instruction', ParamKind.text),
        ParamSpec('Text', ParamKind.text),
        ParamSpec('Icon', ParamKind.choice, choices: {0: 'None', 64: 'Information', 32: 'Question', 48: 'Warning', 16: 'Error'}),
        ParamSpec('Buttons', ParamKind.choice, choices: {0: 'OK', 1: 'OK / Cancel', 4: 'Yes / No'}),
        ParamSpec('Default button', ParamKind.choice, choices: {0: 'Button 1', 1: 'Button 2'}),
        ParamSpec('Action - Condition', ParamKind.choice, choices: {0: 'Button OK / Yes', 1: 'Button Cancel / No'}),
        ParamSpec('Action', ParamKind.choice, choices: {0: 'None', 1: 'Abort current trigger execution'}),
        ParamSpec('Action - Parameters', ParamKind.text),
      ],
      help: 'Shows a message; it can stop the remaining actions.');
  static const globalAutoType =
      TriggerType('4069A536571B4792A9B3736530E0CFC3', 'Perform global auto-type', supported: false);
  static const selectedAutoType =
      TriggerType('31708FAD649343F594EEC81A236E324D', 'Perform auto-type with selected entry', supported: false);
  static const showByTag = TriggerType('42E8378173D34EEC81489E3B36AC8384', 'Show entries by tag', supported: false);
  static const addToolbarButton =
      TriggerType('95818F4599664988AB3E86E81A966836', 'Add custom toolbar button', supported: false);
  static const removeToolbarButton =
      TriggerType('D66D41A26CB244BAA4480A41FA094879', 'Remove custom toolbar button', supported: false);

  static const all = [
    executeCommand, changeTriggerState, openDatabase, save, synchronize, import, export, close, activateTab, wait,
    messageBox, globalAutoType, selectedAutoType, showByTag, addToolbarButton, removeToolbarButton,
  ];
}

TriggerType? findType(List<TriggerType> list, String id) {
  for (final t in list) {
    if (t.id == id) return t;
  }
  return null;
}

/// Names of the types of a trigger that the phone does not run.
List<String> unsupportedParts(List<String> eventIds, List<String> condIds, List<String> actIds) {
  final r = <String>[];
  for (final (ids, list) in [(eventIds, Ev.all), (condIds, Cond.all), (actIds, Act.all)]) {
    for (final id in ids) {
      final t = findType(list, id);
      if (t == null) {
        r.add('unknown type');
      } else if (!t.supported) {
        r.add(t.name);
      }
    }
  }
  return r;
}
