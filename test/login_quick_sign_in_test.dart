import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xaneo/models/auth/recent_account.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/providers/auth_provider.dart';
import 'package:xaneo/screens/auth/login_screen.dart';
import 'package:xaneo/screens/auth/register_screen.dart';
import 'package:xaneo/widgets/common/base_custom_modal.dart';
import 'package:xaneo/widgets/common/chat_context_menu.dart';
import 'package:xaneo/widgets/common/mobile_modal_style.dart';
import 'package:xaneo/widgets/common/mobile_accounts_modal.dart';

RecentAccount _account(int id, String username, {bool available = true}) =>
    RecentAccount(
      accountKey: 'saved-$id',
      id: id,
      username: username,
      email: '$username@example.test',
      lastLogin: DateTime(2026, 11, 24),
      firstLogin: DateTime(2026, 11, 24),
      isAvailable: available,
    );

class _Auth extends ChangeNotifier implements AuthProvider {
  _Auth(this.responses);

  final List<RecentAccountsResponse> responses;
  var loads = 0;
  bool requireTfa = false;
  bool pendingTfa = false;
  bool signedIn = false;
  String? selectedAccount;
  String? submittedCode;

  @override
  bool get isLoading => false;

  @override
  bool get hasPendingQuickLoginTfa => pendingTfa;

  @override
  Future<RecentAccountsResponse> getRecentAccounts() async =>
      responses[loads++];

  @override
  Future<bool> quickLogin({required String accountKey, String? tfaCode}) async {
    selectedAccount = accountKey;
    pendingTfa = requireTfa;
    return signedIn = !requireTfa;
  }

  @override
  Future<bool> verifyQuickLoginTfa(String code) async {
    submittedCode = code;
    pendingTfa = false;
    return signedIn = true;
  }

  @override
  void cancelQuickLoginTfa() => pendingTfa = false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _showLogin(WidgetTester tester, _Auth auth,
    {Size size = const Size(360, 640)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(auth.dispose);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider(create: (_) => AppearanceProvider()),
    ],
    child: const MaterialApp(home: LoginScreen()),
  ));
  await tester.pumpAndSettle();
}

Finder get _quickSignIn => find.widgetWithText(TextButton, 'Quick sign-in');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('tablet auth keeps the form readable across viewport changes',
      (tester) async {
    await _showLogin(tester, _Auth([]), size: const Size(1080, 680));
    final field = find.byType(TextField);
    expect(tester.getRect(field).left, greaterThan(540));
    expect(tester.getSize(field).width, lessThan(488));
    expect(find.text('Xaneo'), findsOneWidget);
    await tester.enterText(field, 'tablet_user');

    tester.view.physicalSize = const Size(800, 1000);
    await tester.pumpAndSettle();
    expect(tester.getCenter(field).dx, 400);
    expect(find.text('tablet_user'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Fallback'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(tester.getCenter(field).dx, 400);
    tester.view.viewInsets = const FakeViewPadding(bottom: 550);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('login starts with a nickname field and a saved accounts sheet',
      (tester) async {
    final auth = _Auth([
      RecentAccountsResponse(success: true, recentAccounts: [
        _account(1, 'saved_user'),
        _account(2, 'expired_user', available: false),
      ]),
    ]);
    await _showLogin(tester, auth);

    expect(find.byType(TextField), findsOneWidget);
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(input.focusNode?.hasFocus, isFalse);
    expect(_quickSignIn.hitTestable(), findsOneWidget);
    expect(tester.getCenter(_quickSignIn).dx,
        tester.getCenter(find.byType(TextField)).dx);
    expect(auth.loads, 0);

    await tester.tap(_quickSignIn);
    await tester.pumpAndSettle();
    final sheet = find.byType(MobileAccountsModal);
    expect(tester.widget(sheet), isA<BaseCustomModal>());
    expect(
        find.descendant(
            of: sheet, matching: find.byType(MobileModalCloseButton)),
        findsOneWidget);
    expect(find.descendant(of: sheet, matching: find.byType(MobileModalFooter)),
        findsNothing);
    expect(find.text('@saved_user'), findsOneWidget);
    expect(find.text('@expired_user'), findsNothing);
    await tester.tap(find.text('@saved_user'));
    await tester.pumpAndSettle();

    expect(auth.selectedAccount, 'saved-1');
    expect(auth.signedIn, isTrue);
    expect(sheet, findsNothing);
  });

  testWidgets('saved account sheet retries an offline account check',
      (tester) async {
    final auth = _Auth([
      const RecentAccountsResponse(success: false),
      const RecentAccountsResponse(success: true),
    ]);
    await _showLogin(tester, auth);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_quickSignIn);
    await tester.pumpAndSettle();
    expect(_quickSignIn.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(_quickSignIn);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    expect(find.text('Could not verify saved sign-ins'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(auth.loads, 2);
    expect(find.text('No saved accounts on this device yet'), findsOneWidget);
  });

  testWidgets('saved account sign-in accepts 2FA and clears a cancelled prompt',
      (tester) async {
    final auth = _Auth([
      RecentAccountsResponse(
          success: true, recentAccounts: [_account(1, 'saved_user')]),
    ])
      ..requireTfa = true;
    await _showLogin(tester, auth);
    await tester.tap(_quickSignIn);
    await tester.pumpAndSettle();
    final entry = find.text('@saved_user');

    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final tfa = find.byType(AccountTfaConfirmationModal);
    expect(tfa, findsOneWidget);
    await tester.tap(find.descendant(of: tfa, matching: find.text('Cancel')));
    await tester.pumpAndSettle();
    expect(auth.pendingTfa, isFalse);
    expect(entry, findsOneWidget);

    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.enterText(
      find.descendant(of: tfa, matching: find.byType(TextField)),
      '372641',
    );
    await tester.tap(find.descendant(of: tfa, matching: find.text('Confirm')));
    await tester.pumpAndSettle();
    expect(auth.submittedCode, '372641');
    expect(auth.signedIn, isTrue);
    expect(find.byType(MobileAccountsModal), findsNothing);
  });
  testWidgets('destructive confirmation uses the shared modal footer actions',
      (tester) async {
    bool? accepted;
    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => AppearanceProvider(),
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                accepted = await ChatActionConfirmationModal.confirm(
                  context: context,
                  title: 'Remove account from this device?',
                  message: 'You will need to sign in again.',
                  confirmLabel: 'Remove',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Remove');
    final cancel = find.widgetWithText(TextButton, 'Cancel');
    expect(find.byType(MobileModalHeader), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(confirm)
            .style
            ?.backgroundColor
            ?.resolve({}),
        MobileModalStyle.destructiveColor);
    expect(tester.getSize(confirm).height, greaterThanOrEqualTo(48));
    expect(cancel, findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(accepted, isFalse);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(accepted, isTrue);
  });
}
