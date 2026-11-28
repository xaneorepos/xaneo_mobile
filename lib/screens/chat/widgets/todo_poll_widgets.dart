import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../l10n/structured_message_strings.dart';
import '../../../models/chat/poll_draft.dart';
import '../../../models/chat/structured_message_delivery.dart';
import '../../../widgets/common/avatar_widget.dart';
import '../../../widgets/xb_todos.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:drift/drift.dart' hide Column;
import '../../../services/database/app_database.dart';
import '../../../services/chat/chat_local_repository.dart';
import '../../../styles/app_styles.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../../widgets/common/custom_toast.dart';

class TodoListWidget extends StatefulWidget {
  static const double preferredWidth = 250;

  final Message message;
  final Dio dio;
  final String? selfId;
  final LocalChatRepository localChatRepo;
  final VoidCallback onStateChanged;
  final Color? foregroundColor;

  const TodoListWidget({
    super.key,
    required this.message,
    required this.dio,
    required this.selfId,
    required this.localChatRepo,
    required this.onStateChanged,
    this.foregroundColor,
  });

  @override
  State<TodoListWidget> createState() => _TodoListWidgetState();
}

class _TodoListWidgetState extends State<TodoListWidget> {
  ({Message message, int index, bool completed})? _pendingCompletion;

  Message get message => widget.message;
  String? get selfId => widget.selfId;

