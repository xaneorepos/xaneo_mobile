import 'package:flutter/material.dart';
import '../styles/app_styles.dart';
import 'common/mobile_modal_style.dart';

class ScheduledModalHeader extends StatelessWidget {
  const ScheduledModalHeader(
      {super.key, required this.title, this.actions = const []});
  final String title;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: MobileModalHeader(
        title: Text(title),
        trailing: actions.isEmpty
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: actions),
      ),
    );
  }
}

class ScheduledModalLabel extends StatelessWidget {
  const ScheduledModalLabel(
      {super.key, required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 8),
      child,
    ]);
  }
}

class ScheduledModalFooter extends StatelessWidget {
  const ScheduledModalFooter(
      {super.key,
      required this.label,
      required this.onSave,
      required this.onCancel,
      required this.cancelLabel,
      this.busy = false});
  final String label;
  final String cancelLabel;
  final VoidCallback onSave;
  final VoidCallback onCancel;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: MobileModalFooter(
        child: FilledButton(
          onPressed: busy ? null : onSave,
          child: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(label),
        ),
      ),
    );
  }
}

class ScheduledModalPanel extends StatelessWidget {
  const ScheduledModalPanel(
      {super.key, required this.child, this.padding = 14});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: context.xaneoSurfaceElevated,
        border: Border.all(color: context.xaneoDivider),
        borderRadius: BorderRadius.circular(context.xaneoRadius(14)),
      ),
      child: child,
    );
  }
}
