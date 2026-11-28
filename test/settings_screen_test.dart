import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import 'package:xaneo/models/auth/user_model.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/providers/auth_provider.dart';
import 'package:xaneo/providers/locale_provider.dart';
import 'package:xaneo/screens/main/settings_screen.dart';
import 'package:xaneo/widgets/common/mobile_settings_modals.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('compact profile refreshes and opens personal data', (
    tester,
  ) async {
    final auth = _Auth();
    await _showSettings(tester, auth);
    final title = find.text('Настройки');
    expect(title, findsOneWidget);
    expect(tester.widget<Text>(title).style?.fontSize, 22);
    expect(tester.widget<Text>(title).style?.fontWeight, FontWeight.bold);
    expect(find.text('Аккаунты'), findsOneWidget);
    expect(find.text('Саша Морозова'), findsOneWidget);
    expect(find.text('sasha@example.test'), findsNothing);

    auth.setName('Саша Волкова');
    await tester.pump();
    expect(find.text('Саша Волкова'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(MobilePersonalModal), findsOneWidget);
    expect(
      find.widgetWithText(SelectableText, 'sasha@example.test'),
      findsOneWidget,
    );
    expect(find.text('На связи после шести'), findsOneWidget);
  });

  testWidgets('settings sections and their values fit on a narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _showSettings(tester, _Auth(), textScale: 1.35);

    await tester.scrollUntilVisible(find.text('Русский'), 150);
    expect(find.text('Язык интерфейса'), findsOneWidget);
    expect(find.text('Русский'), findsOneWidget);
    double chevronRight(String title) {
      final row = find
          .ancestor(of: find.text(title), matching: find.byType(InkWell))
          .first;
      return tester
          .getRect(find.descendant(
            of: row,
            matching: find.byIcon(Icons.chevron_right_rounded),
          ))
          .right;
    }

    final sectionRight = chevronRight('Уведомления');
    expect(chevronRight('Язык интерфейса'), closeTo(sectionRight, 0.01));
    await tester.scrollUntilVisible(find.text('Xaneo Mobile'), 100);
    expect(find.text('Xaneo Mobile'), findsOneWidget);
    expect(chevronRight('Xaneo Mobile'), closeTo(sectionRight, 0.01));
    await tester.scrollUntilVisible(find.text('Выйти из аккаунта'), 100);
    expect(find.text('СЕАНС'), findsOneWidget);
    expect(
      find.widgetWithText(InkWell, 'Выйти из аккаунта'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

Future<void> _showSettings(
  WidgetTester tester,
  _Auth auth, {
  double textScale = 1,
}) async {
  final locale = _Locale();
  addTearDown(auth.dispose);
  addTearDown(locale.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<LocaleProvider>.value(value: locale),
        ChangeNotifierProvider(create: (_) => AppearanceProvider()),
      ],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: SettingsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  UserModel user = _profile('Саша Морозова');

  void setName(String name) {
    user = _profile(name);
    notifyListeners();
  }

  static UserModel _profile(String name) => UserModel(
        id: 1,
        firstName: name,
        username: 'sasha_m',
        email: 'sasha@example.test',
        bio: 'На связи после шести',
        createdAt: DateTime.utc(2026),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Locale extends ChangeNotifier implements LocaleProvider {
  @override
  String get currentLanguageName => 'Русский';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
