import 'package:flutter/material.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../styles/app_styles.dart';

import 'base_custom_modal.dart';
import 'mobile_modal_style.dart';

/// Простое модальное окно "да/нет" (например, подтверждение перехода по
/// внешней ссылке из inline-кнопки бота). Возвращает true/false, либо
/// false при закрытии свайпом/тапом по фону.
class ConfirmActionModal extends BaseCustomModal {
  const ConfirmActionModal({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.destructive = false,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final bool destructive;

  static Future<bool> confirm({
    required BuildContext context,
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final result = await BaseCustomModal.show<bool>(
      context: context,
      child: ConfirmActionModal(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        destructive: destructive,
      ),
    );
    return result ?? false;
  }

  @override
  State<ConfirmActionModal> createState() => _ConfirmActionModalState();
}

class _ConfirmActionModalState
    extends BaseCustomModalState<ConfirmActionModal> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final l10n = AppLocalizations.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MobileModalHeader(title: Text(widget.title)),
        const SizedBox(height: 12),
        Text(
          widget.message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.xaneoTextSecondary,
                height: 1.4,
              ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n?.cancel ??
                    MaterialLocalizations.of(context).cancelButtonLabel),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                style: widget.destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: MobileModalStyle.destructiveColor,
                        foregroundColor: Colors.white,
                      )
                    : null,
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(widget.confirmLabel),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
