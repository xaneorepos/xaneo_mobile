import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xaneo/models/xnx_theme.dart';
import 'package:xaneo/widgets/common/inline_dropdown.dart';
import 'package:xaneo/widgets/common/xnx_theme_editor.dart';

void main() {
  testWidgets('editor shows controls and applies a preset', (tester) async {
    String? applied;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: XnxThemeEditor(
            theme: null,
            isDark: true,
            onApply: (source) async {
              applied = source;
            },
            onModeChanged: (_) {},
            onClear: () async {},
            pickColor: (_, initial, __) async => initial,
          ),
        ),
      ),
    ));

    expect(find.text('Готовые палитры'), findsOneWidget);
    expect(find.text('Экспортировать XNX'), findsOneWidget);
    await tester.tap(find.text('Paper'));
    await tester.pump();
    expect(XnxTheme.parse(applied!).name, 'Paper');
  });

  testWidgets('the inline font field saves the selected family',
      (tester) async {
    XnxTheme? applied;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(
            builder: (context, setState) => XnxThemeEditor(
              theme: applied,
              isDark: true,
              onApply: (source) async =>
                  setState(() => applied = XnxTheme.parse(source)),
              onModeChanged: (_) {},
              onClear: () async {},
              pickColor: (_, initial, __) async => initial,
            ),
          ),
        ),
      ),
    ));

    final dropdown = find.byType(InlineDropdown<String>);
    final trigger =
        find.descendant(of: dropdown, matching: find.byType(OutlinedButton));
    await tester.ensureVisible(trigger);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final option = find.descendant(
      of: dropdown,
      matching: find.widgetWithText(TextButton, 'Geist'),
    );
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(applied?.fontFamily, 'Geist');
    expect(find.descendant(of: trigger, matching: find.text('Geist')),
        findsOneWidget);
    expect(option, findsNothing);
  });

  testWidgets('imported theme shows effective message colors', (tester) async {
    final imported = XnxTheme.parse('''
{
  colors = {
    surface = "#2d1c20"; text = "#eaded3";
    btn-primary-bg = "#a6403d"; btn-primary-text = "#fff1e6";
  };
}
''');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: SingleChildScrollView(
        child: XnxThemeEditor(
          theme: imported,
          isDark: true,
          onApply: (_) async {},
          onModeChanged: (_) {},
          onClear: () async {},
          pickColor: (_, initial, __) async => initial,
        ),
      )),
    ));

    String shownHex(String label) {
      final row =
          find.ancestor(of: find.text(label), matching: find.byType(ListTile));
      final field =
          find.descendant(of: row, matching: find.byType(TextFormField));
      return tester.widget<TextFormField>(field).initialValue!;
    }

    expect(shownHex('Входящее сообщение'), '#2D1C20');
    expect(shownHex('Текст входящего'), '#EADED3');
    expect(shownHex('Исходящее сообщение'), '#A6403D');
    expect(shownHex('Текст исходящего'), '#FFF1E6');
  });

  testWidgets('toast color editor saves only the selected scheme and type',
      (tester) async {
    XnxTheme? saved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: StatefulBuilder(builder: (context, setState) {
            return XnxThemeEditor(
              theme: saved,
              isDark: false,
              onApply: (_) async => fail('General theme was applied'),
              onApplyToastColors: (source) async {
                setState(() => saved = XnxTheme.parse(source));
              },
              onModeChanged: (_) {},
              onClear: () async {},
              pickColor: (_, initial, __) async => initial,
            );
          }),
        ),
      ),
    ));

    final section = find.text('Тост-уведомления');
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();
    final warning = find.widgetWithText(ChoiceChip, 'Предупреждение');
    await tester.ensureVisible(warning);
    await tester.tap(warning);
    await tester.pumpAndSettle();

    final background = find.widgetWithText(ListTile, 'Фон тоста');
    final field = find.descendant(
      of: background,
      matching: find.byType(TextFormField),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, '#12345680');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(saved!.isToastOnly, isTrue);
    expect(saved!.defaultMode, 'light');
    expect(saved!.section('colors', false), {'toast-warning-bg': '#12345680'});
    expect(saved!.section('colors', true), isEmpty);
    expect(tester.widget<ChoiceChip>(warning).selected, isTrue);
  });
}
