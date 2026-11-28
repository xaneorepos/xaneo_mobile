import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/models/chat/poll_draft.dart';
import 'package:xaneo/models/chat/structured_message_delivery.dart';
import 'package:xaneo/screens/chat/chat_screen.dart';
import 'package:xaneo/screens/chat/widgets/todo_poll_widgets.dart';
import 'package:xaneo/services/chat/chat_local_repository.dart';
import 'package:xaneo/services/api/api_client.dart';
import 'package:xaneo/services/database/app_database.dart';
import 'package:xaneo/widgets/common/create_poll_todo_modals.dart';
import 'package:xaneo/widgets/common/inline_dropdown.dart';
import 'package:xaneo/widgets/xb_todos.dart';

void main() {
  testWidgets(
      'structured bubbles stay compact and ignore their own reply reference',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = _BubbleApi();
    addTearDown(api.dio.close);

    final payloads = [
      const PollDraft(
        question: 'Meeting?',
        options: [(id: '0', text: 'Yes'), (id: '1', text: 'No')],
        mode: PollMode.single,
        isAnonymous: false,
        requiresConfirmation: false,
      ).toContent(),
      xbTodoPayload(const XbTodoDraft('Tasks', [
        (text: 'Bring notes', assigneeId: null, assigneeName: null),
      ])),
    ];

    for (final content in payloads) {
      final type = content['type'] as String;
      final draft = Message(
        id: 1,
        chatId: 1,
        serverMessageId: '${pendingStructuredMessagePrefix}draft',
        senderId: 'alice',
        textContent: jsonEncode(content),
        isRead: false,
        timestamp: DateTime.now(),
        messageType: type,
      );
      final repository = _PollRepository(draft);
      addTearDown(repository.updates.dispose);
      Future<void> show(Message message) => tester.pumpWidget(MultiProvider(
            providers: [
              Provider<ApiClient>.value(value: api),
              Provider<LocalChatRepository>.value(value: repository),
              ChangeNotifierProvider(create: (_) => AppearanceProvider()),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: MessageBubble(
                  message: message,
                  isMe: true,
                  currentUser: null,
                  jwtToken: null,
                  senderRealName: 'Alice',
                  onLongPress: (_) {},
                ),
              ),
            ),
          ));
      await show(draft);
      expect(find.text('Pending'), findsOneWidget);
      final confirmed = draft.copyWith(
        serverMessageId: '10',
        messageId: const Value('own-uuid'),
        replyToId: const Value('own-uuid'),
        replyText: const Value('Phantom quote'),
      );
      await show(confirmed);
      expect(find.text('Pending'), findsNothing);
      expect(find.text('Phantom quote'), findsNothing);
      final bubble = find.byWidgetPredicate(
        (widget) => widget is GestureDetector && widget.onLongPress != null,
      );
      expect(tester.getSize(bubble).width, lessThanOrEqualTo(276));
      await show(confirmed.copyWith(
        replyToId: const Value('other-message'),
        replyText: const Value('Real quote'),
      ));
      expect(find.text('Real quote'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  test('quiz settings and option IDs go to the server without the texts', () {
    const draft = PollDraft(
      question: 'Secret question',
      options: [(id: '2', text: 'First'), (id: '7', text: 'Second')],
      mode: PollMode.quiz,
      isAnonymous: false,
      requiresConfirmation: true,
      correctOptionId: '7',
      explanation: 'Secret explanation',
    );
    expect(draft.toConfig(), {
      'options': [
        {'id': '2'},
        {'id': '7'},
      ],
      'is_multiple_choice': false,
      'is_quiz': true,
      'is_anonymous': false,
      'requires_confirmation': true,
      'correct_option_id': '7',
    });
    expect(draft.toContent()['explanation'], 'Secret explanation');
    expect(
        pollStateMetadata({
          'is_anonymous': true,
          'recent_voters': {
            '2': ['someone']
          },
          'selected_options': ['2'],
        }),
        {'is_anonymous': true});
  });

  test('editing to-do keeps original indexes and verified assignments', () {
    final draft = XbTodoDraft.fromContent({
      'title': 'Tasks',
      'items': [
        {'text': 'First', 'assignee_id': 17, 'assignee_name': 'First name'},
        {'text': 'Second', 'assignee_id': 9, 'assignee_name': 'Second name'},
      ],
    }, {
      '0': 17,
      '1': 42
    });
    expect(draft.items.map((item) => item.assigneeId), [17, 42]);
    expect(draft.items[1].assigneeName, isNull);

    final edited = XbTodoDraft('Tasks', [draft.items[1]], sourceIndices: [1]);
    expect(edited.toConfig(), {
      'items': [
        {'assignee_id': 42, 'source_index': 1},
      ],
    });
    expect(
        xbTodoGroups({'0': 17, '2': 42}, 4, '42').entries.map((e) => e.value), [
      [2],
      [0],
      [1, 3],
    ]);
  });

  testWidgets('poll edit keeps voted option IDs and locks settings',
      (tester) async {
    PollDraft? submitted;
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(ChangeNotifierProvider(
        create: (_) => AppearanceProvider(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => CreatePollModal.show(
                context,
                initial: const PollDraft(
                  question: 'Question',
                  options: [(id: 'a', text: 'A'), (id: 'b', text: 'B')],
                  mode: PollMode.quiz,
                  isAnonymous: false,
                  requiresConfirmation: true,
                  correctOptionId: 'b',
                ),
                hasVotes: true,
                onSave: (draft) async {
                  submitted = draft;
                  return null;
                },
              ),
              child: const Text('Edit poll'),
            ),
          ),
        )));
    await tester.tap(find.text('Edit poll'));
    await tester.pumpAndSettle();
    final selector = tester.widget<InlineDropdown<PollMode>>(
      find.byType(InlineDropdown<PollMode>),
    );
    expect(selector.onChanged, isNull);
    expect(
        tester
            .widgetList<SwitchListTile>(find.byType(SwitchListTile))
            .every((tile) => tile.onChanged == null),
        isTrue);
    await tester.enterText(find.byType(TextFormField).at(1), 'Changed A');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(submitted?.options.first, (id: 'a', text: 'Changed A'));
    expect(submitted?.correctOptionId, 'b');
    expect(find.byType(CreatePollModal), findsNothing);
  });

  testWidgets('a confirmed anonymous quiz sends once and reveals the answer',
      (tester) async {
    final requests = <RequestOptions>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        requests.add(request);
        handler.resolve(Response(
          requestOptions: request,
          statusCode: 200,
          data: {
            'success': true,
            'poll_state': {
              'selected_options': ['b'],
              'votes_by_option': {'a': 0, 'b': 1},
              'is_quiz': true,
              'is_anonymous': true,
              'requires_confirmation': true,
              'recent_voters': {
                'b': [
                  {'first_name': 'Private voter'}
                ],
              },
            },
          },
        ));
      }));
    addTearDown(dio.close);
    const draft = PollDraft(
      question: 'Quiz',
      options: [(id: 'a', text: 'Answer A'), (id: 'b', text: 'Answer B')],
      mode: PollMode.quiz,
      isAnonymous: true,
      requiresConfirmation: true,
      correctOptionId: 'b',
      explanation: 'It is B.',
    );
    final repository = _PollRepository(Message(
      id: 1,
      chatId: 1,
      serverMessageId: '1',
      senderId: 'alice',
      textContent: jsonEncode(draft.toContent()),
      isRead: true,
      timestamp: DateTime(2026, 11, 27),
      messageId: 'poll-id',
    ));
    addTearDown(repository.updates.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder(
          valueListenable: repository.updates,
          builder: (context, message, _) => PollWidget(
            message: message,
            dio: dio,
            localChatRepo: repository,
          ),
        ),
      ),
    ));
    expect(find.text('It is B.'), findsNothing);
    await tester.tap(find.text('Answer B'));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await tester.tap(find.text('Confirm selection'));
    await tester.pumpAndSettle();
    expect(requests.single.uri.path, '/api/v1/poll-vote/');
    expect(requests.single.data, {
      'poll_message_id': 'poll-id',
      'confirmed': true,
      'option_ids': ['b'],
    });
    expect(find.text('It is B.'), findsOneWidget);
    expect(find.byTooltip('Private voter'), findsNothing);
    expect(
        repository.updates.value.messageData, isNot(contains('Private voter')));
    await tester.tap(find.text('Answer A'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
  });

  for (final isPoll in [true, false]) {
    testWidgets(
        '${isPoll ? 'poll selection' : 'task completion'} updates before the response and rolls back on rejection',
        (tester) async {
      final response = Completer<void>();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
        ..interceptors
            .add(InterceptorsWrapper(onRequest: (request, handler) async {
          await response.future;
          handler.resolve(Response(
            requestOptions: request,
            statusCode: 200,
            data: {'success': false},
          ));
        }));
      addTearDown(dio.close);
      final content = isPoll
          ? const PollDraft(
              question: 'Meeting?',
              options: [
                (id: 'a', text: 'Option A'),
                (id: 'b', text: 'Option B')
              ],
              mode: PollMode.single,
              isAnonymous: true,
              requiresConfirmation: false,
            ).toContent()
          : xbTodoPayload(const XbTodoDraft('Tasks', [
              (text: 'File notes', assigneeId: null, assigneeName: null),
            ]));
      final original = Message(
        id: 1,
        chatId: 1,
        serverMessageId: '1',
        senderId: 'alice',
        textContent: jsonEncode(content),
        isRead: true,
        timestamp: DateTime(2026, 11, 27),
        messageId: 'structured-id',
      );
      final repository = _PollRepository(original);
      addTearDown(repository.updates.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: repository.updates,
            builder: (context, message, _) => isPoll
                ? PollWidget(
                    message: message, dio: dio, localChatRepo: repository)
                : TodoListWidget(
                    message: message,
                    dio: dio,
                    selfId: 'alice',
                    localChatRepo: repository,
                    onStateChanged: () {},
                  ),
          ),
        ),
      ));

      final option = find.text(isPoll ? 'Option A' : 'File notes');
      bool isChecked() => isPoll
          ? find.byIcon(Icons.check_circle_rounded).evaluate().isNotEmpty
          : tester.widget<Text>(option).style?.decoration ==
              TextDecoration.lineThrough;
      expect(isChecked(), isFalse);
      await tester.tap(option);
      await tester.pump();
      expect(isChecked(), isTrue);
      expect(repository.updates.value, original);
      response.complete();
      await tester.pumpAndSettle();
      expect(isChecked(), isFalse);
      expect(repository.updates.value, original);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _PollRepository extends Fake implements LocalChatRepository {
  _PollRepository(Message message) : updates = ValueNotifier(message);

  final ValueNotifier<Message> updates;

  @override
  Future<void> updateStructuredMessage(
    String messageId, {
    required int chatId,
    String? expectedContent,
    required MessagesCompanion? Function(Message) update,
  }) async {
    final message = updates.value;
    final companion = update(message);
    if (companion == null) return;
    updates.value = message.copyWith(
      messageData: companion.messageData,
      userVotes: companion.userVotes,
      votesByOption: companion.votesByOption,
      completionStatus: companion.completionStatus,
    );
  }
}

class _BubbleApi extends Fake implements ApiClient {
  @override
  final dio = Dio();
}
