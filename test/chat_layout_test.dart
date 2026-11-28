import 'dart:async';
import 'dart:convert';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/providers/playback_provider.dart';
import 'package:xaneo/screens/chat/chat_screen.dart';
import 'package:xaneo/screens/chat/widgets/chat_composer_dock.dart';
import 'package:xaneo/screens/chat/widgets/chat_message_timeline.dart';
import 'package:xaneo/screens/chat/widgets/chat_scaffold.dart';
import 'package:xaneo/services/database/app_database.dart';

void main() {
  testWidgets('attachments keep compact bubbles in a wide phone viewport',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final playback = _IdlePlayback();
    addTearDown(playback.dispose);
    final cases = [
      ('report.pdf', 'application/pdf', '', 304.0),
      ('voice.ogg', 'audio/ogg', '', 264.0),
      ('photo.jpg', 'image/jpeg', 'Photo caption', 284.0),
      ('video.mp4', 'video/mp4', 'Video caption', 304.0),
    ];

    for (final viewportWidth in [360.0, 700.0]) {
      tester.view.physicalSize = Size(viewportWidth, 900);
      for (final (name, mime, caption, preferredWidth) in cases) {
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AppearanceProvider()),
            ChangeNotifierProvider<PlaybackProvider>.value(value: playback),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: MessageBubble(
                key: ValueKey(name),
                message: Message(
                  id: 1,
                  serverMessageId: '1',
                  chatId: 1,
                  senderId: 'sender',
                  textContent: caption,
                  isRead: true,
                  timestamp: DateTime(2026, 11, 27, 12),
                  fileUrl: jsonEncode({
                    'file_id': name,
                    'file_name': name,
                    'mime_type': mime,
                  }),
                ),
                isMe: true,
                currentUser: null,
                jwtToken: null,
                senderRealName: 'Sender',
                onLongPress: (_) {},
              ),
            ),
          ),
        ));
        await tester.pump();
        final bubble = find.byWidgetPredicate(
          (widget) => widget is GestureDetector && widget.onLongPress != null,
        );
        expect(
          tester.getSize(bubble).width,
          closeTo(min(preferredWidth, viewportWidth * 0.70), 0.01),
          reason: '$name at ${viewportWidth.toInt()} dp',
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('timeline paints under the chat bars and clears the IME',
      (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    addTearDown(tester.view.resetViewInsets);
    const toolbarKey = ValueKey('transparent toolbar');
    const composerKey = ValueKey('composer');
    const timelineKey = ValueKey('timeline');
    late EdgeInsets overlayInsets;
    final messages = Stream.value([
      for (var id = 25; id > 0; id--)
        Message(
          id: id,
          serverMessageId: '$id',
          chatId: 1,
          senderId: 'sender',
          textContent: 'Message $id',
          isRead: true,
          timestamp: DateTime(2026, 11, 25),
        ),
    ]);

    await tester.pumpWidget(MaterialApp(
      home: ChatScaffold(
        appBar: AppBar(key: toolbarKey, forceMaterialTransparency: true),
        composer: const SizedBox(key: composerKey, height: 64),
        body: Builder(builder: (context) {
          overlayInsets = MediaQuery.paddingOf(context);
          return ChatMessageTimeline(
            key: timelineKey,
            messages: messages,
            controller: scroll,
            overlayInsets: overlayInsets,
            loadingHistory: false,
            hasMoreMessages: false,
            onMessagesChanged: (_) {},
            isRouteCurrent: () => true,
            emptyBuilder: (_) => const SizedBox.shrink(),
            formatDate: (date) => 'Day ${date.day}',
            messageBuilder: (_, message) => SizedBox(
              key: ValueKey('row ${message.id}'),
              height: 50,
            ),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();

    final toolbar = tester.getRect(find.byKey(toolbarKey));
    final composer = tester.getRect(find.byKey(composerKey));
    final timeline = tester.getRect(find.byKey(timelineKey));
    final latest = find.byKey(const ValueKey('row 25'));
    expect(timeline.top, toolbar.top);
    expect(timeline.bottom, composer.bottom);
    expect(overlayInsets.top, toolbar.height);
    expect(overlayInsets.bottom, composer.height);
    expect(tester.getRect(latest).bottom, composer.top - 8);

    scroll.jumpTo(24);
    await tester.pumpAndSettle();
    expect(tester.getRect(latest).bottom, greaterThan(composer.top));
    expect(tester.getRect(latest).top, lessThan(composer.bottom));

    final oldest = find.byKey(const ValueKey('row 1'));
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(tester.getRect(oldest).top, greaterThan(toolbar.bottom));
    scroll.jumpTo(scroll.position.maxScrollExtent - 55);
    await tester.pumpAndSettle();
    expect(tester.getRect(oldest).top, lessThan(toolbar.bottom));
    expect(tester.getRect(oldest).bottom, greaterThan(toolbar.top));

    scroll.jumpTo(0);
    const keyboardHeight = 200.0;
    tester.view.viewInsets = FakeViewPadding(
      bottom: keyboardHeight * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    final keyboardComposer = tester.getRect(find.byKey(composerKey));
    expect(keyboardComposer.bottom, composer.bottom - keyboardHeight);
    expect(tester.getRect(find.byKey(timelineKey)).bottom,
        keyboardComposer.bottom);
    expect(tester.getRect(latest).bottom, keyboardComposer.top - 8);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an incoming message keeps existing timeline row state', (
    tester,
  ) async {
    final messages = StreamController<List<Message>>();
    final scroll = ScrollController();
    addTearDown(messages.close);
    addTearDown(scroll.dispose);

    Message message(int id, int day) => Message(
          id: id,
          serverMessageId: '$id',
          chatId: 1,
          senderId: 'sender',
          textContent: 'Message $id',
          isRead: true,
          timestamp: DateTime(2026, 11, day),
        );

    final older = message(1, 24);
    final latest = message(2, 25);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatMessageTimeline(
            messages: messages.stream,
            controller: scroll,
            loadingHistory: false,
            hasMoreMessages: false,
            onMessagesChanged: (_) {},
            isRouteCurrent: () => true,
            emptyBuilder: (_) => const SizedBox.shrink(),
            formatDate: (date) => 'Day ${date.day}',
            messageBuilder: (_, message) => _CounterRow(message.textContent),
          ),
        ),
      ),
    );
    messages.add([latest, older]);
    await tester.pumpAndSettle();
    expect(find.text('Day 24'), findsOneWidget);
    expect(find.text('Day 25'), findsOneWidget);

    await tester.tap(find.text('Message 2 (0)'));
    await tester.pump();
    messages.add([message(3, 25), latest, older]);
    await tester.pumpAndSettle();
    expect(find.text('Message 2 (1)'), findsOneWidget);
    expect(find.text('Message 3 (0)'), findsOneWidget);
    expect(find.text('Day 25'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Message 3 (0)')).dy,
      greaterThan(tester.getTopLeft(find.text('Message 2 (1)')).dy),
    );
  });

  testWidgets('floating date and sheet transition leave visible rows intact', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final rowBuilds = <int, int>{};
    final messages = [
      for (var i = 30; i > 0; i--)
        Message(
          id: i,
          serverMessageId: '$i',
          chatId: 1,
          senderId: 'sender',
          textContent: 'Message $i',
          isRead: true,
          timestamp: DateTime(2026, 11, 25),
        ),
    ];
    final stream = Stream.value(messages);
    ModalRoute<dynamic>? route;

    final timeline = ChatMessageTimeline(
      messages: stream,
      controller: scroll,
      loadingHistory: false,
      hasMoreMessages: false,
      onMessagesChanged: (_) {},
      isRouteCurrent: () => route?.isCurrent == true,
      emptyBuilder: (_) => const SizedBox.shrink(),
      formatDate: (date) => 'Day ${date.day}',
      messageBuilder: (_, message) {
        rowBuilds.update(message.id, (count) => count + 1, ifAbsent: () => 1);
        return SizedBox(height: 50, child: Text(message.textContent));
      },
    );
    late BuildContext sheetContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            sheetContext = context;
            route = ModalRoute.of(context);
            return Scaffold(body: timeline);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Day 25'), findsNothing);
    scroll.jumpTo(80);
    await tester.pumpAndSettle();
    expect(find.text('Day 25'), findsOneWidget);
    final visibleRows = Map<int, int>.of(rowBuilds);

    unawaited(
      showModalBottomSheet<void>(
        context: sheetContext,
        builder: (_) => const SizedBox(height: 120, child: Text('Actions')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Actions'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Day 25'), findsNothing);
    expect(rowBuilds, visibleRows);

    Navigator.of(sheetContext).pop();
    await tester.pumpAndSettle();
    expect(rowBuilds, visibleRows);
  });

  testWidgets('emoji panel mounts on demand and keeps state when closed', (
    tester,
  ) async {
    var emojiBuilds = 0;

    Future<void> showDock(bool emojiVisible, double availableHeight) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  height: availableHeight,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: ChatComposerDock(
                      emojiVisible: emojiVisible,
                      emojiHeight: 320,
                      composer: const SizedBox(
                        height: 48,
                        child: Text('Draft'),
                      ),
                      emojiPanelBuilder: (_) {
                        emojiBuilds++;
                        return const _CounterRow('Emoji panel');
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    await showDock(false, 500);
    expect(emojiBuilds, 0);
    await showDock(true, 500);
    await tester.tap(find.text('Emoji panel (0)'));
    await tester.pump();
    expect(find.text('Emoji panel (1)'), findsOneWidget);
    await showDock(false, 500);
    expect(find.text('Emoji panel (1)'), findsNothing);
    await showDock(true, 220);
    expect(find.text('Emoji panel (1)'), findsNothing);
    expect(tester.takeException(), isNull);
    await showDock(true, 280);
    expect(find.text('Emoji panel (1)'), findsOneWidget);
  });
}

class _CounterRow extends StatefulWidget {
  const _CounterRow(this.title);
  final String title;

  @override
  State<_CounterRow> createState() => _CounterRowState();
}

class _CounterRowState extends State<_CounterRow> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => setState(() => _taps++),
        child: Text('${widget.title} ($_taps)'),
      );
}

class _IdlePlayback extends ChangeNotifier implements PlaybackProvider {
  @override
  String? get currentAudioUrl => null;

  @override
  bool get isPlaying => false;

  @override
  bool get isInitialized => false;

  @override
  bool get isLoading => false;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => Duration.zero;

  @override
  double downloadProgressFor(String url) => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
