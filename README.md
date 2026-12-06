# KeePass Mobile

KeePass Mobile is an Android app for KeePass database files (KDBX). It works on the complete database file on the phone and synchronizes it with a master file on an SFTP server, on a Windows share or on the phone. It fills user names and passwords into other apps and web pages through the Android autofill service, and it saves new logins from those forms. Where autofill does not work, it types a login with its own keyboard or with an accessibility service (the phone form of KeePass auto-type).

Version 1.1.0, for Android 8.0 and later.

The function reference is KeePass 2.61.1 for Windows. Files that the app saves stay fully usable by KeePass 2.x and KeePassXC.

## First use

1. Download the APK from the GitHub release of the version (Releases page of this repository, file `keepass-mobile-<version>.apk`), or build it (see Build). Open it on the phone (copy it there first if you downloaded it on a computer); Android asks you to allow the install from that source. There is no release in an app store.
2. Start the app and select the database file with the Android file picker. Unlock it with the master password, the key file, or both. "Use fingerprint next time" on the unlock screen turns on fingerprint unlock.
3. Autofill: open the database menu, Settings, Autofill service. Android shows its list of autofill services. Select KeePass Mobile.
4. Synchronization: open the database menu, Synchronization target, and give the SFTP server, the Windows share or the file on the phone. "Synchronize" in the same menu then runs one synchronization. To synchronize after each open or save, make a trigger from a template in Settings, Triggers.
5. Auto-type (optional): open Settings, Auto-type. "App keyboard" opens the keyboard settings of Android; switch on "KeePass Mobile keyboard" there. "Accessibility service" opens the accessibility settings of Android; open "KeePass Mobile" there and switch on "KeePass Mobile shortcut". Android then shows the accessibility button. The accessibility service needs Android 13 or later.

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
- Auto-type: the app types the key sequence of an entry into another app, as the auto-type of KeePass does. The sequence is the one of the entry, else the first one of its groups, else `{USERNAME}{TAB}{PASSWORD}{ENTER}`. An entry or group with auto-type switched off is not typed. There are two ways to start it; both use the search index of the unlocked database and read no file.
- Auto-type with the app keyboard: a plain English keyboard (letters, digits and all ASCII symbols on two symbol pages; no suggestions, no autocorrection, no learned words). Change to it in a text field of the other app (keyboard icon of Android). A strip above the keys shows the entry for the app; with several entries it shows them to select from. "Login" types the sequence. "User", "Password" and "Fields" (the URL and the custom text fields) type one value. "Select" opens the app to search for another entry; the search uses the same keyboard. "Change" goes back to the entries for the app. After a login the keyboard changes back to the previous keyboard (setting). With a locked database the strip shows "Unlock". In KeePass Mobile itself the strip is not shown. One tap on Shift gives one capital letter, two quick taps give capital letters until the next tap. Delete repeats while you hold it. The globe key changes to the previous keyboard.
- Auto-type with the accessibility service (Android 13 and later): press the accessibility button of Android while the login form is open. The service types the sequence of the matching entry. No keyboard change is necessary. With several matching entries it shows a short list. With a locked database or without a match it opens the app (unlock, search, select) and types after the selection. The service asks Android for no events. It reads the screen only after the button is pressed (the name of the app, and the input fields when no field has the cursor), and it stores nothing. Android gives it a connection to the input field that has the cursor; this is how it types, and it uses the connection only during a login.
- Auto-type from the app: the entry menu "Type into another app" makes the entry ready for the next app, for 5 minutes at most. An entry that was selected for one app is never typed into a different app.

## Permissions and network use

- INTERNET: for the synchronization with an SFTP server or a Windows share, and for the trigger condition "Remote host is reachable". The app makes no other network connection. It has no account, no advertising and no usage statistics.
- USE_BIOMETRIC (and USE_FINGERPRINT for old Android versions): for fingerprint unlock.
- The app has no permission for the storage of the phone. It gets access only to the files that you select with the Android file picker.
- The app keyboard and the accessibility service are off until you switch them on in the Android settings. Android shows a warning for each: a keyboard can read what is typed with it, and an accessibility service can read the screen of other apps. The keyboard of this app saves nothing that you type: it has no suggestions and no learned words. The accessibility service does what the section Functions says; Android does not limit it to that. While it is on, Android keeps the app in memory.

## Differences from KeePass

