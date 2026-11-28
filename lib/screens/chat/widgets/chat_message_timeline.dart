import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../services/database/app_database.dart';
import '../../../styles/app_styles.dart';

typedef ChatMessageBuilder = Widget Function(
    BuildContext context, Message message);

class ChatMessageTimeline extends StatefulWidget {
  const ChatMessageTimeline({
    super.key,
    required this.messages,
    required this.controller,
    required this.loadingHistory,
    required this.hasMoreMessages,
    required this.onMessagesChanged,
    required this.isRouteCurrent,
    required this.messageBuilder,
    required this.emptyBuilder,
    required this.formatDate,
    this.overlayInsets = EdgeInsets.zero,
  });

  final Stream<List<Message>> messages;
  final ScrollController controller;
  final bool loadingHistory;
  final bool hasMoreMessages;
  final ValueChanged<List<Message>> onMessagesChanged;
  final bool Function() isRouteCurrent;
  final ChatMessageBuilder messageBuilder;
  final WidgetBuilder emptyBuilder;
  final String Function(DateTime) formatDate;
  final EdgeInsets overlayInsets;

  @override
  State<ChatMessageTimeline> createState() => _ChatMessageTimelineState();
}

class _ChatMessageTimelineState extends State<ChatMessageTimeline> {
  final _listKey = GlobalKey();
  final _floatingDay = ValueNotifier<DateTime?>(null);
  List<Message>? _messages;
  Map<int, int> _indices = const {};
  List<DateTime> _days = const [];
  RenderSliverMultiBoxAdaptor? _sliver;
  bool _dateUpdateScheduled = false;
  Timer? _hideDate;

  @override
  void dispose() {
    _hideDate?.cancel();
    _floatingDay.dispose();
    super.dispose();
  }

  void _updateMessages(List<Message> messages) {
    if (identical(messages, _messages)) return;
    _messages = messages;
    _indices = {for (var i = 0; i < messages.length; i++) messages[i].id: i};
    _days = [
      for (final message in messages)
        DateUtils.dateOnly(message.timestamp.toLocal()),
    ];
    widget.onMessagesChanged(messages);
  }

  bool _startsDay(int index) =>
      index + 1 == _days.length || _days[index] != _days[index + 1];

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification) {
      _hideDate?.cancel();
    } else if (notification is ScrollEndNotification) {
      _hideDate?.cancel();
      _hideDate = Timer(const Duration(milliseconds: 850), () {
        _floatingDay.value = null;
      });
    } else if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != 0 &&
        !_dateUpdateScheduled &&
        widget.isRouteCurrent()) {
      _dateUpdateScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _dateUpdateScheduled = false;
        if (mounted) _updateFloatingDay();
      });
    }
    return false;
  }

  void _updateFloatingDay() {
    // A scroll already in flight may finish underneath a newly opened sheet.
    if (!widget.isRouteCurrent() || _days.isEmpty) return;
    final root = _listKey.currentContext?.findRenderObject();
    if (root == null) return;
    if (_sliver?.attached != true) {
      void findSliver(RenderObject object) {
        if (_sliver != null) return;
        if (object is RenderSliverMultiBoxAdaptor) {
          _sliver = object;
        } else {
          object.visitChildren(findSliver);
        }
      }

      _sliver = null;
      findSliver(root);
    }
    final sliver = _sliver;
    if (sliver == null) return;
    final Object? viewport = RenderAbstractViewport.maybeOf(sliver);
    if (viewport is! RenderBox || !viewport.hasSize) return;

    final visibleTop = widget.overlayInsets.top;
    final visibleBottom = viewport.size.height - widget.overlayInsets.bottom;
    // The list is reversed. Start on the oldest edge, where the label sits.
    for (var child = sliver.lastChild;
        child != null;
        child = sliver.childBefore(child)) {
      if (!child.hasSize) continue;
      final index = sliver.indexOf(child);
      if (index < 0 || index >= _days.length) continue;
      final top = child.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (top + child.size.height <= visibleTop + 10 || top >= visibleBottom) {
        continue;
      }
      _floatingDay.value = _startsDay(index) && (top - visibleTop).abs() <= 16
          ? null
          : _days[index];
      return;
    }
    _floatingDay.value = null;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Message>>(
      stream: widget.messages,
      builder: (context, snapshot) {
        final messages = snapshot.data ?? const <Message>[];
        _updateMessages(messages);
        if (messages.isEmpty) {
          final waiting = widget.loadingHistory ||
              snapshot.connectionState == ConnectionState.waiting;
          return Padding(
            padding: widget.overlayInsets,
            child: waiting
                ? Center(
                    child: CircularProgressIndicator(
                        color: context.xaneoTextMuted),
                  )
                : widget.emptyBuilder(context),
          );
        }

        return Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView.builder(
                key: _listKey,
                controller: widget.controller,
                reverse: true,
                padding: widget.overlayInsets +
                    const EdgeInsets.symmetric(vertical: 8),
                itemCount: messages.length +
                    (widget.loadingHistory && widget.hasMoreMessages ? 1 : 0),
                findChildIndexCallback: (key) =>
                    key is ValueKey<int> ? _indices[key.value] : null,
                itemBuilder: (context, index) {
                  if (index == messages.length) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.xaneoTextMuted,
                          ),
                        ),
                      ),
                    );
                  }
                  final message = messages[index];
                  return Column(
                    key: ValueKey<int>(message.id),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_startsDay(index))
                        _ChatDateLabel(widget.formatDate(_days[index])),
                      widget.messageBuilder(context, message),
                    ],
                  );
                },
              ),
            ),
            Positioned(
              top: widget.overlayInsets.top + 2,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: ValueListenableBuilder<DateTime?>(
                    valueListenable: _floatingDay,
                    builder: (context, day, _) => day == null
                        ? const SizedBox.shrink()
                        : _ChatDateLabel(
                            widget.formatDate(day),
                            floating: true,
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ChatDateLabel extends StatelessWidget {
  const _ChatDateLabel(this.text, {this.floating = false});

  final String text;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: TextStyle(
        color: context.xaneoTextSecondary,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
      ),
    );
    return Center(
      child: floating
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: context.xaneoSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: label,
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: label,
            ),
    );
  }
}
