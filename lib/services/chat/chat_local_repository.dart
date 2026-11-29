import '../../models/chat/channel_discussion_metadata.dart';
import '../../models/chat/channel_settings_access.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:drift/drift.dart';
import '../../models/chat/chat_model.dart';
import '../../models/chat/structured_message_delivery.dart';
import '../database/app_database.dart';

class LocalChatRepository {
  final AppDatabase _db;
  final String? userId;
  final String? storageScope;
  final _settingsQueue = <String, Future<void>>{};
  final _settingsRevisions = <String, int>{};
  final _archiveActions = <String, Object>{};
  final _readThroughByChat = <String, DateTime>{};
  int _settingsRevision = 0;

  int get chatSettingsRevision => _settingsRevision;

  LocalChatRepository(this._db, {this.userId, this.storageScope});

  // A positive grant from disk may survive a role change in another client.
  final _channelPostingPermissions = <String, bool>{};

  bool canPostToChannel(String chatId) =>
      _channelPostingPermissions[chatId] == true;

  void setChannelPostingPermission(String chatId, bool allowed) {
    _channelPostingPermissions[chatId] = allowed;
  }

  final _channelSettingsAccess = <String, ChannelSettingsAccess>{};

  ChannelSettingsAccess channelSettingsAccess(String chatId) =>
      _channelSettingsAccess[chatId] ?? const ChannelSettingsAccess();

  void setChannelSettingsAccess(String chatId, ChannelSettingsAccess access) {
    _channelSettingsAccess[chatId] = access;
  }

  AppDatabase get database => _db;

  /// Освобождает ресурсы базы данных
  Future<void> dispose() async {
    await _db.close();
  }

  /// Получение всех чатов в виде потока (Stream) для реактивного UI, уже преобразованных в ChatModel.
  Stream<List<ChatModel>> watchAllChats() {
    return (_db.select(_db.chats)
          ..where((c) => c.isArchived.equals(false))
          ..orderBy([(c) => OrderingTerm.desc(c.lastMessageTime)]))
        .watch()
        .map((rows) => rows.map(_mapChatToModel).where((chat) {
              if (chat.isGroup || chat.isChannel) {
                return chat.otherUser?['is_member'] != false;
              }
              return true;
            }).toList());
  }

  /// Получение архивных чатов в виде потока (Stream)
  Stream<List<ChatModel>> watchArchivedChats() {
    return (_db.select(_db.chats)
          ..where((c) => c.isArchived.equals(true))
          ..orderBy([(c) => OrderingTerm.desc(c.lastMessageTime)]))
        .watch()
        .map((rows) => rows.map(_mapChatToModel).where((chat) {
              if (chat.isGroup || chat.isChannel) {
                return chat.otherUser?['is_member'] != false;
              }
              return true;
            }).toList());
  }