- Trigger "Remote host is reachable" tests a TCP connection (port of `host:port`, else 22) instead of an ICMP echo.
- Trigger action "Synchronize active database with a file/URL": an empty File/URL means the synchronization target of the open database. An SFTP target is written as `sftp://server:port/path`. A Windows share is written as `smb://server/share/path` or in the Windows form `\\server\share\path`, so a trigger from KeePass for Windows with a share path runs without an edit.
- Windows share: the connection always uses port 445. A Windows share has no server key, so the app cannot check that the server is your server. On a foreign network, a server with the same name can receive a login attempt.
- A trigger does not start again while its own actions run. This prevents an endless loop of "after save, synchronize".
- Triggers run only while the app runs. "Time - Periodic" runs only while the app is in the foreground. Events, conditions and actions without a use on a phone (command line, auto-type, toolbar buttons, import, export, open database file, application exit) are kept in the trigger file. A trigger that uses one of them shows a note in the list; an unsupported condition or action stops that trigger with an error.
- The public custom data item KPXC_PUBLIC_UUID is never taken from the other file during a synchronization (as in KeePassXC).
- Autofill: a web address that comes from an app that is not a known browser is not filled directly. The app opens a selection with a warning.
- Password generator: "Generate using custom algorithm" does not exist (it needs plugins). The preview shows sample passwords without the line "Average estimated quality". A pattern can give 30000 characters at most. The random numbers come from the secure random source of Android through an HMAC-SHA-512 stream (KeePass: ChaCha20). The dialog for additional entropy takes finger movement and typed characters. A generated password is checked for KeePass placeholders against a list of placeholder names, not by a placeholder compile. Profiles are kept on the phone only.
- Auto-type: a sequence with an item that the phone does not have is not typed at all (the keys Shift, Ctrl and Alt, key groups, function and cursor keys, `{VKEY}`, `{APPACTIVATE}`, `{BEEP}`, `{PICKCHARS}`, one-time passwords and other placeholders that the app does not know). Supported are the entry fields, `{S:name}`, field references, `{TAB}`, `{ENTER}` and `~`, `{BACKSPACE}`, `{SPACE}`, `{DELAY n}`, `{DELAY=n}`, `{CLEARFIELD}`, repeat counts, escaped characters and comments.
- Auto-type: `{TAB}` is the action "next" of the field when the field has one, else the Tab key. `{ENTER}` is the action of the field (go, done, search, send, next) when it has one, else the Enter key. After Tab or Enter, the next text waits for the new field; when no new field comes in 2 seconds, the sequence stops with a message (KeePass continues). There is no check of the field type: as in KeePass, a form that moves the cursor to another field than expected gets the password there.
- Auto-type: the sequences for window titles and the two-channel obfuscation option of an entry are not used. They stay in the file unchanged.
- Auto-type: a new entry is created with auto-type on, as in KeePass. Entries that version 1.0.0 of the app created have auto-type off in the file; switch it on in KeePass for Windows, or use the single keys of the keyboard for them.
- Auto-type in a browser: the app does not read the web address yet, so it shows no entry by itself in a browser. Select the entry with "Select" (keyboard) or in the app window (accessibility button).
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

The native key derivation library (Argon2 and the AES-KDF rounds) is built by CMake from `app/android/app/src/main/cpp`. The release build is signed with the debug key until a release key is set in `app/android/app/build.gradle.kts`. The APK of a GitHub release is signed with the debug key of the build machine. Android installs an update over an installed copy only when both are signed with the same key; otherwise uninstall the old copy first. An uninstall removes the data of the app (settings, list of database files, synchronization targets, triggers, generator profiles, fingerprint unlock), not the database files.

## Structure

| Folder | Content |
| --- | --- |
| `app/lib/core` | Database session, save and verify, merge (KeePass 2.61.1 rules), model helpers, placeholders, password generator and its profiles, native key derivation, autofill bridge, auto-type sequence compiler and bridge, platform calls |
| `app/lib/sync` | Synchronization target, SFTP client, Windows share client, synchronization sequence |
| `app/lib/triggers` | Trigger model and KeePass XML, type table, engine, parameter helpers |
| `app/lib/ui` | Screens |
| `app/android/app/src/main/kotlin` | Activity, file access, biometric key, autofill service (fill and save) and index, auto-type (sequence runner, app keyboard, accessibility service, entry list) |
| `app/android/app/src/main/cpp` | Argon2 (reference implementation, CC0 or Apache 2.0) and AES-256 rounds |
| `app/test` | Unit tests: merge rules, triggers, synchronization targets, connection failures, password generator, match of a saved login, auto-type sequences; widget tests: trigger wizard, password generator |
| `app/assets/licenses` | License texts of libsmb2 and OpenSSL for the license page of the app |

