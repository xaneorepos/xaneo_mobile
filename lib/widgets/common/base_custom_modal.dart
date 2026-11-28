import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/appearance_provider.dart';
import '../../styles/app_styles.dart';
import '../../styles/tablet_layout.dart';
import 'mobile_modal_style.dart';

/// Общая оболочка мобильных bottom sheet без лишних слоёв и ручного кеша.
abstract class BaseCustomModal extends StatefulWidget {
  const BaseCustomModal({super.key});

  /// Открывает мобильную модалку с короткой compositing-анимацией.
  ///
  /// Настройки по умолчанию рассчитаны на фиксированные листы: системный
  /// BottomSheet не создаёт лишний drag gesture arena и не перехватывает focus
  /// во время первого кадра. Для действительно перетаскиваемых листов нужно
  /// явно передать [enableDrag].
  static Future<R?> show<R>({
    required BuildContext context,
    required Widget child,
    bool enableDrag = false,
    bool isDismissible = true,
    bool requestFocus = false,
    Color? barrierColor,
  }) {
    final animationsEnabled =
        context.read<AppearanceProvider>().animationsEnabled &&
            !MediaQuery.disableAnimationsOf(context);
    if (TabletLayout.of(context)) {
      return showDialog<R>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: isDismissible,
        barrierColor: barrierColor ?? MobileModalStyle.barrierOf(context),
        requestFocus: requestFocus,
        animationStyle: animationsEnabled ? null : AnimationStyle.noAnimation,
        builder: (_) => child,
      );
    }
    return showModalBottomSheet<R>(
      context: context,
      isScrollControlled: true,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: false,
      requestFocus: requestFocus,
      elevation: 0,
      backgroundColor: Colors.transparent,
      barrierColor: barrierColor ?? MobileModalStyle.barrierOf(context),
      clipBehavior: Clip.none,
      sheetAnimationStyle: animationsEnabled
          ? const AnimationStyle(
              duration: Duration(milliseconds: 180),
              reverseDuration: Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            )
          : const AnimationStyle(
              duration: Duration.zero,
              reverseDuration: Duration.zero,
            ),
      builder: (_) => child,
    );
  }

  static Future<R?> showContent<R>({
    required BuildContext context,
    required WidgetBuilder builder,
    Color? barrierColor,
  }) =>
      show<R>(
        context: context,
        barrierColor: barrierColor,
        child: _ContentModal(builder: builder),
      );
}

class _ContentModal extends BaseCustomModal {
  const _ContentModal({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_ContentModal> createState() => _ContentModalState();
}

class _ContentModalState extends BaseCustomModalState<_ContentModal> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(
          BuildContext context, ScrollController scrollController) =>
      widget.builder(context);
}

abstract class BaseCustomModalState<T extends BaseCustomModal>
    extends State<T> {
  final ScrollController _internalScrollController = ScrollController();

  bool get fitContent => false;
  bool get isResizable => true;
  double get initialExtent => 0.65;
  double get minExtent => 0.35;
  double get maxExtent => 0.95;
  Color backgroundColor(BuildContext context) =>
      MobileModalStyle.surfaceOf(context);

  Widget buildContent(BuildContext context, ScrollController scrollController);

  @override
  void dispose() {
    _internalScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: MobileModalStyle.themeOf(context),
        child: Builder(builder: _buildSheet),
      );

  Widget _buildSheet(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final availableHeight =
        (screenSize.height - bottomInset).clamp(0.0, screenSize.height);
    final route = ModalRoute.of(context);
    if (route is DialogRoute) {
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        backgroundColor: backgroundColor(context),
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.xaneoRadius(24)),
          side: BorderSide(color: context.xaneoDivider),
        ),
        child: SizedBox(
          width: fitContent ? 440 : 540,
          height: fitContent
              ? null
              : (screenSize.height * initialExtent).clamp(0.0, 720.0),
          child: _buildBody(
            context,
            _internalScrollController,
            showHandle: false,
            floating: true,
          ),
        ),
      );
    }
    final routeDraggable = route is ModalBottomSheetRoute && route.enableDrag;

    final Widget sheet;
    if (fitContent) {
      sheet = ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight * maxExtent),
        child: _buildSurface(
          child: _buildBody(
            context,
            _internalScrollController,
            showHandle: routeDraggable,
          ),
        ),
      );
    } else if (!isResizable) {
      sheet = SizedBox(
        height: availableHeight * initialExtent,
        child: _buildSurface(
          child: _buildBody(
            context,
            _internalScrollController,
            showHandle: routeDraggable,
          ),
        ),
      );
    } else {
      sheet = DraggableScrollableSheet(
        initialChildSize: initialExtent,
        minChildSize: minExtent,
        maxChildSize: maxExtent,
        expand: false,
        builder: (context, scrollController) => _buildSurface(
          child: _buildBody(context, scrollController, showHandle: true),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: sheet,
    );
  }

  Widget _buildBody(
    BuildContext context,
    ScrollController scrollController, {
    required bool showHandle,
    bool floating = false,
  }) =>
      SafeArea(
        top: false,
        child: Padding(
          padding: floating
              ? const EdgeInsets.all(24)
              : const EdgeInsets.fromLTRB(
                  MobileModalStyle.horizontalPadding,
                  12,
                  MobileModalStyle.horizontalPadding,
                  16,
                ),
          child: Column(
            mainAxisSize: fitContent ? MainAxisSize.min : MainAxisSize.max,
            children: [
              if (showHandle) ...[
                _buildHandle(context),
                const SizedBox(height: 16),
              ],
              Flexible(
                fit: fitContent ? FlexFit.loose : FlexFit.tight,
                child: buildContent(context, scrollController),
              ),
            ],
          ),
        ),
      );

  Widget _buildSurface({required Widget child}) {
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor(context),
          borderRadius: BorderRadius.vertical(
              top: Radius.circular(context.xaneoRadius(28))),
          border: Border(
            top: BorderSide(
              color: context.xaneoDivider,
            ),
          ),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }

  Widget _buildHandle(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: context.xaneoOverlay(0.18),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