  Future<T> _queueChatSettings<T>(
    String id,
    Future<T> Function() operation,
  ) {
    final previous = _settingsQueue[id] ?? Future<void>.value();
    _settingsRevisions[id] = ++_settingsRevision;
    final result = previous.then((_) => operation());
    late final Future<void> tail;
    tail = result
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() {
      // Snapshots fetched while a request was pending can still be stale
      // when they reach SQLite after the request completes.
      _settingsRevisions[id] = ++_settingsRevision;
      if (identical(_settingsQueue[id], tail)) _settingsQueue.remove(id);
    });
    _settingsQueue[id] = tail;
    return result;
  }

  Future<bool> setChatArchived(
    String id,
    bool archived, {
    required Future<bool> Function(bool) sync,
    void Function(Future<bool> Function() undo)? onLocalCommit,
    bool optimistic = true,
  }) =>
      _setChatArchived(id, archived,
          sync: sync, onLocalCommit: onLocalCommit, optimistic: optimistic);

  Future<bool> _setChatArchived(
    String id,
    bool archived, {
    required Future<bool> Function(bool) sync,
    void Function(Future<bool> Function() undo)? onLocalCommit,
    bool optimistic = true,
    Object? expectedAction,
  }) =>
      _queueChatSettings(id, () async {
        if (expectedAction != null && _archiveActions[id] != expectedAction) {
          return true;
        }
        final action = Object();
        if (!optimistic && !await sync(archived)) return false;
        final previous = await _db.transaction(() async {
          final row = await _findChat(id);
          if (row == null || row.isArchived == archived) return row;
          await _writeArchive(row, archived, archived ? DateTime.now() : null,
              pinned: archived ? false : null, muted: archived ? true : null);
          return row;
        });
        if (previous == null || previous.isArchived == archived) return true;

        // The toast belongs to this particular mutation, even if it stays
        // visible while another screen issues a newer archive request.
        if (onLocalCommit == null) {
          _archiveActions.remove(id);
        } else {
          _archiveActions[id] = action;
        }
        if (!optimistic) return true;

        var success = false;
        try {
          onLocalCommit?.call(() => _setChatArchived(id, !archived,
              sync: sync, expectedAction: action));
          success = await sync(archived);
          return success;
        } finally {
          if (!success) {
            _archiveActions.remove(id);
            await _db.transaction(() async {
              final row = await _findChat(id);
              if (row == null || row.id != previous.id) return;
              final settings = _readChatMetadata(previous.otherUserJson);
              await _writeArchive(
                row,
                previous.isArchived,
                previous.archivedAt,
                pinned: archived ? settings['_chat_is_pinned'] == true : null,
                muted: archived ? settings['_chat_is_muted'] == true : null,
              );
            });
          }
        }
      });

  Future<Chat?> _findChat(String id) =>
      (_db.select(_db.chats)..where((chat) => chat.serverChatId.equals(id)))
          .getSingleOrNull();

  Future<void> _writeArchive(
    Chat row,
    bool archived,
    DateTime? archivedAt, {
    bool? pinned,
    bool? muted,
  }) async {
    await (_db.update(_db.chats)..where((chat) => chat.id.equals(row.id)))
        .write(ChatsCompanion(
      isArchived: Value(archived),
      archivedAt: Value(archivedAt),
      otherUserJson: _settingsMetadata(row, isPinned: pinned, isMuted: muted),
    ));
  }

  /// Получение сообщений конкретного чата в виде потока
  Stream<List<Message>> watchMessagesForChat(int chatId) {
    return (_db.select(_db.messages)
          ..where((m) => m.chatId.equals(chatId))
          ..orderBy([
            (m) => OrderingTerm.desc(m.timestamp),
            (m) => OrderingTerm.desc(m.id),
          ]))
        .watch();
  }

  /// Получение списка сообщений для конкретного чата (будущее/Future)
  Future<List<Message>> getMessagesForChat(int chatId) {
    return (_db.select(_db.messages)
          ..where((m) => m.chatId.equals(chatId))
          ..orderBy([
            (m) => OrderingTerm.desc(m.timestamp),
            (m) => OrderingTerm.desc(m.id),
          ]))
        .get();
  }

  /// Получение сообщений конкретного чата по его строковому serverChatId с возможностью лимита
  Stream<List<Message>> watchMessagesForServerChat(String serverChatId,
      {int? limit}) {
    final query = _db.select(_db.messages).join(
        [innerJoin(_db.chats, _db.chats.id.equalsExp(_db.messages.chatId))])
      ..where(_db.chats.serverChatId.equals(serverChatId))
      ..orderBy([
        OrderingTerm.desc(_db.messages.timestamp),
        OrderingTerm.desc(_db.messages.id),
      ]);

    if (limit != null) {
      query.limit(limit);
    }

    return query.watch().map((rows) {
      return rows.map((row) => row.readTable(_db.messages)).toList();
    });
  }

  /// Получение локального числового ID чата по его строковому serverChatId
  Future<int?> getLocalChatId(String serverChatId) async {
    final row = await (_db.select(_db.chats)
          ..where((c) => c.serverChatId.equals(serverChatId)))
        .getSingleOrNull();
    return row?.id;
  }

  Future<ChatModel?> getChatByServerId(String serverChatId) async {
    final row = await (_db.select(_db.chats)
          ..where((c) => c.serverChatId.equals(serverChatId)))
        .getSingleOrNull();

    if (row == null) return null;
    return _mapChatToModel(row);
  }

  Future<List<ChatModel>> getAllChats() async {
    final rows = await _db.select(_db.chats).get();
    return rows.map(_mapChatToModel).toList();
  }

  Future<int> deleteChatByServerId(String serverChatId) {
    return _db.transaction(() async {
      final chat = await (_db.select(_db.chats)
            ..where((c) => c.serverChatId.equals(serverChatId)))
          .getSingleOrNull();
      if (chat == null) return 0;

      _archiveActions.remove(serverChatId);
      _readThroughByChat.remove(serverChatId);
      await (_db.delete(_db.messages)
            ..where((message) => message.chatId.equals(chat.id)))
          .go();
      return (_db.delete(_db.chats)..where((row) => row.id.equals(chat.id)))
          .go();
    });
  }

  /// Удаление всех сообщений чата из локальной БД
  Future<int> deleteMessagesForChat(int chatId) {
    return (_db.delete(_db.messages)..where((m) => m.chatId.equals(chatId)))
        .go();
  }

  Future<bool> setChatSettings(
    String serverChatId, {
    bool? isPinned,
    bool? isMuted,
    required Future<bool> Function() sync,
  }) =>
      _queueChatSettings(serverChatId, () async {
        if (!await sync()) return false;
        await _db.transaction(() async {
          final row = await _findChat(serverChatId);
          if (row == null) return;
          await (_db.update(_db.chats)..where((chat) => chat.id.equals(row.id)))
              .write(ChatsCompanion(
            otherUserJson:
                _settingsMetadata(row, isPinned: isPinned, isMuted: isMuted),
          ));
        });
        return true;
      });

  Map<String, dynamic> _readChatMetadata(String? rawMetadata) {
    if (rawMetadata != null && rawMetadata.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawMetadata);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return {};
  }

  Value<String?> _settingsMetadata(Chat row, {bool? isPinned, bool? isMuted}) {
    if (isPinned == null && isMuted == null) return const Value.absent();
    final metadata = _readChatMetadata(row.otherUserJson);
    if (isPinned != null) metadata['_chat_is_pinned'] = isPinned;
    if (isMuted != null) metadata['_chat_is_muted'] = isMuted;
    return Value(jsonEncode(metadata));
  }

  Future<void> clearHistoryByServerChatId(String serverChatId) async {
    await _db.transaction(() async {
      final row = await (_db.select(_db.chats)
            ..where((chat) => chat.serverChatId.equals(serverChatId)))
          .getSingleOrNull();
      if (row == null) return;
      await deleteMessagesForChat(row.id);
      await (_db.update(_db.chats)..where((chat) => chat.id.equals(row.id)))
          .write(
        const ChatsCompanion(
          lastMessage: Value(null),
          lastMessageTime: Value(null),
          lastMessageType: Value(null),
          unreadCount: Value(0),
        ),
      );
    });
  }

  /// Удаление одного сообщения по серверному ID (например, temp-сообщения
  /// оптимистичной отправки при сверке с эхом сервера)
  Future<int> deleteMessageByServerId(String serverMessageId) {
    return (_db.delete(_db.messages)
          ..where((m) => m.serverMessageId.equals(serverMessageId)))
        .go();
  }

  /// Обновление существующего pending-сообщения данными сервера
  /// без пересоздания локальной записи.
  Future<int> updateMessageServerId(
    String tempServerId,
    String newServerId, {
    String? fileUrl,
    String? messageType,
    DateTime? timestamp,
    Value<String?> messageData = const Value.absent(),
  }) {
    return (_db.update(_db.messages)
          ..where((m) => m.serverMessageId.equals(tempServerId)))
        .write(MessagesCompanion(
      serverMessageId: Value(newServerId),
      fileUrl: fileUrl != null ? Value(fileUrl) : const Value.absent(),
      messageType:
          messageType != null ? Value(messageType) : const Value.absent(),
      timestamp: timestamp != null ? Value(timestamp) : const Value.absent(),
      messageData: messageData,
    ));
  }

  /// Пакетное сохранение чатов из API в локальную БД
  Future<void> saveChatsBatch(List<ChatModel> chatModels) async {
    await _db.transaction(() async {
      for (final chatModel in chatModels) {
        await _upsertChat(chatModel);
      }
    });
  }

  /// Применяет полный снимок списка чатов с сервера.
  ///
  /// В отличие от [saveChatsBatch], удаляет локальные чаты, которых больше нет
  /// в серверном списке. Сообщения удаляются первыми, чтобы не оставлять
  /// сиротские строки и не нарушать foreign key constraint.
  Future<void> syncChatsSnapshot(
    List<ChatModel> chatModels, {
    int? settingsRevision,
  }) async {
    final snapshotById = <String, ChatModel>{
      for (final chat in chatModels)
        if (chat.id.isNotEmpty) chat.id: chat,
    };

    for (final chat in snapshotById.values) {
      if (chat.isChannel && chat.raw['settings_access'] is Map) {
        setChannelSettingsAccess(chat.id, ChannelSettingsAccess.fromApi(chat.raw));
      }
      final allowed = chat.raw['can_post'];
      if (chat.isChannel && allowed is bool) {
        setChannelPostingPermission(chat.id, allowed);
      }
    }

    await _db.transaction(() async {
      for (final chat in snapshotById.values) {
        await _upsertChat(chat,
            authoritative: true, settingsRevision: settingsRevision);
      }

      final localChats = await _db.select(_db.chats).get();
      final staleChats = localChats
          .where((chat) => !snapshotById.containsKey(chat.serverChatId))
          .toList();

      for (final staleChat in staleChats) {
        if (_hasNewerSettings(staleChat.serverChatId, settingsRevision)) {
          continue;
        }
        final countExpr = _db.messages.id.count();
        final row = await (_db.selectOnly(_db.messages)
              ..addColumns([countExpr])
              ..where(_db.messages.chatId.equals(staleChat.id)))
            .getSingle();
        final count = row.read(countExpr) ?? 0;
        if (count > 0) {
          // Не удаляем чат, если в локальной базе уже есть отправленные/полученные сообщения
          continue;
        }
        await (_db.delete(_db.messages)
              ..where((message) => message.chatId.equals(staleChat.id)))
            .go();
        if (_hasNewerSettings(staleChat.serverChatId, settingsRevision)) {
          continue;
        }
        _archiveActions.remove(staleChat.serverChatId);
        _readThroughByChat.remove(staleChat.serverChatId);
        await (_db.delete(_db.chats)
              ..where((chat) => chat.id.equals(staleChat.id)))
            .go();
      }
    });
  }

  /// Обновляет данные чата от локального события, сохраняя актуальные настройки.
  Future<int> saveChat(ChatModel chatModel) {
    return _db.transaction(() => _upsertChat(chatModel, keepSettings: true));
  }

  /// Сохранение сообщения
  Future<int> saveMessage(MessagesCompanion message) {
    return _db.into(_db.messages).insert(
          message,
          onConflict: DoUpdate(
            (old) => message,
            target: [_db.messages.serverMessageId],
          ),
        );
  }

  /// Replaces a pending poll or to-do with its server row. If history or the
  /// socket has already written the server row, only remove the local duplicate.
  Future<bool> confirmPendingStructuredMessage(
    String pendingId,
    MessagesCompanion confirmed, {
    required bool keepPendingText,
  }) {
    return _db.transaction(() async {
      final pending = await (_db.select(_db.messages)
            ..where((m) =>
                m.serverMessageId.equals(pendingId) &
                m.chatId.equals(confirmed.chatId.value) &
                m.messageType.equals(confirmed.messageType.value!)))
          .getSingleOrNull();
      if (pending == null) return false;

      final existing =
          await getMessagesByServerIds([confirmed.serverMessageId.value]);
      if (existing.isNotEmpty) {
        await deleteMessageByServerId(pendingId);
      } else {
        final update = keepPendingText
            ? confirmed.copyWith(textContent: Value(pending.textContent))
            : confirmed;
        await (_db.update(_db.messages)..where((m) => m.id.equals(pending.id)))
            .write(update);
      }
      return true;
    });
  }

  /// Пакетное сохранение сообщений (полезно при загрузке истории)
  Future<void> saveMessagesBatch(List<MessagesCompanion> messages) async {
    if (messages.isEmpty) return;
    await _db.batch((batch) {
      for (final msg in messages) {
        batch.insert(
          _db.messages,
          msg,
          onConflict: DoUpdate(
            (old) => msg,
            target: [_db.messages.serverMessageId],
          ),
        );
      }
    });
  }

  /// Очищает только действительно невалидные fileUrl, совпавшие с текстом.
  ///
  /// Валидное E2EE-вложение тоже может хранить один и тот же JSON в textContent
  /// и fileUrl. Массовый UPDATE здесь удалял настоящие фото при каждом входе в
  /// чат, после чего фоновая синхронизация добавляла их обратно.
  Future<void> cleanupFakeFileMessages(int chatId) async {
    final candidates = await (_db.select(_db.messages)
          ..where((tbl) => tbl.chatId.equals(chatId))
          ..where((tbl) => tbl.fileUrl.isNotNull())
          ..where((tbl) => tbl.fileUrl.equalsExp(tbl.textContent)))
        .get();

    for (final message in candidates) {
      if (_isValidCachedAttachment(message.fileUrl, message.messageType)) {
        continue;
      }
      await (_db.update(_db.messages)
            ..where((tbl) => tbl.id.equals(message.id)))
          .write(const MessagesCompanion(fileUrl: Value(null)));
    }

    // Восстанавливаем вложения, которые старая версия этой очистки уже успела
    // занулить. Это выполняется до показа локальной истории, поэтому фото не
    // появляется отдельным вторым кадром после сетевой синхронизации.
    final missingAttachments = await (_db.select(_db.messages)
          ..where((tbl) => tbl.chatId.equals(chatId))
          ..where((tbl) => tbl.fileUrl.isNull()))
        .get();
    for (final message in missingAttachments) {
      if (!_isValidCachedAttachment(message.textContent, message.messageType)) {
        continue;
      }
      await (_db.update(_db.messages)
            ..where((tbl) => tbl.id.equals(message.id)))
          .write(MessagesCompanion(fileUrl: Value(message.textContent)));
    }
  }

  bool _isValidCachedAttachment(String? raw, String? messageType) {
    if (raw == null || raw.isEmpty) return false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;

      final fileId = decoded['file_id']?.toString() ?? '';
      if (fileId.isNotEmpty) return true;

      final files = decoded['files'];
      if (files is List &&
          files.any((file) =>
              file is Map &&
              (file['file_id']?.toString().isNotEmpty ?? false))) {
        return true;
      }

      final type = decoded['type']?.toString();
      return type != null &&
          type == messageType &&
          const {'poll', 'todo_list', 'call'}.contains(type);
    } catch (_) {
      return false;
    }
  }

  /// Count cached messages for server history pagination.
  Future<int> getMessageCount(int chatId) async {
    final countExpr = _db.messages.id.count();
    final query = _db.selectOnly(_db.messages)
      ..addColumns([countExpr])
      ..where(_db.messages.chatId.equals(chatId) &
          _db.messages.serverMessageId
              .substr(1, pendingStructuredMessagePrefix.length)
              .equals(pendingStructuredMessagePrefix)
              .not());
    final row = await query.getSingle();
    return row.read(countExpr) ?? 0;
  }

  /// Получение списка сообщений по их серверным ID (для оптимизации расшифровки)
  Future<List<Message>> getMessagesByServerIds(List<String> serverIds) {
    if (serverIds.isEmpty) return Future.value([]);
    return (_db.select(_db.messages)
          ..where((m) => m.serverMessageId.isIn(serverIds)))
        .get();
  }

  /// Получение порядкового номера (индекса) сообщения по его serverMessageId при сортировке по времени убывания
  Future<int?> getMessageIndexByServerId(
      String serverChatId, String serverMessageId) async {
    final chatId = await getLocalChatId(serverChatId);
    if (chatId == null) return null;

    final targetMsg = await getMessagesByServerIds([serverMessageId]);
    if (targetMsg.isEmpty) return null;
    final target = targetMsg.first;

    final query = _db.select(_db.messages)
      ..where((m) => m.chatId.equals(chatId))
      ..where((m) => m.timestamp.isBiggerOrEqualValue(target.timestamp));
    final list = await query.get();

    list.sort((a, b) {
      final cmp = b.timestamp.compareTo(a.timestamp);
      if (cmp != 0) return cmp;
      return b.id.compareTo(a.id);
    });

    final idx = list.indexWhere((m) => m.serverMessageId == serverMessageId);
    return idx == -1 ? null : idx;
  }

  /// Поиск сообщения в БД по его url или локальному пути
  Future<Message?> getMessageByFileUrlOrPath(String urlOrPath) async {
    String? fileId;
    if (urlOrPath.contains('/api/files/download/')) {
      final regExp = RegExp(r'/api/files/download/([^/]+)');
      final match = regExp.firstMatch(urlOrPath);
      if (match != null) {
        fileId = match.group(1);
      }
    }

    final query = _db.select(_db.messages)..where((m) => m.fileUrl.isNotNull());
    final allFileMsgs = await query.get();

    for (final msg in allFileMsgs) {
      if (msg.fileUrl == null) continue;
      try {
        final parsed = jsonDecode(msg.fileUrl!);
        if (parsed is Map) {
          if (fileId != null && parsed['file_id']?.toString() == fileId) {
            return msg;
          }
          if (parsed['file_id']?.toString() == urlOrPath) {
            return msg;
          }
          if (parsed['local_path']?.toString() == urlOrPath) {
            return msg;
          }
          if (parsed['file_url']?.toString() == urlOrPath) {
            return msg;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Получение сообщения по его messageId (UUID To-do/Poll)
  Future<Message?> getMessageByMessageId(String messageId) {
    return (_db.select(_db.messages)
          ..where((m) => m.messageId.equals(messageId)))
        .getSingleOrNull();
  }

  Future<void> updateStructuredMessage(
    String messageId, {
    required int chatId,
    String? expectedContent,
    required MessagesCompanion? Function(Message) update,
  }) {
    return _db.transaction(() async {
      final message = await getMessageByMessageId(messageId);
      if (message == null ||
          message.chatId != chatId ||
          (expectedContent != null && message.textContent != expectedContent)) {
        return;
      }
      final changes = update(message);
      if (changes == null) return;
      await (_db.update(_db.messages)..where((m) => m.id.equals(message.id)))
          .write(changes);
    });
  }

  /// Обновление сообщения (например, статуса To-Do или голосов в опросе)
  Future<void> updateMessageCompanion(MessagesCompanion companion) async {
    if (companion.id.present) {
      final id = companion.id.value;
      await (_db.update(_db.messages)..where((m) => m.id.equals(id)))
          .write(companion);
    } else if (companion.serverMessageId.present) {
      final serverId = companion.serverMessageId.value;
      await (_db.update(_db.messages)
            ..where((m) => m.serverMessageId.equals(serverId)))
          .write(companion);
    }
  }

  Future<void> markChatRead(String serverChatId,
      {List<String> ownSenderIds = const []}) {
    final openedAt = DateTime.now();
    return _db.transaction(() async {
      final chat = await _findChat(serverChatId);
      if (chat == null) return;
      final lastMessageTime = chat.lastMessageTime;
      final readThrough =
          lastMessageTime != null && lastMessageTime.isAfter(openedAt)
              ? lastMessageTime
              : openedAt;
      final previous = _readThroughByChat[serverChatId];
      if (previous == null || previous.isBefore(readThrough)) {
        _readThroughByChat[serverChatId] = readThrough;
      }
      if (chat.unreadCount != 0) {
        await (_db.update(_db.chats)..where((c) => c.id.equals(chat.id)))
            .write(const ChatsCompanion(unreadCount: Value(0)));
      }
      final incoming = _db.update(_db.messages)
        ..where((m) => m.chatId.equals(chat.id) & m.isRead.equals(false));
      if (ownSenderIds.isNotEmpty) {
        incoming.where((m) => m.senderId.isNotIn(ownSenderIds));
      }
      await incoming.write(const MessagesCompanion(isRead: Value(true)));
    });
  }

  /// Отметить сообщения в локальной базе данных как прочитанные
  Future<void> markMessagesAsReadInDb(int chatId,
      {List<String>? serverMessageIds}) async {
    int updatedCount = 0;
    if (serverMessageIds != null && serverMessageIds.isNotEmpty) {
      updatedCount = await (_db.update(_db.messages)
            ..where((m) => m.chatId.equals(chatId))
            ..where((m) => m.serverMessageId.isIn(serverMessageIds)))
          .write(const MessagesCompanion(isRead: Value(true)));
    } else {
      updatedCount = await (_db.update(_db.messages)
            ..where((m) => m.chatId.equals(chatId)))
          .write(const MessagesCompanion(isRead: Value(true)));
    }
    debugPrint('[READ_STATUS_LOG] marked $updatedCount local messages as read');
  }

  ChatModel _mapChatToModel(Chat row) {
    Map<String, dynamic>? otherUser;
    if (row.otherUserJson != null && row.otherUserJson!.isNotEmpty) {
      try {
        otherUser = jsonDecode(row.otherUserJson!) as Map<String, dynamic>;
      } catch (_) {}
    }
    final rawCallsEnabled = otherUser?['group_calls_enabled'];
    bool groupCallsEnabled = rawCallsEnabled != null
        ? (rawCallsEnabled == true ||
            rawCallsEnabled == 1 ||
            rawCallsEnabled == 'true')
        : true;

    return ChatModel(
      id: row.serverChatId,
      name: row.name,
      avatar: row.avatar,
      avatarGradient: row.avatarGradient,
      lastMessage: row.lastMessage,
      lastMessageTime: row.lastMessageTime,
      unreadCount: row.unreadCount,
      isGroup: row.isGroup,
      isChannel: row.isChannel,
      isPersonal: row.isPersonal,
      isFavorites: row.isFavorites,
      otherUser: otherUser,
      isEncrypted: row.isEncrypted,
      isArchived: row.isArchived,
      archivedAt: row.archivedAt,
      lastMessageType: row.lastMessageType,
      groupCallsEnabled: groupCallsEnabled,
      raw: {
        'is_pinned': otherUser?['_chat_is_pinned'] == true,
        'is_muted': otherUser?['_chat_is_muted'] == true,
      },
    );
  }

  ChatsCompanion _mapModelToCompanion(ChatModel model,
      {Chat? keepSettingsFrom}) {
    Map<String, dynamic> otherUserMap =
        Map<String, dynamic>.from(model.otherUser ?? {});
    otherUserMap['group_calls_enabled'] = model.groupCallsEnabled;
    otherUserMap['_chat_is_pinned'] = model.isPinned;
    otherUserMap['_chat_is_muted'] = model.isMuted;
    if (keepSettingsFrom != null) {
      final settings = _readChatMetadata(keepSettingsFrom.otherUserJson);
      otherUserMap['_chat_is_pinned'] = settings['_chat_is_pinned'] == true;
      otherUserMap['_chat_is_muted'] = settings['_chat_is_muted'] == true;
    }
    final otherUserJson = jsonEncode(otherUserMap);

    return ChatsCompanion(
      serverChatId: Value(model.id),
      name: Value(model.name),
      avatar: Value(model.avatar),
      avatarGradient: Value(model.avatarGradient),
      lastMessage: Value(model.lastMessage),
      lastMessageTime: Value(model.lastMessageTime),
      unreadCount: Value(model.unreadCount),
      isGroup: Value(model.isGroup),
      isChannel: Value(model.isChannel),
      isPersonal: Value(model.isPersonal),
      isFavorites: Value(model.isFavorites),
      otherUserJson: Value(otherUserJson),
      isEncrypted: Value(model.isEncrypted),
      isArchived: Value(keepSettingsFrom?.isArchived ?? model.isArchived),
      archivedAt: Value(keepSettingsFrom == null
          ? model.archivedAt
          : keepSettingsFrom.archivedAt),
      lastMessageType: Value(model.lastMessageType),
    );
  }

  Future<int> _upsertChat(
    ChatModel incoming, {
    bool authoritative = false,
    bool keepSettings = false,
    int? settingsRevision,
  }) async {
    final existing = await _findChat(incoming.id);

    final existingModel = existing == null ? null : _mapChatToModel(existing);
    var merged = existingModel == null
        ? incoming
        : authoritative
            ? _mergeAuthoritativeSnapshot(existingModel, incoming)
            : _mergeChat(existingModel, incoming);

    final readThrough = _readThroughByChat[incoming.id];
    final lastMessageTime = merged.lastMessageTime;
    // A delayed chat-list snapshot can still count messages already opened here.
    if (merged.unreadCount > 0 &&
        readThrough != null &&
        (lastMessageTime == null || !lastMessageTime.isAfter(readThrough))) {
      merged = merged.copyWith(unreadCount: 0);
    }

    if (existing == null) {
      return _db.into(_db.chats).insert(_mapModelToCompanion(merged));
    }

    final preserveSettings =
        keepSettings || _hasNewerSettings(incoming.id, settingsRevision);
    if (!preserveSettings && existing.isArchived != merged.isArchived) {
      _archiveActions.remove(incoming.id);
    }
    return (_db.update(_db.chats)..where((c) => c.id.equals(existing.id)))
        .write(_mapModelToCompanion(merged,
            keepSettingsFrom: preserveSettings ? existing : null));
  }

  bool _hasNewerSettings(String id, int? revision) =>
      _settingsQueue.containsKey(id) ||
      (revision != null && (_settingsRevisions[id] ?? 0) > revision);

  ChatModel _mergeAuthoritativeSnapshot(
    ChatModel existing,
    ChatModel incoming,
  ) {
    final existingTime = existing.lastMessageTime;
    final incomingTime = incoming.lastMessageTime;
    final keepNewerLocalPreview = existingTime != null &&
        (incomingTime == null || existingTime.isAfter(incomingTime));

    return ChatModel(
      id: incoming.id,
      name: incoming.name,
      avatar: incoming.avatar,
      avatarGradient: incoming.avatarGradient,
      lastMessage:
          keepNewerLocalPreview ? existing.lastMessage : incoming.lastMessage,
      lastMessageTime: keepNewerLocalPreview
          ? existing.lastMessageTime
          : incoming.lastMessageTime,
      unreadCount:
          keepNewerLocalPreview ? existing.unreadCount : incoming.unreadCount,
      isGroup: incoming.isGroup,
      isChannel: incoming.isChannel,
      isPersonal: incoming.isPersonal,
      isFavorites: incoming.isFavorites,
      otherUser: incoming.isChannel
          ? {
              ...channelDiscussionMetadata(existing.otherUser ?? {}),
              ...?incoming.otherUser,
              ...channelDiscussionMetadata(incoming.otherUser ?? {}),
            }
          : incoming.otherUser,
      isEncrypted:
          keepNewerLocalPreview ? existing.isEncrypted : incoming.isEncrypted,
      isArchived: incoming.isArchived,
      archivedAt: incoming.archivedAt,
      lastMessageType: keepNewerLocalPreview
          ? existing.lastMessageType
          : incoming.lastMessageType,
      groupCallsEnabled: incoming.groupCallsEnabled,
      raw: incoming.raw,
    );
  }

  ChatModel _mergeChat(ChatModel existing, ChatModel incoming) {
    final hasIncomingTime = incoming.lastMessageTime != null;
    final hasExistingTime = existing.lastMessageTime != null;

    bool incomingIsLatest;
    if (hasIncomingTime && hasExistingTime) {
      incomingIsLatest =
          !incoming.lastMessageTime!.isBefore(existing.lastMessageTime!);
    } else if (hasIncomingTime && !hasExistingTime) {
      incomingIsLatest = true;
    } else if (!hasIncomingTime && hasExistingTime) {
      incomingIsLatest = false;
    } else {
      // Если времени нет ни у кого, используем входящее значение как более актуальное.
      incomingIsLatest = true;
    }

    // Merge user_profiles from existing otherUser if incoming does not have them
    Map<String, dynamic>? mergedOtherUser;
    if (incoming.otherUser != null || existing.otherUser != null) {
      mergedOtherUser = {
        if (incoming.isChannel)
          ...channelDiscussionMetadata(existing.otherUser ?? {}),
        ...?incoming.otherUser,
        if (incoming.isChannel)
          ...channelDiscussionMetadata(incoming.otherUser ?? {}),
      };
      final existingProfiles = existing.otherUser?['user_profiles'];
      if (existingProfiles != null &&
          mergedOtherUser['user_profiles'] == null) {
        mergedOtherUser['user_profiles'] = existingProfiles;
      }
    }

    return ChatModel(
      id: incoming.id,
      name: incoming.name,
      avatar: incoming.avatar ?? existing.avatar,
      avatarGradient: incoming.avatarGradient ?? existing.avatarGradient,
      lastMessage:
          incomingIsLatest ? incoming.lastMessage : existing.lastMessage,
      lastMessageTime: incomingIsLatest
          ? incoming.lastMessageTime
          : existing.lastMessageTime,
      unreadCount: incoming.unreadCount,
      isGroup: incoming.isGroup,
      isChannel: incoming.isChannel,
      isPersonal: incoming.isPersonal,
      isFavorites: incoming.isFavorites,
      otherUser: mergedOtherUser,
      isEncrypted:
          incomingIsLatest ? incoming.isEncrypted : existing.isEncrypted,
      isArchived: incoming.isArchived,
      archivedAt: incoming.archivedAt ?? existing.archivedAt,
      lastMessageType: incomingIsLatest
          ? incoming.lastMessageType
          : existing.lastMessageType,
      groupCallsEnabled:
          incoming.groupCallsEnabled || existing.groupCallsEnabled,
    );
  }
}
