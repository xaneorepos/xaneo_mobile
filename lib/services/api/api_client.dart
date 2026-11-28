import 'dart:async';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../config/app_config.dart';
import '../../utils/ssl_helper.dart';
import '../../utils/xb_attachment_limit.dart';
import '../auth/token_storage.dart';
import 'dart:io';

/// API клиент на базе Dio
///
/// Особенности:
/// - Автоматическое добавление заголовков авторизации
/// - Автоматическое обновление токенов при истечении
/// - Обработка ошибок и rate limiting
/// - Логирование в debug режиме
/// - Поддержка самоподписанных SSL сертификатов (для разработки)
/// - Поддержка cookies для Django-сессий (верификация email)
class ApiClient {
  late final Dio _dio;
  Dio get dio => _dio;
  final TokenStorage _tokenStorage;
  late final CookieJar _cookieJar;
  final String deviceId;

  /// Callback upon session expiration
  VoidCallback? onSessionExpired;

  /// Флаг для предотвращения множественных обновлений токена
  bool _isRefreshing = false;

  /// Очередь запросов, ожидающих обновления токена
  final List<_PendingRequest> _pendingRequests = [];

  ApiClient({
    required TokenStorage tokenStorage,
    this.deviceId = '',
  }) : _tokenStorage = tokenStorage {
    _dio = Dio(BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: AppConfig.apiTimeout,
      receiveTimeout: AppConfig.apiTimeout,
      sendTimeout: AppConfig.apiTimeout,
      headers: {
        'User-Agent': AppConfig.userAgent,
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'X-Device-ID': deviceId,
        'X-Platform': Platform.isAndroid
            ? 'android'
            : (Platform.isIOS ? 'ios' : 'unknown'),
        'X-App-Version': AppConfig.appVersion,
      },
    ));

    // TEMPORARY: allow the configured private development backend in release
    // builds too. The callback still rejects every public host.
    _dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        if (AppConfig.allowInsecurePrivateCertificates) {
          client.badCertificateCallback = allowConfiguredDevelopmentCertificate;
        }
        return client;
      },
    );

    // Инициализируем CookieJar для хранения cookies (Django-сессии)
    _cookieJar = CookieJar();

    // Добавляем интерцепторы
    _dio.interceptors.addAll([
      CookieManager(_cookieJar), // Управление cookies
      _AuthInterceptor(this, _tokenStorage),
      _LoggingInterceptor(),
    ]);
  }

  /// GET запрос
  Future<Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.get(path,
        queryParameters: queryParameters, options: options);
  }

  /// POST запрос
  Future<Response> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    ProgressCallback? onSendProgress,
  }) async {
    if (data is FormData && path.endsWith('/files/upload/')) {
      for (final field in data.files) {
        final size = field.value.length;
        if (size <= freeAttachmentLimit) continue;
        await checkLargeAttachment(size, () async {
          final response = await get('/xb/subscription/status/');
          final data = response.data;
          return response.statusCode == 200 && data is Map
              ? data['max_file_size'] as int?
              : null;
        });
        options = (options ?? Options()).copyWith(
          sendTimeout: Duration.zero,
          receiveTimeout: const Duration(minutes: 30),
        );
      }
    }
    return await _dio.post(path,
        data: data, queryParameters: queryParameters, options: options,
        onSendProgress: onSendProgress);
  }

  /// PUT запрос
  Future<Response> put(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.put(path,
        data: data, queryParameters: queryParameters, options: options);
  }

  /// DELETE запрос
  Future<Response> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    return await _dio.delete(path,
        data: data, queryParameters: queryParameters, options: options);
  }

  /// Обновление access токена
  Future<String?> refreshToken() async {
    if (_isRefreshing) {
      // Если уже обновляем, ждём завершения
      final completer = Completer<String?>();
      _pendingRequests.add(_PendingRequest(completer));
      return completer.future;
    }

    _isRefreshing = true;
    try {
      final session = await _tokenStorage.captureRefreshSession();
      final refreshToken =
          session?.refreshToken ?? await _tokenStorage.getRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        _resolvePendingRequests(null);
        // There is no credential capable of restoring this session. Notify
        // once from the refresh owner; queued callers receive the same result.
        onSessionExpired?.call();
        return null;
      }

      final response = await _dio.post(
        AppConfig.authTokenRefresh,
        data: {'refresh': refreshToken},
        options: Options(headers: {'Authorization': ''}), // Без авторизации
      );

      if (response.statusCode == 200 && response.data['access'] != null) {
        final newAccessToken = response.data['access'] as String;
        final newRefreshToken = response.data['refresh'] as String?;
        final saved = session == null
            ? true
            : await _tokenStorage.saveRefreshedTokensIfCurrent(
                session,
                newAccessToken,
                refreshToken: newRefreshToken,
              );
        if (!saved) {
          // The account changed while refresh was in flight. Never write or
          // return credentials belonging to the previous identity.
          _resolvePendingRequests(null);
          return null;
        }
        if (session == null) {
          await _tokenStorage.saveAccessToken(newAccessToken);
          if (newRefreshToken != null) {
            await _tokenStorage.saveRefreshToken(newRefreshToken);
          }
        }

        _resolvePendingRequests(newAccessToken);
        return newAccessToken;
      }

      _resolvePendingRequests(null);
      return null;
    } on DioException catch (e) {
      _resolvePendingRequests(null);
      final statusCode = e.response?.statusCode;
      // Only an explicit rejection of the refresh credential is a logout.
      // Timeouts, offline starts, TLS failures and 5xx responses must leave
      // the locally stored session intact so a later retry can recover it.
      if (statusCode == 400 || statusCode == 401 || statusCode == 403) {
        onSessionExpired?.call();
      }
      return null;
    } catch (_) {
      _resolvePendingRequests(null);
      return null;
    } finally {
      _isRefreshing = false;
    }
  }

  void _resolvePendingRequests(String? token) {
    for (final pending in _pendingRequests) {
      pending.completer.complete(token);
    }
    _pendingRequests.clear();
  }

  /// Очистка при выходе из аккаунта
  void clearAuth() {
    // Ничего не делаем с Dio, просто очищаем токены через TokenStorage
  }
}

