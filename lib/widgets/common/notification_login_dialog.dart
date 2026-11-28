import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../services/api/api_client.dart';
import '../../services/crypto/crypto_service.dart';
import '../../styles/app_styles.dart';
import 'auth_rejected_modal.dart';
import 'custom_toast.dart';
import 'six_digit_code_input.dart';

class NotificationLoginPanel extends StatefulWidget {
  const NotificationLoginPanel({
    super.key,
    required this.identifier,
    required this.onCancelled,
    required this.onSuccess,
  });

  final String identifier;
  final VoidCallback onCancelled;
  final VoidCallback onSuccess;

  @override
  State<NotificationLoginPanel> createState() => _NotificationLoginPanelState();
}

class _NotificationLoginPanelState extends State<NotificationLoginPanel> {
  late final TextEditingController _identifier;
  final TextEditingController _code = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _tfaCode = TextEditingController();
  crypto.SimpleKeyPair? _keyPair;
  String? _publicKey;
  String? _challenge;
  String? _pollSecret;
  String? _tfaChallengeId;
  Timer? _timer;
  int _step = 0; // request, bot code, approval, password
  bool _busy = false;
  String? _error;
  bool _passwordFallbackAvailable = false;
  int _passwordFallbackRemaining = 120;
  bool _obscurePassword = true;
  String? _passwordHint;
  bool _passwordHintLoading = false;

  ApiClient get _api => context.read<ApiClient>();

  String _text(String ru, String en) =>
      Localizations.localeOf(context).languageCode == 'ru' ? ru : en;

  @override
  void initState() {
    super.initState();
    _identifier = TextEditingController(text: widget.identifier);
    WidgetsBinding.instance.addPostFrameCallback((_) => _request());
  }

