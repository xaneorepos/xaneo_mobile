import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../styles/app_styles.dart';
import 'base_custom_modal.dart';
import 'mobile_modal_style.dart';

/// Модальное окно отказа в авторизации
///
/// Отображается, когда запрос на вход был отклонён на другом устройстве
/// или сервером (reject).
class AuthRejectedModal extends BaseCustomModal {
  const AuthRejectedModal({super.key, this.customReason});

  final String? customReason;

  static Future<void> show(
    BuildContext context, {
    String? customReason,
  }) async {
    await BaseCustomModal.show<void>(
      context: context,
      isDismissible: true,
      child: AuthRejectedModal(customReason: customReason),
    );
  }

  @override
  State<AuthRejectedModal> createState() => _AuthRejectedModalState();
}

class _AuthRejectedModalState extends BaseCustomModalState<AuthRejectedModal> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final l10n = AppLocalizations.of(context);
    final muted = context.xaneoTextSecondary;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MobileModalHeader(
          title: Text(l10n?.authRejectedTitle ?? 'Login Rejected'),
          leading: const _RejectedIcon(),
        ),
        const SizedBox(height: 10),
        Text(
          widget.customReason ??
              l10n?.authRejectedDesc ??
              'The login request was rejected on your other device. If this wasn\'t you, we recommend checking your account security.',
          style: TextStyle(color: muted, fontSize: 14, height: 1.45),
        ),
        const SizedBox(height: 24),
        MobileModalFooter(
            child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            l10n?.authRejectedButton ?? 'Got it',
            textAlign: TextAlign.center,
          ),
        )),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _RejectedIcon extends StatelessWidget {
  const _RejectedIcon();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.25),
        ),
      ),
      child: const Center(
        child: Icon(
          Icons.gpp_bad_rounded,
          size: 24,
          color: Color(0xFFEF4444),
        ),
      ),
    );
  }
}
