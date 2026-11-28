import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/locale_provider.dart';
import '../../services/language_pack_validator.dart';
import '../../services/runtime_translations.dart';
import '../../styles/app_styles.dart';
import 'base_custom_modal.dart';
import 'mobile_modal_style.dart';

/// Helper dialogs and functions for Custom Language Pack import and management in mobile
class CustomLanguagePackDialogs {
  /// Open document/file picker, validate, and show preview dialog
  static Future<void> pickAndImportLanguagePack(BuildContext context) async {
    final localeProvider = Provider.of<LocaleProvider>(context, listen: false);
    final rt = RuntimeTranslations.instance;

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result == null || result.files.isEmpty) return;

      final path = result.files.single.path;
      if (path == null) return;

      final file = File(path);
      if (!await file.exists()) {
        if (context.mounted) {
          _showErrorDialog(context, rt.resolveByText('Файл не найден'));
        }
        return;
      }

      final fileSize = await file.length();
      if (fileSize > LanguagePackValidator.maxPackSizeBytes) {
        if (context.mounted) {
          _showErrorDialog(
              context, rt.resolveByText('Размер файла превышает лимит 2 МБ'));
        }
        return;
      }

      final jsonContent = await file.readAsString();
      final validation = await localeProvider.validatePackJson(jsonContent);

      if (!validation.isValid) {
        if (context.mounted) {
          _showValidationErrorsDialog(context, validation.errors);
        }
        return;
      }

      final normalized = validation.normalizedPack;
      if (normalized == null) return;

      if (context.mounted) {
        _showPreviewDialog(context, normalized, validation.warnings);
      }
    } catch (e) {
      if (context.mounted) {
        _showErrorDialog(
            context, '${rt.resolveByText("Ошибка при чтении файла")}: $e');
      }
    }
  }

  static void _showPackDialog(
    BuildContext context, {
    required String title,
    required WidgetBuilder body,
    WidgetBuilder? footer,
  }) {
    BaseCustomModal.showContent<void>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobileModalHeader(
            title: Text(title),
            trailing: const MobileModalCloseButton(),
          ),
          const SizedBox(height: 12),
          Flexible(child: SingleChildScrollView(child: body(context))),
          if (footer != null) ...[
            const SizedBox(height: 16),
            MobileModalFooter(child: footer(context)),
          ],
        ],
      ),
    );
  }

  static void _showErrorDialog(BuildContext context, String message) {
    final rt = RuntimeTranslations.instance;
    _showPackDialog(
      context,
      title: rt.resolveByText('Ошибка импорта'),
      body: (context) =>
          Text(message, style: TextStyle(color: context.xaneoTextSecondary)),
    );
  }

  static void _showValidationErrorsDialog(
      BuildContext context, List<ValidationIssue> errors) {
    final rt = RuntimeTranslations.instance;
    _showPackDialog(
      context,
      title: rt.resolveByText('Языковой пакет не прошёл валидацию'),
      body: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rt
              .resolveByText('Обнаружены следующие ошибки в структуре JSON:')),
          const SizedBox(height: 12),
          for (final error in errors)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${error.code}: ${error.message}${error.key != null ? ' (${error.key})' : ''}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  static void _showPreviewDialog(
    BuildContext context,
    Map<String, dynamic> pack,
    List<ValidationIssue> warnings,
  ) {
    final rt = RuntimeTranslations.instance;
    final strings = pack['strings'] as Map<String, dynamic>? ?? {};
    final name = pack['name'] ?? '';
    final nativeName = pack['native_name'] ?? '';
    final locale = pack['locale'] ?? '';
    final direction = pack['direction'] ?? 'ltr';
    final fallback = pack['fallback_locale'] ?? 'ru';

    _showPackDialog(
      context,
      title: rt.resolveByText('Импорт пользовательского языка'),
      body: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _infoRow(ctx, rt.resolveByText('Название'), '$name ($nativeName)'),
          const SizedBox(height: 6),
          _infoRow(ctx, rt.resolveByText('Код локали'), locale.toString()),
          const SizedBox(height: 6),
          _infoRow(ctx, rt.resolveByText('Направление письма'),
              direction.toString().toUpperCase()),
          const SizedBox(height: 6),
          _infoRow(ctx, rt.resolveByText('Базовый язык (fallback)'),
              fallback.toString()),
          const SizedBox(height: 6),
          _infoRow(
              ctx, rt.resolveByText('Переведено строк'), '${strings.length}'),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
            ),
            child: Text(
              rt.resolveByText(
                  'Файл создан третьей стороной. Перевод может быть неточным или вводить в заблуждение. Системные сообщения безопасности не заменяются.'),
              style: const TextStyle(fontSize: 12, height: 1.3),
            ),
          ),
          if (warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${rt.resolveByText("Предупреждения")} (${warnings.length}): ${warnings.first.message}',
              style: TextStyle(color: ctx.xaneoTextMuted, fontSize: 11),
            ),
          ],
        ],
      ),
      footer: (ctx) => FilledButton(
        onPressed: () async {
          Navigator.of(ctx).pop();
          final localeProvider = context.read<LocaleProvider>();
          await localeProvider.installAndActivatePack(pack);
        },
        child: Text(rt.resolveByText('Установить и включить')),
      ),
    );
  }

  static Widget _infoRow(BuildContext context, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: TextStyle(color: context.xaneoTextSecondary, fontSize: 13)),
        Text(value,
            style: TextStyle(
                color: context.xaneoTextPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      ],
    );
  }
}
