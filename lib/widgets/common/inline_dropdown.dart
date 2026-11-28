import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/appearance_provider.dart';
import '../../styles/app_styles.dart';

class InlineDropdownOption<T> {
  const InlineDropdownOption(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// A selection field whose choices expand inside the surrounding form.
class InlineDropdown<T> extends StatefulWidget {
  const InlineDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
    this.hint,
    this.compact = false,
    this.group,
  });

  final T value;
  final List<InlineDropdownOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String? label;
  final String? hint;
  final bool compact;

  /// Fields sharing this notifier close when another field in the group opens.
  final ValueNotifier<Object?>? group;

  @override
  State<InlineDropdown<T>> createState() => _InlineDropdownState<T>();
}

class _InlineDropdownState<T> extends State<InlineDropdown<T>> {
  final _group = ValueNotifier<Object?>(null);
  final _panelKey = GlobalKey();
  final _token = Object();

  ValueNotifier<Object?> get _active => widget.group ?? _group;

  bool get _canOpen => widget.onChanged != null && widget.options.isNotEmpty;

  bool get _expanded => _canOpen && identical(_active.value, _token);

  @override
  void dispose() {
    _group.dispose();
    super.dispose();
  }

  void _toggle(Duration duration) {
    _active.value = _expanded ? null : _token;
    if (_expanded && duration == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal(duration);
      });
    }
  }

  void _reveal(Duration duration) {
    final panel = _panelKey.currentContext;
    if (!_expanded ||
        panel == null ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    Scrollable.ensureVisible(
      panel,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

  void _select(T value) {
    _active.value = null;
    widget.onChanged?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ||
            context.watch<AppearanceProvider?>()?.animationsEnabled == false
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return ValueListenableBuilder<Object?>(
      valueListenable: _active,
      builder: (context, _, __) {
        final selected = widget.options
            .where((option) => option.value == widget.value)
            .firstOrNull;
        final label = widget.label;
        final trigger = _trigger(context, selected, duration);
        final labelWidget = label == null
            ? null
            : Text(label,
                style: TextStyle(
                  fontSize: 13,
                  color: context.xaneoTextSecondary,
                ));
        final panel = _expanded
            ? Padding(
                key: _panelKey,
                padding: const EdgeInsets.only(top: 7, bottom: 3),
                child: _InlineOptions<T>(
                  options: widget.options,
                  selected: widget.value,
                  onSelected: _select,
                ),
              )
            : const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.compact && labelWidget != null)
              LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Expanded(child: labelWidget),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: (constraints.maxWidth * 0.46).clamp(0.0, 142.0),
                      child: trigger,
                    ),
                  ],
                ),
              )
            else ...[
              if (labelWidget != null) ...[
                labelWidget,
                const SizedBox(height: 6),
              ],
              trigger,
            ],
            if (duration == Duration.zero)
              panel
            else
              AnimatedSize(
                duration: duration,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                onEnd: () => _reveal(duration),
                child: panel,
              ),
          ],
        );
      },
    );
  }

  Widget _trigger(
    BuildContext context,
    InlineDropdownOption<T>? selected,
    Duration duration,
  ) {
    final accent = context.xaneoButtonBackground;
    final outline = _expanded
        ? Color.alphaBlend(
            accent.withValues(alpha: 0.30), context.xaneoSurfaceElevated)
        : context.xaneoDivider;
    return Semantics(
      label: widget.label,
      expanded: _expanded,
      child: OutlinedButton(
        onPressed: _canOpen ? () => _toggle(duration) : null,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: context.xaneoTextPrimary,
          backgroundColor: _expanded
              ? accent.withValues(alpha: 0.10)
              : context.xaneoOverlay(0.06),
          side: BorderSide(color: outline),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.xaneoRadius(9)),
          ),
        ),
        child: Row(
          children: [
            if (selected?.icon case final icon?) ...[
              Icon(icon, size: 16, color: context.xaneoTextSecondary),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                selected?.label ?? widget.hint ?? widget.label ?? '',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 4),
            AnimatedRotation(
              turns: _expanded ? 0.5 : 0,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineOptions<T> extends StatelessWidget {
  const _InlineOptions({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<InlineDropdownOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;

  static const _labelStyle =
      TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500);

  bool _fitInRow(BuildContext context, double width) {
    if (options.length > 3) return false;
    final direction = Directionality.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final style = DefaultTextStyle.of(context).style.merge(_labelStyle);
    return options.every((option) {
      final painter = TextPainter(
        text: TextSpan(text: option.label, style: style),
        textDirection: direction,
        textScaler: scale,
      )..layout();
      final iconWidth = option.icon == null ? 0 : 21;
      final fits = painter.width + iconWidth + 27 <= width / options.length;
      painter.dispose();
      return fits;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.xaneoButtonBackground;
    return Material(
      color: Color.alphaBlend(
          context.xaneoOverlay(0.03), context.xaneoSurfaceElevated),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.xaneoRadius(11)),
        side: BorderSide(color: context.xaneoDivider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = _fitInRow(context, constraints.maxWidth);
            final buttons = [
              for (final option in options)
                _optionButton(context, option, accent, horizontal),
            ];
            if (horizontal) {
              return Row(
                children: [
                  for (final button in buttons) Expanded(child: button)
                ],
              );
            }
            final list = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: buttons,
            );
            return buttons.length > 5
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 230),
                    child: SingleChildScrollView(primary: false, child: list),
                  )
                : list;
          },
        ),
      ),
    );
  }

  Widget _optionButton(
    BuildContext context,
    InlineDropdownOption<T> option,
    Color accent,
    bool horizontal,
  ) {
    final checked = option.value == selected;
    return Semantics(
      selected: checked,
      child: TextButton(
        onPressed: () => onSelected(option.value),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor:
              checked ? accent.withValues(alpha: 0.13) : Colors.transparent,
          foregroundColor: context.xaneoTextPrimary,
          padding:
              EdgeInsets.symmetric(horizontal: horizontal ? 4 : 9, vertical: 7),
          side: BorderSide(
            color:
                checked ? accent.withValues(alpha: 0.32) : Colors.transparent,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.xaneoRadius(8)),
          ),
        ),
        child: Row(
          mainAxisSize: horizontal ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (option.icon case final icon?) ...[
              Icon(icon,
                  size: 16,
                  color: checked ? accent : context.xaneoTextSecondary),
              const SizedBox(width: 5),
            ],
            Flexible(
              fit: horizontal ? FlexFit.loose : FlexFit.tight,
              child: Text(option.label, style: _labelStyle),
            ),
            if (checked) ...[
              const SizedBox(width: 4),
              Icon(Icons.check_rounded, size: 14, color: accent),
            ],
          ],
        ),
      ),
    );
  }
}
