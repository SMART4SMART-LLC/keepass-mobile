# KeePass Mobile

KeePass Mobile is an Android app for KeePass database files (KDBX). It works on complete local database files and keeps them in step with a master file on the home network. It fills user names and passwords into other apps and web pages through the Android autofill service.

The function reference is KeePass 2.61.1 for Windows. Files that the app saves stay fully usable by KeePass 2.x and KeePassXC.

## Functions

- Database files: KDBX 3.0, 3.1, 4.0 and 4.1. The app opens a file that you select with the Android file picker and keeps the access right for later starts. It keeps no second copy of the file. After each save it reads the file back and compares it. If the compare fails, it writes the old content back.
- Unlock: master password, key file, or both. Fingerprint unlock (strong biometric of Android): the master password is encrypted with a key of the Android key store. A new fingerprint on the phone makes it invalid.
- Groups and entries: browse, search (all words, all text fields except the password, as KeePass), view, copy, edit, add, move, delete to the recycle bin. Each edit keeps the old state in the entry history, with the history limits of the database. Attachments can be saved to a file. Field references ({REF:...}) are resolved.
- Data that the app does not show stays in the file unchanged: custom data (also the trigger key of KeePassXC), deletion records, history, custom icons, passkey and one-time password fields, tags.
- Clipboard: copied values are marked as sensitive and are cleared after the set time.
- Lock: after a time without use, when leaving the app (optional), and on Back in the top group. Unsaved changes are saved first.
- Synchronization: as KeePass "File > Synchronize". The app reads the other file with the key of the open database, merges it with the rules of KeePass 2.61.1, saves the open database and writes the saved file over the other file. The other file is on an SFTP server or on the phone. The SFTP user name and password come from an entry of the database. The host key of a server is shown at the first connection and is then fixed. When the server cannot be reached, the app shows one short line and changes nothing: no network permission, server name not found, or the master does not answer. The exception text goes to the debug log only (database menu, Debug log).
- Save conflict: when another program changed the file since the app read it, the app merges those changes before it saves.
- Triggers: the KeePass trigger system for the events, conditions and actions that have a use on a phone. A wizard makes and edits triggers on the phone in four steps (When, If, Do, Name and options), from a template such as "Synchronize with the master" or from a blank trigger. Triggers can also come as KeePass XML (from the clipboard or a file) and go back the same way. The trigger list is a plain KeePass XML file in the private folder of the app.
- Autofill: while a database is unlocked, the app keeps a search index in memory for the autofill service. Matching entries show directly in the form. With a locked database the service only offers "Unlock KeePass Mobile" and does no other work.

## Differences from KeePass

- Trigger "Remote host is reachable" tests a TCP connection (port of `host:port`, else 22) instead of an ICMP echo.
- Trigger action "Synchronize active database with a file/URL": an empty File/URL means the synchronization target of the open database. An SFTP target is written as `sftp://server:port/path`.
- A trigger does not start again while its own actions run. This prevents an endless loop of "after save, synchronize".
- Triggers run only while the app runs. "Time - Periodic" runs only while the app is in the foreground. Events, conditions and actions without a use on a phone (command line, auto-type, toolbar buttons, import, export, open database file, application exit) are kept in the trigger file. A trigger that uses one of them shows a note in the list; an unsupported condition or action stops that trigger with an error.
- The public custom data item KPXC_PUBLIC_UUID is never taken from the other file during a synchronization (as in KeePassXC).
- Autofill: a web address that comes from an app that is not a known browser is not filled directly. The app opens a selection with a warning.

## Build

Requirements: Flutter 3.50 or later, the Android SDK with NDK 28 and CMake 3.22.1.

```
cd app
flutter pub get
flutter test
flutter build apk --release
```

The app icon comes from `app/assets/icon.png` (and `icon_foreground.png`, the white lock on a transparent canvas for the adaptive and themed icon). After a change to these images, run `dart run flutter_launcher_icons` in `app`.

The native key derivation library (Argon2 and the AES-KDF rounds) is built by CMake from `app/android/app/src/main/cpp`. The release build is signed with the debug key until a release key is set in `app/android/app/build.gradle.kts`.

## Structure

| Folder | Content |
| --- | --- |
| `app/lib/core` | Database session, save and verify, merge (KeePass 2.61.1 rules), model helpers, placeholders, native key derivation, autofill bridge, platform calls |
| `app/lib/sync` | Synchronization target, SFTP client, synchronization sequence |
| `app/lib/triggers` | Trigger model and KeePass XML, type table, engine, parameter helpers |
| `app/lib/ui` | Screens |
| `app/android/app/src/main/kotlin` | Activity, file access, biometric key, autofill service and index |
| `app/android/app/src/main/cpp` | Argon2 (reference implementation, CC0 or Apache 2.0) and AES-256 rounds |
| `app/test` | Unit tests: merge rules, triggers; widget tests: trigger wizard |

## Test status

- Unit and widget tests: merge (KeePass rules and synchronize scenarios), triggers and the trigger wizard. Run with `flutter test`.
- Release build on the Android 13 emulator: synchronization over SFTP (trigger after open), the messages for an unknown server name and for a stopped server.
- Tested on an Android 13 emulator: open, unlock with password and key file, edit and save, synchronization over SFTP (also with the server off), triggers after open and after save (also a trigger made with the wizard), autofill locked and unlocked.
- Not tested yet: fingerprint unlock (the emulator could not enroll a fingerprint), a real phone, a real OpenSSH server (the test server had no atomic rename, so the fallback direct write was used).

## License

GNU General Public License. The version is not set yet.
