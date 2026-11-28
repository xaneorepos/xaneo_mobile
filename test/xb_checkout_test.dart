import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/services/api/api_client.dart';
import 'package:xaneo/widgets/common/mobile_xb_subscription_modal.dart';

void main() {
  testWidgets('XB opens and reopens checkout in app and checks on resume',
      (tester) async {
    SharedPreferences.setMockInitialValues({'mobile_animations': false});
    final originalLauncher = UrlLauncherPlatform.instance;
    final launcher = _PaymentLauncher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() => UrlLauncherPlatform.instance = originalLauncher);
    await tester.binding.setSurfaceSize(const Size(440, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final api = _CheckoutApi();

    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: api),
        ChangeNotifierProvider(create: (_) => AppearanceProvider()),
      ],
      child:
          const MaterialApp(home: Scaffold(body: MobileXbSubscriptionModal())),
    ));
    await tester.pumpAndSettle();
    final buy = find.text('Get XB for 159 ₽');
    await tester.ensureVisible(buy);
    await tester.tap(buy);
    await tester.pumpAndSettle();
    expect(launcher.modes, [PreferredLaunchMode.inAppBrowserView]);
    final retry = find.text('Proceed to payment');
    await tester.ensureVisible(retry);
    launcher.supported = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(launcher.modes, [PreferredLaunchMode.inAppBrowserView]);

    launcher.supported = true;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(
        launcher.modes, List.filled(2, PreferredLaunchMode.inAppBrowserView));
    expect(api.checkouts, 1);
    final checks = api.orderChecks;
    api.paid = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(api.orderChecks, checks + 1);
    expect(retry, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final scenario in ['verified', 'unverified', 'rejected']) {
    testWidgets('XB receipt email uses the account profile ($scenario)',
        (tester) async {
      SharedPreferences.setMockInitialValues({'mobile_animations': false});
      await tester.binding.setSurfaceSize(const Size(440, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _CheckoutApi(
        receiptRequired: true,
        emailVerified: scenario != 'unverified',
        rejectProfileEmail: scenario == 'rejected',
        payUrl: null,
      );
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider(create: (_) => AppearanceProvider()),
        ],
        child: const MaterialApp(
            home: Scaffold(body: MobileXbSubscriptionModal())),
      ));
      await tester.pumpAndSettle();
      expect(api.profileChecks, 1);
      final field = find.byType(TextField);
      final buy = find.text('Get XB for 159 ₽');
      Future<void> purchase() async {
        await tester.ensureVisible(buy);
        await tester.tap(buy);
        await tester.pumpAndSettle();
      }

      if (scenario != 'unverified') {
        expect(field, findsNothing);
        await purchase();
        expect(api.receiptEmails, ['account@example.test']);
      }
      if (scenario != 'verified') {
        expect(field, findsOneWidget);
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        await tester.ensureVisible(field);
        await tester.enterText(field, 'manual@example.test');
        await purchase();
        expect(api.receiptEmails, [
          if (scenario == 'rejected') 'account@example.test',
          'manual@example.test',
        ]);
      }
      expect(api.profileChecks, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _PaymentLauncher extends UrlLauncherPlatform {
  final modes = <PreferredLaunchMode>[];
  bool supported = true;

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      supported && mode == PreferredLaunchMode.inAppBrowserView;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(url, 'https://yoomoney.ru/checkout');
    modes.add(options.mode);
    return true;
  }
}

class _CheckoutApi extends Fake implements ApiClient {
  _CheckoutApi({
    this.receiptRequired = false,
    this.emailVerified = false,
    this.rejectProfileEmail = false,
    this.payUrl = 'https://yoomoney.ru/checkout',
  });

  static const _orderId = 'xb_0123456789abcdef0123456789abcdef';
  final bool receiptRequired;
  final bool emailVerified;
  final bool rejectProfileEmail;
  final String? payUrl;
  final receiptEmails = <String?>[];
  int profileChecks = 0;
  int checkouts = 0;
  int orderChecks = 0;
  bool paid = false;

  @override
  Future<Response> get(String path,
      {Map<String, dynamic>? queryParameters, Options? options}) async {
    if (path == '/user/profile/') {
      profileChecks++;
      return Response(
        requestOptions: RequestOptions(path: path),
        data: {
          'email': 'account@example.test',
          'email_verified': emailVerified,
        },
      );
    }
    if (queryParameters?['order_id'] == _orderId) orderChecks++;
    return Response(
      requestOptions: RequestOptions(path: path),
      data: <String, dynamic>{
        'checkout_available': true,
        'receipt_email_required': receiptRequired,
        if (paid) ...{
          'is_active': true,
          'active_until':
              DateTime.now().add(const Duration(days: 30)).toIso8601String(),
          'payment_status': 'paid',
        },
      },
    );
  }

  @override
  Future<Response> post(String path,
      {dynamic data,
      Map<String, dynamic>? queryParameters,
      Options? options,
      ProgressCallback? onSendProgress}) async {
    checkouts++;
    final email = (data as Map)['receipt_email'] as String?;
    receiptEmails.add(email);
    if (rejectProfileEmail && email == 'account@example.test') {
      final request = RequestOptions(path: path);
      throw DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 400,
          data: {'error': 'invalid_receipt_email'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      data: <String, dynamic>{
        'order_id': _orderId,
        'pay_url': payUrl,
      },
    );
  }
}
