import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xaneo/models/xnx_theme.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/widgets/common/custom_toast.dart';

const _source = '''
{
  colors = {
    toast-warning-bg = "#1234";
    toast-warning-icon = "rgba(10, 20, 30, .5)";
    toast-warning-text = "#abcdef";
    toast-warning-border = "#fedcba";
  };
  schemes = {
    light = { colors = { toast-warning-text = "#334455"; }; };
  };
}
''';

void main() {
  test('toast palette matches CSS alpha, schemes and per-type Raven fallback',
      () {
    final theme = XnxTheme.parse(_source);
    final dark = ToastPalette(
      ToastType.warning,
      theme: theme,
      dark: true,
      useRaven: true,
    );
    final light = ToastPalette(ToastType.warning, theme: theme, dark: false);

    expect(dark.raven, isFalse);
    expect(dark[ToastColor.bg], const Color(0x44112233));
    expect(dark[ToastColor.icon], const Color(0x800A141E));
    expect(dark[ToastColor.text], const Color(0xFFABCDEF));
    expect(light[ToastColor.text], const Color(0xFF334455));
    expect(light[ToastColor.border], dark[ToastColor.border]);
    expect(
      ToastPalette(ToastType.info, theme: theme, dark: true, useRaven: true)
          .raven,
      isTrue,
    );
    expect(
      ToastPalette(ToastType.success,
          theme: theme, dark: false)[ToastColor.border],
      const Color(0xFF4CAF50),
    );

    final key = ToastType.warning.colorKey(ToastColor.bg);
    final edited =
        theme.withColor(key, const Color(0x80123456), false, cssHexAlpha: true);
    final imported = XnxTheme.parse(edited.toSource());
    expect(imported.section('colors', false)[key], '#12345680');
    expect(
        imported.color(key, false, cssHexAlpha: true), const Color(0x80123456));
    expect(imported.color(key, true, cssHexAlpha: true), dark[ToastColor.bg]);
  });

  testWidgets('root overlay applies the active scheme and handles an action',
      (tester) async {
    SharedPreferences.setMockInitialValues({'imported_xnx_theme': _source});
    final appearance = AppearanceProvider();
    addTearDown(appearance.dispose);
    late BuildContext toastContext;
    var actionCount = 0;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: appearance,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            toastContext = context;
            return const SizedBox.shrink();
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(appearance.interfaceXnxTheme, isNull);
    CustomToast.show(toastContext, 'Archive',
        type: ToastType.warning,
        actionLabel: 'Undo',
        onAction: () => actionCount++);
    await tester.pumpAndSettle();
    expect(find.byType(ToastSurface), findsOneWidget);
    expect(tester.getSize(find.byType(ToastSurface)).height,
        lessThanOrEqualTo(38));
    expect(tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded)).color,
        const Color(0x800A141E));
    TextStyle? messageStyle() =>
        DefaultTextStyle.of(tester.element(find.text('Archive'))).style;
    expect(messageStyle()?.color, const Color(0xFFABCDEF));

    await appearance.setDarkMode(false);
    await tester.pumpAndSettle();
    expect(messageStyle()?.color, const Color(0xFF334455));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(actionCount, 1);
    expect(find.byType(ToastSurface), findsNothing);
  });

  testWidgets('closing a replaced progress toast keeps the new toast visible',
      (tester) async {
    late BuildContext toastContext;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
      toastContext = context;
      return const SizedBox.shrink();
    })));

    final progress =
        CustomToast.showContent(toastContext, const Text('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('Progress'), findsOneWidget);

    CustomToast.show(toastContext, 'Done', type: ToastType.success);
    await tester.pumpAndSettle();
    await progress.closed;
    progress.close();
    expect(find.text('Progress'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(tester.getSize(find.byType(ToastSurface)).height,
        lessThanOrEqualTo(30));

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
  });
}
