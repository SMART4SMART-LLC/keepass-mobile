# KeePass Mobile

KeePass Mobile is an Android app for KeePass database files (KDBX). It works on the complete database file on the phone and synchronizes it with a master file on an SFTP server, on a Windows share or on the phone. It fills user names and passwords into other apps and web pages through the Android autofill service, and it saves new logins from those forms.

Version 1.0.0, for Android 8.0 and later.

The function reference is KeePass 2.61.1 for Windows. Files that the app saves stay fully usable by KeePass 2.x and KeePassXC.

## First use

1. Build the APK (see Build) and install it on the phone. There is no release in an app store.
2. Start the app and select the database file with the Android file picker. Unlock it with the master password, the key file, or both. "Use fingerprint next time" on the unlock screen turns on fingerprint unlock.
3. Autofill: open the database menu, Settings, Autofill service. Android shows its list of autofill services. Select KeePass Mobile.
4. Synchronization: open the database menu, Synchronization target, and give the SFTP server, the Windows share or the file on the phone. "Synchronize" in the same menu then runs one synchronization. To synchronize after each open or save, make a trigger from a template in Settings, Triggers.

## Functions

- Database files: KDBX 3.0, 3.1, 4.0 and 4.1. The app opens a file that you select with the Android file picker and keeps the access right for later starts. It keeps no second copy of the file. After each save it reads the file back and compares it. If the compare fails, it writes the old content back.
- Unlock: master password, key file, or both. Fingerprint unlock (strong biometric of Android): the master password is encrypted with a key of the Android key store. A new fingerprint on the phone makes it invalid.
- Groups and entries: browse, search (all words, all text fields except the password, as KeePass), view, copy, edit, add, move, delete to the recycle bin. Each edit keeps the old state in the entry history, with the history limits of the database. Attachments can be saved to a file. Field references ({REF:...}) are resolved.
- Password generator: the generator of KeePass 2.61.1 with its options. Character set: length, upper-case, lower-case, digits, minus, underline, space, special, brackets, Latin-1 Supplement and own characters. Pattern: the KeePass pattern language, with an option to permute the result. Advanced: each character at most once, exclude look-alike characters, exclude own characters. Profiles: the profile for new entries, a profile derived from the current password, the built-in profiles of KeePass (hex keys, MAC address) and own profiles. A preview shows sample passwords. The generator opens from the password field of the entry form and from the database menu. A new entry gets a password from the profile "Automatically generated passwords for new entries".
- Data that the app does not show stays in the file unchanged: custom data (also the trigger key of KeePassXC), deletion records, history, custom icons, passkey and one-time password fields, tags.
- Clipboard: copied values are marked as sensitive and are cleared after the set time.
- Lock: after a time without use, when leaving the app (optional), and on Back in the top group. Unsaved changes are saved first.
- Screenshots: the app can block screenshots and hide its content in the list of recent apps (setting).
- Synchronization: as KeePass "File > Synchronize". The app reads the other file with the key of the open database, merges it with the rules of KeePass 2.61.1, saves the open database and writes the saved file over the other file. The other file is on an SFTP server, on a Windows share (SMB 2 or 3) or on the phone. The user name and password of the server come from an entry of the database. The host key of an SFTP server is shown at the first connection and is then fixed. A Windows share is given as server, share and file path, with an optional domain. The write to a Windows share goes to a temporary file and one rename over the master. When the server cannot be reached, the app shows one short line and changes nothing: no network permission, server name not found, or the master does not answer. The exception text goes to the debug log only (database menu, Debug log).
- Save conflict: when another program changed the file since the app read it, the app merges those changes before it saves.
- Triggers: the KeePass trigger system for the events, conditions and actions that have a use on a phone. A wizard makes and edits triggers on the phone in four steps (When, If, Do, Name and options), from a template such as "Synchronize with the master" or from a blank trigger. Triggers can also come as KeePass XML (from the clipboard or a file) and go back the same way. The trigger list is a plain KeePass XML file in the private folder of the app.
- Autofill: while a database is unlocked, the app keeps a search index in memory for the autofill service. Matching entries show directly in the form. With a locked database the service only offers "Unlock KeePass Mobile" and does no other work.
- Save a new login: after you send a form with a new user name or password, Android asks if KeePass Mobile saves it. The app then shows the entry form, filled in with the title, the user name, the password, the address and the group (after the unlock, if the database is locked). When the database has an entry for the same site or app and user name, the app offers to update its password; the old state goes to the history. After the save the app goes to the background. The login waits in memory only, for 5 minutes at most. The offer can be turned off in the settings.

## Permissions and network use

- INTERNET: for the synchronization with an SFTP server or a Windows share, and for the trigger condition "Remote host is reachable". The app makes no other network connection. It has no account, no advertising and no usage statistics.
- USE_BIOMETRIC (and USE_FINGERPRINT for old Android versions): for fingerprint unlock.
- The app has no permission for the storage of the phone. It gets access only to the files that you select with the Android file picker.

## Differences from KeePass