  Future<void> _request() async {
    if (_identifier.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _passwordHint = null;
      _passwordHintLoading = false;
    });
    try {
      final pair = await crypto.X25519().newKeyPair();
      final pub = await pair.extractPublicKey();
      final pubHex = Uint8List.fromList(pub.bytes)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final rawDeviceName =
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
      final deviceName = rawDeviceName.length > 120
          ? rawDeviceName.substring(0, 120)
          : rawDeviceName;
      final response =
          await _api.post('/auth/notification-login/request/', data: {
        'identifier': _identifier.text.trim(),
        'client_type': 'mobile',
        'recipient_public_key': pubHex,
        'device_name': deviceName,
      });
      final data = Map<String, dynamic>.from(response.data as Map);
      if (!mounted) return;
      final challenge = data['challenge_id']?.toString() ?? '';
      final pollSecret = data['poll_secret']?.toString() ?? '';
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(challenge) ||
          pollSecret.length < 32) {
        throw StateError('Некорректный ответ сервера');
      }
      _keyPair = pair;
      _publicKey = pubHex;
      _challenge = challenge;
      _pollSecret = pollSecret;
      setState(() {
        _busy = false;
        _step = 1;
      });
      _timer?.cancel();
      _timer =
          Timer.periodic(const Duration(milliseconds: 1500), (_) => _poll());
      await _poll();
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _error = l10n?.authNotificationErrorSendFailed ??
              'Failed to send code. Please try again later.';
        });
      }
    }
  }

  Future<void> _verify() async {
    if (_code.text.length != 6) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.post('/auth/notification-login/verify/', data: {
        'challenge_id': _challenge,
        'poll_secret': _pollSecret,
        'code': _code.text,
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        _step = 2;
      });
      final l10n = AppLocalizations.of(context);
      CustomToast.show(
        context,
        l10n?.authNotificationConfirmSubtitle ??
            'Continue on an authorized device.',
        type: ToastType.success,
      );
      _timer ??=
          Timer.periodic(const Duration(milliseconds: 1500), (_) => _poll());
      await _poll();
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _error = l10n?.authNotificationErrorInvalidCode ??
              'Invalid or expired code';
        });
      }
    }
  }

  Future<void> _poll() async {
    final challenge = _challenge;
    if (challenge == null || _pollSecret == null || _step == 0 || _step == 3) {
      return;
    }
    bool isCurrent() => mounted && _challenge == challenge && _step != 3;
    try {
      final response = await _api.post('/auth/device-login/status/', data: {
        'challenge_id': challenge,
        'poll_secret': _pollSecret,
      });
      if (!isCurrent()) return;
      final data = Map<String, dynamic>.from(response.data as Map);
      final status = data['status']?.toString();
      if (status == 'rejected' || status == 'declined' || status == 'denied') {
        _timer?.cancel();
        _timer = null;
        if (!mounted) return;
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _step = 1;
          _code.clear();
          _error = l10n?.authNotificationErrorRequestExpired ??
              'Request rejected or expired';
        });
        await AuthRejectedModal.show(context);
        return;
      }
      if (status != 'approved') {
        if (!mounted) return;
        final remaining = data['password_fallback_remaining'];
        setState(() {
          _passwordFallbackAvailable = data['allow_password_fallback'] == true;
          if (remaining is num) {
            _passwordFallbackRemaining = remaining.ceil().clamp(0, 120);
          }
        });
        return;
      }
      if (!mounted) return;
      _timer?.cancel();
      setState(() => _busy = true);
      await _completeLogin(data);
    } on DioException catch (e) {
      if (!isCurrent()) return;
      final respData = e.response?.data;
      final status = respData is Map ? respData['status']?.toString() : null;
      final isRejected =
          status == 'rejected' || status == 'declined' || status == 'denied';
      if (isRejected) {
        _timer?.cancel();
        _timer = null;
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _step = 1;
          _code.clear();
          _error = l10n?.authNotificationErrorRequestExpired ??
              'Request rejected or expired';
        });
        await AuthRejectedModal.show(context);
        return;
      }
      if (_step == 2) {
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _error = l10n?.authNotificationErrorRequestExpired ??
              'Request rejected or expired';
        });
      }
    } catch (_) {
      if (isCurrent() && _step == 2) {
        final l10n = AppLocalizations.of(context);
        setState(() {
          _busy = false;
          _error = l10n?.authNotificationErrorRequestExpired ??
              'Request rejected or expired';
        });
      }
    }
  }

  void _openPasswordFallback() {
    _timer?.cancel();
    setState(() {
      _step = 3;
      _error = null;
      _passwordHint = null;
      _passwordHintLoading = false;
      _password.clear();
      _tfaChallengeId = null;
      _tfaCode.clear();
    });
  }

  Future<void> _showPasswordHint() async {
    final challenge = _challenge;
    final secret = _pollSecret;
    if (challenge == null || secret == null || _passwordHintLoading) return;
    bool isCurrent() =>
        mounted &&
        _challenge == challenge &&
        _step == 3 &&
        _tfaChallengeId == null;
    setState(() => _passwordHintLoading = true);
    try {
      final response = await _api.post(
        '/auth/notification-login/password-hint/',
        data: {'challenge_id': challenge, 'poll_secret': secret},
      );
      if (!isCurrent()) return;
      final data = Map<String, dynamic>.from(response.data as Map);
      setState(() {
        _passwordHintLoading = false;
        _passwordHint = data['hint']?.toString() ?? '';
      });
    } catch (_) {
      if (isCurrent()) {
        setState(() {
          _passwordHintLoading = false;
          _error =
              _text('Не удалось получить подсказку', 'Could not load hint');
        });
      }
    }
  }

  Future<void> _loginWithPassword({bool resendCode = false}) async {
    final password = _password.text;
    final tfaChallenge = _tfaChallengeId;
    final code = _tfaCode.text;
    final verifyTfa = tfaChallenge != null && !resendCode;
    if (_busy ||
        _step != 3 ||
        password.isEmpty ||
        _challenge == null ||
        _pollSecret == null ||
        (verifyTfa && code.length != 6)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response =
          await _api.post('/auth/notification-login/password/', data: {
        'challenge_id': _challenge,
        'poll_secret': _pollSecret,
        'password': password,
        if (verifyTfa) ...{
          'tfa_code': code,
          'tfa_challenge_id': tfaChallenge,
        },
      });
      if (!mounted) return;
      final data = Map<String, dynamic>.from(response.data as Map);
      if (data['requires_2fa'] == true) {
        final challengeId = data['tfa_challenge_id'];
        if (challengeId is! String || challengeId.isEmpty) {
          throw const FormatException('Missing 2FA challenge');
        }
        setState(() {
          _tfaCode.clear();
          _tfaChallengeId = challengeId;
          _busy = false;
        });
        return;
      }
      if (data['success'] != true) {
        _showPasswordLoginError(data['code']);
        return;
      }
      await _completeLogin(data, password: password);
      if (mounted) {
        _password.clear();
        _tfaCode.clear();
      }
    } on DioException catch (error) {
      final data = error.response?.data;
      _showPasswordLoginError(data is Map ? data['code'] : null);
    } catch (_) {
      _showPasswordLoginError(null);
    }
  }

  void _showPasswordLoginError(Object? code) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = false;
      _error = switch (code) {
        'INVALID_TFA_CODE' =>
          l10n?.authNotificationErrorInvalidCode ?? 'Invalid or expired code.',
        'TFA_DELIVERY_FAILED' => l10n?.authNotificationErrorSendFailed ??
            'Failed to send code. Please try again later.',
        'INVALID_CHALLENGE' ||
        'SESSION_EXPIRED' ||
        'TOO_MANY_FAILED_ATTEMPTS' =>
          l10n?.authNotificationErrorRequestExpired ??
              'Request rejected or expired.',
        'RATE_LIMITED' => _text(
            'Слишком много попыток. Попробуйте позже.',
            'Too many attempts. Please try again later.',
          ),
        _ when _tfaChallengeId != null && code == null =>
          l10n?.connectionError ?? 'Connection error. Please try again.',
        _ => l10n?.authNotificationErrorPasswordFailed ??
            'Failed to log in. Check your password or start over.',
      };
    });
  }

  Future<void> _completeLogin(
    Map<String, dynamic> data, {
    String? password,
  }) async {
    if (!mounted) return;
    final cryptoService = context.read<CryptoService>();
    final auth = context.read<AuthProvider>();
    final access = data['access']?.toString();
    final refresh = data['refresh']?.toString();
    final deviceGrant = data['device_grant']?.toString();
    final user = data['user'];
    if (access == null ||
        refresh == null ||
        deviceGrant == null ||
        user is! Map) {
      throw StateError('Некорректный ответ сервера');
    }
    final userData = Map<String, dynamic>.from(user);
    final targetUserId = (userData['id'] as num?)?.toInt();
    if (targetUserId == null) throw StateError('Некорректный пользователь');
    final previousUserId = auth.user?.id;
    await cryptoService.activateAccountScope(targetUserId.toString());
    try {
      final transfer = data['transfer_payload'];
      if (transfer is Map && _keyPair != null && _publicKey != null) {
        final ok = await cryptoService.importDeviceTransferPayload(
          transferPayload: Map<String, dynamic>.from(transfer),
          ephemeralKeyPair: _keyPair!,
          token: _challenge!,
          recipientPublicKeyHex: _publicKey!,
        );
        if (!ok) throw StateError('Не удалось перенести ключи шифрования');
      } else if (data['xsec2'] is Map && password != null) {
        final ok = await cryptoService.tryRestoreKeysFromServerPayload(
          Map<String, dynamic>.from(data['xsec2'] as Map),
          password: password,
          username: _identifier.text.trim(),
        );
        if (!ok) {
          throw StateError('Не удалось восстановить ключи шифрования');
        }
      }
    } catch (_) {
      if (previousUserId != null) {
        await cryptoService.activateAccountScope(previousUserId.toString());
      } else {
        await cryptoService.deactivateAccountScope();
      }
      rethrow;
    }
    await auth.authService.tokenStorage.saveAccountSession(
      userData: userData,
      accessToken: access,
      refreshToken: refresh,
      deviceGrant: deviceGrant,
    );
    await auth.checkAuthStatus(cryptoService: cryptoService);
    if (mounted) widget.onSuccess();
  }

  Future<void> _close() async {
    _timer?.cancel();
    if (_challenge != null && _pollSecret != null) {
      try {
        await _api.post('/auth/device-login/cancel/',
            data: {'challenge_id': _challenge, 'poll_secret': _pollSecret});
      } catch (_) {}
    }
    if (mounted) widget.onCancelled();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _identifier.dispose();
    _code.dispose();
    _password.dispose();
    _tfaCode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final awaitingTfa = _step == 3 && _tfaChallengeId != null;
    final title = awaitingTfa
        ? (l10n?.dvuhfaktornayaAutentifikatsiya_acdc ??
            'Two-factor authentication')
        : _step == 0
            ? (l10n?.authNotificationSendingCode ?? 'Sending code')
            : _step == 1
                ? (l10n?.authNotificationEnterCode ?? 'Enter code')
                : _step == 2
                    ? (l10n?.authNotificationConfirmLogin ?? 'Confirm login')
                    : (l10n?.authNotificationPasswordLogin ?? 'Password login');
    final subtitle = awaitingTfa
        ? (l10n?.naVashEmailOtpravlen6_b457 ??
            'Enter the six-digit code sent to your email.')
        : _step == 0
            ? (l10n?.authNotificationSendingSubtitle ??
                'The code will be sent to the "Xaneo Notifications" chat. Do not close this screen.')
            : _step == 1
                ? (l10n?.authNotificationEnterCodeSubtitle ??
                    'Enter the 6-digit code from the message.')
                : _step == 2
                    ? (l10n?.authNotificationConfirmSubtitle ??
                        'Open Xaneo on an already authorized device and check request details.')
                    : (l10n?.authNotificationPasswordSubtitle ??
                        'This method is only available after a waiting period. Password is not saved.');
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppStyles.titleLarge),
          const SizedBox(height: 8),
          Text(subtitle, style: AppStyles.bodyMuted.copyWith(height: 1.4)),
          const SizedBox(height: 22),
          if (_step == 0)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(22),
                child: CircularProgressIndicator(),
              ),
            ),
          if (_step == 1)
            Column(children: [
              SixDigitCodeInput(
                controller: _code,
                onSubmitted: (_) => _verify(),
              ),
              const SizedBox(height: 10),
              Text(
                l10n?.authNotificationBotSource ??
                    'The code is sent from "Xaneo Notifications".',
                style: AppStyles.bodyMuted.copyWith(fontSize: 12),
              ),
              const SizedBox(height: 16),
              if (_passwordFallbackAvailable)
                TextButton(
                  onPressed: _busy ? null : _openPasswordFallback,
                  child: Text(l10n?.authNotificationLoginWithPassword ??
                      'Log in with password'),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    l10n?.authNotificationPasswordAvailableIn(
                            _passwordFallbackRemaining) ??
                        'Password login will be available in $_passwordFallbackRemaining sec.',
                    style: AppStyles.bodyMuted.copyWith(fontSize: 12),
                  ),
                ),
            ]),
          if (_step == 2)
            const Center(
                child: Padding(
                    padding: EdgeInsets.all(22),
                    child: CircularProgressIndicator())),
          if (_step == 3 && !awaitingTfa)
            TextField(
              controller: _password,
              autofocus: true,
              obscureText: _obscurePassword,
              enableSuggestions: false,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              style:
                  AppStyles.inputText.copyWith(color: context.xaneoTextPrimary),
              cursorColor: context.xaneoTextPrimary,
              decoration: InputDecoration(
                filled: false,
                hintText: l10n?.parol_5ebe ?? 'Password',
                hintStyle:
                    AppStyles.inputHint.copyWith(color: context.xaneoTextMuted),
                border: UnderlineInputBorder(
                    borderSide: BorderSide(color: context.xaneoDivider)),
                enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: context.xaneoDivider)),
                focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: context.xaneoTextPrimary)),
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? _text('Показать пароль', 'Show password')
                      : _text('Скрыть пароль', 'Hide password'),
                  color: context.xaneoTextMuted,
                  iconSize: 20,
                  icon: Icon(_obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              onSubmitted: (_) => _loginWithPassword(),
            ),
          if (_step == 3 && !awaitingTfa) ...[
            TextButton(
              onPressed: _passwordHintLoading ? null : _showPasswordHint,
              child: Text(_passwordHintLoading
                  ? _text('Загрузка подсказки…', 'Loading hint…')
                  : _text('Показать подсказку к паролю', 'Show password hint')),
            ),
            if (_passwordHint != null)
              Text(_passwordHint!.isEmpty
                  ? _text('Подсказка не задана', 'No hint set')
                  : _passwordHint!),
          ],
          if (awaitingTfa) ...[
            SixDigitCodeInput(
              controller: _tfaCode,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _loginWithPassword(),
            ),
            TextButton(
              onPressed:
                  _busy ? null : () => _loginWithPassword(resendCode: true),
              child: Text(l10n?.otpravitKodPovtorno_7703 ?? 'Resend code'),
            ),
          ],
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: const TextStyle(color: AppStyles.errorColor))),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(
                child: OutlinedButton(
                    onPressed: _busy ? null : _close,
                    child: Text(l10n?.otmena_987b ?? 'Cancel'))),
            if (_step != 2) ...[
              const SizedBox(width: 12),
              Expanded(
                  child: FilledButton(
                      onPressed:
                          _busy || (awaitingTfa && _tfaCode.text.length != 6)
                              ? null
                              : (_step == 0
                                  ? _request
                                  : _step == 1
                                      ? _verify
                                      : _loginWithPassword),
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_step == 0
                              ? (l10n?.authNotificationGetCodeBtn ?? 'Get code')
                              : _step == 1
                                  ? (l10n?.prodolzhit_e9c3 ?? 'Continue')
                                  : (l10n?.voyti_63a7 ?? 'Log in')))),
            ],
          ]),
        ],
      ),
    );
  }
}
