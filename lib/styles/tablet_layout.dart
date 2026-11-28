import 'package:flutter/material.dart';

abstract final class TabletLayout {
  static bool fits(Size size) => size.width >= 760 && size.height >= 480;

  // Embedded chat panes report their own width through MediaQuery.
  static bool of(BuildContext context) =>
      fits(MediaQuery.sizeOf(Navigator.of(context).context));
}