- Trigger "Remote host is reachable" tests a TCP connection (port of `host:port`, else 22) instead of an ICMP echo.
- Trigger action "Synchronize active database with a file/URL": an empty File/URL means the synchronization target of the open database. An SFTP target is written as `sftp://server:port/path`. A Windows share is written as `smb://server/share/path` or in the Windows form `\\server\share\path`, so a trigger from KeePass for Windows with a share path runs without an edit.
- Windows share: the connection always uses port 445. A Windows share has no server key, so the app cannot check that the server is your server. On a foreign network, a server with the same name can receive a login attempt.
- A trigger does not start again while its own actions run. This prevents an endless loop of "after save, synchronize".
- Triggers run only while the app runs. "Time - Periodic" runs only while the app is in the foreground. Events, conditions and actions without a use on a phone (command line, auto-type, toolbar buttons, import, export, open database file, application exit) are kept in the trigger file. A trigger that uses one of them shows a note in the list; an unsupported condition or action stops that trigger with an error.
- The public custom data item KPXC_PUBLIC_UUID is never taken from the other file during a synchronization (as in KeePassXC).
- Autofill: a web address that comes from an app that is not a known browser is not filled directly. The app opens a selection with a warning.
- Password generator: "Generate using custom algorithm" does not exist (it needs plugins). The preview shows sample passwords without the line "Average estimated quality". A pattern can give 30000 characters at most. The random numbers come from the secure random source of Android through an HMAC-SHA-512 stream (KeePass: ChaCha20). The dialog for additional entropy takes finger movement and typed characters. A generated password is checked for KeePass placeholders against a list of placeholder names, not by a placeholder compile. Profiles are kept on the phone only.
- Save a new login: a login in two steps (user name on one page, password on the next) is saved without the user name. For an app whose name Android does not give, the title is the package name of the app.

## Build

Requirements: Flutter 3.50 or later, the Android SDK with NDK 28 and CMake 3.22.1.

```
cd app
flutter pub get
flutter test
flutter build apk --release
```

The first build needs a network connection: the package `dart_smb2` downloads its compiled native library (libsmb2 with the libcrypto of OpenSSL) from the releases of the package and checks its SHA-256. The package version is fixed in `app/pubspec.yaml`.

The app icon comes from `app/assets/icon.png` (and `icon_foreground.png`, the white lock on a transparent canvas for the adaptive and themed icon). After a change to these images, run `dart run flutter_launcher_icons` in `app`.

The native key derivation library (Argon2 and the AES-KDF rounds) is built by CMake from `app/android/app/src/main/cpp`. The release build is signed with the debug key until a release key is set in `app/android/app/build.gradle.kts`.

## Structure

| Folder | Content |
| --- | --- |
| `app/lib/core` | Database session, save and verify, merge (KeePass 2.61.1 rules), model helpers, placeholders, password generator and its profiles, native key derivation, autofill bridge, platform calls |
| `app/lib/sync` | Synchronization target, SFTP client, Windows share client, synchronization sequence |
| `app/lib/triggers` | Trigger model and KeePass XML, type table, engine, parameter helpers |
| `app/lib/ui` | Screens |
| `app/android/app/src/main/kotlin` | Activity, file access, biometric key, autofill service (fill and save) and index |
| `app/android/app/src/main/cpp` | Argon2 (reference implementation, CC0 or Apache 2.0) and AES-256 rounds |
| `app/test` | Unit tests: merge rules, triggers, synchronization targets, connection failures, password generator, match of a saved login; widget tests: trigger wizard, password generator |
| `app/assets/licenses` | License texts of libsmb2 and OpenSSL for the license page of the app |

## Test status

Version 1.0.0. The unit and widget tests pass (79 tests, one skipped) and the analyzer reports no issues. Run them with `flutter test` and `flutter analyze` in `app`.

Covered by unit and widget tests: merge (KeePass rules and synchronize scenarios), triggers, the trigger wizard, the text forms of a synchronization target, the failure messages, the password generator (generation, profiles, screen) and the match of a saved login with the entries.

Tested by hand with the release build on an Android 13 emulator:

- Database: open, unlock with password and key file, edit and save.
- Synchronization over SFTP, also with the server off and with an unknown server name.
- Triggers after open and after save, also a trigger made with the wizard.
- Autofill with a locked and with an unlocked database.
- Save a new login, with a test app that has a login form: the question of Android, the line on the start screen with a locked database, the filled entry form after the unlock, the save and the return to the test app. The same login again gives no question. A changed password gives the choice and updates the entry with one history item.
- Password generator: character set and pattern, the dialog for additional entropy, the preview, save as profile, the password of a new entry, "Use this password" in the entry form.
- Windows share: the login to the SMB server of a Windows PC was refused with a wrong account, as expected. The messages for an unknown server name and for a server that does not answer were shown.

Not tested yet:

- A real phone, in full. Synchronization on a phone is not tested again after the INTERNET permission was added.
- Windows share: a read and a write of a file on a share.
- SFTP with a real OpenSSH server. The test server had no atomic rename, so the fallback direct write was used.
- Fingerprint unlock (the emulator could not enroll a fingerprint).
- Save a new login: web pages in a browser, and forms with several password fields.
- Password generator: the delete of a profile has a widget test only.

## License

GNU General Public License, version 3.

Parts with their own license:

- Argon2 reference implementation in `app/android/app/src/main/cpp/argon2`: CC0 or Apache 2.0.
- libsmb2 (SMB client library, by Ronnie Sahlberg and contributors, https://github.com/sahlberg/libsmb2): GNU Lesser General Public License, version 2.1 or later. The app contains it as the compiled library of the package `dart_smb2` (BSD 3-Clause). The source of that build is https://github.com/ales-drnz/libsmb2-scripts at the commit that `app/assets/licenses/libsmb2-NOTICE.txt` names.
- OpenSSL libcrypto, inside the libsmb2 library: Apache License 2.0.

The app shows these license texts in Settings, Licenses.
