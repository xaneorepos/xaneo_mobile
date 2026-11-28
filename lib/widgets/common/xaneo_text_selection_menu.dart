import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../styles/app_styles.dart';

typedef XaneoTextSelectionAction = ({
  IconData icon,
  String label,
  VoidCallback? onPressed,
});

/// An anchored toolbar for editable text, with an optional second group of
/// actions specific to the field.
class XaneoTextSelectionMenu extends StatelessWidget {
  const XaneoTextSelectionMenu({
    super.key,
    required this.editableText,
    this.extraActions = const [],
  });

  final EditableTextState editableText;
  final List<XaneoTextSelectionAction> extraActions;

  static Widget forField(
          BuildContext context, EditableTextState editableText) =>
      XaneoTextSelectionMenu(editableText: editableText);

  @override
  Widget build(BuildContext context) {
    final actions = [
      for (final item in editableText.contextMenuButtonItems)
        if (_fieldAction(context, item) case final action?) action,
    ];
    if (actions.isEmpty && extraActions.isEmpty) {
      return const SizedBox.shrink();
    }

    final anchors = editableText.contextMenuAnchors;
    final safeArea = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context);
    final insets = EdgeInsets.fromLTRB(
      math.max(safeArea.left, keyboard.left) + 8,
      math.max(safeArea.top, keyboard.top) + 8,
      math.max(safeArea.right, keyboard.right) + 8,
      math.max(safeArea.bottom, keyboard.bottom) + 8,
    );
    final surface = context.isDarkTheme
        ? Color.alphaBlend(
            context.xaneoOverlay(0.06), context.xaneoSurfaceElevated)
        : context.xaneoSurfaceElevated;
    final outline = Color.alphaBlend(context.xaneoOverlay(0.22), surface);

    return TextFieldTapRegion(
      groupId: editableText.widget.groupId,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        builder: (context, progress, child) => Opacity(
          opacity: progress,
          child: CustomMultiChildLayout(
            delegate: _MenuLayout(
              anchors: anchors,
              insets: insets,
              entranceOffset: (1 - progress) * 7,
            ),
            children: [
              LayoutId(id: _MenuPart.panel, child: child!),
              LayoutId(
                id: _MenuPart.pointerAbove,
                child: _MenuPointer(surface: surface, outline: outline),
              ),
              LayoutId(
                id: _MenuPart.pointerBelow,
                child: _MenuPointer(
                    surface: surface, outline: outline, flip: true),
              ),
            ],
          ),
        ),
        child: Material(
          color: surface,
          elevation: 8,
          shadowColor: Colors.black54,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.xaneoRadius(14)),
            side: BorderSide(color: outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (actions.isNotEmpty) _group(context, actions),
                if (actions.isNotEmpty && extraActions.isNotEmpty)
                  Divider(height: 1, color: context.xaneoDivider),
                if (extraActions.isNotEmpty) _group(context, extraActions),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(BuildContext context, List<XaneoTextSelectionAction> actions) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, action) in actions.indexed)
          TextButton(
            onPressed: action.onPressed,
            style: TextButton.styleFrom(
              foregroundColor: context.xaneoTextPrimary,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (index != 0)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 9),
                    child: SizedBox(
                      width: 1,
                      height: 19,
                      child: ColoredBox(color: context.xaneoDivider),
                    ),
                  ),
                Icon(action.icon, size: 16, color: context.xaneoTextSecondary),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    action.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  XaneoTextSelectionAction? _fieldAction(
    BuildContext context,
    ContextMenuButtonItem item,
  ) {
    if (item.onPressed == null) return null;
    final strings = AppLocalizations.of(context);
    final action = switch (item.type) {
      ContextMenuButtonType.cut => (Icons.content_cut, strings?.vyrezat_a195),
      ContextMenuButtonType.copy => (
          Icons.content_copy,
          strings?.kopirovat_112b
        ),
      ContextMenuButtonType.paste => (
          Icons.content_paste,
          strings?.vstavit_dcc4
        ),
      ContextMenuButtonType.selectAll => (
          Icons.select_all,
          strings?.vybratVse_4d09
        ),
      _ => null,
    };
    if (action == null) return null;
    final (icon, label) = action;
    return (
      icon: icon,
      label: item.label ??
          label ??
          AdaptiveTextSelectionToolbar.getButtonLabel(context, item),
      onPressed: item.onPressed,
    );
  }
}

