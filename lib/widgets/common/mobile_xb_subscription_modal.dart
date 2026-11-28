import '../../styles/app_styles.dart';
import 'mobile_modal_style.dart';
import '../../config/feature_flags.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/xb_subscription_localizations.dart';
import '../../models/xb_subscription_status.dart';
import '../../services/api/api_client.dart';
import '../../services/xb_subscription_service.dart';
import '../../providers/appearance_provider.dart';
import 'base_custom_modal.dart';
import '../xb_subscription_design.dart';

class MobileXbSubscriptionModal extends BaseCustomModal {
  const MobileXbSubscriptionModal({super.key});

  static Future<void> show(BuildContext context) {
    if (!FeatureFlags.xbSubscriptionEnabled) return Future<void>.value();
    return BaseCustomModal.show<void>(
      context: context,
      enableDrag: true,
      child: const MobileXbSubscriptionModal(),
    );
  }

  @override
  State<MobileXbSubscriptionModal> createState() =>
      _MobileXbSubscriptionModalState();
}

class _MobileXbSubscriptionModalState
    extends BaseCustomModalState<MobileXbSubscriptionModal> {
  @override
  bool get isResizable => true;
  @override
  double get initialExtent => 0.88;
  @override
  double get maxExtent => 0.95;

  String _selectedPlan = 'month'; // 'month' or 'year'
  bool _isLoading = true;
  bool _isProcessingAction = false;
  bool _isOpeningPayment = false;
  String? _errorMessage;
  final _receiptEmail = TextEditingController();
  String? _accountReceiptEmail;
  bool _checkingStatus = false;

  XbSubscriptionStatus? _status;
  XbCheckout? _checkout;
  bool _isCheckoutView = false;
  Timer? _checkoutPollTimer;
  late final AppLifecycleListener _appLifecycle;

  final Map<String, int> _prices = {
    'month': 159,
    'year': 999,
  };

  @override
  void initState() {
    super.initState();
    _appLifecycle = AppLifecycleListener(onResume: () {
      if (_checkout != null) unawaited(_loadStatus(silent: true));
    });
    _loadStatus();
  }

  @override
  void dispose() {
    _appLifecycle.dispose();
    _checkoutPollTimer?.cancel();
    _receiptEmail.dispose();
    super.dispose();
  }

  Future<void> _loadStatus({bool silent = false}) async {
    if (_checkingStatus) return;
    _checkingStatus = true;
    final service = XbSubscriptionService(context.read<ApiClient>());
    try {
      final status = await service.getStatus(orderId: _checkout?.orderId);
      if (!mounted) return;
      final shouldLoadReceiptEmail =
          status != null &&
          status.receiptEmailRequired &&
          status.checkoutAvailable &&
          !status.isActive &&
          (_status?.receiptEmailRequired != true ||
              _status?.checkoutAvailable != true ||
              _status?.isActive == true);
      final accountEmail = shouldLoadReceiptEmail
          ? await service.getVerifiedReceiptEmail()
          : null;
      if (!mounted) return;
      final l10n = XbSubscriptionLocalizations.of(context);
      setState(() {
        _isLoading = false;
        if (status == null) {
          if (!silent)
            _errorMessage = l10n.text('messenger.premium.paymentUnavailable');
          return;
        }
        _status = status;
        if (shouldLoadReceiptEmail) _accountReceiptEmail = accountEmail;
        if (status.isActive ||
            const {'paid', 'canceled', 'refunded'}
                .contains(status.paymentStatus)) {
          _checkoutPollTimer?.cancel();
          _checkout = null;
          _isCheckoutView = false;
          _errorMessage = status.isActive
              ? null
              : l10n.text('messenger.premium.checkoutFailed');
        }
      });
    } catch (_) {
      if (!mounted) return;
      final l10n = XbSubscriptionLocalizations.of(context);
      setState(() {
        _isLoading = false;
        if (!silent)
          _errorMessage = l10n.text('messenger.premium.paymentUnavailable');
      });
    } finally {
      _checkingStatus = false;
    }
  }

  Future<void> _handleBuy() async {
    if (_isProcessingAction ||
        _status?.isActive != false ||
        _status?.checkoutAvailable != true) {
      return;
    }
    final l10n = XbSubscriptionLocalizations.of(context);
    final service = XbSubscriptionService(context.read<ApiClient>());
    setState(() {
      _isProcessingAction = true;
      _errorMessage = null;
    });
    try {
      final checkout = await service.checkout(
        _selectedPlan,
        receiptEmail: _status?.receiptEmailRequired == true
            ? (_accountReceiptEmail ?? _receiptEmail.text.trim())
            : null,
      );
      if (!mounted) return;
      setState(() {
        _checkout = checkout;
        _isCheckoutView = true;
      });
      _checkoutPollTimer?.cancel();
      _checkoutPollTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _loadStatus(silent: true),
      );
      final payUrl = checkout.payUrl;
      if (payUrl != null) {
        await _openPayment(payUrl);
      } else {
        await _loadStatus(silent: true);
      }
    } on XbCheckoutException catch (error) {
      if (!mounted) return;
      if (error.code == 'already_active') {
        await _loadStatus();
      } else {
        final key = switch (error.code) {
          'invalid_receipt_email' => 'receiptEmailError',
          'payment_in_progress' => 'checkoutPending',
          _ => 'paymentUnavailable',
        };
        setState(() {
          if (error.code == 'invalid_receipt_email') _accountReceiptEmail = null;
          _errorMessage = l10n.text('messenger.premium.$key');
        });
      }
    } catch (_) {
      if (mounted)
        setState(() =>
            _errorMessage = l10n.text('messenger.premium.paymentUnavailable'));
    } finally {
      if (mounted) setState(() => _isProcessingAction = false);
    }
  }

  Future<void> _openPayment(Uri uri) async {
    if (_isOpeningPayment) return;
    setState(() {
      _isOpeningPayment = true;
      _errorMessage = null;
    });
    final isMobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final mode =
        isMobile ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication;
    try {
      if (isMobile && !await supportsLaunchMode(mode)) {
        throw StateError('In-app browser is unavailable');
      }
      if (!mounted || _checkout?.payUrl != uri) return;
      if (!await launchUrl(uri, mode: mode)) {
        throw StateError('Could not open payment page');
      }
      if (mounted) await _loadStatus(silent: true);
    } catch (_) {
      if (mounted && _checkout?.payUrl == uri) {
        final l10n = XbSubscriptionLocalizations.of(context);
        setState(() =>
            _errorMessage = l10n.text('messenger.premium.paymentUnavailable'));
      }
    } finally {
      if (mounted) setState(() => _isOpeningPayment = false);
    }
  }

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    const scale = 1.0;
    final isDark = context.isDarkTheme;
    final l10n = XbSubscriptionLocalizations.of(context);
    final canChoosePlan =
        _status?.isActive == false && _status?.checkoutAvailable == true;

    return SingleChildScrollView(
      controller: scrollController,
      padding: EdgeInsets.only(top: 8 * scale, bottom: 24 * scale),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobileModalHeader(
            title: Text(l10n.text('messenger.premium.spaceTitle')),
            trailing: const MobileModalCloseButton(),
          ),
          const SizedBox(height: 8),
          XbSubscriptionHero(
            brand: l10n.text('messenger.premium.pill'),
            height: 166,
            showClose: false,
            animationsEnabled:
                context.watch<AppearanceProvider>().animationsEnabled,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.text('messenger.premium.spaceLead'),
            style: TextStyle(
                fontSize: 13 * scale,
                color: context.xaneoTextSecondary,
                height: 1.45),
          ),
          SizedBox(height: 15 * scale),
          for (final benefit in const [
            (
              Icons.cloud_upload_outlined,
              'messenger.premium.benefitUpload',
              'messenger.premium.benefitUploadSub'
            ),
            (
              Icons.emoji_emotions_outlined,
              'messenger.premium.benefitCustomReactions',
              'messenger.premium.benefitCustomReactionsSub'
            ),
            (
              Icons.code_rounded,
              'messenger.markdown.benefit',
              'messenger.markdown.benefitHint'
            ),
          ])
            Padding(
              padding: EdgeInsets.symmetric(vertical: 7 * scale),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(benefit.$1,
                      color: context.xaneoTextPrimary, size: 23 * scale),
                  SizedBox(width: 12 * scale),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.text(benefit.$2),
                            style: TextStyle(
                                color: context.xaneoTextPrimary,
                                fontSize: 13 * scale,
                                fontWeight: FontWeight.w600)),
                        SizedBox(height: 2 * scale),
                        Text(l10n.text(benefit.$3),
                            style: TextStyle(
                                color: context.xaneoTextSecondary,
                                fontSize: 12 * scale,
                                height: 1.4)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(height: 14 * scale),
          if (_isLoading)
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  XbLoadingMark(
                    animationsEnabled:
                        context.watch<AppearanceProvider>().animationsEnabled,
                  ),
                  SizedBox(width: 10 * scale),
                  Expanded(
                    child: Text(
                      l10n.text('messenger.premium.checkoutChecking'),
                      style: TextStyle(
                          color: context.xaneoTextSecondary,
                          fontSize: 12 * scale),
                    ),
                  ),
                ],
              ),
            ),
          if (_errorMessage != null) ...[
            _buildMessageBanner(
              text: _errorMessage!,
              color: const Color(0xFFF87171),
              icon: Icons.error_outline_rounded,
            ),
            SizedBox(height: 12 * scale),
          ],
          if (!_isLoading && _status == null)
            TextButton(
              onPressed: _loadStatus,
              child: Text(l10n.text('messenger.premium.checkStatus')),
            ),
          if (_status?.isActive == true)
            _buildActiveSubscriptionBanner(l10n)
          else if (_isCheckoutView)
            _buildCheckoutSection(l10n, isDark)
          else if (canChoosePlan) ...[
            _buildPlans(l10n, scale),
            SizedBox(height: 12 * scale),
            Text(
              l10n.text('messenger.premium.footnote'),
              style: TextStyle(
                  color: context.xaneoTextSecondary,
                  fontSize: 11 * scale,
                  height: 1.4),
            ),
            SizedBox(height: 16 * scale),
            _buildActions(l10n),
          ] else if (_status != null)
            _buildMessageBanner(
              text: l10n.text('messenger.premium.paymentUnavailable'),
              color: context.xaneoTextPrimary,
              icon: Icons.pause_circle_outline_rounded,
            ),
        ],
      ),
    );
  }

  Widget _buildPlans(XbSubscriptionLocalizations l10n, double scale) {
    Widget tile(String plan, {required bool yearly}) => XbPlanTile(
          title: l10n.text(yearly
              ? 'messenger.premium.planYear'
              : 'messenger.premium.planMonth'),
          price: '${_prices[plan]} ₽',
          period: l10n.text(yearly
              ? 'messenger.premium.per365Days'
              : 'messenger.premium.perThirtyDays'),
          note: l10n.text(yearly
              ? 'messenger.premium.yearSavings'
              : 'messenger.premium.oneTimePayment'),
          selected: _selectedPlan == plan,
          onTap: _isProcessingAction
              ? null
              : () => setState(() => _selectedPlan = plan),
          scale: scale,
        );
    final month = tile('month', yearly: false);
    final year = tile('year', yearly: true);
    final gap = 10 * scale;
    return Semantics(
      container: true,
      label: l10n.text('messenger.premium.planChoice'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 285 * scale ||
              MediaQuery.textScalerOf(context).scale(12 * scale) > 17 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [month, SizedBox(height: gap), year],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: month),
                SizedBox(width: gap),
                Expanded(child: year)
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildActiveSubscriptionBanner(
    XbSubscriptionLocalizations l10n,
  ) {
    final status = _status!;
    String dateStr = '';
    if (status.activeUntil != null) {
      final d = status.activeUntil!;
      dateStr =
          '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.xaneoSurfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.xaneoDivider,
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 20,
            color: Color(0xFF10B981),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.text('messenger.premium.title'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF10B981),
                  ),
                ),
                if (dateStr.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    l10n.text('messenger.premium.activeUntil',
                        params: {'date': dateStr}),
                    style: TextStyle(
                      fontSize: 11,
                      color: context.xaneoTextSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckoutSection(
    XbSubscriptionLocalizations l10n,
    bool isDark,
  ) {
    final isPaid = _status?.isActive == true;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.xaneoSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: xbLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.text('messenger.premium.checkoutTitle'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: context.xaneoTextPrimary,
                ),
              ),
              if (_status?.checkoutMode == 'sandbox')
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    l10n.text('messenger.premium.checkoutSandboxBadge'),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.amber,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.text('messenger.premium.checkoutSubtitle'),
            style: TextStyle(
              fontSize: 12,
              color: context.xaneoTextSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isPaid
                  ? const Color(0xFF10B981).withValues(alpha: 0.12)
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.04)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isPaid
                    ? const Color(0xFF10B981).withValues(alpha: 0.3)
                    : (isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06)),
              ),
            ),
            child: Row(
              children: [
                if (isPaid)
                  Icon(Icons.check, color: const Color(0xFF10B981), size: 16)
                else
                  XbLoadingMark(
                    animationsEnabled:
                        context.watch<AppearanceProvider>().animationsEnabled,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isPaid
                        ? l10n.text('messenger.premium.checkoutPaid')
                        : l10n.text('messenger.premium.checkoutPending'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isPaid
                          ? const Color(0xFF10B981)
                          : context.xaneoTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_checkout?.payUrl case final Uri payUrl when !isPaid) ...[
            FilledButton(
              onPressed: _isOpeningPayment ? null : () => _openPayment(payUrl),
              child: Text(
                l10n.text('messenger.premium.payNow'),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextButton(
            onPressed: () => _loadStatus(),
            child: Text(
              l10n.text('messenger.premium.checkStatus'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => setState(() => _isCheckoutView = false),
            child: Text(
              l10n.text('messenger.premium.planChoice'),
              style: TextStyle(
                fontSize: 12,
                color: context.xaneoTextSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(
    XbSubscriptionLocalizations l10n,
  ) {
    final buyLabel = _selectedPlan == 'year'
        ? l10n.text('messenger.premium.purchaseYear')
        : l10n.text('messenger.premium.purchaseMonth');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.text('messenger.premium.paymentCountryNotice'),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.xaneoTextSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        if (_status?.receiptEmailRequired == true && _accountReceiptEmail == null)
          TextField(
            controller: _receiptEmail,
            enabled: !_isProcessingAction,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
                labelText: l10n.text('messenger.premium.receiptEmail')),
          ),
        FilledButton(
          onPressed: _isProcessingAction ? null : _handleBuy,
          child: _isProcessingAction
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    XbLoadingMark(
                      animationsEnabled:
                          context.watch<AppearanceProvider>().animationsEnabled,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                        child: Text(
                            l10n.text('messenger.premium.openingCheckout'))),
                  ],
                )
              : Text(
                  buyLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => launchUrl(
            Uri.https('xaneo.ru', '/support/').replace(fragment: 'xb-offer'),
            mode: LaunchMode.externalApplication,
          ),
          child: Text(l10n.text('messenger.premium.offerTerms')),
        ),
        Text(
          l10n.text('messenger.premium.paymentProvider'),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.xaneoTextSecondary, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildMessageBanner({
    required String text,
    required Color color,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: context.xaneoTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
