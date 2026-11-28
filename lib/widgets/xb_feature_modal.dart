import 'package:flutter/material.dart';

import 'common/base_custom_modal.dart';
import 'common/mobile_modal_style.dart';

Future<T?> showXbFeatureModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? barrierColor,
}) =>
    BaseCustomModal.showContent<T>(
      context: context,
      barrierColor: barrierColor,
      builder: builder,
    );

class XbFeatureContent extends StatelessWidget {
  const XbFeatureContent({
    super.key,
    required this.title,
    required this.content,
    this.actions = const [],
    this.icon,
    this.subtitle,
    this.trailing,
  });

  final Widget title;
  final Widget content;
  final List<Widget> actions;
  final IconData? icon;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MobileModalHeader(
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          leading: icon == null
              ? null
              : Icon(icon, size: 22, color: theme.listTileTheme.iconColor),
        ),
        const SizedBox(height: 16),
        Flexible(child: content),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 8),
          MobileModalFooter(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: actions,
            ),
          ),
        ],
      ],
    );
  }
}