enum _MenuPart { panel, pointerAbove, pointerBelow }

class _MenuLayout extends MultiChildLayoutDelegate {
  _MenuLayout({
    required this.anchors,
    required this.insets,
    required this.entranceOffset,
  });

  static const _pointerWidth = 14.0;
  static const _pointerHeight = 7.0;
  final TextSelectionToolbarAnchors anchors;
  final EdgeInsets insets;
  final double entranceOffset;

  @override
  void performLayout(Size size) {
    final left = math.min(insets.left, size.width);
    final right = math.max(left, size.width - insets.right);
    final top = math.min(insets.top, size.height);
    final bottom = math.max(top, size.height - insets.bottom);

    final upper = anchors.primaryAnchor;
    final lower = anchors.secondaryAnchor ?? upper;
    final upperEdge = (upper.dy - 20).clamp(top, bottom);
    final lowerEdge = (lower.dy + 22).clamp(top, bottom);
    final roomAbove = upperEdge - top;
    final roomBelow = bottom - lowerEdge;
    final panel = layoutChild(
      _MenuPart.panel,
      BoxConstraints(
        maxWidth: math.min(520, right - left),
        maxHeight: math.max(roomAbove, roomBelow),
      ),
    );

    final above = panel.height <= roomAbove;
    final anchor = above ? upper : lower;
    final x = (anchor.dx - panel.width / 2).clamp(left, right - panel.width);
    final restingY = above ? upperEdge - panel.height : lowerEdge;
    final y = (restingY + (above ? entranceOffset : -entranceOffset))
        .clamp(top, bottom - panel.height);
    positionChild(_MenuPart.panel, Offset(x, y));

    final showPointer = panel.width >= 40 && panel.height >= 20;
    final pointerAbove = showPointer && above;
    final pointerBelow = showPointer && !above;
    layoutChild(
      _MenuPart.pointerAbove,
      BoxConstraints.tight(
          pointerAbove ? const Size(_pointerWidth, _pointerHeight) : Size.zero),
    );
    layoutChild(
      _MenuPart.pointerBelow,
      BoxConstraints.tight(
          pointerBelow ? const Size(_pointerWidth, _pointerHeight) : Size.zero),
    );
    final pointerX = panel.width < 40
        ? x
        : (anchor.dx - _pointerWidth / 2)
            .clamp(x + 12, x + panel.width - 12 - _pointerWidth);
    positionChild(
        _MenuPart.pointerAbove, Offset(pointerX, y + panel.height - 1));
    positionChild(
        _MenuPart.pointerBelow, Offset(pointerX, y - _pointerHeight + 1));
  }

  @override
  bool shouldRelayout(_MenuLayout oldDelegate) =>
      anchors != oldDelegate.anchors ||
      insets != oldDelegate.insets ||
      entranceOffset != oldDelegate.entranceOffset;
}

class _MenuPointer extends StatelessWidget {
  const _MenuPointer({
    required this.surface,
    required this.outline,
    this.flip = false,
  });

  final Color surface;
  final Color outline;
  final bool flip;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          painter: _PointerPainter(surface, outline, flip),
        ),
      );
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter(this.surface, this.outline, this.flip);

  final Color surface;
  final Color outline;
  final bool flip;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final base = flip ? size.height : 0.0;
    final tip = flip ? 0.5 : size.height - 0.5;
    final path = Path()
      ..moveTo(0.5, base)
      ..lineTo(size.width / 2, tip)
      ..lineTo(size.width - 0.5, base);
    canvas.drawPath(path, Paint()..color = surface);
    canvas.drawPath(
      path,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_PointerPainter oldDelegate) =>
      oldDelegate.surface != surface ||
      oldDelegate.outline != outline ||
      oldDelegate.flip != flip;
}
