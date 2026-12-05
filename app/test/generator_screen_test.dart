// Widget tests of the password generator screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:keepassmobile/core/app_state.dart';
import 'package:keepassmobile/core/pw_profiles.dart';
import 'package:keepassmobile/ui/generator_screen.dart';
import 'package:keepassmobile/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

String? result;

class _Host extends StatelessWidget {
  const _Host({this.previous});

  final String? previous;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            child: const Text('open'),
            onPressed: () async {
              result = await Navigator.of(context)
                  .push<String>(MaterialPageRoute(builder: (_) => GeneratorScreen(previous: previous)));
            },
          ),
        ),
      );
}

Future<void> open(WidgetTester tester, {String? previous}) async {
  result = null;
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  await tester.pumpWidget(
      AppScope(
      state: AppState(pwProfiles: PwProfiles(persist: false)),
      child: MaterialApp(theme: buildTheme(), home: _Host(previous: previous))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The password in the header of the screen.
String shown(WidgetTester tester) => tester.widget<SelectableText>(find.byType(SelectableText).first).data ?? '';

void main() {
  testWidgets('starts with the profile for new entries; a change gives "(Custom)"', (tester) async {
    await open(tester);
    expect(find.text('(Automatically generated passwords for new entries)'), findsOneWidget);
    expect(RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(shown(tester)), isTrue);

    await tester.tap(find.text('Digits (0, 1, 2, ...)'));
    await tester.pumpAndSettle();
    expect(find.text('(Custom)'), findsOneWidget);
    expect(RegExp(r'^[A-Za-z]{20}$').hasMatch(shown(tester)), isTrue);

    await tester.tap(find.text('Minus (-)'));
    await tester.tap(find.text('Upper-case (A, B, C, ...)'));
    await tester.tap(find.text('Lower-case (a, b, c, ...)'));
    await tester.pumpAndSettle();
    expect(shown(tester), '-' * 20);

    await tester.tap(find.byTooltip('Use this password'));
    await tester.pumpAndSettle();
    expect(result, '-' * 20);
  });

  testWidgets('pattern, error text, advanced mark and preview', (tester) async {
    await open(tester);
    await tester.tap(find.text('Generate using pattern'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Pattern'), r'dd\-dd');
    await tester.pumpAndSettle();
    expect(RegExp(r'^\d\d-\d\d$').hasMatch(shown(tester)), isTrue);

    await tester.enterText(find.widgetWithText(TextField, 'Pattern'), 'q');
    await tester.pumpAndSettle();
    expect(find.text('The pattern is invalid.'), findsOneWidget);
    // An error gives nothing to use.
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.check)).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextField, 'Pattern'), 'd{4}');
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Each character must occur at most once *'));
    await tester.pumpAndSettle();
    expect(find.text('Advanced (!)'), findsOneWidget);
    expect(shown(tester).split('').toSet().length, 4);

    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    final samples = tester.widget<SelectableText>(find.byType(SelectableText).last).data!.split('\n');
    expect(samples.length, 30);
    expect(samples.every((s) => RegExp(r'^\d{4}$').hasMatch(s)), isTrue);
  });

  testWidgets('save as profile, select it again, delete it', (tester) async {
    await open(tester);
    await tester.tap(find.text('Generate using pattern'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Pattern'), 'dddddd');
    await tester.pumpAndSettle();
    // A user profile can be deleted, the others cannot.
    IconButton delete() => tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.delete_outline));
    expect(delete().onPressed, isNull);

    await tester.tap(find.byTooltip('Save as profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'MAC Address');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('The entered name is invalid and cannot be used.'), findsOneWidget);

    await tester.tap(find.byTooltip('Save as profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Pin');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Pin'), findsOneWidget);
    expect(delete().onPressed, isNotNull);

    // A change gives "(Custom)"; the profile brings its settings back.
    await tester.enterText(find.widgetWithText(TextField, 'Pattern'), 'll');
    await tester.pumpAndSettle();
    expect(find.text('(Custom)'), findsOneWidget);
    await tester.tap(find.text('(Custom)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin').last);
    await tester.pumpAndSettle();
    expect(RegExp(r'^\d{6}$').hasMatch(shown(tester)), isTrue);

    await tester.tap(find.byTooltip('Delete profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('(Custom)'), findsOneWidget);
    await tester.tap(find.text('(Custom)'));
    await tester.pumpAndSettle();
    expect(find.text('Pin'), findsNothing);
  });

  testWidgets('with a password the profile is derived from it', (tester) async {
    await open(tester, previous: 'ab-12');
    expect(find.text('(Derive from previous password)'), findsOneWidget);
    expect(RegExp(r'^[a-z0-9\-]{5}$').hasMatch(shown(tester)), isTrue);
  });
}