  @override
  Widget build(BuildContext context) {
    final foreground = widget.foregroundColor ?? context.xaneoTextPrimary;
    final muted = foreground.withValues(alpha: 0.5);
    String title =
        (AppLocalizations.of(context)?.spisokZadach_1852 ?? 'Fallback');
    List<dynamic> items = [];

    // Parse todo list structure from decrypted textContent
    try {
      final parsed = jsonDecode(message.textContent);
      if (parsed is Map) {
        title = parsed['title']?.toString() ??
            (AppLocalizations.of(context)?.spisokZadach_1852 ?? 'Fallback');
        items = parsed['items'] as List<dynamic>? ?? [];
      }
    } catch (_) {}

    final completionStatus = xbTodoMap(message.completionStatus);
    final pending = _pendingCompletion;
    if (pending != null &&
        pending.message.messageId == message.messageId &&
        pending.message.textContent == message.textContent) {
      completionStatus[pending.index.toString()] = pending.completed;
    }

    final serverAssignments =
        xbTodoMap(message.messageData)['_server_todo_assignees'];
    final assignees = xbTodoMap(serverAssignments);
    final groups = xbTodoGroups(assignees, items.length, selfId);

    return Container(
      width: TodoListWidget.preferredWidth,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Row(
            children: [
              FaIcon(
                FontAwesomeIcons.clipboardList,
                size: 16,
                color: foreground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    fontFamily: null,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final group in groups.entries) ...[
            if (assignees.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  group.key == null
                      ? structuredMessageText(context, 'todoDelegation.anyone')
                      : xbTodoLabel(
                          items[group.value.first], group.key!, selfId),
                  style: TextStyle(
                      color: muted, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ...group.value.map((index) {
              final item = items[index];
              final itemText = item is Map
                  ? item['text']?.toString() ?? ''
                  : item.toString();
              final status = completionStatus[index.toString()];
              final isCompleted = status == true ||
                  (status is Map && status.values.contains(true));
              final assignee = group.key;
              final awaitingAssignments = serverAssignments is! Map &&
                  item is Map &&
                  item['assignee_id'] != null;
              final canCheck = !awaitingAssignments &&
                  (assignee == null || assignee.toString() == selfId);

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: GestureDetector(
                  onTap: pending != null ||
                          isPendingStructuredMessage(message.serverMessageId)
                      ? null
                      : canCheck
                          ? () => _toggleItem(context, index, isCompleted)
                          : () => CustomToast.show(
                                context,
                                structuredMessageText(
                                    context, 'todoDelegation.assigneeOnly'),
                                type: ToastType.warning,
                              ),
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Premium Custom Animated Checkbox
                      AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        curve: Curves.easeInOut,
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isCompleted ? foreground : Colors.transparent,
                          border: Border.all(
                            color: isCompleted ? foreground : muted,
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: AnimatedScale(
                            scale: isCompleted ? 1.0 : 0.0,
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 150),
                            child: Icon(
                              Icons.check,
                              color: Theme.of(context).scaffoldBackgroundColor,
                              size: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Item text (strike-through when completed)
                      Expanded(
                        child: Text(
                          itemText,
                          style: TextStyle(
                            color:
                                isCompleted || !canCheck ? muted : foreground,
                            fontSize: 13.5,
                            decoration:
                                isCompleted ? TextDecoration.lineThrough : null,
                            decorationColor: muted,
                            fontFamily: null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Future<void> _toggleItem(
      BuildContext context, int index, bool currentCompleted) async {
    final sentMessage = message;
    final todoId = sentMessage.messageId;
    if (todoId == null || todoId.isEmpty || _pendingCompletion != null) return;
    final completed = !currentCompleted;
    setState(() => _pendingCompletion = (
          message: sentMessage,
          index: index,
          completed: completed,
        ));
    try {
      final result = await updateXbTodo(widget.dio, todoId, index, completed);
      final returnedStatus = xbTodoMap(result['completion_status']);
      await widget.localChatRepo.updateStructuredMessage(
        todoId,
        chatId: sentMessage.chatId,
        expectedContent: sentMessage.textContent,
        update: (fresh) {
          final itemKey = index.toString();
          final currentStatus = xbTodoMap(fresh.completionStatus);
          final statusChanged =
              fresh.completionStatus != sentMessage.completionStatus;
          final status = statusChanged
              ? (currentStatus..[itemKey] = returnedStatus[itemKey] ?? false)
              : returnedStatus;
          final assignees = xbTodoMap(fresh.messageData);
          final sentMetadata = xbTodoMap(sentMessage.messageData);
          final assignmentsUnchanged =
              jsonEncode(assignees['_server_todo_assignees']) ==
                  jsonEncode(sentMetadata['_server_todo_assignees']);
          return todoCompletionUpdate(
            fresh,
            status,
            assignmentsUnchanged ? result['todo_assignees'] : null,
          );
        },
      );
      if (mounted) widget.onStateChanged();
    } catch (_) {
      if (context.mounted) {
        CustomToast.show(
          context,
          structuredMessageText(context, 'todoDelegation.requestError'),
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _pendingCompletion = null);
    }
  }
}

MessagesCompanion todoCompletionUpdate(
  Message message,
  Map<String, dynamic> status,
  Object? assignees,
) {
  final metadata = xbTodoMap(message.messageData);
  if (assignees is Map) metadata['_server_todo_assignees'] = assignees;
  return MessagesCompanion(
    completionStatus: Value(jsonEncode(status)),
    messageData:
        assignees is Map ? Value(jsonEncode(metadata)) : const Value.absent(),
  );
}

MessagesCompanion pollStateUpdate(
  Message message,
  Map<String, dynamic> state, {
  required bool ownVote,
}) {
  final metadata = xbTodoMap(message.messageData);
  metadata['_server_poll_state'] = pollStateMetadata(state);
  final selection = state['selected_options'];
  final counts = state['votes_by_option'];
  return MessagesCompanion(
    messageData: Value(jsonEncode(metadata)),
    votesByOption:
        counts is Map ? Value(jsonEncode(counts)) : const Value.absent(),
    userVotes: ownVote && selection is List
        ? Value(jsonEncode(selection))
        : const Value.absent(),
  );
}

class PollWidget extends StatefulWidget {
  static const double preferredWidth = 250;

  const PollWidget({
    super.key,
    required this.message,
    required this.dio,
    required this.localChatRepo,
    this.foregroundColor,
  });

  final Message message;
  final Dio dio;
  final LocalChatRepository localChatRepo;
  final Color? foregroundColor;

  @override
  State<PollWidget> createState() => _PollWidgetState();
}

class _PollWidgetState extends State<PollWidget> {
  Set<String>? _draft;
  Set<String>? _pendingVote;

  Message get _message => widget.message;

  String _text(String key) => structuredMessageText(context, key);

  @override
  void didUpdateWidget(PollWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.messageId != _message.messageId ||
        oldWidget.message.textContent != _message.textContent) {
      _draft = null;
      _pendingVote = null;
    }
  }

  Set<String> _selected(String? encoded) {
    if (encoded == null) return {};
    try {
      final decoded = jsonDecode(encoded);
      return decoded is List ? decoded.map((id) => id.toString()).toSet() : {};
    } on FormatException {
      return {};
    }
  }

  String _serverOptionId(String id, Map counts, bool hasServerState) {
    if (!hasServerState || counts.containsKey(id) || !id.startsWith('opt_')) {
      return id;
    }
    final legacyIndex = int.tryParse(id.substring(4));
    return legacyIndex == null ? id : legacyIndex.toString();
  }

  @override
  Widget build(BuildContext context) {
    final foreground = widget.foregroundColor ?? context.xaneoTextPrimary;
    final muted = foreground.withValues(alpha: 0.6);
    final state =
        xbTodoMap(xbTodoMap(_message.messageData)['_server_poll_state']);
    final poll =
        PollDraft.fromContent(xbTodoMap(_message.textContent), state: state);
    final counts = xbTodoMap(_message.votesByOption);
    final recent = poll.isAnonymous
        ? <String, dynamic>{}
        : xbTodoMap(state['recent_voters']);
    final current = _selected(_message.userVotes);
    final pending = _pendingVote;
    final selected = pending ?? _draft ?? current;
    if (pending != null) _adjustVoteCounts(counts, current, pending);
    final total =
        counts.values.fold<int>(0, (sum, count) => sum + (_count(count)));
    final quiz = poll.mode == PollMode.quiz;
    final answered = quiz && current.isNotEmpty;
    final closed = state['is_closed'] == true;
    final canVote = !answered &&
        !closed &&
        pending == null &&
        !isPendingStructuredMessage(_message.serverMessageId);
    final canConfirm =
        poll.requiresConfirmation && !setEquals(selected, current);
    final correctId = poll.correctOptionId == null
        ? null
        : _serverOptionId(poll.correctOptionId!, counts, state.isNotEmpty);

    return Container(
      width: PollWidget.preferredWidth,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            poll.question.isEmpty
                ? AppLocalizations.of(context)?.opros_9f36 ?? 'Poll'
                : poll.question,
            style: TextStyle(
                color: foreground, fontSize: 15.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            [
              _text('pollModal.${poll.mode.name}'),
              _text(poll.isAnonymous ? 'poll.anonymous' : 'poll.public'),
              if (closed) _text('poll.closed'),
            ].join(' · '),
            style: TextStyle(color: muted, fontSize: 11),
          ),
          const SizedBox(height: 8),
          for (final option in poll.options)
            _option(
              option: option,
              id: _serverOptionId(option.id, counts, state.isNotEmpty),
              selected: selected,
              counts: counts,
              recent: recent,
              total: total,
              correctId: answered ? correctId : null,
              showResult: !quiz || answered || closed,
              canVote: canVote,
              foreground: foreground,
              onToggle: (id) {
                if (poll.requiresConfirmation) {
                  final next = Set<String>.of(selected);
                  final remove = next.remove(id);
                  if (!remove) {
                    if (poll.mode != PollMode.multiple) next.clear();
                    next.add(id);
                  }
                  setState(() => _draft = next);
                } else {
                  final next = current.contains(id)
                      ? (Set<String>.of(current)..remove(id))
                      : poll.mode == PollMode.multiple
                          ? {...current, id}
                          : {id};
                  _vote(next, optionId: id, remove: current.contains(id));
                }
              },
            ),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            child: canConfirm
                ? TextButton(
                    onPressed: canVote && (!quiz || selected.isNotEmpty)
                        ? () => _vote(selected)
                        : null,
                    child: Text(_text('poll.confirm')),
                  )
                : const SizedBox.shrink(),
          ),
          if (answered && correctId != null) ...[
            const SizedBox(height: 5),
            Text(
              _text(current.contains(correctId)
                  ? 'poll.correct'
                  : 'poll.incorrect'),
              style: TextStyle(color: foreground, fontWeight: FontWeight.w600),
            ),
            if (poll.explanation.isNotEmpty)
              Text(poll.explanation, style: TextStyle(color: muted)),
          ],
          const SizedBox(height: 5),
          Text(
            _text('poll.responses').replaceAll('{count}', '$total'),
            style: TextStyle(color: muted, fontSize: 11),
          ),
        ],
      ),
    );
  }

  int _count(dynamic count) => int.tryParse(count?.toString() ?? '') ?? 0;

  Widget _option({
    required PollOption option,
    required String id,
    required Set<String> selected,
    required Map<String, dynamic> counts,
    required Map<String, dynamic> recent,
    required int total,
    required String? correctId,
    required bool showResult,
    required bool canVote,
    required Color foreground,
    required ValueChanged<String> onToggle,
  }) {
    final percent = showResult && total > 0 ? _count(counts[id]) / total : 0.0;
    final checked = selected.contains(id);
    final correct = correctId == id;
    final optionVoters = recent[id];
    final voters = showResult && optionVoters is List
        ? optionVoters.whereType<Map>().take(3)
        : <Map>[];
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250);
    final statusColor = correct ? const Color(0xFF4ADE80) : foreground;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Semantics(
        selected: checked,
        button: true,
        child: InkWell(
          onTap: canVote ? () => onToggle(id) : null,
          borderRadius: BorderRadius.circular(8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedFractionallySizedBox(
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      widthFactor: percent.clamp(0.0, 1.0),
                      child: ColoredBox(
                          color: statusColor.withValues(
                              alpha: checked || correct ? 0.2 : 0.08)),
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: statusColor.withValues(
                            alpha: checked || correct ? 0.5 : 0.15)),
                  ),
                  child: Row(
                    children: [
                      if (checked || correct) ...[
                        Icon(Icons.check_circle_rounded,
                            color: statusColor, size: 14),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                          child: Text(option.text,
                              style: TextStyle(
                                  color: foreground, fontSize: 13.5))),
                      if (voters.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        _recentVoters(voters.toList()),
                      ],
                      if (showResult) ...[
                        const SizedBox(width: 5),
                        Text('${(percent * 100).round()}%',
                            style: TextStyle(color: foreground, fontSize: 12)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _recentVoters(List<Map> voters) {
    String name(Map voter) {
      if (voter['is_deleted'] == true) return _text('poll.deletedVoter');
      final display = (voter['first_name'] ?? '').toString().trim();
      final username = (voter['username'] ?? '').toString().trim();
      return display.isNotEmpty
          ? display
          : username.isNotEmpty
              ? username
              : _text('poll.participant');
    }

    return Tooltip(
      message: voters.map(name).join(', '),
      child: SizedBox(
        width: 22 + (voters.length - 1) * 14,
        height: 22,
        child: Stack(
          children: [
            for (var index = voters.length - 1; index >= 0; index--)
              PositionedDirectional(
                start: index * 14.0,
                child: AvatarWidget(
                  username: name(voters[index]),
                  avatar: voters[index]['is_deleted'] == true
                      ? null
                      : voters[index]['avatar_url']?.toString(),
                  size: 22,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _adjustVoteCounts(
      Map<String, dynamic> counts, Set<String> previous, Set<String> next) {
    for (final id in previous.difference(next)) {
      counts[id] = (_count(counts[id]) - 1).clamp(0, 999999);
    }
    for (final id in next.difference(previous)) {
      counts[id] = _count(counts[id]) + 1;
    }
  }

  Future<void> _vote(
    Set<String> next, {
    String? optionId,
    bool remove = false,
  }) async {
    final message = _message;
    final id = message.messageId;
    if (id == null || _pendingVote != null) return;
    setState(() => _pendingVote = next);
    try {
      final response = await widget.dio.postUri(
        Uri.parse(widget.dio.options.baseUrl).resolve('/api/v1/poll-vote/'),
        data: {
          'poll_message_id': id,
          if (optionId == null) ...{
            'confirmed': true,
            'option_ids': next.toList(),
          } else ...{
            'option_id': optionId,
            'remove_vote': remove,
          },
        },
      );
      final result = xbTodoMap(response.data);
      final state = xbTodoMap(result['poll_state']);
      if (result['success'] != true) throw StateError('Vote was rejected');
      await widget.localChatRepo.updateStructuredMessage(
        id,
        chatId: message.chatId,
        expectedContent: message.textContent,
        update: (fresh) {
          final current = _selected(fresh.userVotes);
          if (state.isNotEmpty) {
            // An own-vote event can reach SQLite before the HTTP response.
            if (fresh.userVotes != message.userVotes &&
                setEquals(current, next)) {
              return null;
            }
            return pollStateUpdate(fresh, state, ownVote: true);
          }
          if (optionId == null || setEquals(current, next)) return null;
          final votes = xbTodoMap(fresh.votesByOption);
          _adjustVoteCounts(votes, current, next);
          return MessagesCompanion(
            userVotes: Value(jsonEncode(next.toList())),
            votesByOption: Value(jsonEncode(votes)),
          );
        },
      );
      if (mounted && identical(_pendingVote, next)) {
        setState(() => _draft = null);
      }
    } catch (_) {
      if (mounted && identical(_pendingVote, next)) {
        CustomToast.show(context, _text('poll.voteError'),
            type: ToastType.error);
      }
    } finally {
      if (mounted && identical(_pendingVote, next)) {
        setState(() => _pendingVote = null);
      }
    }
  }
}
