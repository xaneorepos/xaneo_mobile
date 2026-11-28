import 'dart:math' show max, min;

import 'package:flutter/material.dart';

class ChatComposerDock extends StatefulWidget {
  const ChatComposerDock({
    super.key,
    required this.composer,
    required this.emojiVisible,
    required this.emojiHeight,
    required this.emojiPanelBuilder,
  });

  final Widget composer;
  final bool emojiVisible;
  final double emojiHeight;
  final WidgetBuilder emojiPanelBuilder;

  @override
  State<ChatComposerDock> createState() => _ChatComposerDockState();
}

class _ChatComposerDockState extends State<ChatComposerDock> {
  bool _hasOpenedEmojiPanel = false;

  @override
  Widget build(BuildContext context) {
    _hasOpenedEmojiPanel |= widget.emojiVisible;
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Leave room for the composer and a visible part of the timeline.
          final reservedHeight = (constraints.maxHeight / 3).clamp(72.0, 160.0);
          final height = min(
            widget.emojiHeight,
            max(0.0, constraints.maxHeight - reservedHeight),
          );
          final showEmoji = widget.emojiVisible && height >= 160;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  reverse: true,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      4,
                      12,
                      widget.emojiVisible ? 4 : 8,
                    ),
                    child: RepaintBoundary(child: widget.composer),
                  ),
                ),
              ),
              if (_hasOpenedEmojiPanel)
                Visibility(
                  visible: showEmoji,
                  maintainState: true,
                  child: TickerMode(
                    enabled: showEmoji,
                    child: SizedBox(
                      height: max(height, 160.0),
                      child: RepaintBoundary(
                        child: Builder(builder: widget.emojiPanelBuilder),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
