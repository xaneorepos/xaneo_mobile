import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/appearance_provider.dart';
import '../../styles/app_styles.dart';

class MobileModalStyle {
  const MobileModalStyle._();

  static const horizontalPadding = 20.0;
  static const destructiveColor = Color(0xFFB43736);

  static bool _usesXnx(BuildContext context) =>
      context.read<AppearanceProvider?>()?.interfaceXnxTheme != null;

  static Color surfaceOf(BuildContext context) =>
      context.isDarkTheme && !_usesXnx(context)
          ? const Color(0xFF1B1B1E)
          : context.xaneoSurface;

  static Color barrierOf(BuildContext context) =>
      context.isDarkTheme ? Colors.black54 : Colors.black38;

  static ThemeData themeOf(BuildContext context) {
    final base = Theme.of(context);
    final radius = BorderRadius.circular(context.xaneoRadius(14));
    final shape = RoundedRectangleBorder(
      borderRadius: radius,
    );
    final outline = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: context.xaneoDivider),
    );
    final buttonColor = _usesXnx(context)
        ? context.xaneoButtonBackground
        : context.isDarkTheme
            ? const Color(0xFFF2EDDF)
            : const Color(0xFF232326);
    final buttonText = _usesXnx(context)
        ? context.xaneoButtonForeground
        : context.isDarkTheme
            ? const Color(0xFF202023)
            : Colors.white;
    final labelStyle = base.textTheme.labelLarge?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);
    const minimumSize = Size(0, 48);

    return base.copyWith(
      dividerTheme: base.dividerTheme.copyWith(
        color: context.xaneoDivider,
        thickness: 1,
      ),
      listTileTheme: base.listTileTheme.copyWith(
        textColor: context.xaneoTextPrimary,
        iconColor: context.xaneoTextSecondary,
        titleTextStyle: base.textTheme.bodyLarge?.copyWith(fontSize: 15),
        subtitleTextStyle: base.textTheme.bodySmall?.copyWith(
          color: _usesXnx(context)
              ? context.xaneoTextMuted
              : context.xaneoTextSecondary,
          fontSize: 13,
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: context.xaneoOverlay(.045),
        border: outline,
        enabledBorder: outline,
        disabledBorder: outline,
        focusedBorder: outline.copyWith(
          borderSide: BorderSide(color: context.xaneoTextSecondary),
        ),
        errorBorder: outline.copyWith(
          borderSide: BorderSide(color: base.colorScheme.error),
        ),
        focusedErrorBorder: outline.copyWith(
          borderSide: BorderSide(color: base.colorScheme.error, width: 1.5),
        ),
        hintStyle: base.textTheme.bodyMedium?.copyWith(
          color: context.xaneoTextMuted,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      switchTheme: base.switchTheme.copyWith(
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? buttonColor
                : base.switchTheme.trackColor?.resolve(states)),
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? buttonText
                : base.switchTheme.thumbColor?.resolve(states)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: buttonColor,
          foregroundColor: buttonText,
          disabledBackgroundColor: context.xaneoOverlay(.08),
          disabledForegroundColor: context.xaneoTextMuted,
          minimumSize: minimumSize,
          padding: buttonPadding,
          shape: shape,
          textStyle: labelStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: context.xaneoTextPrimary,
          side: BorderSide(color: context.xaneoDivider),
          minimumSize: minimumSize,
          padding: buttonPadding,
          shape: shape,
          textStyle: labelStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: context.xaneoTextSecondary,
          minimumSize: minimumSize,
          padding: buttonPadding,
          shape: shape,
          textStyle: labelStyle,
        ),
      ),
    );
  }
}

class MobileModalHeader extends StatelessWidget {
  const MobileModalHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
  });

  final Widget title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(
      children: [
        if (leading case final widget?) ...[
          widget,
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              DefaultTextStyle.merge(
                style: type.titleLarge?.copyWith(
                  color: context.xaneoTextPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
                child: Semantics(header: true, child: title),
              ),
              if (subtitle case final caption?) ...[
                const SizedBox(height: 4),
                Text(
                  caption,
                  style: type.bodyMedium?.copyWith(
                    color: context.xaneoTextSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing case final action?) ...[
          const SizedBox(width: 8),
          action,
        ],
      ],
    );
  }
}

class MobileModalCloseButton extends StatelessWidget {
  const MobileModalCloseButton({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: enabled ? () => Navigator.of(context).pop() : null,
        color: context.xaneoTextSecondary,
        icon: const Icon(Icons.close, size: 20),
      );
}

class MobileModalFooter extends StatelessWidget {
  const MobileModalFooter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Divider(height: 1),
          const SizedBox(height: 12),
          child,
        ],
      );
}

/// Keeps the title and primary action visible when form fields must scroll.
class MobileModalFormLayout extends StatelessWidget {
  const MobileModalFormLayout({
    super.key,
    required this.header,
    required this.controller,
    required this.body,
    required this.action,
    this.pinAction = false,
  });

  final Widget header;
  final ScrollController controller;
  final Widget body;
  final Widget action;
  final bool pinAction;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: pinAction ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 12),
          Flexible(
            fit: pinAction ? FlexFit.tight : FlexFit.loose,
            child: SingleChildScrollView(
              controller: controller,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(bottom: 12),
              child: body,
            ),
          ),
          MobileModalFooter(child: action),
        ],
      );
}
