import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:xaneo/models/auth/user_model.dart';
import 'package:xaneo/providers/auth_provider.dart';
import 'package:xaneo/services/api/api_client.dart';
import 'package:xaneo/services/auth/auth_service.dart';
import 'package:xaneo/services/auth/token_storage.dart';
import 'package:xaneo/services/crypto/crypto_service.dart';
import 'package:xaneo/widgets/common/notification_login_dialog.dart';
import 'package:xaneo/widgets/common/six_digit_code_input.dart';

void main() {
  for (final requiresTfa in [true, false]) {
    testWidgets(
      requiresTfa
          ? 'password login verifies the email code before saving the session'
          : 'password login still accepts a single-factor account',
      (tester) async {
        final api = _LoginApi(requiresTfa: requiresTfa);
        final tokens = _Tokens();
        final auth = _Auth(AuthService(apiClient: api, tokenStorage: tokens));
        addTearDown(auth.dispose);
        final crypto = _Crypto();
        var completed = false;
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<ApiClient>.value(value: api),
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              Provider<CryptoService>.value(value: crypto),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => completed
                      ? const SizedBox.shrink()
                      : NotificationLoginPanel(
                          identifier: 'demo',
                          onCancelled: () {},
                          onSuccess: () => setState(() => completed = true),
                        ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Log in with password'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'demo-password');
        final submit = find.widgetWithText(FilledButton, 'Log in');
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(api.passwordRequests.single['tfa_code'], isNull);

        if (requiresTfa) {
          expect(find.text('Two-factor authentication'), findsOneWidget);
          expect(tester.widget<TextField>(find.byType(TextField)).obscureText,
              isFalse);
          expect(tokens.saved, 0);
          expect(completed, isFalse);
          expect(tester.widget<FilledButton>(submit).onPressed, isNull);

          final input = find.descendant(
            of: find.byType(SixDigitCodeInput),
            matching: find.byType(TextField),
          );
          await tester.enterText(input, '111111');
          await tester.pump();
          await tester.tap(submit);
          await tester.pumpAndSettle();
          expect(api.passwordRequests.last['tfa_challenge_id'], 'challenge-1');
          expect(find.text('Invalid or expired code.'), findsOneWidget);
          expect(tokens.saved, 0);

          await tester.tap(find.text('Resend code'));
          await tester.pumpAndSettle();
          expect(api.passwordRequests.last['tfa_code'], isNull);
          expect(tester.widget<TextField>(input).controller!.text, isEmpty);
          await tester.enterText(input, '654321');
          await tester.pump();
          await tester.tap(submit);
          await tester.pumpAndSettle();
          expect(api.passwordRequests.last['tfa_challenge_id'], 'challenge-2');
          expect(api.passwordRequests.last['tfa_code'], '654321');
          expect(api.passwordRequests.last['password'], 'demo-password');
        }

        expect(crypto.passwordUsedForKeyRestore, 'demo-password');
        expect(tokens.saved, 1);
        expect(completed, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

class _LoginApi extends Fake implements ApiClient {
  _LoginApi({required this.requiresTfa});

  final bool requiresTfa;
  final passwordRequests = <Map<String, dynamic>>[];
  int _challenge = 0;

  @override
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    ProgressCallback? onSendProgress,
  }) async {
    final request = RequestOptions(path: path, data: data);
    Response respond(Map<String, dynamic> json, {int statusCode = 200}) =>
        Response(requestOptions: request, statusCode: statusCode, data: json);

    switch (path) {
      case '/auth/notification-login/request/':
        return respond({
          'challenge_id': '0123456789abcdef0123456789abcdef',
          'poll_secret': 'a-test-poll-secret-at-least-32-characters',
        });
      case '/auth/device-login/status/':
        return respond(
            {'status': 'pending_code', 'allow_password_fallback': true});
      case '/auth/notification-login/password/':
        final fields = Map<String, dynamic>.from(data as Map);
        passwordRequests.add(fields);
        if (requiresTfa && fields['tfa_code'] == null) {
          return respond({
            'success': false,
            'requires_2fa': true,
            'tfa_challenge_id': 'challenge-${++_challenge}',
          });
        }
        if (requiresTfa &&
            (fields['tfa_code'] != '654321' ||
                fields['tfa_challenge_id'] != 'challenge-$_challenge')) {
          throw DioException(
            requestOptions: request,
            response: respond({'code': 'INVALID_TFA_CODE'}, statusCode: 400),
            type: DioExceptionType.badResponse,
          );
        }
        return respond({
          'success': true,
          'access': 'access',
          'refresh': 'refresh',
          'device_grant': 'grant',
          'user': {'id': 42, 'username': 'demo'},
          'xsec2': {'test': 'payload'},
        });
      default:
        throw StateError('Unexpected request: $path');
    }
  }
}

class _Tokens extends Fake implements TokenStorage {
  int saved = 0;

  @override
  Future<void> saveAccountSession({
    required Map<String, dynamic> userData,
    required String accessToken,
    required String refreshToken,
    String? deviceGrant,
  }) async {
    saved++;
  }
}

class _Auth extends ChangeNotifier implements AuthProvider {
  _Auth(this.authService);

  @override
  final AuthService authService;

  @override
  UserModel? get user => null;

  @override
  Future<void> checkAuthStatus({CryptoService? cryptoService}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Crypto extends Fake implements CryptoService {
  String? passwordUsedForKeyRestore;

  @override
  Future<void> activateAccountScope(String userId) async {}

  @override
  Future<bool> tryRestoreKeysFromServerPayload(
    Map<String, dynamic>? payload, {
    String? password,
    String? username,
  }) async {
    passwordUsedForKeyRestore = password;
    return true;
  }
}
