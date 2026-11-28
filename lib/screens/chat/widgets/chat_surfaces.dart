import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/message_color_presets.dart';
import '../../../providers/appearance_provider.dart';
import '../../../styles/app_styles.dart';

class ChatBackdrop extends StatelessWidget {
  const ChatBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final appearance = context
        .select<
          AppearanceProvider,
          ({ChatWallpaper wallpaper, int blur, bool themed})
        >(
          (appearance) => (
            wallpaper: appearance.wallpaper,
            blur: appearance.interfaceXnxTheme?.blurPercent ?? 0,
            themed: appearance.interfaceXnxTheme != null,
          ),
        );
    final decoration = appearance.wallpaper.resolveDecoration();
    if (decoration != null) {
      final wallpaper = DecoratedBox(decoration: decoration);
      final sigma = appearance.blur * 0.24;
      return RepaintBoundary(
        child: sigma > 0
            ? ClipRect(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                  child: wallpaper,
                ),
              )
            : wallpaper,
      );
    }

    final theme = Theme.of(context);
    return ColoredBox(
      color: !appearance.themed && theme.brightness == Brightness.dark
          ? const Color(0xFF0D0D0F)
          : theme.scaffoldBackgroundColor,
    );
  }
}

class ChatGlassSurface extends StatelessWidget {
  const ChatGlassSurface({
    super.key,
    required this.child,
    required this.radius,
    this.border = true,
  });

  final Widget child;
  final double radius;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return Material(
      type: MaterialType.transparency,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: ShapeDecoration(
          shape: shape.copyWith(
            side: border
                ? BorderSide(color: context.xaneoDivider)
                : BorderSide.none,
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [context.xaneoOverlay(0.13), context.xaneoOverlay(0.05)],
          ),
        ),
        child: child,
      ),
    );
  }
}