## Test status

Version 1.1.0. The unit and widget tests pass (88 tests, one skipped) and the analyzer reports no issues. Run them with `flutter test` and `flutter analyze` in `app`.

Covered by unit and widget tests: merge (KeePass rules and synchronize scenarios), triggers, the trigger wizard, the text forms of a synchronization target, the failure messages, the password generator (generation, profiles, screen), the match of a saved login with the entries, and the auto-type sequences (sequence of entry and groups, auto-type switch, supported and unsupported items).

Tested by hand with the release build on an Android 13 emulator:

- Database: open, unlock with password and key file, edit and save.
- Synchronization over SFTP, also with the server off and with an unknown server name.
- Triggers after open and after save, also a trigger made with the wizard.
- Autofill with a locked and with an unlocked database.
- Save a new login, with a test app that has a login form: the question of Android, the line on the start screen with a locked database, the filled entry form after the unlock, the save and the return to the test app. The same login again gives no question. A changed password gives the choice and updates the entry with one history item.
- Password generator: character set and pattern, the dialog for additional entropy, the preview, save as profile, the password of a new entry, "Use this password" in the entry form.
- Windows share: the login to the SMB server of a Windows PC was refused with a wrong account, as expected. The messages for an unknown server name and for a server that does not answer were shown.
- Auto-type (debug build; the release build with one keyboard login): the app keyboard and the accessibility service in a test app with a login form and in a form of the Android settings (user name, next field, password, Enter). Several matching entries, the key "Fields", the key "Change", a sequence that is not supported, a locked database (unlock, select, then typed), and the entry menu "Type into another app".
- App keyboard as a full keyboard (debug build, tablet screen and phone screen size; the release build opens it): letters, Shift once and all capitals, both symbol pages, Delete once and held, the master password and the entry search in the app window typed with it, then "Login" in the test app.
- The APK of the GitHub release 1.1.0: it installs over the earlier build, shows version 1.1.0, starts, and the app keyboard opens.

Not tested yet:

- Auto-type in a browser (Chrome, Firefox, Edge, Bromite) and on a web page. The reading of the web address from the address bar of a browser is not built in yet.
- App keyboard: a number field (the keyboard opens on the digit page), the Fields list, landscape on a phone, use with a screen reader.
- Auto-type on a real phone, also the steps of Android to switch on the keyboard and the accessibility service of an app that was not installed from a store.
- A real phone, in full. Synchronization on a phone is not tested again after the INTERNET permission was added.
- Windows share: a read and a write of a file on a share.
- SFTP with a real OpenSSH server. The test server had no atomic rename, so the fallback direct write was used.
- Fingerprint unlock (the emulator could not enroll a fingerprint).
- Save a new login: web pages in a browser, and forms with several password fields.
- Password generator: the delete of a profile has a widget test only.

## Versions

- 1.1.0: auto-type with the app keyboard (a full English keyboard with an auto-type strip) and with the accessibility service (Android 13 and later); the entry menu "Type into another app"; a new entry gets auto-type on. Fix: when the lock time of the app ran out, it also erased the search index that a selection for autofill or auto-type had just made.
- 1.0.0: the first numbered version. New against the first build: synchronization with a Windows share next to the SFTP server, the trigger wizard, save of a new login from autofill, the password generator of KeePass, the license page.

## License

GNU General Public License, version 3.

Parts with their own license:

- Argon2 reference implementation in `app/android/app/src/main/cpp/argon2`: CC0 or Apache 2.0.
- libsmb2 (SMB client library, by Ronnie Sahlberg and contributors, https://github.com/sahlberg/libsmb2): GNU Lesser General Public License, version 2.1 or later. The app contains it as the compiled library of the package `dart_smb2` (BSD 3-Clause). The source of that build is https://github.com/ales-drnz/libsmb2-scripts at the commit that `app/assets/licenses/libsmb2-NOTICE.txt` names.
- OpenSSL libcrypto, inside the libsmb2 library: Apache License 2.0.

The app shows these license texts in Settings, Licenses.
