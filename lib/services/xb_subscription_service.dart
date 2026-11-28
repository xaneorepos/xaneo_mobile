import 'package:dio/dio.dart';

import '../models/xb_subscription_status.dart';
import 'api/api_client.dart';

class XbSubscriptionService {
  final ApiClient _apiClient;

  XbSubscriptionService(this._apiClient);

  Future<XbSubscriptionStatus?> getStatus({String? orderId}) async {
    try {
      final response = await _apiClient.get(
        '/xb/subscription/status/',
        queryParameters: {if (orderId != null) 'order_id': orderId},
      );
      return response.data is Map<String, dynamic>
          ? XbSubscriptionStatus.fromJson(response.data as Map<String, dynamic>)
          : null;
    } on DioException {
      return null;
    }
  }

  Future<XbCheckout> checkout(String plan, {String? receiptEmail}) async {
    try {
      final response = await _apiClient.post(
        '/xb/subscription/checkout/',
        data: {
          'plan': plan,
          if (receiptEmail != null) 'receipt_email': receiptEmail
        },
      );
      return XbCheckout.fromJson(response.data as Map<String, dynamic>);
    } on DioException catch (error) {
      final data = error.response?.data;
      throw XbCheckoutException(data is Map
          ? data['error']?.toString() ?? 'checkout_unavailable'
          : 'checkout_unavailable');
    }
  }

  Future<String?> getVerifiedReceiptEmail() async {
    try {
      final response = await _apiClient.get('/user/profile/');
      final profile = response.data;
      if (profile is! Map || profile['email_verified'] != true) return null;
      final email = profile['email'];
      if (email is! String) return null;
      final address = email.trim();
      return address.isEmpty ? null : address;
    } on DioException {
      return null;
    }
  }
}