/// Вспомогательный класс для ожидающих запросов
class _PendingRequest {
  final Completer<String?> completer;
  _PendingRequest(this.completer);
}

/// Интерцептор для авторизации
class _AuthInterceptor extends Interceptor {
  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  _AuthInterceptor(this._apiClient, this._tokenStorage);

  @override
  void onRequest(
      RequestOptions options, RequestInterceptorHandler handler) async {
    // Пропускаем запросы без авторизации
    final skipAuth = _shouldSkipAuth(options);
    if (skipAuth) {
      return handler.next(options);
    }

    final accessToken = await _tokenStorage.getAccessToken();
    if (accessToken != null) {
      options.headers['Authorization'] = 'Bearer $accessToken';
    }

    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    // Если 401 и это не запрос на обновление токена
    if (err.response?.statusCode == 401 &&
        !_isRefreshRequest(err.requestOptions.path)) {
      final newToken = await _apiClient.refreshToken();
      if (newToken != null) {
        // Повторяем запрос с новым токеном
        err.requestOptions.headers['Authorization'] = 'Bearer $newToken';
        try {
          final response = await _apiClient._dio.fetch(err.requestOptions);
          return handler.resolve(response);
        } catch (e) {
          return handler.next(err);
        }
      }
    }

    handler.next(err);
  }

  bool _shouldSkipAuth(RequestOptions options) {
    final path = options.path;
    return path == AppConfig.authMobileLogin ||
        path == AppConfig.authRegister ||
        path == AppConfig.authMobileRegister ||
        path == AppConfig.authCheckUsername ||
        path == AppConfig.authCheckEmail ||
        path == AppConfig.authSendPhoneCode ||
        path == AppConfig.authCheckInboundPhoneStatus ||
        path == AppConfig.authVerifyPhoneCode ||
        path == AppConfig.authSendVerificationCode ||
        path == AppConfig.authVerifyEmailCode ||
        path == AppConfig.authTokenRefresh ||
        path == AppConfig.authTokenVerify ||
        path == AppConfig.authRecentAccounts ||
        path == AppConfig.authQuickLogin;
  }

  bool _isRefreshRequest(String path) {
    return path == AppConfig.authTokenRefresh;
  }
}

/// Интерцептор для логирования
class _LoggingInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (kDebugMode) {
      debugPrint('🌐 API Request: ${options.method} ${options.uri.path}');
      if (options.data != null) {
        debugPrint(
            ' Request body: <omitted, type=${options.data.runtimeType}>');
      }
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (kDebugMode) {
      debugPrint(
          '✅ API Response: ${response.statusCode} ${response.requestOptions.uri.path}');
      if (response.data != null) {
        debugPrint(
            ' Response body: <omitted, type=${response.data.runtimeType}>');
      }
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (kDebugMode) {
      debugPrint(
          '❌ API Error: ${err.response?.statusCode} ${err.requestOptions.uri.path}');
      debugPrint(' Error type: ${err.type}');
      if (err.response?.data != null) {
        debugPrint(
            ' Error body: <omitted, type=${err.response?.data.runtimeType}>');
      }
    }
    handler.next(err);
  }
}
