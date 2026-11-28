import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/message_color_presets.dart';
import '../../models/xnx_theme.dart';
import '../../providers/appearance_provider.dart';

enum ToastType {
  success(
    Icons.check_circle_outline_rounded,
    Color(0xFF4CAF50),
    Color(0xFF44FF44),
  ),
  warning(Icons.warning_amber_rounded, Color(0xFFFF9800), Color(0xFFFFB300)),
  error(Icons.error_outline_rounded, Color(0xFFF44336), Color(0xFFFF4444)),
  info(Icons.info_outline_rounded, Color(0xFF2196F3), Color(0x8AFFFFFF));

  const ToastType(this.icon, this.accent, this.ravenAccent);

  final IconData icon;
  final Color accent;
  final Color ravenAccent;

  String colorKey(ToastColor field) => 'toast-$name-${field.name}';
}

enum ToastColor { bg, text, border, icon }

class ToastHandle {
  final _closed = Completer<void>();
  VoidCallback? _remove;

  Future<void> get closed => _closed.future;
  bool get _isClosed => _closed.isCompleted;

  void close() {
    if (_isClosed) return;
    _remove?.call();
    _remove = null;
    _closed.complete();
  }
}

class CustomToast {
  static final _visible = Expando<ToastHandle>();

  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    showContent(
      context,
      Text(message),
      type: type,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  static ToastHandle showContent(
    BuildContext context,
    Widget content, {
    ToastType type = ToastType.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final handle = ToastHandle();
    if (!context.mounted) return handle..close();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return handle..close();

    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!overlay.mounted || handle._isClosed) {
        handle.close();
        return;
      }
      _visible[overlay]?.close();
      late final OverlayEntry entry;
      entry = OverlayEntry(
        builder: (_) => _ToastPresentation(
          handle: handle,
          type: type,
          duration: duration,
          actionLabel: actionLabel,
          onAction: onAction,
          content: content,
        ),
      );
      overlay.insert(entry);
      _visible[overlay] = handle;
      handle._remove = () {
        _visible[overlay] = null;
        entry.remove();
        entry.dispose();
      };
    });
    binding.ensureVisualUpdate();
    return handle;
  }
}

class _ToastPresentation extends StatefulWidget {
  const _ToastPresentation({
    required this.handle,
    required this.type,
    required this.duration,
    required this.actionLabel,
    required this.onAction,
    required this.content,
  });

  final ToastHandle handle;
  final ToastType type;
  final Duration? duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget content;

  @override
  State<_ToastPresentation> createState() => _ToastPresentationState();
}

class _ToastPresentationState extends State<_ToastPresentation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late final _fade = _controller.drive(CurveTween(curve: Curves.ease));
  late final _slide = _fade.drive(
    Tween(begin: const Offset(0, .3), end: Offset.zero),
  );
  Timer? _timer;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_started) {
      _controller.forward();
    }
    _started = true;
    if (widget.duration != null) {
      _timer ??= Timer(widget.duration!, _expire);
    }
  }

  Future<void> _expire() async {
    if (widget.onAction != null && MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await _controller.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted) widget.handle.close();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    if (!widget.handle._isClosed) {
      scheduleMicrotask(widget.handle.close);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.onAction;
    final bottom = MediaQuery.viewInsetsOf(context).bottom +
        MediaQuery.paddingOf(context).bottom;
    return Positioned(
      bottom: 24 + bottom,
      left: 20,
      right: 20,
      child: Center(
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(
            position: _slide,
            child: IgnorePointer(
              ignoring: action == null,
              child: Semantics(
                liveRegion: true,
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: ToastSurface(
                      type: widget.type,
                      actionLabel: widget.actionLabel,
                      onAction: action == null
                          ? null
                          : () {
                              widget.handle.close();
                              action();
                            },
                      child: widget.content,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ToastPalette {
  ToastPalette(
    ToastType type, {
    XnxTheme? theme,
    required bool dark,
    bool useRaven = false,
  }) : _type = type {
    _overrides = {
      for (final field in ToastColor.values)
        if (theme?.color(type.colorKey(field), dark, cssHexAlpha: true)
            case final color?)
          field: color,
    };
    raven = useRaven && _overrides.isEmpty;
  }

  final ToastType _type;
  late final Map<ToastColor, Color> _overrides;
  late final bool raven;

  Color operator [](ToastColor field) =>
      _overrides[field] ??
      switch (field) {
        ToastColor.bg => raven
            ? const Color(0xE6000000)
            : _type.accent
                .withValues(alpha: _type == ToastType.warning ? .93 : .9),
        ToastColor.text => Colors.white,
        ToastColor.border => raven ? const Color(0x1AFFFFFF) : _type.accent,
        ToastColor.icon => raven ? _type.ravenAccent : Colors.white,
      };
}

class ToastSurface extends StatelessWidget {
  const ToastSurface({
    super.key,
    required this.type,
    required this.child,
    this.palette,
    this.actionLabel,
    this.onAction,
  });

  final ToastType type;
  final Widget child;
  final ToastPalette? palette;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final appearance = context.watch<AppearanceProvider?>();
    final theme = Theme.of(context);
    final colors = palette ??
        ToastPalette(
          type,
          theme: appearance?.xnxTheme,
          dark: appearance?.isDarkMode ?? theme.brightness == Brightness.dark,
          useRaven: appearance?.notificationStyle == NotificationStyle.raven,
        );
    final raven = colors.raven;
    final frame = colors[ToastColor.border];
    final foreground = colors[ToastColor.text];
    final hasStripe = !raven || type != ToastType.info;
    final radius = BorderRadius.circular(raven ? 25 : 12);

    Widget body = Stack(
      children: [
        ColoredBox(
          color: colors[ToastColor.bg],
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              hasStripe ? 20 : 16,
              5,
              16,
              5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(type.icon, color: colors[ToastColor.icon], size: 16),
                const SizedBox(width: 10),
                Flexible(
                  child: DefaultTextStyle(
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: foreground,
                      fontSize: 14,
                    ),
                    child: child,
                  ),
                ),
                if (onAction != null && actionLabel != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: foreground,
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(actionLabel!, textAlign: TextAlign.center),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (hasStripe)
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: ColoredBox(color: raven ? type.ravenAccent : frame),
          ),
      ],
    );
    if (raven) {
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: body,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (raven && hasStripe)
            BoxShadow(
              color: type.ravenAccent.withValues(alpha: .15),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          BoxShadow(
            color: Colors.black.withValues(alpha: raven ? .5 : .3),
            blurRadius: raven ? 32 : 16,
            offset: Offset(0, raven ? 8 : 4),
          ),
        ],
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: frame),
          borderRadius: radius,
        ),
        child: ClipRRect(borderRadius: radius, child: body),
      ),
    );
  }
}
