import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xaneo/models/chat/chat_model.dart';
import 'package:xaneo/models/chat/structured_message_delivery.dart';
import 'package:xaneo/services/chat/chat_local_repository.dart';
import 'package:xaneo/services/database/app_database.dart';

void main() {
  group('database isolation', () {
    test('uses a different file for each server and user pair', () {
      final production = AppDatabase.databaseFileName(
        serverScope: 'https://xaneo.ru/api/v1',
        userId: '42',
      );
      final local = AppDatabase.databaseFileName(
        serverScope: 'http://192.168.1.113/api/v1',
        userId: '42',
      );
      final otherUser = AppDatabase.databaseFileName(
        serverScope: 'https://xaneo.ru/api/v1',
        userId: '7',
      );

      expect(production, isNot(local));
      expect(production, isNot(otherUser));
    });

    test('normalizes equivalent server URLs to the same scope', () {
      final first = AppDatabase.databaseFileName(
        serverScope: 'HTTPS://XANEO.RU:443/api/v1/',
        userId: '42',
      );
      final second = AppDatabase.databaseFileName(
        serverScope: 'https://xaneo.ru/api/v1',
        userId: '42',
      );

      expect(first, second);
    });
  });

  group('chat snapshot sync', () {
    late AppDatabase database;
    late LocalChatRepository repository;

    setUp(() {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      repository = LocalChatRepository(database);
    });

    tearDown(() async {
      await repository.dispose();
    });

    test('read clears the live badge and ignores an older unread snapshot',
        () async {
      final sentAt = DateTime.now().subtract(const Duration(minutes: 1));
      final chat = ChatModel(
        id: 'chat',
        name: 'Chat',
        lastMessageTime: sentAt,
        unreadCount: 2,
      );
      final localId = await repository.saveChat(chat);
      for (final sender in ['alice', 'bob']) {
        await repository.saveMessage(MessagesCompanion.insert(
          chatId: localId,
          senderId: sender,
          serverMessageId: sender,
          textContent: sender,
          timestamp: sentAt,
        ));
      }
      final watched = StreamIterator(repository.watchAllChats());
      addTearDown(watched.cancel);
      expect(await watched.moveNext(), isTrue);
      expect(watched.current.single.unreadCount, 2);

      final nextUpdate = watched.moveNext();
      await repository.markChatRead(chat.id, ownSenderIds: ['alice']);
      expect(await nextUpdate, isTrue);
      expect(watched.current.single.unreadCount, 0);
      final messages =
          await repository.getMessagesByServerIds(['alice', 'bob']);
      expect(
          messages.singleWhere((row) => row.senderId == 'bob').isRead, isTrue);
      expect(messages.singleWhere((row) => row.senderId == 'alice').isRead,
          isFalse);

      await repository.syncChatsSnapshot([chat]);
      await repository.saveChat(chat);
      expect((await repository.getChatByServerId(chat.id))?.unreadCount, 0);
      await repository.saveChat(chat.copyWith(
        lastMessageTime: DateTime.now().add(const Duration(minutes: 1)),
        unreadCount: 1,
      ));
      expect((await repository.getChatByServerId(chat.id))?.unreadCount, 1);
      await watched.cancel();
    });

    test('concurrent updates use the latest stored structured message',
        () async {
      final localId =
          await repository.saveChat(ChatModel(id: 'todo', name: 'Tasks'));
      await repository.saveMessage(MessagesCompanion.insert(
        chatId: localId,
        senderId: 'alice',
        serverMessageId: '42',
        textContent: 'original content',
        timestamp: DateTime.now(),
        messageId: const Value('uuid'),
      ));

      Future<void> addStatus(String item, {String? expectedContent}) =>
          repository.updateStructuredMessage(
            'uuid',
            chatId: localId,
            expectedContent: expectedContent,
            update: (message) => MessagesCompanion(
              completionStatus: Value('${message.completionStatus ?? ''}$item'),
            ),
          );
      await Future.wait([addStatus('a'), addStatus('b')]);
      await addStatus('x', expectedContent: 'outdated content');
      expect((await repository.getMessageByMessageId('uuid'))?.completionStatus,
          anyOf('ab', 'ba'));
    });

    test('structured confirmations reuse pending rows and preserve newer state',
        () async {
      final chatId =
          await repository.saveChat(ChatModel(id: 'chat', name: 'Chat'));
      final localId = (await repository.getLocalChatId('chat'))!;
      expect(chatId, greaterThan(0));
      final first = await pendingStructuredMessageId('sealed poll');
      final second = await pendingStructuredMessageId('sealed to-do');
      expect(first, isNot(second));
      final now = DateTime.now();

      MessagesCompanion message(String id, String type, String text) =>
          MessagesCompanion.insert(
            serverMessageId: id,
            chatId: localId,
            senderId: '42',
            textContent: text,
            timestamp: now,
            messageType: Value(type),
          );

      final pollRow =
          await repository.saveMessage(message(first, 'poll', 'Draft poll'));
      await repository.saveMessage(message(second, 'todo_list', 'Draft to-do'));
      expect(await repository.getMessageCount(localId), 0);

      expect(
        await repository.confirmPendingStructuredMessage(
          first,
          message('10', 'poll', 'sealed poll').copyWith(
            messageId: const Value('poll-uuid'),
          ),
          keepPendingText: true,
        ),
        isTrue,
      );
      final poll = (await repository.getMessagesByServerIds(['10'])).single;
      expect(poll.id, pollRow);
      expect(poll.messageId, 'poll-uuid');
      expect(poll.textContent, 'Draft poll');
      expect(await repository.getMessagesByServerIds([first]), isEmpty);
      expect(await repository.getMessagesByServerIds([second]), hasLength(1));

      await repository.saveMessage(message('11', 'todo_list', 'Server to-do')
          .copyWith(completionStatus: const Value('{"0":true}')));
      expect(
        await repository.confirmPendingStructuredMessage(
          second,
          message('11', 'todo_list', 'Echo'),
          keepPendingText: false,
        ),
        isTrue,
      );
      final todo = (await repository.getMessagesByServerIds(['11'])).single;
      expect(todo.textContent, 'Server to-do');
      expect(todo.completionStatus, '{"0":true}');
      expect(await repository.getMessagesByServerIds([second]), isEmpty);
      expect(await repository.getMessageCount(localId), 2);
    });

    test('updates authoritative rows and preserves chats with cached messages',
        () async {
      await repository.syncChatsSnapshot([
        ChatModel(id: 'chat-a', name: 'Old name', unreadCount: 9),
        ChatModel(id: 'chat-b', name: 'Cached chat'),
      ]);

      final cachedChatId = await repository.getLocalChatId('chat-b');
      expect(cachedChatId, isNotNull);
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'message-b',
          chatId: cachedChatId!,
          senderId: '7',
          textContent: 'stale',
          timestamp: DateTime.utc(2026),
        ),
      );

      await repository.syncChatsSnapshot([
        ChatModel(id: 'chat-a', name: 'Current name', unreadCount: 0),
      ]);

      final current = await repository.getChatByServerId('chat-a');
      expect(current?.name, 'Current name');
      expect(current?.unreadCount, 0);
      expect(await repository.getChatByServerId('chat-b'), isNotNull);
      expect(await repository.getMessagesByServerIds(['message-b']), hasLength(1));
    });

    test('a valid empty snapshot clears the local chat list', () async {
      await repository.syncChatsSnapshot([
        ChatModel(id: 'chat-a', name: 'Chat'),
      ]);

      await repository.syncChatsSnapshot([]);

      expect(await repository.getAllChats(), isEmpty);
    });

    test('does not overwrite a newer websocket preview with an older snapshot',
        () async {
      await repository.saveChat(
        ChatModel(
          id: 'chat-a',
          name: 'Old metadata',
          lastMessage: 'new websocket message',
          lastMessageTime: DateTime.utc(2026, 8, 2, 12),
          unreadCount: 3,
        ),
      );

      await repository.syncChatsSnapshot([
        ChatModel(
          id: 'chat-a',
          name: 'Fresh server metadata',
          lastMessage: 'older snapshot message',
          lastMessageTime: DateTime.utc(2026, 8, 2, 11),
          unreadCount: 1,
        ),
      ]);

      final chat = await repository.getChatByServerId('chat-a');
      expect(chat?.name, 'Fresh server metadata');
      expect(chat?.lastMessage, 'new websocket message');
      expect(chat?.unreadCount, 3);
    });
  });

  group('chat archive isolation', () {
    const id = 'chat-a';
    final active = ChatModel(
      id: id,
      name: 'Chat',
      raw: {'is_pinned': true, 'is_muted': false},
    );
    late LocalChatRepository repository;

    setUp(() async {
      repository = LocalChatRepository(
        AppDatabase.forTesting(NativeDatabase.memory()),
      );
      await repository.saveChat(active);
    });
    tearDown(() => repository.dispose());

    test('publishes a complete archive state and ignores older snapshots',
        () async {
      final before = repository.chatSettingsRevision;
      final committed = Completer<void>();
      final server = Completer<bool>();
      final archived = repository.watchArchivedChats().firstWhere(
            (chats) => chats.isNotEmpty,
          );
      final action = repository.setChatArchived(
        id,
        true,
        sync: (_) => server.future,
        onLocalCommit: (_) => committed.complete(),
      );
      await committed.future;
      final visible = (await archived).single;
      expect(visible.isPinned, isFalse);
      expect(visible.isMuted, isTrue);
      expect(visible.archivedAt, isNotNull);
      final during = repository.chatSettingsRevision;

      await repository.syncChatsSnapshot([active], settingsRevision: before);
      expect((await repository.getChatByServerId(id))?.isArchived, isTrue);
      server.complete(true);
      expect(await action, isTrue);
      await repository.syncChatsSnapshot([], settingsRevision: during);
      await repository.saveChat(active.copyWith(lastMessage: 'New preview'));
      final updated = (await repository.getChatByServerId(id))!;
      expect(updated.isArchived, isTrue);
      expect(updated.archivedAt, visible.archivedAt);
      expect(updated.isPinned, isFalse);
      expect(updated.isMuted, isTrue);
      expect(updated.lastMessage, 'New preview');

      await repository.syncChatsSnapshot(
        [active],
        settingsRevision: repository.chatSettingsRevision,
      );
      expect((await repository.getChatByServerId(id))?.isArchived, isFalse);
    });

    test('sends undo after the archive request, even when tapped immediately',
        () async {
      final committed = Completer<Future<bool> Function()>();
      final server = Completer<bool>();
      final requests = <bool>[];
      final action = repository.setChatArchived(
        id,
        true,
        sync: (archived) {
          requests.add(archived);
          return archived ? server.future : Future.value(true);
        },
        onLocalCommit: committed.complete,
      );
      final undo = (await committed.future)();
      expect(requests, [true]);
      server.complete(true);
      expect(await action, isTrue);
      expect(await undo, isTrue);
      expect(requests, [true, false]);
      expect((await repository.getChatByServerId(id))?.isArchived, isFalse);
    });

    test('a stale undo cannot reverse a newer archive', () async {
      final committed = Completer<Future<bool> Function()>();
      final requests = <bool>[];
      Future<bool> sync(bool archived) async {
        requests.add(archived);
        return true;
      }

      await repository.setChatArchived(id, true,
          sync: sync, onLocalCommit: committed.complete);
      await repository.setChatArchived(id, false, sync: sync);
      await repository.setChatArchived(id, true, sync: sync);
      expect(await (await committed.future)(), isTrue);
      expect(requests, [true, false, true]);
      expect((await repository.getChatByServerId(id))?.isArchived, isTrue);
    });

    test('rolls back before a queued settings change and skips failed undo',
        () async {
      final committed = Completer<Future<bool> Function()>();
      final server = Completer<bool>();
      final requests = <String>[];
      final action = repository.setChatArchived(
        id,
        true,
        sync: (archived) {
          requests.add('archive $archived');
          return server.future;
        },
        onLocalCommit: committed.complete,
      );
      final undo = (await committed.future)();
      final settings = repository.setChatSettings(
        id,
        isMuted: true,
        sync: () async {
          requests.add('mute');
          final restored = (await repository.getChatByServerId(id))!;
          expect(restored.isArchived, isFalse);
          expect(restored.archivedAt, isNull);
          expect(restored.isPinned, isTrue);
          expect(restored.isMuted, isFalse);
          expect(restored.lastMessage, 'Concurrent preview');
          return true;
        },
      );
      await repository
          .saveChat(active.copyWith(lastMessage: 'Concurrent preview'));
      server.complete(false);
      expect(await action, isFalse);
      expect(await undo, isTrue);
      expect(await settings, isTrue);
      expect(requests, ['archive true', 'mute']);
      expect((await repository.getChatByServerId(id))?.isMuted, isTrue);
    });
  });

  group('cached message attachments', () {
    late AppDatabase database;
    late LocalChatRepository repository;
    late int chatId;

    setUp(() async {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      repository = LocalChatRepository(database);
      await repository.saveChat(ChatModel(id: 'chat-a', name: 'Chat'));
      chatId = (await repository.getLocalChatId('chat-a'))!;
    });

    tearDown(() async {
      await repository.dispose();
    });

    test('keeps a valid E2EE attachment when file JSON equals message text',
        () async {
      const fileJson =
          '{"type":"image","file_id":"file-1","file_name":"photo.jpg"}';
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'message-1',
          chatId: chatId,
          senderId: '7',
          textContent: fileJson,
          fileUrl: const Value(fileJson),
          messageType: const Value('image'),
          timestamp: DateTime.utc(2026),
        ),
      );

      await repository.cleanupFakeFileMessages(chatId);

      final message =
          (await repository.getMessagesByServerIds(['message-1'])).single;
      expect(message.fileUrl, fileJson);
    });

    test('removes an invalid attachment-shaped text payload', () async {
      const fakeJson = '{"type":"image"}';
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'message-2',
          chatId: chatId,
          senderId: '7',
          textContent: fakeJson,
          fileUrl: const Value(fakeJson),
          timestamp: DateTime.utc(2026),
        ),
      );

      await repository.cleanupFakeFileMessages(chatId);

      final message =
          (await repository.getMessagesByServerIds(['message-2'])).single;
      expect(message.fileUrl, isNull);
    });

    test('restores a valid attachment cleared by an older client', () async {
      const fileJson =
          '{"type":"image","file_id":"file-3","file_name":"old.jpg"}';
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'message-3',
          chatId: chatId,
          senderId: '7',
          textContent: fileJson,
          messageType: const Value('image'),
          timestamp: DateTime.utc(2026),
        ),
      );

      await repository.cleanupFakeFileMessages(chatId);

      final message =
          (await repository.getMessagesByServerIds(['message-3'])).single;
      expect(message.fileUrl, fileJson);
    });
  });

  group('optimistic message acknowledgement', () {
    late AppDatabase database;
    late LocalChatRepository repository;
    late int chatId;

    setUp(() async {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      repository = LocalChatRepository(database);
      await repository.saveChat(ChatModel(id: 'bot-chat', name: 'Bot'));
      chatId = (await repository.getLocalChatId('bot-chat'))!;
    });

    tearDown(() async {
      await repository.dispose();
    });

    test('server echo saves the Markdown presentation metadata', () async {
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'temp-md',
          chatId: chatId,
          senderId: 'me',
          textContent: '[Link](https://example.org)',
          timestamp: DateTime.utc(2026, 9, 4),
        ),
      );

      await repository.updateMessageServerId(
        'temp-md',
        '42',
        messageData: const Value('{"_server_content_format":"markdown"}'),
      );

      final message = (await repository.getMessagesByServerIds(['42'])).single;
      expect(message.messageData, '{"_server_content_format":"markdown"}');
      expect(message.textContent, '[Link](https://example.org)');
    });

    test('replaces local time with server time to preserve reply order',
        () async {
      final localTime = DateTime.utc(2026, 9, 4, 12, 0, 5);
      final sentAt = DateTime.utc(2026, 9, 4, 12);
      final repliedAt = DateTime.utc(2026, 9, 4, 12, 0, 1);

      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'temp-1',
          chatId: chatId,
          senderId: 'me',
          textContent: 'question',
          timestamp: localTime,
        ),
      );
      await repository.updateMessageServerId(
        'temp-1',
        'message-1',
        timestamp: sentAt,
      );
      await repository.saveMessage(
        MessagesCompanion.insert(
          serverMessageId: 'message-2',
          chatId: chatId,
          senderId: 'bot',
          textContent: 'answer',
          timestamp: repliedAt,
        ),
      );

      final messages = await repository.getMessagesForChat(chatId);
      expect(
        messages.map((message) => message.serverMessageId),
        ['message-2', 'message-1'],
      );
      expect(
        (await repository.getMessagesByServerIds(['message-1']))
            .single
            .timestamp
            .toUtc(),
        sentAt,
      );
    });
  });
}
