import '../../models/chat/channel_discussion_metadata.dart';
import '../../models/chat/channel_settings_access.dart';
import '../../config/feature_flags.dart';
import '../../widgets/xb_markdown_text.dart';
import '../../widgets/xb_markdown_composer.dart';
import '../../widgets/xb_reaction_picker.dart';
import '../../widgets/xb_personalization.dart';
import '../../widgets/xb_todos.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' show max, min, pi, Random;
import 'dart:ui';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';

import '../../config/app_config.dart';
import '../../models/chat/chat_model.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/video_thumbnail_widget.dart';
import '../../widgets/common/track_artwork.dart';
import '../../models/auth/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/appearance_provider.dart';
import '../../models/message_color_presets.dart';
import 'widgets/chat_composer_dock.dart';
import 'widgets/chat_message_timeline.dart';
import 'widgets/chat_scaffold.dart';
import 'widgets/chat_surfaces.dart';
import '../../services/auth/token_storage.dart';
import '../../services/api/api_client.dart';
import '../../services/chat/chat_local_repository.dart';
import '../../services/chat/chat_service.dart';
import '../../services/chat/chat_websocket_service.dart';
import '../../services/chat/group_channel_service.dart';
import '../../services/crypto/crypto_service.dart';
import '../../services/grpc_service.dart';
import '../../services/database/app_database.dart';
import '../../styles/app_styles.dart';
import '../../utils/audio_metadata.dart';
import '../../utils/message_links.dart';
import '../../services/scheduled_messages.dart';
import '../../services/xb_subscription_service.dart';
import '../../models/xb_subscription_status.dart';
import '../../l10n/xb_subscription_localizations.dart';
import '../../widgets/scheduled_messages_dialog.dart';
import '../../widgets/linked_message_text.dart';
import '../../controllers/draft_link_preview_controller.dart';
import '../../widgets/draft_link_preview_composer.dart';
import '../../utils/chat_name_localizer.dart';
import '../../utils/avatar_resolver.dart';
import 'chat_info_screen.dart';
import '../../widgets/common/chat_context_menu.dart';
import '../../widgets/common/base_custom_modal.dart';
import '../../widgets/common/mobile_modal_style.dart';
import '../../widgets/common/mobile_xb_subscription_modal.dart';
import '../../widgets/common/chat_action_sheet.dart';
import '../../widgets/common/xaneo_text_selection_menu.dart';
import '../../widgets/common/forward_message_modal.dart';
import '../../widgets/common/blur_hash_placeholder.dart';
import '../../widgets/common/compress_image_modal.dart';
import '../../widgets/common/confirm_action_modal.dart';
import '../../widgets/common/music_playlist_modal.dart';
import '../../services/webrtc/call_manager.dart';
import '../webrtc/active_call_screen.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import '../../utils/local_proxy.dart';
import 'package:record/record.dart';
import 'widgets/todo_poll_widgets.dart';
import '../../widgets/common/create_poll_todo_modals.dart';
import '../../models/chat/poll_draft.dart';
import '../../models/chat/structured_message_delivery.dart';
import '../../l10n/structured_message_strings.dart';
import '../../widgets/common/edit_community_modal.dart';
import 'package:camera/camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/video_message_player.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../providers/playback_provider.dart';
import '../../widgets/voice_waveform_slider.dart';
import '../../widgets/emoji_picker_panel.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import 'package:xaneo/l10n/community_settings_localizations.dart';
import '../../services/runtime_translations.dart';
import '../../widgets/xb_display_name.dart';
import '../../widgets/common/custom_toast.dart';

class ChannelDiscussion {
  const ChannelDiscussion({
    required this.channelId,
    required this.postId,
    required this.channelName,
  });
  final int channelId;
  final int postId;
  final String channelName;
}

class ChannelCommentFooter extends StatelessWidget {
  const ChannelCommentFooter({super.key, required this.onOpen, this.summary});
  final Future<void> Function() onOpen;
  final Map<String, dynamic>? summary;

  String _label(int count) {
    if (count == 0) return 'Прокомментировать';
    final mod100 = count % 100;
    final mod10 = count % 10;
    if (mod100 >= 11 && mod100 <= 19) return '$count комментариев';
    if (mod10 == 1) return '$count комментарий';
    if (mod10 >= 2 && mod10 <= 4) return '$count комментария';
    return '$count комментариев';
  }

  Widget _avatar(
    Map<String, dynamic> commenter,
    Color foreground,
    Color surface,
  ) {
    final name = commenter['name']?.toString() ?? '';
    final url = commenter['avatar']?.toString() ?? '';
    final fallback = ColoredBox(
      color: foreground.withValues(alpha: 0.16),
      child: Center(
        child: Text(
          name.isEmpty ? '?' : name[0].toUpperCase(),
          style: TextStyle(
            color: foreground,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    Widget child = fallback;
    if (url.startsWith('data:image/svg+xml')) {
      final bytes = Uri.tryParse(url)?.data?.contentAsBytes();
      if (bytes != null) child = SvgPicture.memory(bytes, fit: BoxFit.cover);
    } else if (url.startsWith('http')) {
      child = url.toLowerCase().contains('.svg')
          ? SvgPicture.network(url, fit: BoxFit.cover)
          : Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
            );
    }
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: surface, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final foreground =
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;
    final count = int.tryParse(summary?['count']?.toString() ?? '') ?? 0;
    final commenters = (summary?['recent_commenters'] as List? ?? [])
        .whereType<Map>()
        .take(3)
        .map((value) => Map<String, dynamic>.from(value))
        .toList();
    final label = _label(count);

    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.only(top: 9),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: foreground.withValues(alpha: 0.14)),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Row(
                children: [
                  if (count > 0 && commenters.isNotEmpty)
                    SizedBox(
                      width: 22.0 + (commenters.length - 1) * 16,
                      height: 22,
                      child: Stack(
                        children: [
                          for (var i = 0; i < commenters.length; i++)
                            Positioned(
                              left: i * 16.0,
                              child: _avatar(
                                commenters[i],
                                foreground,
                                surface,
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Icon(
                      Icons.mode_comment_outlined,
                      size: 18,
                      color: foreground.withValues(alpha: 0.78),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: foreground.withValues(alpha: 0.88),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 12,
                    color: foreground.withValues(alpha: 0.55),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Immutable state class для оптимизации Selector
String? _parseReplyField(dynamic val) {
  if (val == null) return null;
  final str = val.toString().trim();
  if (str.isEmpty || str == 'null' || str == 'None' || str == '0') return null;
  return str;
}

String? _encodeMessageData(dynamic value) {
  if (value == null) return null;
  if (value is String) {
    final normalized = value.trim();
    return normalized.isEmpty ? null : normalized;
  }
  if (value is Map) return jsonEncode(value);
  return null;
}

Map<String, dynamic>? _storedNamePerson(String? data, String key) {
  final stored = xbTodoMap(data)[key];
  return stored is Map ? Map<String, dynamic>.from(stored) : null;
}

String? _formatMessageData(Map<String, dynamic> source) {
  final raw = source['message_data'];
  final isMarkdown = source['content_format'] == 'markdown';
  final preview = source['link_preview'];
  final assignees = source['todo_assignees'];
  final pollState = source['poll_state'];
  final structuredVersion = isStructuredMessageType(source['message_type'])
      ? source['updated_at'] ?? source['created_at']
      : null;
  final author = xbMessagePerson(source);
  final replyAuthor = source['reply_author'];
  Map<String, dynamic> metadata = {};
  if (raw is Map) {
    metadata = Map<String, dynamic>.from(raw);
  } else if (raw is String) {
    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      // Older messages can carry opaque metadata.
    }
    if (decoded is Map) {
      metadata = Map<String, dynamic>.from(decoded);
    } else if (!isMarkdown && preview is! Map && assignees is! Map &&
        pollState is! Map && structuredVersion == null &&
        author?['name_emojis'] is! List && replyAuthor is! Map) {
      return _encodeMessageData(raw);
    }
  }
  metadata.remove('_server_content_format');
  metadata.remove('_server_todo_assignees');
  metadata.remove('_server_poll_state');
  metadata.remove('_server_structured_version');
  metadata.remove('_server_name_author');
  metadata.remove('_server_reply_author');
  if (author?['name_emojis'] is List) metadata['_server_name_author'] = author;
  if (replyAuthor is Map) metadata['_server_reply_author'] = replyAuthor;
  if (assignees is Map) metadata['_server_todo_assignees'] = assignees;
  if (pollState is Map) {
    metadata['_server_poll_state'] = pollStateMetadata(xbTodoMap(pollState));
  }
  if (structuredVersion != null) {
    metadata['_server_structured_version'] = structuredVersion;
  }
  if (isMarkdown) metadata['_server_content_format'] = 'markdown';
  if (preview is Map) metadata['link_preview'] = preview;
  return metadata.isEmpty ? null : _encodeMessageData(metadata);
}

String? _serverReplyToId(Map<String, dynamic> source, Object? type) {
  final replyId = _parseReplyField(
    source['reply_to_id'] ?? source['reply_to_ref'] ?? source['reply_to'],
  );
  return isStructuredMessageSelfReference(
      type, replyId, _parseReplyField(source['message_id'])) ? null : replyId;
}

bool _isOwnStructuredAuthor(Map source, UserModel? user) {
  if (user == null) return false;
  final username = source['author_username'] ?? source['creator_username'];
  final userId = source['author_id'] ?? source['creator_id'] ?? source['sender_id'];
  return username == user.username || userId?.toString() == user.id.toString();
}

DateTime? _storedStructuredVersion(Message? message) => DateTime.tryParse(
    xbTodoMap(message?.messageData)['_server_structured_version']?.toString() ?? '');

Value<String?> _pollSelection(Map<String, dynamic> source) {
  final selected = xbTodoMap(source['poll_state'])['selected_options'];
  return selected is List ? Value(jsonEncode(selected)) : const Value.absent();
}

String? _pollCounts(Map<String, dynamic> source) {
  final counts = xbTodoMap(source['poll_state'])['votes_by_option'] ??
      source['votes_by_option'];
  return counts is Map ? jsonEncode(counts) : null;
}

bool _areSameChat(String? id1, String? id2) {
  if (id1 == null || id2 == null) return false;
  if (id1 == id2) return true;

  final s1 = id1.toString().trim();
  final s2 = id2.toString().trim();
  if (s1 == s2) return true;

  if (s1.startsWith('personal_') || s2.startsWith('personal_')) {
    if (s1.startsWith('personal_') && s2.startsWith('personal_')) {
      final parts1 = s1.replaceFirst('personal_', '').split('_');
      final parts2 = s2.replaceFirst('personal_', '').split('_');
      if (parts1.length == 2 && parts2.length == 2) {
        return (parts1[0] == parts2[0] && parts1[1] == parts2[1]) ||
            (parts1[0] == parts2[1] && parts1[1] == parts2[0]);
      }
    }
    return false;
  }

  if (s1.startsWith('favorites_') || s2.startsWith('favorites_')) {
    return s1 == s2;
  }

  final isGroup1 = s1.startsWith('group_');
  final isGroup2 = s2.startsWith('group_');
  final isChannel1 = s1.startsWith('channel_');
  final isChannel2 = s2.startsWith('channel_');

  // A group chat and a channel must NEVER be considered the same chat
  if ((isGroup1 && isChannel2) || (isChannel1 && isGroup2)) {
    return false;
  }

  String norm(String s) {
    if (s.startsWith('group_')) return s.replaceFirst('group_', '');
    if (s.startsWith('channel_')) return s.replaceFirst('channel_', '');
    return s;
  }

  if (isGroup1 && !isGroup2 && !RegExp(r'^\d+$').hasMatch(s2)) return false;
  if (isGroup2 && !isGroup1 && !RegExp(r'^\d+$').hasMatch(s1)) return false;
  if (isChannel1 && !isChannel2 && !RegExp(r'^\d+$').hasMatch(s2)) return false;
  if (isChannel2 && !isChannel1 && !RegExp(r'^\d+$').hasMatch(s1)) return false;

  return norm(s1) == norm(s2);
}

String _replyCipherChatId(Map<String, dynamic> message, String chatId) {
  final channelId = int.tryParse(message['reply_channel_id']?.toString() ?? '');
  return channelId != null && channelId > 0 ? 'channel_$channelId' : chatId;
}

bool _messageAllowsUserActions(Message message) {
  const blockedTypes = {
    'system',
    'user_joined',
    'user_joined_group',
    'user_left',
    'user_left_group',
    'user_left_channel',
    'user_invited_group',
    'user_invited_channel',
    'user_subscribed_channel',
    'user_unsubscribed_channel',
    'call',
  };
  return !isPendingStructuredMessage(message.serverMessageId) &&
      !blockedTypes.contains(message.messageType?.toLowerCase());
}

class _VoicePlaybackState {
  final String? currentAudioUrl;
  final bool isPlaying;
  final bool isInitialized;
  final bool isLoading;
  final double downloadProgress;
  final Duration position;
  final Duration duration;

  const _VoicePlaybackState({
    required this.currentAudioUrl,
    required this.isPlaying,
    required this.isInitialized,
    required this.isLoading,
    required this.downloadProgress,
    required this.position,
    required this.duration,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _VoicePlaybackState &&
          runtimeType == other.runtimeType &&
          currentAudioUrl == other.currentAudioUrl &&
          isPlaying == other.isPlaying &&
          isInitialized == other.isInitialized &&
          isLoading == other.isLoading &&
          downloadProgress == other.downloadProgress &&
          position == other.position &&
          duration == other.duration;

  @override
  int get hashCode =>
      currentAudioUrl.hashCode ^
      isPlaying.hashCode ^
      isInitialized.hashCode ^
      isLoading.hashCode ^
      downloadProgress.hashCode ^
      position.hashCode ^
      duration.hashCode;
}

class ChatScreen extends StatefulWidget {
  final ChatModel chat;
  final ChannelDiscussion? discussion;
  final VoidCallback? onClose;
  final VoidCallback? onBack;
  final bool showBackButton;

  const ChatScreen({
    super.key,
    required this.chat,
    this.discussion,
    this.onClose,
    this.onBack,
    this.showBackButton = true,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final Map<int, Map<String, dynamic>> _commentSummaries = {};
  final Set<int> _requestedCommentSummaryIds = {};
  final Set<int> _pendingCommentSummaryIds = {};
  Timer? _commentSummaryTimer;
  final List<Map<String, dynamic>> _discussionRows = [];
  Timer? _discussionRefreshTimer;
  List<Message> _discussionMessages = [];
  String? _discussionChannelName;
  int? _discussionMirrorId;
  int _discussionStartOffset = 0;
  late final LocalChatRepository _localChatRepo;
  late final ChatService _chatService;
  late final ChatWebSocketService _chatWebSocketService;
  StreamSubscription? _wsEventsSub;

  final _messageController = FormattedTextEditingController();
  ModalRoute<dynamic>? _chatRoute;
  final _canSendDraft = ValueNotifier(false);
  String _lastDraftText = '';
  late final DraftLinkPreviewController _draftLinkPreview =
      DraftLinkPreviewController(
        fetch: (uri) async {
          final response = await context.read<ApiClient>().post(
            '/link-preview/',
            data: {'url': uri.toString()},
          );
          return response.data;
        },
      );
  String get _draftPreviewScope =>
      '${widget.chat.id}:${widget.discussion?.channelId}:${widget.discussion?.postId}';
  final List<AttachmentComposition> _attachments = [];
  final Map<String, List<AttachmentComposition>> _outgoingTransfers = {};
  final _messageFocusNode = FocusNode();
  final _scrollController = ScrollController();

  bool _isEmojiPickerVisible = false;
  double _emojiPickerHeight = 300;
  TextSelection _emojiInsertionSelection = const TextSelection.collapsed(
    offset: 0,
  );

  int? _localChatId;
  bool _isLoading = true;
  bool _isVoiceMode = true;
  late bool _isChatPinned;
  late bool _isChatMuted;

  // Recording state variables
  final AudioRecorder _audioRecorder = AudioRecorder();
  bool _isRecording = false;
  Timer? _recordingTimer;
  final _recordingElapsed = ValueNotifier(0);
  final _recordingDrag = ValueNotifier(0.0);
  bool _isHoldingButton = false;

  // Video recording state variables
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  bool _isRecordingVideo = false;
  Timer? _videoRecordingTimer;
  double _videoRecordingDurationSeconds = 0.0;
  final Map<String, String> _pendingVideoTempIds =
      {}; // file_id -> temp serverMessageId
  final Map<String, String> _pendingVideoLocalPaths =
      {}; // file_id -> локальный путь к записи
  late Stream<List<Message>> _messagesStream;

  // Local copy of otherUser to reflect WS status updates
  Map<String, dynamic>? _otherUser;
  static final Map<String, List<Map<String, String>>> _botCommandsCache = {};
  List<Map<String, String>> _botCommands = const [];

  // State variables for pagination/virtualization
  bool _isHistoryLoading = false;
  bool _hasMoreMessages = true;
  int _limit = 20;
  String? _highlightedMessageId;
  List<Message> _loadedMessages = [];

  // In-memory reactions cache: serverMessageId -> list of reaction maps
  final Map<String, List<dynamic>> _messageReactions = {};

  Future<void> _loadCachedReactions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'chat_reactions_${widget.chat.id}';
      final jsonStr = prefs.getString(key);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final decoded = jsonDecode(jsonStr);
        if (decoded is Map) {
          if (mounted) {
            setState(() {
              decoded.forEach((k, v) {
                if (v is List) {
                  _messageReactions[k.toString()] = List<dynamic>.from(v);
                }
              });
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading cached reactions: $e');
    }
  }

  Future<void> _saveCachedReactions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = 'chat_reactions_${widget.chat.id}';
      await prefs.setString(key, jsonEncode(_messageReactions));
    } catch (e) {
      debugPrint('Error saving cached reactions: $e');
    }
  }

  // Typing state variables (sending)
  bool _isTyping = false;
  Timer? _typingRepeatTimer;
  Timer? _typingStopTimer;

  // Typing state variables (receiving)
  final _typingStatus = ValueNotifier<({String text, String? animation})?>(
    null,
  );
  Timer? _typingTimer;
  String? _jwtToken;
  final Map<String, String> _typingUsers = {};
  final Map<String, String> _typingLottiePaths = {};
  final Map<String, Timer> _typingTimers = {};
  final Map<String, Map<String, dynamic>> _userProfiles = {};

  void _cacheUserProfileFromMap(Map<String, dynamic> item) {
    final senderId = item['author_username']?.toString() ??
        item['sender_id']?.toString() ??
        item['author_id']?.toString();
    if (senderId != null && senderId.isNotEmpty && senderId != 'unknown') {
      String? firstName;
      String? avatar;
      String? gradient;

      if (item['author'] is Map) {
        final authorMap = Map<String, dynamic>.from(item['author']);
        firstName = authorMap['first_name']?.toString();
        avatar = authorMap['avatar']?.toString() ??
            authorMap['avatar_url']?.toString();
        gradient = authorMap['avatar_gradient']?.toString();
      }

      firstName ??= item['author_first_name']?.toString() ??
          item['first_name']?.toString();
      avatar ??=
          item['author_avatar']?.toString() ?? item['avatar']?.toString();
      gradient ??= item['author_avatar_gradient']?.toString() ??
          item['avatar_gradient']?.toString();

      final person = xbMessagePerson(item);
      final existing = _userProfiles[senderId];
      if (existing != null) {
        firstName ??= existing['first_name']?.toString();
        avatar ??= existing['avatar']?.toString();
        if (gradient == null || gradient.isEmpty) {
          gradient = existing['avatar_gradient']?.toString();
        }
      }

      if (firstName != null ||
          avatar != null ||
          (gradient != null && gradient.isNotEmpty) || person?['name_emojis'] != null) {
        _userProfiles[senderId] = {
          'first_name': (firstName != null && firstName.isNotEmpty)
              ? firstName
              : senderId,
          'avatar': avatar,
          'avatar_gradient': gradient,
          if (existing?['id'] != null) 'id': existing!['id'],
          if (existing?['name_emojis'] != null) 'name_emojis': existing!['name_emojis'],
          if (person?['id'] != null) 'id': person!['id'],
          if (person?['name_emojis'] != null) 'name_emojis': person!['name_emojis'],
          if (person?['is_deleted'] != null) 'is_deleted': person!['is_deleted'],
        };
      }
    }
  }

  // Sets of message IDs to manage animations
  final Set<String> _initialMessageIds = {};
  bool _isInitialLoadDone = false;
  final Set<String> _animatedMessageIds = {};
  final Set<String> _messagesToAnimate = {};
  ChannelSettingsAccess _channelAccess = const ChannelSettingsAccess();
  bool get _canOpenCommunitySettings => widget.discussion == null &&
      (widget.chat.isChannel
          ? _channelAccess.canOpen
          : widget.chat.isGroup && (_isOwner || _isCommunityAdmin));
  bool _isOwner = false;
  bool _isCommunityAdmin = false;
  bool _isMember = true;
  bool _canWrite = false;
  bool get _mayPublish => !widget.chat.isChannel ||
      widget.discussion != null || _canWrite;
  Timer? _slowModeTimer;
  final _slowModeCountdown = ValueNotifier(0);
  DateTime? _slowModeEndsAt;
  bool _isJoining = false;
  bool _isEphemeralPreview = false;
  String? _chatName;
  Message? _replyingToMessage;
  bool _editingStructuredMessage = false;
  Timer? _structuredConfirmationTimer;

  Future<int?> _ensureLocalChatId({ChatModel? overrideChat}) async {
    final chatToSave = overrideChat ?? widget.chat;
    await _localChatRepo.saveChat(chatToSave);
    final localId = await _localChatRepo.getLocalChatId(chatToSave.id);
    if (mounted && localId != null) {
      if (_localChatId != localId || _isEphemeralPreview) {
        setState(() {
          _localChatId = localId;
          _isEphemeralPreview = false;
        });
      }
    }
    return localId ?? _localChatId;
  }

  Future<void> _ensureChatSavedLocally() async {
    await _ensureLocalChatId();
  }

  // Оптимистичная отправка голосовых: temp-сообщение показывается сразу,
  // затем сверяется с эхом сервера по file_id (чтобы не плодить дубли).
  final Map<String, String> _pendingVoiceTempIds =
      {}; // file_id -> temp serverMessageId
  final Map<String, String> _pendingVoiceLocalPaths =
      {}; // file_id -> локальный путь к записи
  final List<String> _pendingTextTempIds =
      []; // temp serverMessageId for optimistic text messages

  Future<void> _loadJwtToken() async {
    final token = await TokenStorage().getAccessToken();
    if (mounted) {
      setState(() {
        _jwtToken = token;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _chatName = widget.chat.name;
    _isChatPinned = widget.chat.isPinned;
    _isChatMuted = widget.chat.isMuted;
    _loadJwtToken();
    _otherUser = widget.chat.otherUser != null
        ? Map<String, dynamic>.from(widget.chat.otherUser!)
        : null;
    _localChatRepo = context.read<LocalChatRepository>();
    if (widget.chat.isChannel) {
      _otherUser = {
        ...?_otherUser,
        ...channelDiscussionMetadata(widget.chat.raw),
      };
      if (widget.chat.raw['settings_access'] is Map) {
        _localChatRepo.setChannelSettingsAccess(
          widget.chat.id, ChannelSettingsAccess.fromApi(widget.chat.raw),
        );
      }
      _channelAccess = _localChatRepo.channelSettingsAccess(widget.chat.id);
      final initialGrant = widget.chat.raw['can_post'];
      if (initialGrant is bool) {
        _localChatRepo.setChannelPostingPermission(widget.chat.id, initialGrant);
      }
      _canWrite = _localChatRepo.canPostToChannel(widget.chat.id);
    }
    _chatService = ChatService(apiClient: context.read<ApiClient>());
    _loadBotCommands();
    _messagesStream = _localChatRepo.watchMessagesForServerChat(widget.chat.id,
        limit: _limit);
    _chatWebSocketService = ChatWebSocketService(
      tokenStorage: TokenStorage(),
      apiClient: context.read<ApiClient>(),
    );

    _scrollController.addListener(_scrollListener);
    _messageController.addListener(_onTextChanged);
    _initChat();

    if (widget.chat.isGroup) {
      final callsEnabled = widget.chat.groupCallsEnabled;
      final rawCallsEnabled = widget.chat.raw['group_calls_enabled'];
      final otherCallsEnabled = widget.chat.otherUser?['group_calls_enabled'];
      debugPrint('====================================================');
      debugPrint(
          '👥 [GROUP CALL LOG] Заход в групповой чат ID=${widget.chat.id} "${widget.chat.name}":');
      debugPrint('   -> widget.chat.groupCallsEnabled = $callsEnabled');
      debugPrint(
          '   -> widget.chat.raw["group_calls_enabled"] = $rawCallsEnabled');
      debugPrint(
          '   -> widget.chat.otherUser["group_calls_enabled"] = $otherCallsEnabled');
      debugPrint(
        '   -> Кнопка звонка разрешена в UI (_canCall()): ${_canCall()}',
      );
      debugPrint('====================================================');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _commentSummaryTimer?.cancel();
    _discussionRefreshTimer?.cancel();
    _structuredConfirmationTimer?.cancel();
    _scrollController.removeListener(_scrollListener);
    _draftLinkPreview.dispose();
    _messageController.removeListener(_onTextChanged);
    _wsEventsSub?.cancel();
    _chatWebSocketService.dispose();
    _messageController.dispose();
    _canSendDraft.dispose();
    _recordingElapsed.dispose();
    _recordingDrag.dispose();
    _messageFocusNode.dispose();
    _scrollController.dispose();

    _typingRepeatTimer?.cancel();
    _typingStopTimer?.cancel();
    _typingTimer?.cancel();
    _typingStatus.dispose();
    _slowModeTimer?.cancel();
    _slowModeCountdown.dispose();
    for (final timer in _typingTimers.values) {
      timer.cancel();
    }
    _recordingTimer?.cancel();
    _audioRecorder.dispose();
    _videoRecordingTimer?.cancel();
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _chatWebSocketService.reconnect(widget.chat.id);
      if (widget.chat.isChannel && widget.discussion == null) _fetchChatDetails();
    }
  }

  void _onTextChanged() {
    final text = _messageController.text;
    if (text == _lastDraftText) return;
    _lastDraftText = text;
    _canSendDraft.value = text.trim().isNotEmpty;
    if (text.isNotEmpty) {
      _startTypingState();
    } else {
      _stopTypingState();
    }
  }

  void _sendTypingEvent(bool isTypingNow, {String action = 'typing'}) {
    _chatWebSocketService.send({
      'type': 'typing',
      'is_typing': isTypingNow,
      'action': action,
    });
  }

  void _startTypingState() {
    if (_isTyping) {
      _typingStopTimer?.cancel();
      _typingStopTimer = Timer(const Duration(seconds: 2), _stopTypingState);
      return;
    }

    _isTyping = true;
    _sendTypingEvent(true);

    _typingRepeatTimer?.cancel();
    _typingRepeatTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (_isTyping) {
        _sendTypingEvent(true);
      }
    });

    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(seconds: 2), _stopTypingState);
  }

  void _stopTypingState() {
    if (!_isTyping) return;
    _isTyping = false;
    _sendTypingEvent(false);

    _typingRepeatTimer?.cancel();
    _typingRepeatTimer = null;
    _typingStopTimer?.cancel();
    _typingStopTimer = null;
  }

  void _scrollListener() {
    // If we scroll close to the top (maxScrollExtent), load more history
    if (_scrollController.hasClients &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200) {
      _loadMoreMessages();
    }
  }

  Future<void> _initChat() async {
    if (widget.discussion != null) {
      await _loadDiscussion();
      if (!mounted) return;
      _wsEventsSub = _chatWebSocketService.events.listen(_handleWsEvent);
      if (_isMember) await _chatWebSocketService.connect(widget.chat.id);
      if (!mounted) return;
      _discussionRefreshTimer =
          Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted && !_isHistoryLoading) _loadDiscussion();
      });
      return;
    }
    // Pre-load saved user profiles from widget.chat.otherUser
    if (widget.chat.otherUser != null &&
        widget.chat.otherUser!['user_profiles'] is Map) {
      try {
        final savedProfiles =
            widget.chat.otherUser!['user_profiles'] as Map<String, dynamic>;
        savedProfiles.forEach((key, val) {
          if (val is Map) {
            _userProfiles[key] = Map<String, dynamic>.from(val);
          }
        });
      } catch (e) {
        debugPrint('Error restoring user_profiles from otherUser: $e');
      }
    }

    if (widget.chat.otherUser != null) {
      if (widget.chat.otherUser!['is_member'] != null) {
        _isMember = widget.chat.otherUser!['is_member'] == true;
      }
    }

    // 1. Check if chat exists locally
    var localId = await _localChatRepo.getLocalChatId(widget.chat.id);
    if (!mounted) return;
    final isGroupOrChannel = widget.chat.isGroup || widget.chat.isChannel;
    final bool initialIsMember;
    if (!isGroupOrChannel) {
      initialIsMember = true;
    } else if (widget.chat.otherUser?['is_member'] != null) {
      initialIsMember = widget.chat.otherUser!['is_member'] == true;
    } else if (localId != null) {
      initialIsMember = true;
    } else {
      // Brand new group/channel not in local DB with no explicit is_member -> default to false
      initialIsMember = false;
    }

    if (localId == null) {
      final existingOtherUser =
          Map<String, dynamic>.from(widget.chat.otherUser ?? {});
      if (isGroupOrChannel) {
        existingOtherUser['is_member'] = initialIsMember;
      }
      final chatToSave = widget.chat.copyWith(otherUser: existingOtherUser);
      await _localChatRepo.saveChat(chatToSave);
      if (!mounted) return;
      localId = await _localChatRepo.getLocalChatId(widget.chat.id);
      if (!mounted) return;
    }

    _isEphemeralPreview = !initialIsMember;
    _isMember = initialIsMember;
    if (widget.chat.isChannel) _fetchChatDetails();

    if (initialIsMember && localId != null) {
      final user = context.read<AuthProvider>().user;
      await _localChatRepo.markChatRead(
        widget.chat.id,
        ownSenderIds: [if (user != null) ...[user.id.toString(), user.username]],
      );
      if (!mounted) return;
    }

    await _loadCachedReactions();
    if (!mounted) return;

    if (localId != null) {
      await _localChatRepo.cleanupFakeFileMessages(localId);
      final localCount = await _localChatRepo.getMessageCount(localId);
      if (!mounted) return;

      if (localCount > 0) {
        await _warmVisibleImageCache(localId);
        if (!mounted) return;
      }

      if (mounted) {
        setState(() {
          _localChatId = localId;
          _isEphemeralPreview = !initialIsMember;
          _isMember = initialIsMember;
          if (localCount > 0) {
            _isLoading = false;
          }
          // Set initial limit up to the number of local messages (or at least 20)
          _limit = localCount > 0 ? (localCount < 20 ? localCount : 20) : 20;
          _updateStream();
        });
      }

      if (localCount > 0) {
        // If we have messages locally, sync the latest ones in the background without blocking the UI
        _syncLatestMessages();
      } else {
        // If we have no messages locally, do a blocking load of the first page
        await _loadMoreMessages();
        if (!mounted) return;
        await _warmVisibleImageCache(localId);
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }

    // 3. Connect to WebSocket for E2EE updates
    if (!mounted) return;
    _wsEventsSub = _chatWebSocketService.events.listen(_handleWsEvent);
    await _chatWebSocketService.connect(widget.chat.id);
    if (!mounted) return;

    // 4. Mark messages as read since the chat is open
    _markChatAsRead();

    if (!widget.chat.isChannel) _fetchChatDetails();

    if (_localChatId != null) {
      _sweepEncryptedMessages(_localChatId!);
    }
  }

  bool _isImageFileData(Map<String, dynamic> fileData) {
    final type = (fileData['mime_type'] ?? fileData['type'] ?? '')
        .toString()
        .toLowerCase();
    final name = (fileData['file_name'] ?? fileData['name'] ?? '')
        .toString()
        .toLowerCase();
    return type == 'image' ||
        type.startsWith('image/') ||
        name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.png') ||
        name.endsWith('.gif') ||
        name.endsWith('.webp') ||
        name.endsWith('.bmp');
  }

  String _remoteFileUrl(Map<String, dynamic> fileData) {
    final fileId = fileData['file_id']?.toString() ?? '';
    var suffix = fileData['file_url']?.toString() ?? '';
    if (suffix.isEmpty && fileId.isNotEmpty) {
      suffix = '/api/files/download/$fileId/';
    }
    if (suffix.isEmpty || suffix.startsWith('http')) return suffix;

    final uri = Uri.parse(AppConfig.apiBaseUrl);
    final host =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ":${uri.port}" : ""}';
    return '$host${suffix.startsWith('/') ? '' : '/'}$suffix';
  }

  Future<bool> _cacheHistoricalImage(
    Map<String, dynamic> fileData,
    Directory cacheDir,
    ApiClient apiClient,
  ) async {
    if (!_isImageFileData(fileData)) return false;

    final oldLocalPath = fileData['local_path']?.toString();
    if (oldLocalPath != null &&
        oldLocalPath.isNotEmpty &&
        await File(oldLocalPath).exists()) {
      return false;
    }

    final fileId = fileData['file_id']?.toString() ?? '';
    final remoteUrl = _remoteFileUrl(fileData);
    if (fileId.isEmpty || remoteUrl.isEmpty) return false;

    final rawName =
        (fileData['file_name'] ?? fileData['name'] ?? 'image').toString();
    final extensionMatch = RegExp(r'\.[a-zA-Z0-9]{1,8}$').firstMatch(rawName);
    final extension = extensionMatch?.group(0)?.toLowerCase() ?? '.img';
    final safeId = fileId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final cachedFile = File('${cacheDir.path}/$safeId$extension');

    if (!await cachedFile.exists() || await cachedFile.length() == 0) {
      final partialFile = File('${cachedFile.path}.part');
      try {
        final cancelToken = CancelToken();
        await apiClient.dio
            .download(
          remoteUrl,
          partialFile.path,
          cancelToken: cancelToken,
        )
            .timeout(
          const Duration(seconds: 12),
          onTimeout: () {
            cancelToken.cancel('Historical image cache timeout');
            throw TimeoutException(
                'Historical image cache timeout for $fileId');
          },
        );
        if (await cachedFile.exists()) {
          await cachedFile.delete();
        }
        await partialFile.rename(cachedFile.path);
      } catch (error) {
        if (await partialFile.exists()) {
          await partialFile.delete();
        }
        debugPrint('Historical image cache failed: ${error.runtimeType}');
        return false;
      }
    }

    fileData['local_path'] = cachedFile.path;
    return true;
  }

  Future<void> _warmVisibleImageCache(int localId) async {
    final apiClient = context.read<ApiClient>();
    final messages = await _localChatRepo.getMessagesForChat(localId);
    if (messages.isEmpty) return;

    final tempDir = await getTemporaryDirectory();
    final safeChatId = widget.chat.id.replaceAll(
      RegExp(r'[^a-zA-Z0-9_-]'),
      '_',
    );
    final cacheDir =
        Directory('${tempDir.path}/xaneo_media/$safeChatId/history');
    await cacheDir.create(recursive: true);

    Future<void> cacheMessage(Message message) async {
      final rawFileInfo = message.fileUrl;
      if (rawFileInfo == null || rawFileInfo.isEmpty) return;
      try {
        final decoded = jsonDecode(rawFileInfo);
        if (decoded is! Map) return;
        final fileInfo = Map<String, dynamic>.from(decoded);
        var changed = false;

        final files = fileInfo['files'];
        if (files is List) {
          final mutableFiles = <dynamic>[];
          for (final item in files) {
            if (item is Map) {
              final file = Map<String, dynamic>.from(item);
              changed =
                  await _cacheHistoricalImage(file, cacheDir, apiClient) ||
                      changed;
              mutableFiles.add(file);
            } else {
              mutableFiles.add(item);
            }
          }
          fileInfo['files'] = mutableFiles;
        } else {
          changed = await _cacheHistoricalImage(fileInfo, cacheDir, apiClient);
        }

        if (changed) {
          await _localChatRepo.updateMessageCompanion(
            MessagesCompanion(
              id: Value(message.id),
              fileUrl: Value(jsonEncode(fileInfo)),
            ),
          );
        }
      } catch (error) {
        debugPrint(
            'Failed to prepare cached media for ${message.serverMessageId}: $error');
      }
    }

    // Достаточно прогреть сообщения первого экрана. Параллельная загрузка не
    // заставляет пользователя ждать по 12 секунд на каждую старую фотографию.
    final visibleMessages = messages.take(_limit < 8 ? _limit : 8);
    await Future.wait(visibleMessages.map(cacheMessage));
  }

  Future<void> _sweepEncryptedMessages(int localId) async {
    try {
      final messages = await _localChatRepo.getMessagesForChat(localId);
      if (!mounted) return;
      final List<MessagesCompanion> companionsToUpdate = [];
      final cryptoService = context.read<CryptoService>();

      for (final m in messages) {
        bool needsUpdate = false;
        String? newTextContent = m.textContent;
        String? newReplyText = m.replyText;

        if (cryptoService.isEncryptedMessage(m.textContent)) {
          final decrypted = await cryptoService.decryptChatMessage(
              m.textContent, widget.chat.id);
          if (decrypted != null && decrypted != m.textContent) {
            newTextContent = decrypted;
            needsUpdate = true;
          }
        }

        if (m.replyText != null &&
            cryptoService.isEncryptedMessage(m.replyText!)) {
          final decryptedReply = await cryptoService.decryptChatMessage(
              m.replyText!, widget.chat.id);
          if (decryptedReply != null && decryptedReply != m.replyText) {
            newReplyText = decryptedReply;
            needsUpdate = true;
          }
        }

        if (needsUpdate) {
          companionsToUpdate.add(MessagesCompanion(
            id: Value(m.id),
            serverMessageId: Value(m.serverMessageId),
            chatId: Value(m.chatId),
            senderId: Value(m.senderId),
            textContent: Value(newTextContent),
            fileUrl: Value(m.fileUrl),
            isRead: Value(m.isRead),
            timestamp: Value(m.timestamp),
            messageType: Value(m.messageType),
            messageId: Value(m.messageId),
            completionStatus: Value(m.completionStatus),
            votesByOption: Value(m.votesByOption),
            userVotes: Value(m.userVotes),
            replyToId: Value(m.replyToId),
            replyText: Value(newReplyText),
            replyAuthorName: Value(m.replyAuthorName),
            messageData: Value(m.messageData),
          ));
        }
      }

      if (companionsToUpdate.isNotEmpty) {
        await _localChatRepo.saveMessagesBatch(companionsToUpdate);
        debugPrint(
            'XSEC-2: Swept and decrypted ${companionsToUpdate.length} previously encrypted messages');
      }
    } catch (e) {
      debugPrint('XSEC-2: Error during encrypted messages sweep: $e');
    }
  }

  bool _parseIsRead(Map<String, dynamic> item, {bool isFavorites = false}) {
    if (isFavorites) {
      return true;
    }

    final isReadVal = item['is_read_by_recipient'] ??
        item['is_read'] ??
        item['isRead'] ??
        item['read'] ??
        item['is_read_by_current_user'];

    if (isReadVal == true ||
        isReadVal == 1 ||
        isReadVal == 'true' ||
        isReadVal == '1') {
      return true;
    }

    final status = item['status']?.toString().toLowerCase();
    if (status == 'read' || status == 'seen') {
      return true;
    }

    final readAt = item['read_at'] ?? item['readAt'] ?? item['read_time'];
    if (readAt != null &&
        readAt.toString().isNotEmpty &&
        readAt.toString() != 'null') {
      return true;
    }

    final readBy = item['read_by'] ?? item['readBy'] ?? item['readers'];
    if (readBy is List && readBy.isNotEmpty) {
      return true;
    }
    return false;
  }

  void _markChatAsRead() {
    if (!mounted || _isEphemeralPreview || widget.discussion != null) return;
    final chatId = widget.chat.id;
    final currentUser = context.read<AuthProvider>().user;
    unawaited(_localChatRepo.markChatRead(
      chatId,
      ownSenderIds: [
        if (currentUser != null) ...[currentUser.id.toString(), currentUser.username],
      ],
    ));
    unawaited(_chatService.markMessagesAsRead(chatId));
    if (currentUser != null) {
      XaneoGrpcService().markAsRead(chatId, currentUser.id.toString());
    }
    _chatWebSocketService.send({
      'type': 'mark_read',
      'chat_id': chatId,
    });
  }

  String? _parseFileInfo(Map<String, dynamic> item, String? decrypted) {
    if ((item['message_type'] == 'call' || item['type'] == 'call') &&
        item['message_data'] != null) {
      return jsonEncode(item['message_data']);
    }
    // 1. Check if it's already inside decrypted text (polls/todos or file info JSON)
    final hasServerFile = (item['attached_file_id'] != null &&
            item['attached_file_id'].toString().isNotEmpty) ||
        (item['file_id'] != null && item['file_id'].toString().isNotEmpty) ||
        (item['file_url'] != null && item['file_url'].toString().isNotEmpty);
    if (hasServerFile &&
        decrypted != null &&
        decrypted.trim().startsWith('{')) {
      try {
        final parsed = jsonDecode(decrypted);
        if (parsed is Map &&
            (parsed['type'] == 'file' ||
                parsed['type'] == 'audio' ||
                parsed['type'] == 'music' ||
                parsed['type'] == 'voice' ||
                parsed['type'] == 'video' ||
                parsed['type'] == 'image' ||
                parsed['type'] == 'video_message') &&
            parsed['file_id'] != null &&
            parsed['file_id'].toString().isNotEmpty) {
          return jsonEncode(audioPayloadWithMetadata(
            Map<String, dynamic>.from(parsed),
            item,
          ));
        }
      } catch (_) {}
    }

    // 2. Check if we have multiple images (collage)
    final imagesList = item['images'];
    if (imagesList is List && imagesList.isNotEmpty) {
      if (imagesList.length > 1) {
        final List<Map<String, dynamic>> files = [];
        for (final img in imagesList) {
          if (img is Map) {
            final fId = img['file_id']?.toString();
            if (fId != null && fId.isNotEmpty) {
              final fName = img['name']?.toString() ??
                  img['file_name']?.toString() ??
                  'file';
              final fSize =
                  img['size'] as int? ?? img['file_size'] as int? ?? 0;
              final fType = img['file_type']?.toString() ??
                  img['type']?.toString() ??
                  img['mime_type']?.toString() ??
                  'image/jpeg';
              String fUrl =
                  img['url']?.toString() ?? img['file_url']?.toString() ?? '';
              if (fUrl.isEmpty) {
                fUrl = '/api/files/download/$fId/';
              }
              files.add({
                'file_id': fId,
                'file_name': fName,
                'file_size': fSize,
                'file_type': fType,
                'mime_type': fType,
                'file_url': fUrl,
                'blur_hash': img['blur_hash']?.toString(),
                'placeholder_url': img['placeholder_url']?.toString(),
                'width': img['width'],
                'height': img['height'],
              });
            }
          }
        }
        if (files.isNotEmpty) {
          return jsonEncode({
            'type': 'collage',
            'files': files,
          });
        }
      } else {
        // Одиночный файл внутри списка images (отправленный сокета)
        final first = imagesList.first;
        if (first is Map) {
          final fId =
              first['file_id']?.toString() ?? item['file_id']?.toString();
          if (fId != null && fId.isNotEmpty) {
            final fName = first['name']?.toString() ??
                first['file_name']?.toString() ??
                'file';
            final fSize =
                first['size'] as int? ?? first['file_size'] as int? ?? 0;
            final fType = first['file_type']?.toString() ??
                first['type']?.toString() ??
                first['mime_type']?.toString() ??
                'application/octet-stream';
            String fUrl =
                first['url']?.toString() ?? first['file_url']?.toString() ?? '';
            if (fUrl.isEmpty) {
              fUrl = '/api/files/download/$fId/';
            }
            final lowerName = fName.toLowerCase();
            String detectedType = 'file';
            if (fType == 'document') {
              detectedType = 'file';
            } else if (fType == 'audio' ||
                fType == 'music' ||
                fType.startsWith('audio/') ||
                lowerName.endsWith('.mp3') ||
                lowerName.endsWith('.wav') ||
                lowerName.endsWith('.ogg') ||
                lowerName.endsWith('.m4a') ||
                lowerName.endsWith('.flac') ||
                lowerName.endsWith('.aac') ||
                lowerName.endsWith('.wma') ||
                lowerName.endsWith('.opus') ||
                lowerName.endsWith('.aiff') ||
                lowerName.endsWith('.alac')) {
              detectedType = 'audio';
            } else if (fType == 'video' ||
                fType.startsWith('video/') ||
                lowerName.endsWith('.mp4') ||
                lowerName.endsWith('.mov') ||
                lowerName.endsWith('.avi') ||
                lowerName.endsWith('.mkv') ||
                lowerName.endsWith('.webm')) {
              detectedType = 'video';
            } else if (fType == 'image' ||
                fType.startsWith('image/') ||
                lowerName.endsWith('.jpg') ||
                lowerName.endsWith('.jpeg') ||
                lowerName.endsWith('.png') ||
                lowerName.endsWith('.gif') ||
                lowerName.endsWith('.webp')) {
              detectedType = 'image';
            }
            return jsonEncode({
              'type': detectedType,
              'file_id': fId,
              'file_name': fName,
              'file_size': fSize,
              'mime_type': fType,
              'file_url': fUrl,
              'blur_hash': first['blur_hash']?.toString(),
              'placeholder_url': first['placeholder_url']?.toString(),
              'width': first['width'],
              'height': first['height'],
            });
          }
        }
      }
    }

    // 3. Check for single attached file
    Map<String, dynamic>? attachedDict;
    if (item['attached_file'] is Map) {
      attachedDict = Map<String, dynamic>.from(item['attached_file']);
    } else if (item['file'] is Map) {
      attachedDict = Map<String, dynamic>.from(item['file']);
    }

    final fileId = item['attached_file_id']?.toString() ??
        item['file_id']?.toString() ??
        attachedDict?['file_id']?.toString() ??
        attachedDict?['id']?.toString();

    if (fileId != null && fileId.isNotEmpty) {
      final fileName = item['attached_file_name']?.toString() ??
          item['file_name']?.toString() ??
          attachedDict?['original_filename']?.toString() ??
          attachedDict?['file_name']?.toString() ??
          attachedDict?['name']?.toString() ??
          'file';
      final fileSize = item['attached_file_size'] as int? ??
          item['file_size'] as int? ??
          attachedDict?['file_size'] as int? ??
          attachedDict?['size'] as int? ??
          0;
      final fileType = item['attached_file_kind']?.toString() ??
          item['file_type']?.toString() ??
          attachedDict?['file_type']?.toString() ??
          item['attached_file_type']?.toString() ??
          item['mime_type']?.toString() ??
          attachedDict?['mime_type']?.toString() ??
          'application/octet-stream';
      String fileUrlSuffix = item['attached_file_url']?.toString() ??
          item['file_url']?.toString() ??
          attachedDict?['file_url']?.toString() ??
          attachedDict?['url']?.toString() ??
          '';
      if (fileUrlSuffix.isEmpty) {
        fileUrlSuffix = '/api/files/download/$fileId/';
      }

      final lowerName = fileName.toLowerCase();
      String detectedType = 'file';
      if (fileType == 'document') {
        detectedType = 'file';
      } else if (fileType == 'audio' ||
          fileType == 'music' ||
          fileType.startsWith('audio/') ||
          lowerName.endsWith('.mp3') ||
          lowerName.endsWith('.wav') ||
          lowerName.endsWith('.ogg') ||
          lowerName.endsWith('.m4a') ||
          lowerName.endsWith('.flac') ||
          lowerName.endsWith('.aac') ||
          lowerName.endsWith('.wma') ||
          lowerName.endsWith('.opus') ||
          lowerName.endsWith('.aiff') ||
          lowerName.endsWith('.alac')) {
        detectedType = 'audio';
      } else if (fileType == 'video' ||
          fileType.startsWith('video/') ||
          lowerName.endsWith('.mp4') ||
          lowerName.endsWith('.mov') ||
          lowerName.endsWith('.avi') ||
          lowerName.endsWith('.mkv') ||
          lowerName.endsWith('.webm')) {
        detectedType = 'video';
      } else if (fileType == 'image' ||
          fileType.startsWith('image/') ||
          lowerName.endsWith('.jpg') ||
          lowerName.endsWith('.jpeg') ||
          lowerName.endsWith('.png') ||
          lowerName.endsWith('.gif') ||
          lowerName.endsWith('.webp')) {
        detectedType = 'image';
      }

      return jsonEncode(audioPayloadWithMetadata({
        'type': detectedType,
        'file_id': fileId,
        'file_name': fileName,
        'file_size': fileSize,
        'mime_type': fileType,
        'file_url': fileUrlSuffix,
      }, item, attachedDict));
    }

    return null;
  }

  String? _mergeFileInfoWithCache(String? fresh, String? cached) {
    if (fresh == null || fresh.isEmpty) return cached;
    if (cached == null || cached.isEmpty) return fresh;

    try {
      final freshDecoded = jsonDecode(fresh);
      final cachedDecoded = jsonDecode(cached);
      if (freshDecoded is! Map || cachedDecoded is! Map) return fresh;

      final merged = Map<String, dynamic>.from(freshDecoded);
      if (cachedDecoded['local_path'] != null) {
        merged['local_path'] = cachedDecoded['local_path'];
      }

      final freshFiles = merged['files'];
      final cachedFiles = cachedDecoded['files'];
      if (freshFiles is List && cachedFiles is List) {
        merged['files'] = List.generate(freshFiles.length, (index) {
          final freshFile = freshFiles[index];
          if (freshFile is! Map) return freshFile;
          final file = Map<String, dynamic>.from(freshFile);
          if (index < cachedFiles.length && cachedFiles[index] is Map) {
            final cachedFile = cachedFiles[index] as Map;
            if (cachedFile['local_path'] != null) {
              file['local_path'] = cachedFile['local_path'];
            }
          }
          return file;
        });
      }
      return jsonEncode(merged);
    } catch (_) {
      return fresh;
    }
  }

  Future<Set<String>> _saveStructuredHistory(
    List<MessagesCompanion> messages,
    Map<String, String> sentCiphertexts,
  ) async {
    final replaced = <String>{};
    final remaining = <MessagesCompanion>[];
    for (final message in messages) {
      final id = message.serverMessageId.value;
      final ciphertext = sentCiphertexts[id];
      if (ciphertext != null &&
          await _localChatRepo.confirmPendingStructuredMessage(
            await pendingStructuredMessageId(ciphertext),
            message,
            keepPendingText: message.textContent.value == ciphertext,
          )) {
        replaced.add(id);
      } else {
        remaining.add(message);
      }
    }
    if (remaining.isNotEmpty) await _localChatRepo.saveMessagesBatch(remaining);
    return replaced;
  }

  Future<void> _syncLatestMessages() async {
    final localId = _localChatId;
    if (localId == null) return;

    try {
      final cryptoService = context.read<CryptoService>();
      final currentUser = context.read<AuthProvider>().user;
      final response = await _chatService.getEncryptedMessages(
        widget.chat.id,
        limit: 20,
        offset: 0,
      );

      if (!mounted) return;
      if (response != null) {
        final results = response['results'] as List<dynamic>? ?? [];
        if (results.isEmpty) {
          _applyDiscussionBinding(response);
          return;
        }

        final List<MessagesCompanion> companions = [];
        final sentCiphertexts = <String, String>{};
        final msgIds = results
            .map((item) => item['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();

        final existingMessages =
            await _localChatRepo.getMessagesByServerIds(msgIds);
        final existingMap = {
          for (final m in existingMessages) m.serverMessageId: m
        };

        int newMessagesCount = 0;
        for (final item in results) {
          _cacheUserProfileFromMap(Map<String, dynamic>.from(item));
          final msgId = item['id']?.toString() ?? '';
          if (msgId.isNotEmpty) {
            if (!existingMap.containsKey(msgId)) {
              newMessagesCount++;
            }
            if (item['reactions'] != null && item['reactions'] is List) {
              _messageReactions[msgId] = List<dynamic>.from(item['reactions']);
            }
          }
          final senderId = item['author_username']?.toString() ?? 'unknown';
          final encryptedText = item['encrypted_text']?.toString() ?? '';
          final timestamp =
              _parseDateTime(item['created_at']) ?? DateTime.now();

          String? decrypted;
          String? existingFileUrl;
          if (existingMap.containsKey(msgId)) {
            final existingMsg = existingMap[msgId]!;
            final existingText = existingMsg.textContent;
            existingFileUrl = existingMsg.fileUrl;
            final incomingVersion = isStructuredMessageType(item['message_type'])
                ? DateTime.tryParse((item['updated_at'] ?? item['created_at'])?.toString() ?? '')
                : null;
            final cachedVersion = _storedStructuredVersion(existingMsg);
            if (incomingVersion != null &&
                cachedVersion != null &&
                incomingVersion.isBefore(cachedVersion)) {
              continue;
            }
            final structuredChanged = incomingVersion != null &&
                (cachedVersion == null || incomingVersion.isAfter(cachedVersion));
            if ((structuredChanged || cryptoService.isEncryptedMessage(existingText)) &&
                encryptedText.isNotEmpty) {
              decrypted = await cryptoService.decryptChatMessage(
                  encryptedText, widget.chat.id,
                  message: Map<String, dynamic>.from(item));
              await Future.delayed(Duration.zero);
              if (structuredChanged && xbTodoMap(decrypted)['type'] != item['message_type']) {
                continue;
              }
            } else {
              decrypted = existingText;
            }
          } else if (encryptedText.isNotEmpty) {
            decrypted = await cryptoService.decryptChatMessage(
                encryptedText, widget.chat.id,
                message: Map<String, dynamic>.from(item));
            // Yield event loop to prevent UI stutter during heavy decryption loop
            await Future.delayed(Duration.zero);
          }

          final fileInfoJson = _mergeFileInfoWithCache(
            _parseFileInfo(Map<String, dynamic>.from(item), decrypted),
            existingFileUrl,
          );

          final messageType = item['message_type']?.toString() ??
              existingMap[msgId]?.messageType;
          final messageId = item['message_id']?.toString();
          if (isStructuredMessageType(messageType) &&
              encryptedText.isNotEmpty &&
              _isOwnStructuredAuthor(item, currentUser)) {
            sentCiphertexts[msgId] = encryptedText;
          }
          final completionStatusVal = item['completion_status'] != null
              ? jsonEncode(item['completion_status'])
              : null;
          final votesByOptionVal = _pollCounts(item);
          final itemMessageData = item['message_data'];
          final messageDataVal = _formatMessageData(item);
          final replyMarkupVal = (itemMessageData is Map &&
                  itemMessageData['reply_markup'] != null)
              ? jsonEncode(itemMessageData['reply_markup'])
              : null;

          final isServerRead = _parseIsRead(Map<String, dynamic>.from(item),
              isFavorites: widget.chat.isFavorites);
          final isReadFinal = isServerRead ||
              (existingMap.containsKey(msgId) && existingMap[msgId]!.isRead);
          final replyToIdVal = _serverReplyToId(item, messageType);
          final replyTextRaw = _parseReplyField(item['reply_text']);
          String? replyTextVal;
          if (replyTextRaw != null) {
            replyTextVal = await cryptoService.decryptChatMessage(
                    replyTextRaw, _replyCipherChatId(item, widget.chat.id)) ??
                replyTextRaw;
          }
          final replyAuthorNameVal = _parseReplyField(
              item['reply_author_name'] ?? item['reply_author']);

          companions.add(
            MessagesCompanion(
              serverMessageId: Value(msgId),
              chatId: Value(localId),
              senderId: Value(senderId),
              textContent: Value(decrypted ?? encryptedText),
              timestamp: Value(timestamp),
              fileUrl: Value(fileInfoJson),
              messageType: Value(messageType),
              messageId: Value(messageId),
              completionStatus: Value(completionStatusVal),
              votesByOption: Value(votesByOptionVal),
              userVotes: _pollSelection(item),
              isRead: Value(isReadFinal),
              replyToId: Value(replyToIdVal),
              replyText: Value(replyTextVal),
              replyAuthorName: Value(replyAuthorNameVal),
              replyMarkup: Value(replyMarkupVal),
              messageData: Value(messageDataVal),
            ),
          );
        }

        final replaced = await _saveStructuredHistory(companions, sentCiphertexts);
        newMessagesCount -= replaced.where((id) => !existingMap.containsKey(id)).length;

        if (mounted) {
          _applyDiscussionBinding(response);
          setState(() {
            if (newMessagesCount > 0) {
              _limit += newMessagesCount;
              _updateStream();
            }
          });
          _saveCachedReactions();
        }
      }
    } catch (e) {
      debugPrint('Error syncing latest messages: $e');
    }
  }

  double _estimateMessageHeight(Message msg) {
    double height = 7.0 +
        3.0 +
        14.0 +
        5.0; // vertical padding/margins + time row + safety margin

    if (msg.textContent.isNotEmpty && !msg.textContent.startsWith('{')) {
      final textLength = msg.textContent.length;
      final lines = (textLength / 32).ceil();
      height += lines * 19.0;
    }

    if (msg.fileUrl != null && msg.fileUrl!.isNotEmpty) {
      try {
        final fileData = jsonDecode(msg.fileUrl!);
        if (fileData is Map) {
          final type = fileData['type'];
          if (type == 'collage') {
            final filesList = fileData['files'] as List?;
            final fileCount = filesList?.length ?? 0;
            if (fileCount > 0) {
              height += ((fileCount / 2).ceil() * 120.0).clamp(120.0, 360.0);
            }
          } else if (type == 'video_message') {
            height += 170.0;
          } else if (type == 'voice') {
            height += 48.0;
          } else {
            final mime = (fileData['mime_type'] ?? '').toString().toLowerCase();
            final fileName =
                (fileData['file_name'] ?? '').toString().toLowerCase();
            final isImage = mime.startsWith('image/') ||
                fileName.endsWith('.jpg') ||
                fileName.endsWith('.jpeg') ||
                fileName.endsWith('.png') ||
                fileName.endsWith('.gif') ||
                fileName.endsWith('.webp');
            final isVideo = mime.startsWith('video/') ||
                fileName.endsWith('.mp4') ||
                fileName.endsWith('.mov') ||
                fileName.endsWith('.avi');

            if (isImage || isVideo) {
              height += 200.0;
            } else {
              height += 68.0;
            }
          }
        }
      } catch (_) {}
    } else if (msg.messageType == 'poll') {
      height += 220.0;
    } else if (msg.messageType == 'todo_list') {
      height += 200.0;
    }

    return height;
  }

  double _calculateScrollOffsetForIndex(int targetIndex) {
    double offset = 16.0; // bottom padding
    for (int i = 0; i < targetIndex; i++) {
      if (i >= _loadedMessages.length) break;
      offset += _estimateMessageHeight(_loadedMessages[i]);

      // Add estimated height of date separator (approx.loc_50.0 pixels including padding and margins)
      bool hasDateSeparator = false;
      if (i == _loadedMessages.length - 1) {
        hasDateSeparator = true;
      } else {
        final currentMsg = _loadedMessages[i];
        final nextMsg =
            _loadedMessages[i + 1]; // visually above currentMsg (older)
        if (currentMsg.timestamp.year != nextMsg.timestamp.year ||
            currentMsg.timestamp.month != nextMsg.timestamp.month ||
            currentMsg.timestamp.day != nextMsg.timestamp.day) {
          hasDateSeparator = true;
        }
      }
      if (hasDateSeparator) {
        offset += 50.0;
      }
    }
    return offset;
  }

  String _formatDateSeparator(DateTime dt) {
    dt = dt.toLocal();
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final targetDate = DateTime(dt.year, dt.month, dt.day);

    if (targetDate == today) {
      return l10n?.today ?? 'Today';
    } else if (targetDate == yesterday) {
      return l10n?.yesterday ?? 'Yesterday';
    } else {
      final months = [
        l10n?.monthJan ?? 'January',
        l10n?.monthFeb ?? 'February',
        l10n?.monthMar ?? 'March',
        l10n?.monthApr ?? 'April',
        l10n?.monthMay ?? 'May',
        l10n?.monthJun ?? 'June',
        l10n?.monthJul ?? 'July',
        l10n?.monthAug ?? 'August',
        l10n?.monthSep ?? 'September',
        l10n?.monthOct ?? 'October',
        l10n?.monthNov ?? 'November',
        l10n?.monthDec ?? 'December',
      ];
      final monthStr = months[dt.month - 1];
      if (dt.year == now.year) {
        return '${dt.day} $monthStr';
      } else {
        return '${dt.day} $monthStr ${dt.year}';
      }
    }
  }

  Element? _findElementByKey(Key key) {
    Element? foundElement;
    void visitor(Element element) {
      if (foundElement != null) return;
      if (element.widget.key == key) {
        foundElement = element;
        return;
      }
      element.visitChildren(visitor);
    }

    context.visitChildElements(visitor);
    return foundElement;
  }

  Future<void> _scrollToMessage(String msgId) async {
    final index =
        await _localChatRepo.getMessageIndexByServerId(widget.chat.id, msgId);
    debugPrint(
        '[_scrollToMessage] Target msgId: $msgId, resolved index in SQLite: $index');
    if (index != null && index != -1) {
      if (index >= _limit) {
        setState(() {
          _limit = index + 15;
          _updateStream();
        });

        int retries = 0;
        while (retries < 20 &&
            !_loadedMessages.any((m) => m.serverMessageId == msgId)) {
          await Future.delayed(const Duration(milliseconds: 100));
          retries++;
        }
        await Future.delayed(const Duration(milliseconds: 150));
      }

      if (_loadedMessages.isEmpty) {
        debugPrint('[_scrollToMessage] Warning: _loadedMessages is empty!');
        return;
      }

      final actualIndex =
          _loadedMessages.indexWhere((m) => m.serverMessageId == msgId);
      debugPrint(
          '[_scrollToMessage] Index in active list: $actualIndex, loaded count: ${_loadedMessages.length}');
      if (actualIndex != -1) {
        setState(() {
          _highlightedMessageId = msgId;
        });

        // Iterative jump loop: maxScrollExtent grows lazily as ListView
        // builds more off-screen items, so a single jump from offset 0
        // usually lands short. We keep recalculating and jumping until
        // the target element actually appears in the widget tree.
        Element? element;
        final targetKey = ValueKey('msg_${_loadedMessages[actualIndex].id}');
        final totalCount = _loadedMessages.length;
        final ratio = actualIndex / totalCount;

        for (int attempt = 0; attempt < 5; attempt++) {
          if (!_scrollController.hasClients) break;

          final maxScroll = _scrollController.position.maxScrollExtent;
          final targetOffset = (ratio * maxScroll).clamp(0.0, maxScroll);

          debugPrint(
              '[_scrollToMessage] Attempt ${attempt + 1}: jumpTo $targetOffset (maxScroll: $maxScroll)');
          _scrollController.jumpTo(targetOffset);

          // Let Flutter build the newly visible items
          await Future.delayed(const Duration(milliseconds: 80));

          element = _findElementByKey(targetKey);
          if (element != null) break;
        }

        // Final centering with smooth animation
        if (element != null) {
          debugPrint('[_scrollToMessage] Found element, centering...');
          await Scrollable.ensureVisible(
            element,
            alignment: 0.5,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        } else {
          debugPrint(
              '[_scrollToMessage] Warning: Element not found after all attempts');
        }

        Future.delayed(const Duration(milliseconds: 1500), () {
          if (mounted && _highlightedMessageId == msgId) {
            setState(() {
              _highlightedMessageId = null;
            });
          }
        });
      }
    } else {
      CustomToast.show(
        context,
        (AppLocalizations.of(context)
                ?.soobschenieNahoditsyaVysheVIstorii_dc90 ??
            'Fallback'),
      );
    }
  }

  /// Helper: only recreates the stream when needed, avoiding redundant StreamBuilder resets.
  void _updateStream() {
    if (widget.discussion != null) {
      _messagesStream = Stream.value(_discussionMessages);
      return;
    }
    _messagesStream = _localChatRepo.watchMessagesForServerChat(
      widget.chat.id,
      limit: _limit,
    );
  }

  Future<void> _loadDiscussion({bool more = false}) async {
    final discussion = widget.discussion;
    if (discussion == null || _isHistoryLoading) return;
    _isHistoryLoading = true;
    try {
      final api = context.read<ApiClient>();
      final crypto = context.read<CryptoService>();
      final path = '/channels/${discussion.channelId}/posts/'
          '${discussion.postId}/comments/';
      var offset = more ? max(0, _discussionStartOffset - 100) : 0;
      var limit = more ? _discussionStartOffset - offset : 100;
      var response = await api
          .get(path, queryParameters: {'offset': offset, 'limit': limit});
      var payload = Map<String, dynamic>.from(response.data as Map);
      if (!more) {
        final count = int.tryParse(payload['count']?.toString() ?? '') ?? 0;
        if (count > 100) {
          offset = count - 100;
          response = await api
              .get(path, queryParameters: {'offset': offset, 'limit': 100});
          payload = Map<String, dynamic>.from(response.data as Map);
        }
      }
      final groupId = int.tryParse(payload['group_id']?.toString() ?? '');
      final post = payload['post'] is Map
          ? Map<String, dynamic>.from(payload['post'] as Map)
          : null;
      final rows = (payload['comments'] as List? ?? [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final previousRows = !more && _discussionRows.isNotEmpty
          ? _discussionRows.where((old) => !rows
              .any((fresh) => fresh['id']?.toString() == old['id']?.toString()))
          : const <Map<String, dynamic>>[];
      final allRows =
          more ? [...rows, ..._discussionRows] : [...previousRows, ...rows];
      if (!more && previousRows.isNotEmpty) {
        offset = min(offset, _discussionStartOffset);
      }
      final messages = <Message>[];
      if (groupId != null) {
        for (final row in allRows.reversed) {
          _cacheUserProfileFromMap(row);
          final encrypted = row['encrypted_text']?.toString() ?? '';
          final plain = await crypto.decryptChatMessage(
                  encrypted, 'group_$groupId',
                  message: row) ??
              '[Не удалось расшифровать]';
          final id = int.tryParse(row['id']?.toString() ?? '');
          if (id == null) continue;
          messages.add(Message(
            id: id,
            serverMessageId: '$id',
            chatId: -1,
            senderId: row['author_username']?.toString() ??
                row['author_id']?.toString() ??
                'unknown',
            textContent: plain,
            fileUrl: _parseFileInfo(row, plain),
            isRead: true,
            timestamp: _parseDateTime(row['created_at']) ?? DateTime.now(),
            messageType: row['message_type']?.toString() ?? 'regular',
            messageData: _formatMessageData(row),
          ));
        }
      }
      if (post != null) {
        final origin = await crypto.decryptChatMessage(
          post['encrypted_text']?.toString() ?? '',
          'channel_${discussion.channelId}',
          message: post,
        );
        messages.add(Message(
          id: discussion.postId,
          serverMessageId: '${discussion.postId}',
          chatId: -1,
          senderId: 'me',
          textContent: origin ?? '[Не удалось расшифровать]',
          fileUrl: _parseFileInfo(post, origin),
          isRead: true,
          timestamp: _parseDateTime(post['created_at']) ?? DateTime.now(),
          messageType: post['message_type']?.toString() ?? 'regular',
          messageData: _formatMessageData(post),
        ));
      }
      if (!mounted) return;
      setState(() {
        _discussionRows
          ..clear()
          ..addAll(allRows);
        _discussionMessages = messages;
        _discussionMirrorId =
            int.tryParse(payload['group_post_id']?.toString() ?? '');
        _discussionChannelName =
            payload['channel_name']?.toString() ?? discussion.channelName;
        _discussionStartOffset = offset;
        _hasMoreMessages = offset > 0;
        _isMember = payload['is_member'] == true;
        _localChatId = -1;
        _isLoading = false;
        _chatName = 'Комментарии';
        _updateStream();
      });
    } catch (error) {
      debugPrint('Failed to load channel discussion: $error');
      if (mounted) setState(() => _isLoading = false);
    } finally {
      _isHistoryLoading = false;
    }
  }

  Future<void> _loadMoreMessages() async {
    if (_isHistoryLoading) return;
    if (widget.discussion != null) {
      if (_hasMoreMessages) await _loadDiscussion(more: true);
      return;
    }

    final localId = _localChatId;
    if (localId == null) return;

    // Set loading flag without rebuilding stream
    setState(() => _isHistoryLoading = true);

    try {
      final localCount = await _localChatRepo.getMessageCount(localId);
      if (!mounted) return;

      // If we have more messages locally than what we are currently showing, just show them
      if (localCount > _limit) {
        if (mounted) {
          setState(() {
            _limit = (_limit + 20).clamp(0, localCount);
            _updateStream();
            _isHistoryLoading = false;
          });
        }
        return;
      }

      // If we don't have more messages locally, fetch from the server
      if (!_hasMoreMessages) {
        if (mounted) setState(() => _isHistoryLoading = false);
        return;
      }

      final cryptoService = context.read<CryptoService>();
      final currentUser = context.read<AuthProvider>().user;
      final response = await _chatService.getEncryptedMessages(
        widget.chat.id,
        limit: 20,
        offset: localCount,
      );

      if (!mounted) return;
      if (response != null) {
        final results = response['results'] as List<dynamic>? ?? [];
        if (results.isEmpty) {
          if (mounted) {
            _applyDiscussionBinding(response);
            setState(() {
              _hasMoreMessages = false;
              _isHistoryLoading = false;
            });
          }
          return;
        }

        final List<MessagesCompanion> companions = [];
        final sentCiphertexts = <String, String>{};
        final msgIds = results
            .map((item) => item['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();

        final existingMessages =
            await _localChatRepo.getMessagesByServerIds(msgIds);
        final existingMap = {
          for (final m in existingMessages) m.serverMessageId: m
        };

        for (final item in results) {
          _cacheUserProfileFromMap(Map<String, dynamic>.from(item));
          final msgId = item['id']?.toString() ?? '';
          if (msgId.isNotEmpty &&
              item['reactions'] != null &&
              item['reactions'] is List) {
            _messageReactions[msgId] = List<dynamic>.from(item['reactions']);
          }
          final senderId = item['author_username']?.toString() ?? 'unknown';
          final encryptedText = item['encrypted_text']?.toString() ?? '';
          final timestamp =
              _parseDateTime(item['created_at']) ?? DateTime.now();

          String? decrypted;
          String? existingFileUrl;
          if (existingMap.containsKey(msgId)) {
            final existingMsg = existingMap[msgId]!;
            final existingText = existingMsg.textContent;
            existingFileUrl = existingMsg.fileUrl;
            final incomingVersion = isStructuredMessageType(item['message_type'])
                ? DateTime.tryParse((item['updated_at'] ?? item['created_at'])?.toString() ?? '')
                : null;
            final cachedVersion = _storedStructuredVersion(existingMsg);
            if (incomingVersion != null &&
                cachedVersion != null &&
                incomingVersion.isBefore(cachedVersion)) {
              continue;
            }
            final structuredChanged = incomingVersion != null &&
                (cachedVersion == null || incomingVersion.isAfter(cachedVersion));
            if ((structuredChanged || cryptoService.isEncryptedMessage(existingText)) &&
                encryptedText.isNotEmpty) {
              decrypted = await cryptoService.decryptChatMessage(
                  encryptedText, widget.chat.id,
                  message: Map<String, dynamic>.from(item));
              await Future.delayed(Duration.zero);
              if (structuredChanged && xbTodoMap(decrypted)['type'] != item['message_type']) {
                continue;
              }
            } else {
              decrypted = existingText;
            }
          } else if (encryptedText.isNotEmpty) {
            decrypted = await cryptoService.decryptChatMessage(
                encryptedText, widget.chat.id,
                message: Map<String, dynamic>.from(item));
            // Yield event loop to prevent UI stutter during heavy decryption loop
            await Future.delayed(Duration.zero);
          }

          final fileInfoJson = _mergeFileInfoWithCache(
            _parseFileInfo(Map<String, dynamic>.from(item), decrypted),
            existingFileUrl,
          );

          final messageType = item['message_type']?.toString() ??
              existingMap[msgId]?.messageType;
          final messageId = item['message_id']?.toString();
          if (isStructuredMessageType(messageType) &&
              encryptedText.isNotEmpty &&
              _isOwnStructuredAuthor(item, currentUser)) {
            sentCiphertexts[msgId] = encryptedText;
          }
          final completionStatusVal = item['completion_status'] != null
              ? jsonEncode(item['completion_status'])
              : null;
          final votesByOptionVal = _pollCounts(item);
          final itemMessageData = item['message_data'];
          final messageDataVal = _formatMessageData(item);
          final replyMarkupVal = (itemMessageData is Map &&
                  itemMessageData['reply_markup'] != null)
              ? jsonEncode(itemMessageData['reply_markup'])
              : null;

          final isServerRead = _parseIsRead(Map<String, dynamic>.from(item),
              isFavorites: widget.chat.isFavorites);
          final isReadFinal = isServerRead ||
              (existingMap.containsKey(msgId) && existingMap[msgId]!.isRead);

          final replyToIdVal = _serverReplyToId(item, messageType);
          final replyTextRaw = _parseReplyField(item['reply_text']);
          String? replyTextVal;
          if (replyTextRaw != null) {
            replyTextVal = await cryptoService.decryptChatMessage(
                    replyTextRaw, _replyCipherChatId(item, widget.chat.id)) ??
                replyTextRaw;
          }
          final replyAuthorNameVal = _parseReplyField(
              item['reply_author_name'] ?? item['reply_author']);

          companions.add(
            MessagesCompanion(
              serverMessageId: Value(msgId),
              chatId: Value(localId),
              senderId: Value(senderId),
              textContent: Value(decrypted ?? encryptedText),
              timestamp: Value(timestamp),
              fileUrl: Value(fileInfoJson),
              messageType: Value(messageType),
              messageId: Value(messageId),
              completionStatus: Value(completionStatusVal),
              votesByOption: Value(votesByOptionVal),
              userVotes: _pollSelection(item),
              isRead: Value(isReadFinal),
              replyToId: Value(replyToIdVal),
              replyText: Value(replyTextVal),
              replyAuthorName: Value(replyAuthorNameVal),
              replyMarkup: Value(replyMarkupVal),
              messageData: Value(messageDataVal),
            ),
          );
        }

        await _saveStructuredHistory(companions, sentCiphertexts);

        if (mounted) {
          _applyDiscussionBinding(response);
          // Update the stream and pagination together.
          setState(() {
            _limit = localCount + results.length + _loadedMessages.where(
              (message) => isPendingStructuredMessage(message.serverMessageId),
            ).length;
            _updateStream();
            if (results.length < 20) _hasMoreMessages = false;
            _isHistoryLoading = false;
          });
          _saveCachedReactions();
        }
      } else {
        if (mounted) {
          setState(() {
            _hasMoreMessages = false;
            _isHistoryLoading = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading message history: $e');
      if (mounted) setState(() => _isHistoryLoading = false);
    }
  }

  Future<void> _handleWsEvent(Map<String, dynamic> event) async {
    final type = event['type']?.toString();
    if (widget.discussion != null) {
      final replyId = int.tryParse(
          (event['reply_to'] ?? event['reply_to_id'])?.toString() ?? '');
      if ((type == 'channel_comment' || type == 'encrypted_message') &&
          replyId == _discussionMirrorId) {
        await _loadDiscussion();
      }
      return;
    }
    if (type == 'error' && event['code'] == 'channel_post_forbidden' &&
        widget.chat.isChannel && mounted) {
      _localChatRepo.setChannelPostingPermission(widget.chat.id, false);
      setState(() => _canWrite = false);
      if (event['message'] is String) {
        CustomToast.show(context, event['message'] as String, type: ToastType.error);
      }
      final clientId = event['client_message_id'];
      if (clientId is String &&
          (_pendingTextTempIds.remove(clientId) ||
              isPendingStructuredMessage(clientId))) {
        await _localChatRepo.deleteMessageByServerId(clientId);
      }
      return;
    }
    if (type == 'error' &&
        const {
          'reaction_limit', 'xb_required', 'invalid_reaction', 'reaction_not_allowed',
          'invalid_poll', 'invalid_options', 'invalid_option', 'invalid_mode',
          'invalid_poll_settings', 'correct_answer_required', 'invalid_explanation',
          'todo_invalid', 'todo_invalid_assignee', 'todo_xb_required', 'todo_scope', 'todo_forbidden',
        }.contains(event['code']) &&
        event['message'] is String && mounted) {
      CustomToast.show(
        context,
        event['message'] as String,
        type: ToastType.error,
      );
      return;
    }

    if (type == 'structured_message_updated') {
      if (_areSameChat(event['chat_id']?.toString(), widget.chat.id)) {
        try {
          final id = int.tryParse(event['message_id']?.toString() ?? '');
          if (id == null) return;
          final snapshot = event['message'] is Map
              ? event
              : await _getStructuredSnapshot(context.read<ApiClient>(), id);
          if (mounted) await _applyStructuredSnapshot(snapshot);
        } catch (error) {
          debugPrint('Could not refresh structured message: $error');
        }
      }
      return;
    }

    if (type == 'comment_count_update') {
      final postId = int.tryParse(event['post_id']?.toString() ?? '');
      if (widget.chat.isChannel && postId != null) {
        _requestedCommentSummaryIds.remove(postId);
        _queueCommentSummary(postId);
      }
      return;
    }
    if (type == 'slow_mode_activated') {
      _startSlowModeTimer(event['duration_seconds']);
      return;
    }

    if (type == 'user_typing' || type == 'typing') {
      final userId =
          event['user_id']?.toString() ?? event['username']?.toString();
      if (userId != null && userId.isNotEmpty) {
        final eventIsTyping = event['is_typing'] == true;
        final action = event['action']?.toString() ?? 'typing';

        // 🟢 Игнорируем собственные события "печатает"
        final currentUser = context.read<AuthProvider>().user;
        final currentUserId = currentUser?.id.toString();
        final currentUsername = currentUser?.username;
        if ((currentUserId != null &&
                currentUserId.isNotEmpty &&
                userId == currentUserId) ||
            (currentUsername != null &&
                currentUsername.isNotEmpty &&
                event['username']?.toString() == currentUsername)) {
          return;
        }

        String getActionText(String? action) {
          switch (action) {
            case 'recording_voice':
              return (AppLocalizations.of(context)?.zapisyvaetGolosovoe_2a5c ??
                  'Fallback');
            case 'sending_photo':
              return (AppLocalizations.of(context)?.otpravlyaetFoto_67c1 ??
                  'Fallback');
            case 'sending_video':
              return (AppLocalizations.of(context)?.otpravlyaetVideo_ce80 ??
                  'Fallback');
            case 'sending_file':
              return (AppLocalizations.of(context)?.otpravlyaetFayl_5e88 ??
                  'Fallback');
            case 'typing':
            default:
              return (AppLocalizations.of(context)?.pechataet_812c ??
                  'Fallback');
          }
        }

        String getLottieAsset(String? action) {
          switch (action) {
            case 'recording_voice':
              return 'assets/animations/recording_voice.json';
            case 'sending_photo':
              return 'assets/animations/sending_photo.json';
            case 'sending_video':
              return 'assets/animations/sending_video.json';
            case 'sending_file':
              return 'assets/animations/sending_file.json';
            case 'typing':
            default:
              return 'assets/animations/typing.json';
          }
        }

        if (widget.chat.isPersonal) {
          final otherId = _otherUser?['id']?.toString();
          final otherUsername = _otherUser?['username']?.toString();
          if (userId == otherId ||
              event['username']?.toString() == otherUsername) {
            _typingTimer?.cancel();
            _typingStatus.value = eventIsTyping
                ? (
                    text: getActionText(action),
                    animation: getLottieAsset(action),
                  )
                : null;
            if (eventIsTyping) {
              _typingTimer = Timer(const Duration(seconds: 5), () {
                if (mounted) _typingStatus.value = null;
              });
            }
          }
        } else {
          void stopTyping() {
            _typingUsers.remove(userId);
            _typingLottiePaths.remove(userId);
            _typingTimers.remove(userId)?.cancel();
            _updateGroupTypingStatus();
          }

          if (eventIsTyping) {
            _typingUsers[userId] = getActionText(action);
            _typingLottiePaths[userId] = getLottieAsset(action);
            _updateGroupTypingStatus();
            _typingTimers[userId]?.cancel();
            _typingTimers[userId] = Timer(const Duration(seconds: 5), () {
              if (mounted) stopTyping();
            });
          } else {
            stopTyping();
          }
        }
        return;
      }

      if (type == 'user_status_update') {
        if (mounted && widget.chat.isPersonal && _otherUser != null) {
          final eventUserId = event['user_id']?.toString();
          final eventUsername = event['username']?.toString();
          final otherId = _otherUser!['id']?.toString();
          final otherUsername = _otherUser!['username']?.toString();

          if ((eventUserId != null && eventUserId == otherId) ||
              (eventUsername != null && eventUsername == otherUsername)) {
            setState(() {
              _otherUser!['is_online'] = event['is_online'];
              _otherUser!['online'] =
                  event['is_online']; // Sync both properties
              _otherUser!['last_seen'] = event['timestamp'];
            });
          }
        }
        return;
      }

      if (type == 'chat_user_status') {
        if (mounted) {
          setState(() {
            _otherUser ??= {};
            _otherUser!['online_count'] = event['online_count'];
          });
        }
        return;
      }
    }

    if (type == 'reaction_update') {
      final msgIdRaw = event['message_id'];
      final msgId =
          msgIdRaw is int ? msgIdRaw : int.tryParse(msgIdRaw?.toString() ?? '');
      final action = event['action']?.toString();
      final emoji = event['emoji']?.toString();
      final userIdRaw = event['user_id'];
      final userId = userIdRaw is int
          ? userIdRaw
          : int.tryParse(userIdRaw?.toString() ?? '');

      if (msgId != null && emoji != null && userId != null) {
        if (mounted) {
          setState(() {
            // Find the matching message in _loadedMessages by numeric server id
            final match = _loadedMessages.cast<Message?>().firstWhere(
              (m) {
                final parsed = int.tryParse(m!.serverMessageId) ?? m.id;
                return parsed == msgId;
              },
              orElse: () => null,
            );
            final key = match?.serverMessageId ?? msgId.toString();
            final reactions = List<dynamic>.from(_messageReactions[key] ?? []);

            reactions.removeWhere((r) {
              final rUserIdRaw = r['user_id'];
              final rUserId = rUserIdRaw is int
                  ? rUserIdRaw
                  : int.tryParse(rUserIdRaw?.toString() ?? '');
              return rUserId == userId && r['emoji'] == emoji;
            });

            if (action == 'add') {
              reactions.add({
                'user_id': userId,
                'user_username': event['user_username'] ?? '',
                'user_first_name': event['user_first_name'] ?? '',
                'user_avatar': event['user_avatar'] ?? '',
                'user_avatar_gradient': event['user_avatar_gradient'] ?? '',
                'emoji': emoji,
                'created_at':
                    event['timestamp'] ?? DateTime.now().toIso8601String(),
              });
            }
            _messageReactions[key] = reactions;
          });
          _saveCachedReactions();
        }
      }
      return;
    }

    if (type == 'messages_read' ||
        type == 'message_read' ||
        type == 'read_event' ||
        type == 'messages_marked_read' ||
        type == 'read_receipt') {
      final eventChatId =
          event['chat_id']?.toString() ?? event['chatId']?.toString();
      if (eventChatId == null || _areSameChat(eventChatId, widget.chat.id)) {
        final localId = _localChatId;
        if (localId != null) {
          final rawIds = event['message_ids'] ??
              event['ids'] ??
              event['message_id'] ??
              event['server_message_id'];
          List<String>? serverMessageIds;
          if (rawIds is List) {
            serverMessageIds = rawIds.map((e) => e.toString()).toList();
          } else if (rawIds != null) {
            serverMessageIds = [rawIds.toString()];
          }
          await _localChatRepo.markMessagesAsReadInDb(localId,
              serverMessageIds: serverMessageIds);
          if (mounted) {
            setState(() {});
          }
        }
      }
      return;
    }

    if (type == 'voice_message') {
      await _handleIncomingVoiceMessage(event);
      return;
    }

    if (type == 'video_message') {
      await _handleIncomingVideoMessage(event);
      return;
    }

    if (type == 'channel_post_mirror') {
      if (!widget.chat.isGroup) return;
      event = {
        ...event,
        'id': event['group_message_id'],
        'chat_id': widget.chat.id,
        'message_type': 'channel_post_mirror',
      };
    }
    if (type == 'channel_comment' || event['is_channel_comment'] == true) {
      if (widget.chat.isChannel) {
        final postId = int.tryParse(
            (event['reply_to'] ?? event['reply_to_id'])?.toString() ?? '');
        if (postId != null) {
          _requestedCommentSummaryIds.remove(postId);
          _queueCommentSummary(postId);
        }
        return;
      }
      if (!widget.chat.isGroup) return;
      event = {...event, 'chat_id': widget.chat.id, 'message_type': 'regular'};
    }

    if (type != 'encrypted_message' &&
        type != 'channel_post_mirror' &&
        type != 'channel_comment' &&
        type != 'poll_message' &&
        type != 'todo_list_message' &&
        type != 'file_message' &&
        type != 'file') {
      if (type == 'todo_completion_update') {
        await _handleTodoCompletionUpdate(event);
        return;
      }
      if (type == 'poll_vote_update') {
        await _handlePollVoteUpdate(event);
        return;
      }
      return;
    }

    final chatId = event['chat_id']?.toString();
    final encryptedText = event['encrypted_text']?.toString() ??
        event['encrypted_content']?.toString();

    if (chatId == null ||
        !_areSameChat(chatId, widget.chat.id) ||
        encryptedText == null) return;

    _cacheUserProfileFromMap(Map<String, dynamic>.from(event));

    final cryptoService = context.read<CryptoService>();
    final decrypted = await cryptoService
        .decryptChatMessage(encryptedText, widget.chat.id, message: event);
    if (!mounted || !_areSameChat(chatId, widget.chat.id)) return;

    final localId = _localChatId;
    if (localId != null) {
      final timestamp = _parseDateTime(event['created_at']) ?? DateTime.now();
      final senderId = event['author_username']?.toString() ??
          event['author_id']?.toString() ??
          event['sender_id']?.toString() ??
          event['creator_username']?.toString() ??
          event['creator_id']?.toString() ??
          'system';
      final msgId = event['id']?.toString() ??
          'ws_${DateTime.now().millisecondsSinceEpoch}';

      String? fileInfoJson =
          _parseFileInfo(Map<String, dynamic>.from(event), decrypted);

      String? messageType = event['message_type']?.toString();
      messageType = inferChatMessageType(event, fallback: messageType);
      if (messageType == null) {
        if (type == 'todo_list_message') messageType = 'todo_list';
        if (type == 'poll_message') messageType = 'poll';
      }
      final messageId = event['message_id']?.toString();
      final completionStatusVal = event['completion_status'] != null
          ? jsonEncode(event['completion_status'])
          : null;
      final votesByOptionVal = _pollCounts(event);
      final eventMessageData = event['message_data'];
      final messageDataVal = _formatMessageData({
        ...event,
        'message_type': messageType,
      });
      final replyMarkupVal =
          (eventMessageData is Map && eventMessageData['reply_markup'] != null)
              ? jsonEncode(eventMessageData['reply_markup'])
              : null;

      final bool isAlreadyKnown = _initialMessageIds.contains(msgId) ||
          _animatedMessageIds.contains(msgId);
      final currentUser2 = context.read<AuthProvider>().user;
      final isOutgoing = senderId == currentUser2?.username ||
          senderId == currentUser2?.id?.toString();

      final replyToIdVal = _serverReplyToId(event, messageType);
      final replyTextRaw = _parseReplyField(event['reply_text']);
      String? replyTextVal;
      if (replyTextRaw != null) {
        replyTextVal = await cryptoService.decryptChatMessage(
                replyTextRaw, _replyCipherChatId(event, widget.chat.id)) ??
            replyTextRaw;
      }
      final replyAuthorNameVal =
          _parseReplyField(event['reply_author_name'] ?? event['reply_author']);

      // A bot response can arrive while our optimistic message is still
      // pending. Only an echo authored by the current user may acknowledge it.
      var replacedStructured = false;
      if (isOutgoing &&
          !isStructuredMessageType(messageType) &&
          _pendingTextTempIds.isNotEmpty) {
        final tempId = _pendingTextTempIds.removeAt(0);
        String? finalFileUrl = fileInfoJson;
        String? finalMessageType = messageType;
        String? finalMessageData = messageDataVal;
        try {
          final existing =
              await _localChatRepo.getMessagesByServerIds([tempId]);
          if (existing.isNotEmpty &&
              xbTodoMap(messageDataVal)['link_preview'] is! Map) {
            final localPreview =
                xbTodoMap(existing.first.messageData)['link_preview'];
            if (localPreview is Map) {
              finalMessageData = _formatMessageData({
                ...event,
                'link_preview': localPreview,
              });
            }
          }
          if (existing.isNotEmpty && existing.first.fileUrl != null) {
            final oldParsed = jsonDecode(existing.first.fileUrl!);
            if (oldParsed is Map) {
              final newParsed =
                  finalFileUrl != null ? jsonDecode(finalFileUrl) : null;
              final Map<String, dynamic> merged = newParsed is Map
                  ? Map<String, dynamic>.from(newParsed)
                  : Map<String, dynamic>.from(oldParsed);
              if (oldParsed['local_path'] != null) {
                merged['local_path'] = oldParsed['local_path'];
              }
              final oldFiles = oldParsed['files'];
              final newFiles = merged['files'];
              if (oldFiles is List && newFiles is List) {
                merged['files'] = List.generate(newFiles.length, (index) {
                  final newFile = newFiles[index];
                  if (newFile is! Map) return newFile;
                  final file = Map<String, dynamic>.from(newFile);
                  if (index < oldFiles.length && oldFiles[index] is Map) {
                    final oldFile = oldFiles[index] as Map;
                    if (oldFile['local_path'] != null) {
                      file['local_path'] = oldFile['local_path'];
                    }
                  }
                  return file;
                });
              }
              if (oldParsed['type'] != null &&
                  (merged['type'] == null || merged['type'] == 'file')) {
                merged['type'] = oldParsed['type'];
              }
              finalFileUrl = jsonEncode(merged);
              if (existing.first.messageType != null &&
                  (finalMessageType == null || finalMessageType == 'file')) {
                finalMessageType = existing.first.messageType;
              }
            }
          }
        } catch (_) {}

        await _localChatRepo.updateMessageServerId(
          tempId,
          msgId,
          fileUrl: finalFileUrl,
          messageType: finalMessageType,
          timestamp: timestamp,
          messageData: finalMessageData == null
              ? const Value.absent()
              : Value(finalMessageData),
        );
        _outgoingTransfers.remove(tempId);
        _messagesToAnimate.remove(tempId);
        _animatedMessageIds.add(msgId);
      } else {
        final confirmed = MessagesCompanion(
            serverMessageId: Value(msgId),
            chatId: Value(localId),
            senderId: Value(senderId),
            textContent: Value(decrypted ?? encryptedText),
            timestamp: Value(timestamp),
            fileUrl: Value(fileInfoJson),
            messageType: Value(messageType),
            messageId: Value(messageId),
            completionStatus: Value(completionStatusVal),
            votesByOption: Value(votesByOptionVal),
            userVotes: _pollSelection(event),
            isRead: Value(isOutgoing
                ? false
                : _parseIsRead(Map<String, dynamic>.from(event),
                    isFavorites: widget.chat.isFavorites)),
            replyToId: Value(replyToIdVal),
            replyText: Value(replyTextVal),
            replyAuthorName: Value(replyAuthorNameVal),
            replyMarkup: Value(replyMarkupVal),
            messageData: Value(messageDataVal),
        );
        if (isStructuredMessageType(messageType) &&
            _isOwnStructuredAuthor(event, currentUser2)) {
          final pendingId = await pendingStructuredMessageId(encryptedText);
          replacedStructured = await _localChatRepo.confirmPendingStructuredMessage(
            pendingId, confirmed, keepPendingText: decrypted == null,
          );
          if (replacedStructured) {
            _messagesToAnimate.remove(pendingId);
            _animatedMessageIds.add(msgId);
          }
        }
        if (!replacedStructured) await _localChatRepo.saveMessage(confirmed);
      }

      if (!isAlreadyKnown && !replacedStructured) {
        _messagesToAnimate.add(msgId);
        if (mounted) {
          setState(() {
            _limit++;
            _updateStream();
          });
        }
      }

      if (!mounted) return;
      // Mark the message as read on the server only for incoming messages
      final currentUser = context.read<AuthProvider>().user;
      final isMyMessage = senderId == currentUser?.username ||
          senderId == currentUser?.id?.toString();
      if (!isMyMessage) {
        _markChatAsRead();
      }

      // Update local chat preview
      final updatedChat = ChatModel(
        id: widget.chat.id,
        name: widget.chat.name,
        avatar: widget.chat.avatar,
        avatarGradient: widget.chat.avatarGradient,
        lastMessage: decrypted ?? encryptedText,
        lastMessageTime: timestamp,
        unreadCount: 0,
        isGroup: widget.chat.isGroup,
        isChannel: widget.chat.isChannel,
        isPersonal: widget.chat.isPersonal,
        isFavorites: widget.chat.isFavorites,
        otherUser: _otherUser,
        isEncrypted: decrypted == null,
        isArchived: widget.chat.isArchived,
        archivedAt: widget.chat.archivedAt,
        lastMessageType: messageType,
      );
      await _localChatRepo.saveChat(updatedChat);
    }
  }

  Future<void> _handleIncomingVoiceMessage(Map<String, dynamic> event) async {
    if (event['is_channel_comment'] == true && widget.chat.isChannel) return;
    final chatId = event['chat_id']?.toString();
    if (chatId == null || !_areSameChat(chatId, widget.chat.id)) return;

    final localId = _localChatId;
    if (localId == null) return;

    final fileId = event['file_id']?.toString();
    if (fileId == null) return;

    final timestamp = _parseDateTime(event['created_at']) ?? DateTime.now();
    final senderId = event['author_username']?.toString() ??
        event['author_id']?.toString() ??
        event['sender_id']?.toString() ??
        'system';
    final msgId = event['id']?.toString() ??
        event['message_id']?.toString() ??
        'ws_${timestamp.millisecondsSinceEpoch}';

    final duration = event['duration'] is num
        ? (event['duration'] as num).toInt()
        : int.tryParse(event['duration']?.toString() ?? '') ?? 0;
    final mimeType = event['mime_type']?.toString() ?? 'audio/wav';

    // Сверка с оптимистичной отправкой: если это эхо нашего же ГС,
    // схлопываем temp-сообщение в реальное (без дубля и без новой анимации),
    // сохраняя local_path — чтобы наше сообщение проигрывалось из локального файла.
    final String? tempId = _pendingVoiceTempIds.remove(fileId);
    final String? localPath = _pendingVoiceLocalPaths.remove(fileId);
    final bool isOwnEcho = tempId != null;

    if (isOwnEcho) {
      await _localChatRepo.deleteMessageByServerId(tempId);
      _messagesToAnimate.remove(tempId);
      _animatedMessageIds
          .add(msgId); // считаем уже "проявленным" — не анимируем заново
    }

    // Шаблон голосового: плеер сам подгрузит и расшифрует файл по file_id.
    // Для своего сообщения добавляем local_path для мгновенного проигрывания.
    final fileInfoJson = jsonEncode({
      'type': 'voice',
      'file_id': fileId,
      'duration': duration,
      'mime_type': mimeType,
      if (localPath != null) 'local_path': localPath,
    });

    final bool isAlreadyKnown = isOwnEcho ||
        _initialMessageIds.contains(msgId) ||
        _animatedMessageIds.contains(msgId);

    await _localChatRepo.saveMessage(
      MessagesCompanion(
        serverMessageId: Value(msgId),
        chatId: Value(localId),
        senderId: Value(senderId),
        textContent: Value(fileInfoJson),
        timestamp: Value(timestamp),
        fileUrl: Value(fileInfoJson),
        messageType: const Value('voice'),
      ),
    );

    if (!isAlreadyKnown) {
      _messagesToAnimate.add(msgId);
    }
    if (mounted) {
      setState(() {
        if (!isAlreadyKnown) _limit++;
        _updateStream();
      });
    }

    _markChatAsRead();

    final updatedChat = ChatModel(
      id: widget.chat.id,
      name: widget.chat.name,
      avatar: widget.chat.avatar,
      avatarGradient: widget.chat.avatarGradient,
      lastMessage: (AppLocalizations.of(context)?.golosovoeSoobschenie_4a85 ??
          'Fallback'),
      lastMessageTime: timestamp,
      unreadCount: 0,
      isGroup: widget.chat.isGroup,
      isChannel: widget.chat.isChannel,
      isPersonal: widget.chat.isPersonal,
      isFavorites: widget.chat.isFavorites,
      otherUser: _otherUser,
      isEncrypted: false,
      isArchived: widget.chat.isArchived,
      archivedAt: widget.chat.archivedAt,
      lastMessageType: 'voice',
    );
    await _localChatRepo.saveChat(updatedChat);
  }

  Future<void> _handleIncomingVideoMessage(Map<String, dynamic> event) async {
    if (event['is_channel_comment'] == true && widget.chat.isChannel) return;
    final chatId = event['chat_id']?.toString();
    if (chatId == null || !_areSameChat(chatId, widget.chat.id)) return;

    final localId = _localChatId;
    if (localId == null) return;

    final fileId = event['file_id']?.toString();
    if (fileId == null) return;

    final timestamp = _parseDateTime(event['created_at']) ?? DateTime.now();
    final senderId = event['author_username']?.toString() ??
        event['author_id']?.toString() ??
        event['sender_id']?.toString() ??
        'system';
    final msgId = event['id']?.toString() ??
        event['message_id']?.toString() ??
        'ws_${timestamp.millisecondsSinceEpoch}';

    final duration = event['duration'] is num
        ? (event['duration'] as num).toDouble()
        : double.tryParse(event['duration']?.toString() ?? '') ?? 0.0;

    final String? tempId = _pendingVideoTempIds.remove(fileId);
    final String? localPath = _pendingVideoLocalPaths.remove(fileId);
    final bool isOwnEcho = tempId != null;

    if (isOwnEcho) {
      await _localChatRepo.deleteMessageByServerId(tempId);
      _messagesToAnimate.remove(tempId);
      _animatedMessageIds.add(msgId);
    }

    final fileInfoJson = jsonEncode({
      'type': 'video_message',
      'file_id': fileId,
      'duration': duration,
      'mime_type': 'video/mp4',
      if (localPath != null) 'local_path': localPath,
    });

    final bool isAlreadyKnown = isOwnEcho ||
        _initialMessageIds.contains(msgId) ||
        _animatedMessageIds.contains(msgId);

    await _localChatRepo.saveMessage(
      MessagesCompanion(
        serverMessageId: Value(msgId),
        chatId: Value(localId),
        senderId: Value(senderId),
        textContent: Value(fileInfoJson),
        timestamp: Value(timestamp),
        fileUrl: Value(fileInfoJson),
        messageType: const Value('video_message'),
        messageId: Value(msgId),
      ),
    );

    if (!isAlreadyKnown) {
      _messagesToAnimate.add(msgId);
    }
    if (mounted) {
      setState(() {
        if (!isAlreadyKnown) _limit++;
        _updateStream();
      });
    }

    _markChatAsRead();

    final updatedChat = ChatModel(
      id: widget.chat.id,
      name: widget.chat.name,
      avatar: widget.chat.avatar,
      avatarGradient: widget.chat.avatarGradient,
      lastMessage:
          (AppLocalizations.of(context)?.videosoobschenie_57f1 ?? 'Fallback'),
      lastMessageTime: timestamp,
      unreadCount: 0,
      isGroup: widget.chat.isGroup,
      isChannel: widget.chat.isChannel,
      isPersonal: widget.chat.isPersonal,
      isFavorites: widget.chat.isFavorites,
      otherUser: _otherUser,
      isEncrypted: false,
      isArchived: widget.chat.isArchived,
      archivedAt: widget.chat.archivedAt,
      lastMessageType: 'video_message',
    );
    await _localChatRepo.saveChat(updatedChat);
  }

  Future<String?> _insertOptimisticVideoMessage(
      String path, double duration) async {
    final localId = _localChatId;
    if (localId == null) return null;

    final currentUser = context.read<AuthProvider>().user;
    final senderId =
        currentUser?.username ?? currentUser?.id.toString() ?? 'me';
    final timestamp = DateTime.now();
    final tempId = 'temp_video_${timestamp.millisecondsSinceEpoch}';

    final fileInfoJson = jsonEncode({
      'type': 'video_message',
      'file_id': tempId,
      'duration': duration,
      'mime_type': 'video/mp4',
      'local_path': path,
    });

    await _localChatRepo.saveMessage(
      MessagesCompanion(
        serverMessageId: Value(tempId),
        chatId: Value(localId),
        senderId: Value(senderId),
        textContent: Value(fileInfoJson),
        timestamp: Value(timestamp),
        fileUrl: Value(fileInfoJson),
        messageType: const Value('video_message'),
        messageId: Value(tempId),
      ),
    );

    if (mounted) {
      setState(() {
        _limit++;
        _updateStream();
      });
    }

    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });

    final updatedChat = ChatModel(
      id: widget.chat.id,
      name: widget.chat.name,
      avatar: widget.chat.avatar,
      avatarGradient: widget.chat.avatarGradient,
      lastMessage:
          '${AppLocalizations.of(context)?.videoMessage ?? 'Video message'} • ${duration.toStringAsFixed(1)}s',
      lastMessageTime: timestamp,
      unreadCount: widget.chat.unreadCount,
      isGroup: widget.chat.isGroup,
      isChannel: widget.chat.isChannel,
      isPersonal: widget.chat.isPersonal,
      isFavorites: widget.chat.isFavorites,
      otherUser: _otherUser,
      isEncrypted: false,
      isArchived: widget.chat.isArchived,
      archivedAt: widget.chat.archivedAt,
      lastMessageType: 'video_message',
    );
    await _localChatRepo.saveChat(updatedChat);

    return tempId;
  }

  Future<bool> _requestCameraPermissions() async {
    final cameraStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();
    return cameraStatus.isGranted && micStatus.isGranted;
  }

  Future<CameraDescription?> _getCameraToUse() async {
    if (_cameras.isEmpty) {
      _cameras = await availableCameras();
    }
    if (_cameras.isEmpty) return null;

    final prefs = await SharedPreferences.getInstance();
    final savedDirection =
        prefs.getString('last_used_camera_lens_direction') ?? 'front';

    CameraDescription? selectedCamera;
    if (savedDirection == 'back') {
      selectedCamera = _cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );
    } else {
      selectedCamera = _cameras.firstWhere(
        (cam) => cam.lensDirection == CameraLensDirection.front,
        orElse: () => _cameras.first,
      );
    }
    return selectedCamera;
  }

  Future<void> _toggleCamera() async {
    if (_cameras.length < 2) return;
    if (_cameraController == null) return;

    final currentLens = _cameraController!.description.lensDirection;
    final nextLens = currentLens == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;

    final nextCam = _cameras.firstWhere(
      (cam) => cam.lensDirection == nextLens,
      orElse: () => _cameras.first,
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'last_used_camera_lens_direction',
      nextLens == CameraLensDirection.back ? 'back' : 'front',
    );

    await _cameraController!.dispose();
    _cameraController = CameraController(
      nextCam,
      ResolutionPreset.medium,
      enableAudio: true,
    );

    try {
      await _cameraController!.initialize();
      if (_isRecordingVideo) {
        await _cameraController!.startVideoRecording();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      debugPrint('Error toggling camera: $e');
    }
  }

  Future<void> _startVideoRecording() async {
    try {
      final hasPermission = await _requestCameraPermissions();
      if (!hasPermission) {
        if (mounted) {
          CustomToast.show(
            context,
            (AppLocalizations.of(context)
                    ?.trebuetsyaRazreshenieNaKameruI_06fa ??
                'Fallback'),
            type: ToastType.warning,
          );
        }
        return;
      }

      final camera = await _getCameraToUse();
      if (camera == null) {
        if (mounted) {
          CustomToast.show(
            context,
            (AppLocalizations.of(context)?.kameraNeNaydena_208d ?? 'Fallback'),
            type: ToastType.warning,
          );
        }
        return;
      }

      _cameraController = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: true,
      );

      try {
        await Feedback.forLongPress(context);
      } catch (_) {}

      await _cameraController!.initialize();

      if (!_isHoldingButton) {
        await _cameraController!.dispose();
        _cameraController = null;
        return;
      }

      await _cameraController!.startVideoRecording();

      if (!_isHoldingButton) {
        try {
          await _cameraController!.stopVideoRecording();
        } catch (_) {}
        await _cameraController!.dispose();
        _cameraController = null;
        return;
      }

      _sendTypingEvent(true, action: 'recording_voice');

      if (mounted) {
        setState(() {
          _isRecordingVideo = true;
          _videoRecordingDurationSeconds = 0.0;
          _recordingElapsed.value = 0;
          _recordingDrag.value = 0.0;
        });
      }

      _videoRecordingTimer =
          Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (mounted) {
          _videoRecordingDurationSeconds = timer.tick / 10;
          _recordingElapsed.value = _videoRecordingDurationSeconds.toInt();
          if (_videoRecordingDurationSeconds >= 60.0) {
            _stopAndSendVideoRecording();
          }
        }
      });
    } catch (e) {
      debugPrint('Error starting video recording: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.kameraNeNaydena_208d ?? 'Camera error'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _cancelVideoRecording() async {
    if (!_isRecordingVideo) return;
    try {
      _videoRecordingTimer?.cancel();
      _videoRecordingTimer = null;

      if (_cameraController != null) {
        try {
          final file = await _cameraController!.stopVideoRecording();
          final localFile = File(file.path);
          if (await localFile.exists()) {
            await localFile.delete();
          }
        } catch (_) {}
        await _cameraController!.dispose();
        _cameraController = null;
      }

      _sendTypingEvent(false);

      if (mounted) {
        setState(() {
          _isRecordingVideo = false;
        });
        CustomToast.show(
          context,
          (AppLocalizations.of(context)?.zapisVideoOtmenena_1db7 ?? 'Fallback'),
          duration: const Duration(seconds: 1),
        );
      }
    } catch (e) {
      debugPrint('Error cancelling video recording: $e');
    }
  }

  Future<void> _stopAndSendVideoRecording() async {
    if (!_isRecordingVideo) return;
    try {
      _videoRecordingTimer?.cancel();
      _videoRecordingTimer = null;

      if (_cameraController == null) return;

      final XFile file;
      try {
        file = await _cameraController!.stopVideoRecording();
      } catch (e) {
        debugPrint('Error stopping video recording: $e');
        return;
      } finally {
        await _cameraController!.dispose();
        _cameraController = null;
      }

      _sendTypingEvent(false);

      final path = file.path;
      final duration = _videoRecordingDurationSeconds;

      if (mounted) {
        setState(() {
          _isRecordingVideo = false;
        });
      }

      if (duration < 1.0) {
        final localFile = File(path);
        if (await localFile.exists()) {
          await localFile.delete();
        }
        if (mounted) {
          CustomToast.show(
            context,
            (AppLocalizations.of(context)
                    ?.slishkomKorotkoeVideosoobschenie_4676 ??
                'Fallback'),
            type: ToastType.warning,
            duration: const Duration(seconds: 1),
          );
        }
        return;
      }

      final tempId = await _insertOptimisticVideoMessage(path, duration);
      await _uploadAndSendVideoMessage(path, duration, tempId);
    } catch (e) {
      debugPrint('Error stopping video recording: $e');
    }
  }

  Future<void> _uploadAndSendVideoMessage(String path, double duration,
      [String? tempId]) async {
    try {
      final file = File(path);
      if (!await file.exists()) return;

      final filename = path.split('/').last;

      final formData = FormData.fromMap({
        'file_type': 'video_message',
        'chat_id': widget.chat.id,
        'file': await MultipartFile.fromFile(
          file.path,
          filename: filename,
        ),
        'duration': duration,
      });

      final apiClient = context.read<ApiClient>();

      final response = await apiClient.post(
        '/files/upload/',
        data: formData,
      );

      if (response.statusCode == 201 && response.data['success'] == true) {
        final fileId = response.data['file_id'] as String;

        if (tempId != null) {
          _pendingVideoTempIds[fileId] = tempId;
          _pendingVideoLocalPaths[fileId] = path;
        }

        final cryptoService = context.read<CryptoService>();

        final videoMetadata = jsonEncode({
          'type': 'video_message',
          'file_id': fileId,
          'duration': duration,
          'mime_type': 'video/mp4',
        });

        final encryptedText =
            await cryptoService.encryptMessage(videoMetadata, widget.chat.id);

        if (encryptedText != null) {
          await _chatWebSocketService.send({
            'type': 'video_message',
            'file_id': fileId,
            'duration': duration,
            'chat_id': widget.chat.id,
            'encrypted_text': encryptedText,
          });
        } else {
          await _chatWebSocketService.send({
            'type': 'video_message',
            'file_id': fileId,
            'duration': duration,
            'chat_id': widget.chat.id,
          });
        }
      } else {
        throw Exception('Failed to upload video message to backend');
      }
    } catch (e) {
      debugPrint('Error uploading video message: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.videoMessage ?? 'Video message'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _handleTodoCompletionUpdate(Map<String, dynamic> event) async {
    final chatId = _localChatId;
    final messageId = event['todo_message_id']?.toString();
    final itemIndex = event['item_index'];
    final isCompleted = event['is_completed'];

    if (chatId == null ||
        messageId == null ||
        itemIndex == null ||
        isCompleted is! bool) {
      return;
    }

    final completion = event['completion_status'];
    await _localChatRepo.updateStructuredMessage(
      messageId,
      chatId: chatId,
      update: (message) {
        final status = completion is Map
            ? xbTodoMap(completion)
            : (xbTodoMap(message.completionStatus)
              ..[itemIndex.toString()] = isCompleted);
        return todoCompletionUpdate(message, status, event['todo_assignees']);
      },
    );
  }

  Future<void> _handlePollVoteUpdate(Map<String, dynamic> event) async {
    final chatId = _localChatId;
    final messageId = event['poll_message_id']?.toString();
    if (chatId == null || messageId == null) return;

    final pollState = xbTodoMap(event['poll_state']);
    if (pollState.isNotEmpty) {
      await _localChatRepo.updateStructuredMessage(
        messageId,
        chatId: chatId,
        update: (message) => pollStateUpdate(
          message,
          pollState,
          ownVote: event['is_own_vote'] == true,
        ),
      );
      return;
    }

    final optionId = event['option_id']?.toString();
    if (optionId == null) return;
    final removeVote = event['remove_vote'] == true;
    final userId = event['user_id']?.toString();
    final username = event['username']?.toString();
    final user = context.read<AuthProvider>().user;
    final isOwnVote = user != null &&
        (userId == user.id.toString() || username == user.username);

    // Legacy servers broadcast a single option instead of a full snapshot.
    await _localChatRepo.updateStructuredMessage(
      messageId,
      chatId: chatId,
      update: (message) {
        var userVotes = <String>[];
        try {
          userVotes = List<String>.from(jsonDecode(message.userVotes ?? '[]'));
        } catch (_) {}

        if (isOwnVote) {
          if (removeVote != userVotes.contains(optionId)) return null;
          if (removeVote) {
            userVotes.remove(optionId);
          } else {
            userVotes.add(optionId);
          }
        }

        final votesByOption = xbTodoMap(message.votesByOption);
        final optionCount = votesByOption[optionId];
        final current = optionCount is num
            ? optionCount.toInt()
            : int.tryParse(optionCount.toString()) ?? 0;
        votesByOption[optionId] =
            removeVote ? (current - 1).clamp(0, 999999) : current + 1;
        return MessagesCompanion(
          votesByOption: Value(jsonEncode(votesByOption)),
          userVotes:
              isOwnVote ? Value(jsonEncode(userVotes)) : const Value.absent(),
        );
      },
    );
  }

  ScheduledMessagesApi _scheduledApi() {
    final client = context.read<ApiClient>();
    return ScheduledMessagesApi(
      baseUrl: Uri.parse(AppConfig.apiBaseUrl),
      request: (method, path, data, query) => client.dio.request(
        path,
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          contentType: data is FormData
              ? 'multipart/form-data'
              : Headers.jsonContentType,
        ),
      ),
    );
  }

  void _showScheduledMenu() {
    if (_isRecording || _isRecordingVideo) return;
    ChatActionSheet.show(
      context,
      actions: [
        if (FeatureFlags.xbSubscriptionEnabled)
          ChatSheetAction(
            icon: Icons.code_rounded,
            title: 'Markdown · XB',
            subtitle: 'Заголовки, цитаты, таблицы и код',
            onSelected: _openXbMarkdownComposer,
          ),
        if (_messageController.text.trim().isNotEmpty ||
            _attachments.isNotEmpty)
          ChatSheetAction(
            icon: Icons.schedule_rounded,
            title: scheduleText(context, 'title'),
            subtitle: scheduleText(context, 'timezone'),
            onSelected: _scheduleDraft,
          ),
        ChatSheetAction(
          icon: Icons.event_note_rounded,
          title: scheduleText(context, 'list'),
          subtitle: scheduleText(context, 'reschedule'),
          onSelected: _openScheduledList,
        ),
      ],
    );
  }

  Future<void> _openScheduledList() async {
    final chatId = widget.chat.id;
    final crypto = context.read<CryptoService>();
    await showScheduledMessages(
      context,
      api: _scheduledApi(),
      chatId: chatId,
      seal: (text, sendAt) async {
        final dio = context.read<ApiClient>().dio;
        final payload = await crypto.encryptScheduledMessage(text, chatId);
        await authorizeXbEmojis(dio, text: text, cipher: payload['encrypted_text'] as String, chatId: chatId, sendAt: sendAt);
        return payload;
      },
      decrypt: (payload) => crypto.decryptScheduledMessage(payload, chatId),
      foreground: context.xaneoTextPrimary,
      background: context.xaneoSurface,
    );
  }

  Future<void> _scheduleDraft() async {
    if (!_mayPublish) return;
    final original = _messageController.text;
    final text = original.trim();
    final files = List<AttachmentComposition>.from(_attachments);
    final chatId = widget.chat.id;
    try {
      if ((text.isEmpty && files.isEmpty) ||
          text.length > 4096 ||
          files.length > 10)
        throw ScheduleException(scheduleText(context, 'draftRequired'));
      if (files.any((file) => file.status == 'preparing'))
        throw ScheduleException(scheduleText(context, 'uploadRequired'));
      final reply = _replyingToMessage;
      final replyId =
          _discussionMirrorId ?? int.tryParse(reply?.serverMessageId ?? '');
      if (reply != null && replyId == null)
        throw ScheduleException(scheduleText(context, 'unsupportedReply'));
      final comment = widget.discussion != null;
      final crypto = context.read<CryptoService>();
      final dio = context.read<ApiClient>().dio;
      final submission = ScheduledSubmission(
        api: _scheduledApi(),
        authorize: (payload, date) => authorizeXbEmojis(dio,
          text: text, cipher: payload['encrypted_text'] as String, chatId: chatId, sendAt: date),
        prepare: () async {
          await Future.wait(
            files.map((file) => file.uploadFuture).whereType<Future<void>>(),
          );
          if (files.any(
            (file) => file.status != 'success' || file.fileId == null,
          ))
            throw ScheduleException(scheduleText(context, 'uploadRequired'));
          return {
            ...await crypto.encryptScheduledMessage(text, chatId),
            'chat_id': chatId,
            'images': files.map((file) => {'file_id': file.fileId}).toList(),
            if (replyId != null) 'reply_to_id': replyId,
            'is_channel_comment': comment,
          };
        },
      );
      final saved = await showScheduleCreate(
        context,
        submission: submission,
        preview: text.isEmpty ? scheduleText(context, 'attachments') : text,
        foreground: context.xaneoTextPrimary,
        background: context.xaneoSurface,
      );
      if (!saved || !mounted) return;
      if (widget.chat.id == chatId && _messageController.text == original) {
        _messageController.clear();
        setState(() {
          _attachments.removeWhere(files.contains);
          if (identical(reply, _replyingToMessage)) _replyingToMessage = null;
        });
        _stopTypingState();
      }
      CustomToast.show(
        context,
        scheduleText(context, 'saved'),
        type: ToastType.success,
      );
    } catch (error) {
      if (mounted)
        CustomToast.show(
          context,
          error.toString(),
          type: ToastType.error,
        );
    }
  }

  Future<void> _sendMessage() async {
    if (!_mayPublish) return;
    if (widget.discussion != null) {
      await _sendDiscussionMessage();
      return;
    }
    final text = _messageController.text.trim();
    if (text.isEmpty && _attachments.isEmpty) return;

    if (_attachments.any((a) => a.status == 'preparing')) return;

    if (_isSlowModeActive) {
      _showSlowModeBlockedMessage();
      return;
    }

    if (_attachments.any((a) => a.status == 'error')) {
      CustomToast.show(
        context,
        AppLocalizations.of(context)?.oshibkaZagruzkiFayla_86e5 ??
            'File upload error',
        type: ToastType.error,
      );
      return;
    }

    final api = context.read<ApiClient>();
    final localAttachments = List<AttachmentComposition>.from(_attachments);
    final linkPreviewFuture = _draftLinkPreview.snapshotForSend(text, scope: _draftPreviewScope);
    _messageController.clear();
    setState(() {
      _attachments.clear();
    });

    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }

    final cryptoService = context.read<CryptoService>();
    final timestamp = DateTime.now();

    String previewText = text;
    String? previewMessageType;
    if (previewText.isEmpty && localAttachments.isNotEmpty) {
      previewText = localAttachments.length == 1
          ? '${AppLocalizations.of(context)?.file ?? 'File'}: ${localAttachments[0].fileName}'
          : '${AppLocalizations.of(context)?.files ?? 'Files'} (${localAttachments.length})';

      if (localAttachments.length > 1 &&
          localAttachments.every(
              (attachment) => attachment.fileType.toLowerCase() == 'image')) {
        previewMessageType = 'collage';
      } else if (localAttachments.length == 1) {
        previewMessageType =
            switch (localAttachments.first.fileType.toLowerCase()) {
          'image' => 'image',
          'video' => 'video',
          'audio' => 'audio',
          'document' => 'file',
          final type => type.isEmpty ? 'file' : type,
        };
      } else {
        previewMessageType = 'file';
      }
    }

    final updatedChat = ChatModel(
      id: widget.chat.id,
      name: widget.chat.name,
      avatar: widget.chat.avatar,
      avatarGradient: widget.chat.avatarGradient,
      lastMessage: previewText,
      lastMessageTime: timestamp,
      unreadCount: 0,
      isGroup: widget.chat.isGroup,
      isChannel: widget.chat.isChannel,
      isPersonal: widget.chat.isPersonal,
      isFavorites: widget.chat.isFavorites,
      otherUser: _otherUser,
      isEncrypted: false,
      isArchived: widget.chat.isArchived,
      archivedAt: widget.chat.archivedAt,
      lastMessageType: previewMessageType,
    );
    final localId = await _ensureLocalChatId(overrideChat: updatedChat);
    if (localId == null) return;

    final replyToId = _replyingToMessage?.serverMessageId;
    final replyText = _replyingToMessage?.textContent;
    if (_replyingToMessage != null) {
      setState(() {
        _replyingToMessage = null;
      });
    }

    String? optimisticFileInfoJson;
    if (localAttachments.isNotEmpty) {
      if (localAttachments.length == 1) {
        final att = localAttachments[0];
        optimisticFileInfoJson = jsonEncode({
          'file_id': att.fileId,
          'file_name': att.fileName,
          'file_size': att.fileSize,
          'type': att.fileType,
          'mime_type': att.fileType,
          if (att.file.path.isNotEmpty) 'local_path': att.file.path,
        });
      } else {
        optimisticFileInfoJson = jsonEncode({
          'type': 'collage',
          'files': localAttachments
              .map((att) => {
                    'file_id': att.fileId,
                    'file_name': att.fileName,
                    'file_size': att.fileSize,
                    'type': att.fileType,
                    'mime_type': att.fileType,
                    if (att.file.path.isNotEmpty) 'local_path': att.file.path,
                  })
              .toList(),
        });
      }
    }

    final tempId = 'temp_text_${timestamp.millisecondsSinceEpoch}';
    if (localAttachments.isNotEmpty) {
      _outgoingTransfers[tempId] = localAttachments;
    }
    final currentUser = context.read<AuthProvider>().user;
    final currentSenderId =
        currentUser?.username ?? currentUser?.id.toString() ?? 'me';

    await _localChatRepo.saveMessage(
      MessagesCompanion(
        serverMessageId: Value(tempId),
        chatId: Value(localId),
        senderId: Value(currentSenderId),
        textContent: Value(text),
        timestamp: Value(timestamp),
        fileUrl: Value(optimisticFileInfoJson),
        messageType: Value(previewMessageType ??
            (optimisticFileInfoJson != null ? 'file' : null)),
        isRead: const Value(false),
        replyToId: Value(replyToId),
        replyText: Value(replyText),
      ),
    );

    _messagesToAnimate.add(tempId);
    if (mounted) {
      setState(() {
        _limit++;
        _updateStream();
      });
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    }

    try {
      await Future.wait(
        localAttachments
            .map((attachment) => attachment.uploadFuture)
            .whereType<Future<void>>(),
      );
      if (localAttachments.any((attachment) =>
          attachment.status != 'success' ||
          attachment.fileId == null ||
          attachment.fileId!.isEmpty)) {
        throw StateError('One or more attachments failed to upload');
      }

      if (localAttachments.isNotEmpty) {
        final uploadedFileInfoJson = localAttachments.length == 1
            ? jsonEncode({
                'file_id': localAttachments.first.fileId,
                'file_name': localAttachments.first.fileName,
                'file_size': localAttachments.first.fileSize,
                'type': localAttachments.first.fileType,
                'mime_type': localAttachments.first.fileType,
                'local_path': localAttachments.first.file.path,
              })
            : jsonEncode({
                'type': 'collage',
                'files': localAttachments
                    .map((attachment) => {
                          'file_id': attachment.fileId,
                          'file_name': attachment.fileName,
                          'file_size': attachment.fileSize,
                          'type': attachment.fileType,
                          'mime_type': attachment.fileType,
                          'local_path': attachment.file.path,
                        })
                    .toList(),
              });
        await _localChatRepo.updateMessageServerId(
          tempId,
          tempId,
          fileUrl: uploadedFileInfoJson,
          messageType: previewMessageType,
        );
      }

      final encryptedText =
          await cryptoService.encryptMessage(text, widget.chat.id);
      if (encryptedText == null) {
        throw StateError(
            'Encryption key is not available for chat ${widget.chat.id}');
      }

      await authorizeXbEmojis(api.dio, text: text, cipher: encryptedText, chatId: widget.chat.id);

      final String? firstFileId =
          localAttachments.isNotEmpty ? localAttachments[0].fileId : null;

      final allFilesList = localAttachments
          .map((file) => {
                'file_id': file.fileId,
                'name': file.fileName,
                'size': file.fileSize,
                'type': file.fileType,
                'mime_type': file.fileType,
              })
          .toList();

      final linkPreview = await linkPreviewFuture;
      if (linkPreview != null) {
        await _localChatRepo.saveMessage(MessagesCompanion(
          serverMessageId: Value(tempId), chatId: Value(localId),
          senderId: Value(currentSenderId), textContent: Value(text), timestamp: Value(timestamp),
          messageData: Value(jsonEncode({'link_preview': linkPreview})),
        ));
      }
      if (!mounted || !_mayPublish) throw StateError('Posting permission changed');
      final bool sent;
      _pendingTextTempIds.add(tempId);
      if (localAttachments.isNotEmpty) {
        sent = await _chatWebSocketService.send({
          'type': 'encrypted_message',
          'chat_id': widget.chat.id,
          if (widget.chat.isChannel) 'client_message_id': tempId,
          'encrypted_text': encryptedText,
          if (linkPreview != null) 'link_preview': linkPreview,
          'file_id': firstFileId,
          'images': allFilesList,
          if (replyToId != null) 'reply_to_id': replyToId,
        });
      } else {
        sent = await _chatWebSocketService.send({
          'type': 'encrypted_message',
          'chat_id': widget.chat.id,
          if (widget.chat.isChannel) 'client_message_id': tempId,
          'encrypted_text': encryptedText,
          if (linkPreview != null) 'link_preview': linkPreview,
          'images': [],
          'image': null,
          if (replyToId != null) 'reply_to_id': replyToId,
        });
      }
      if (!sent) {
        throw StateError('WebSocket is not connected');
      }
      _outgoingTransfers.remove(tempId);
    } catch (e) {
      debugPrint('Error sending E2EE message over WS: $e');
      _pendingTextTempIds.remove(tempId);
      _outgoingTransfers.remove(tempId);
      try {
        await _localChatRepo.deleteMessageByServerId(tempId);
      } catch (deleteError) {
        debugPrint('Failed to remove unsent local message: $deleteError');
      }
      if (mounted) {
        setState(() {
          for (final attachment in localAttachments.reversed) {
            if (!_attachments.contains(attachment)) {
              _attachments.insert(0, attachment);
            }
          }
          if (text.isNotEmpty && _messageController.text.trim().isEmpty) {
            _messageController.text = text;
            _messageController.selection = TextSelection.collapsed(
              offset: _messageController.text.length,
            );
          }
          _updateStream();
        });
        CustomToast.show(
          context,
          'Не удалось отправить сообщение. Попробуйте ещё раз.',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _sendDiscussionMessage() async {
    final discussion = widget.discussion;
    final mirrorId = _discussionMirrorId;
    if (discussion == null || mirrorId == null || !_isMember) return;
    final text = _messageController.text.trim();
    if (text.isEmpty && _attachments.isEmpty) return;
    if (_attachments.any((file) => file.status != 'success')) return;
    final crypto = context.read<CryptoService>();
    final api = context.read<ApiClient>();
    final linkPreviewFuture = _draftLinkPreview.snapshotForSend(text, scope: _draftPreviewScope);
    try {
      final cipher = await crypto.encryptMessage(text, widget.chat.id);
      if (cipher == null || cipher.isEmpty) throw StateError('No group key');
      await authorizeXbEmojis(api.dio, text: text, cipher: cipher, chatId: widget.chat.id);
      final files = _attachments
          .map((file) => {
                'file_id': file.fileId,
                'name': file.fileName,
                'size': file.fileSize,
                'type': file.fileType,
                'mime_type': file.fileType,
              })
          .toList();
      final linkPreview = await linkPreviewFuture;
      final sent = await _chatWebSocketService.send({
        'type': 'encrypted_message',
        'chat_id': widget.chat.id,
        'encrypted_text': cipher,
        if (linkPreview != null) 'link_preview': linkPreview,
        'reply_to_id': mirrorId,
        'is_channel_comment': true,
        'images': files,
        if (files.length == 1) 'file_id': files.first['file_id'],
      });
      if (!sent) {
        if (files.isNotEmpty) throw StateError('No WebSocket for files');
        await api.post(
            '/channels/${discussion.channelId}/posts/'
            '${discussion.postId}/comments/create/',
            data: {
              'encrypted_text': cipher,
              'signature': await crypto.signMessage(cipher),
            });
      }
      if (!mounted) return;
      if (_messageController.text.trim() == text) _messageController.clear();
      setState(() => _attachments.clear());
      await _loadDiscussion();
    } catch (_) {
      if (mounted)
        CustomToast.show(
          context,
          'Не удалось отправить комментарий',
          type: ToastType.error,
        );
    }
  }

  Future<void> _createPoll() async {
    final draft = await CreatePollModal.show(context);
    if (draft == null || !mounted) return;
    await _sendStructuredMessage(
      content: draft.toContent(),
      heading: draft.question,
      config: draft.toConfig(),
    );
  }

  bool get _supportsTodoAssignment =>
      !widget.chat.isFavorites && (widget.chat.isPersonal || widget.chat.isGroup);

  Future<void> _createTodoList() async {
    final draft = await showXbTodoComposer(
      context, context.read<ApiClient>().dio, widget.chat.id,
      supportsAssignment: _supportsTodoAssignment,
    );
    if (draft == null || !mounted) return;
    await _sendStructuredMessage(
      content: xbTodoPayload(draft),
      heading: draft.title,
      config: draft.toConfig(),
    );
  }

  Future<void> _sendStructuredMessage({
    required Map<String, dynamic> content,
    required String heading,
    required Map<String, dynamic> config,
  }) async {
    if (!_mayPublish) return;
    final type = content['type'] as String;
    final poll = type == 'poll';
    final chatId = widget.chat.id;
    final crypto = context.read<CryptoService>();
    final currentUser = context.read<AuthProvider>().user;
    final socket = _chatWebSocketService;
    final repository = _localChatRepo;
    final startedAt = DateTime.now();
    final text = jsonEncode(content);
    final errorKey = poll ? 'pollModal.sendError' : 'todoModal.sendError';
    var pendingId = '$pendingStructuredMessagePrefix'
        '${startedAt.microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 31)}';

    try {
      final localId = _localChatId ?? await _ensureLocalChatId();
      if (!mounted || !_areSameChat(chatId, widget.chat.id)) return;
      if (localId == null || currentUser == null) {
        throw StateError('Chat or sender unavailable');
      }
      await repository.saveMessage(MessagesCompanion(
        serverMessageId: Value(pendingId),
        chatId: Value(localId),
        senderId: Value(currentUser.username),
        textContent: Value(text),
        messageType: Value(type),
        timestamp: Value(startedAt),
      ));
      if (mounted && _areSameChat(chatId, widget.chat.id)) {
        setState(() {
          _limit++;
          _updateStream();
        });
        if (_scrollController.hasClients) {
          _scrollController.animateTo(0,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      }

      final encrypted = await crypto.encryptMessage(text, chatId);
      final encryptedHeading = await crypto.encryptMessage(heading, chatId);
      if (encrypted == null || encryptedHeading == null) {
        throw StateError('Could not encrypt structured message');
      }
      final correlatedId = await pendingStructuredMessageId(encrypted);
      if (await repository.updateMessageServerId(pendingId, correlatedId) != 1) {
        throw StateError('Local pending message unavailable');
      }
      pendingId = correlatedId;
      if (!mounted || !_mayPublish) throw StateError('Posting permission changed');
      if (!await socket.send({
        'type': poll ? 'poll_message' : 'todo_list_message',
        'encrypted_content': encrypted,
        if (poll) 'encrypted_question': encryptedHeading
        else 'encrypted_title': encryptedHeading,
        if (poll) 'poll_config': config else 'todo_config': config,
        'chat_id': chatId,
        if (widget.chat.isChannel) 'client_message_id': pendingId,
      })) {
        throw StateError('Could not send structured message');
      }
    } catch (error) {
      debugPrint('Could not submit $type: $error');
      try {
        await repository.deleteMessageByServerId(pendingId);
      } catch (cacheError) {
        debugPrint('Could not clear local pending message: $cacheError');
      }
      if (mounted && _areSameChat(chatId, widget.chat.id)) {
        CustomToast.show(
          context,
          structuredMessageText(context, errorKey),
          type: ToastType.error,
        );
      }
    }
  }

  String _detectFileType(String path) {
    final lowerPath = path.toLowerCase();
    if (lowerPath.endsWith('.jpg') ||
        lowerPath.endsWith('.jpeg') ||
        lowerPath.endsWith('.png') ||
        lowerPath.endsWith('.gif') ||
        lowerPath.endsWith('.webp') ||
        lowerPath.endsWith('.bmp') ||
        lowerPath.endsWith('.svg')) {
      return 'image';
    }
    if (lowerPath.endsWith('.mp4') ||
        lowerPath.endsWith('.avi') ||
        lowerPath.endsWith('.mov') ||
        lowerPath.endsWith('.wmv') ||
        lowerPath.endsWith('.flv') ||
        lowerPath.endsWith('.webm') ||
        lowerPath.endsWith('.mkv') ||
        lowerPath.endsWith('.loc_3gp') ||
        lowerPath.endsWith('.ogv') ||
        lowerPath.endsWith('.m4v')) {
      return 'video';
    }
    if (lowerPath.endsWith('.mp3') ||
        lowerPath.endsWith('.wav') ||
        lowerPath.endsWith('.ogg') ||
        lowerPath.endsWith('.m4a') ||
        lowerPath.endsWith('.flac') ||
        lowerPath.endsWith('.aac') ||
        lowerPath.endsWith('.wma') ||
        lowerPath.endsWith('.opus') ||
        lowerPath.endsWith('.aiff') ||
        lowerPath.endsWith('.alac')) {
      return 'audio';
    }
    return 'document';
  }

  /// Выбор представления: фото в чате или обычный файл.
  /// Оба режима передают исходные байты без JPEG-перекодирования.
  Future<bool?> _showCompressImageDialog() {
    return CompressImageModal.show(context);
  }

  Future<File> _cachePickedFile(File source) async {
    final tempDir = await getTemporaryDirectory();
    final safeChatId = widget.chat.id.replaceAll(
      RegExp(r'[^a-zA-Z0-9_-]'),
      '_',
    );
    final cacheDir = Directory('${tempDir.path}/xaneo_media/$safeChatId');
    await cacheDir.create(recursive: true);

    final sourceName = source.path.split(Platform.pathSeparator).last;
    final safeName = sourceName.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final cachePath =
        '${cacheDir.path}/${DateTime.now().microsecondsSinceEpoch}_$safeName';
    return source.copy(cachePath);
  }

  Future<void> _processPickedFiles(List<File> files) async {
    if (files.isEmpty || !mounted) return;

    final staged = files
        .map((file) => AttachmentComposition(
              file: file,
              status: 'preparing',
              fileType: _detectFileType(file.path),
              fileSize: 0,
              fileName: file.path.split(Platform.pathSeparator).last,
            ))
        .toList();
    setState(() => _attachments.addAll(staged));

    bool isCompressibleImage(File f) =>
        _detectFileType(f.path) == 'image' &&
        !f.path.toLowerCase().endsWith('.gif');

    bool displayImagesAsPhotos = true;
    if (files.any(isCompressibleImage)) {
      final choice = await _showCompressImageDialog();
      if (!mounted) return;
      if (choice == null) {
        setState(() => _attachments.removeWhere(staged.contains));
        return;
      }
      displayImagesAsPhotos = choice;
    }

    for (final attachment in staged) {
      if (!_attachments.contains(attachment)) continue;
      final file = attachment.file;
      final type = attachment.fileType;
      final uploadType = type == 'image' &&
              !file.path.toLowerCase().endsWith('.gif') &&
              !displayImagesAsPhotos
          ? 'document'
          : type;
      try {
        final effectiveFile = await _cachePickedFile(file);
        if (!mounted) return;
        if (!_attachments.contains(attachment)) continue;
        final size = await effectiveFile.length();
        setState(() {
          attachment.file = effectiveFile;
          attachment.fileSize = size;
          attachment.fileType = uploadType;
          attachment.status = 'uploading';
        });
        attachment.uploadFuture = _uploadAttachment(attachment);
      } catch (e) {
        debugPrint('Error preparing attachment: $e');
        if (mounted && _attachments.contains(attachment)) {
          setState(() => attachment.status = 'error');
        }
      }
    }
  }

  Future<void> _pickFilesUnified() async {
    try {
      final result = await FilePicker.pickFiles(
        allowMultiple: true,
        type: FileType.any,
      );
      if (!mounted) return;
      if (result != null && result.files.isNotEmpty) {
        final List<File> files = [];
        for (final pf in result.files) {
          if (pf.path != null) {
            files.add(File(pf.path!));
          }
        }
        if (files.isNotEmpty) {
          await _processPickedFiles(files);
        }
      }
    } catch (e) {
      debugPrint('Error picking files: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.otpravkaFaylov_aaca ?? 'Files'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _uploadAttachment(AttachmentComposition attachment) async {
    try {
      final apiClient = context.read<ApiClient>();
      final formData = FormData.fromMap({
        'file_type': attachment.fileType,
        'chat_id': widget.chat.id,
        'file': await MultipartFile.fromFile(
          attachment.file.path,
          filename: attachment.fileName,
        ),
      });

      final response = await apiClient.post(
        '/files/upload/',
        data: formData,
        onSendProgress: (sent, total) {
          if (total <= 0 ||
              !mounted ||
              (!_attachments.contains(attachment) &&
                  !_outgoingTransfers.values
                      .any((items) => items.contains(attachment)))) {
            return;
          }
          final percent = (sent * 100 / total).round().clamp(0, 100);
          if (attachment.progress != percent) {
            setState(() => attachment.progress = percent);
          }
        },
      );

      final isSuccess = response.statusCode != null &&
          (response.statusCode == 200 || response.statusCode == 201) &&
          response.data != null &&
          (response.data['success'] == true ||
              response.data['file_id'] != null);

      if (isSuccess) {
        final fileId =
            (response.data['file_id'] ?? response.data['id'])?.toString();
        if (fileId != null && fileId.isNotEmpty) {
          attachment.status = 'success';
          attachment.progress = 100;
          attachment.fileId = fileId;
          if (mounted) {
            setState(() {});
          }
        } else {
          throw Exception('No file_id in response');
        }
      } else {
        throw Exception('Failed to upload file (HTTP ${response.statusCode})');
      }
    } catch (e) {
      debugPrint('Error uploading attachment: $e');
      attachment.status = 'error';
      if (mounted) {
        setState(() {});
      }
    }
  }

  Widget _buildAttachmentsPreviewPanel() {
    if (_attachments.isEmpty) return const SizedBox.shrink();

    return Container(
      height: 90,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _attachments.length,
        itemBuilder: (context, index) {
          final att = _attachments[index];
          final isMedia = att.fileType == 'image' || att.fileType == 'video';

          Widget previewChild;
          if (isMedia) {
            previewChild = Image.file(
              att.file,
              fit: BoxFit.cover,
              width: 74,
              height: 74,
              errorBuilder: (context, error, stackTrace) => Container(
                color: Colors.black26,
                child: const Icon(Icons.broken_image,
                    color: Colors.white54, size: 24),
              ),
            );
          } else {
            final icon = att.fileType == 'audio'
                ? FontAwesomeIcons.music
                : FontAwesomeIcons.fileLines;
            previewChild = Container(
              color: Colors.black26,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FaIcon(icon, color: Colors.white70, size: 24),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4.0),
                      child: Text(
                        att.fileName,
                        style:
                            const TextStyle(color: Colors.white70, fontSize: 8),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return Container(
            margin: const EdgeInsets.only(right: 8),
            width: 74,
            height: 74,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: previewChild,
                ),
                if (att.status == 'preparing' || att.status == 'uploading')
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black45,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (att.status == 'preparing' || att.progress < 100)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                              att.status == 'preparing'
                                  ? 'Подготовка'
                                  : att.progress >= 100
                                      ? 'Обработка'
                                      : '${att.progress}%',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          if (att.status == 'uploading')
                            SizedBox(
                              width: 56,
                              child: LinearProgressIndicator(
                                value: att.progress / 100,
                                minHeight: 3,
                                color: Colors.white,
                                backgroundColor: Colors.white30,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (att.status == 'error')
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Center(
                      child: Icon(Icons.error_outline,
                          color: Colors.redAccent, size: 20),
                    ),
                  ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        _attachments.removeAt(index);
                      });
                    },
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(3),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                        size: 12,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showCallTypeMenu() {
    final l10n = AppLocalizations.of(context);
    ChatActionSheet.show(context, actions: [
      ChatSheetAction(
        icon: Icons.phone_rounded,
        title: l10n?.audiozvonok_dcf6 ?? 'Fallback',
        subtitle: l10n?.pozvonitPoGolosovoySvyazi_4069 ?? 'Fallback',
        onSelected: () => _initiateCall('audio'),
      ),
      ChatSheetAction(
        icon: Icons.videocam_rounded,
        title: l10n?.videozvonok_8142 ?? 'Fallback',
        subtitle: l10n?.pozvonitSVklyuchennoyKameroy_fb05 ?? 'Fallback',
        onSelected: () => _initiateCall('video'),
      ),
    ]);
  }

  Future<void> _openXbMarkdownComposer() async {
    final scope = _draftPreviewScope;
    final original = _messageController.text;
    final result = await showXbMarkdownComposer(
      context,
      original,
    );
    if (!mounted || result == null || _draftPreviewScope != scope ||
        _messageController.text != original) return;
    _messageController.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.text.length),
    );
    if (result.send) {
      await _sendMessage();
    } else {
      _messageFocusNode.requestFocus();
    }
  }

  bool _checkingMarkdownAccess = false;

  Future<void> _selectAttachmentMarkdown() async {
    final auth = context.read<AuthProvider>();
    final userId = auth.user?.id;
    if (userId == null || _checkingMarkdownAccess) return;
    final scope = _draftPreviewScope;
    bool isCurrent() => mounted &&
        auth.user?.id == userId &&
        _draftPreviewScope == scope &&
        ModalRoute.of(context)?.isCurrent != false;

    final strings = AppLocalizations.of(context);
    final service = XbSubscriptionService(context.read<ApiClient>());
    _checkingMarkdownAccess = true;
    ToastHandle? progress;
    final showProgress = Timer(const Duration(milliseconds: 250), () {
      if (isCurrent()) {
        progress = CustomToast.showContent(
          context,
          Text(strings?.proverkaDostupnosti_da13 ?? 'Checking availability…'),
        );
      }
    });

    XbSubscriptionStatus? status;
    try {
      status = await service.getStatus();
    } catch (_) {
      // An invalid response also leaves the entitlement unconfirmed.
    } finally {
      showProgress.cancel();
      progress?.close();
      _checkingMarkdownAccess = false;
    }
    if (!isCurrent()) return;
    if (status == null) {
      CustomToast.show(
        context,
        strings?.connectionError ?? 'Could not check XB access. Try again.',
        type: ToastType.error,
      );
    } else if (status.isActive) {
      await _openXbMarkdownComposer();
    } else {
      await MobileXbSubscriptionModal.show(context);
    }
  }

  void _showAttachmentMenu() {
    final l10n = AppLocalizations.of(context);
    ChatActionSheet.show(
      context,
      actions: [
        if (FeatureFlags.xbSubscriptionEnabled)
          ChatSheetAction(
            icon: Icons.code_rounded,
            title: 'Markdown · XB',
            subtitle: XbSubscriptionLocalizations.of(context)
                .text('messenger.markdown.benefitHint'),
            onSelected: _selectAttachmentMarkdown,
          ),
        ChatSheetAction(icon: Icons.event_note_rounded, title: scheduleText(context, 'list'),
          subtitle: scheduleText(context, 'reschedule'), onSelected: _openScheduledList),
        ChatSheetAction(
          icon: Icons.insert_drive_file_rounded,
          title: l10n?.fayly_200c ?? 'Fallback',
          subtitle: l10n?.otpravitFotoVideoAudioIli_37e9 ?? 'Fallback',
          onSelected: _pickFilesUnified,
        ),
        ChatSheetAction(
          icon: Icons.poll_rounded,
          title: l10n?.sozdatOpros_8401 ?? 'Fallback',
          subtitle: l10n?.provedenieGolosovaniyaVChate_a629 ?? 'Fallback',
          onSelected: _createPoll,
        ),
        ChatSheetAction(
          icon: Icons.check_box_rounded,
          title: l10n?.sozdatToDoSpisok_cb50 ?? 'Fallback',
          subtitle: l10n?.spisokZadachSOtmetkamiVypolneniya_c778 ?? 'Fallback',
          onSelected: _createTodoList,
        ),
      ],
    );
  }

  Future<void> _startRecording() async {
    try {
      final hasPermission = await _audioRecorder.hasPermission();
      if (!hasPermission) {
        if (mounted) {
          CustomToast.show(
            context,
            (AppLocalizations.of(context)
                    ?.trebuetsyaRazreshenieNaZapisAudio_8175 ??
                'Fallback'),
            type: ToastType.warning,
          );
        }
        return;
      }

      final tempDir = await getTemporaryDirectory();
      // WAV PCM16 даёт точный seek. 48 kHz не срезает верхнюю
      // полосу голоса; backend теперь сохраняет этот файл без транскодирования.
      final path =
          '${tempDir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.wav';

      // Haptic feedback
      try {
        await Feedback.forLongPress(context);
      } catch (_) {}

      await _audioRecorder.start(
        const RecordConfig(
          // AudioEncoder.wav = PCM16 С RIFF/WAVE заголовком.
          // pcm16bits писал headerless raw PCM → ffmpeg на бэке не мог его распознать,
          // а клиенты не могли декодировать. wav даёт валидный самодостаточный файл.
          encoder: AudioEncoder.wav,
          sampleRate: 48000,
          bitRate: 768000,
          numChannels: 1,
        ),
        path: path,
      );

      _sendTypingEvent(true, action: 'recording_voice');

      if (mounted) {
        setState(() {
          _isRecording = true;
          _recordingElapsed.value = 0;
          _recordingDrag.value = 0.0;
        });
      }

      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (mounted && _isRecording) {
          _recordingElapsed.value = timer.tick;
        }
      });
    } catch (e) {
      debugPrint('Error starting recording: $e');
    }
  }

  Future<void> _cancelRecording() async {
    if (!_isRecording) return;
    try {
      _recordingTimer?.cancel();
      _recordingTimer = null;

      final path = await _audioRecorder.stop();
      if (path != null) {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
      }

      _sendTypingEvent(false);

      if (mounted) {
        setState(() {
          _isRecording = false;
        });

        CustomToast.show(
          context,
          (AppLocalizations.of(context)?.zapisOtmenena_1609 ?? 'Fallback'),
          duration: const Duration(seconds: 1),
        );
      }
    } catch (e) {
      debugPrint('Error cancelling recording: $e');
    }
  }

  Future<void> _stopAndSendRecording() async {
    if (!_isRecording) return;
    try {
      _recordingTimer?.cancel();
      _recordingTimer = null;

      final path = await _audioRecorder.stop();
      _sendTypingEvent(false);

      if (mounted) {
        setState(() {
          _isRecording = false;
        });
      }

      if (path == null) return;

      final duration = _recordingElapsed.value;
      if (duration < 1) {
        // Delete file if too short
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
        }
        if (mounted) {
          CustomToast.show(
            context,
            (AppLocalizations.of(context)?.slishkomKorotkoeSoobschenie_c2ee ??
                'Fallback'),
            type: ToastType.warning,
            duration: const Duration(seconds: 1),
          );
        }
        return;
      }

      // Оптимистично показываем ГС СРАЗУ (играется из локального файла),
      // а загрузка/отправка идут в фоне.
      final tempId = await _insertOptimisticVoice(path, duration);

      // Upload file в фоне; tempId нужен для сверки с эхом сервера.
      await _uploadAndSendVoiceMessage(path, duration, tempId);
    } catch (e) {
      debugPrint('Error stopping recording: $e');
    }
  }

  /// Вставляет локальное "temp" голосовое сообщение, которое отображается мгновенно
  /// и проигрывается прямо из записанного файла. Возвращает его serverMessageId (temp).
  Future<String?> _insertOptimisticVoice(String path, int duration) async {
    final localId = await _ensureLocalChatId();
    if (localId == null) return null;

    final currentUser = context.read<AuthProvider>().user;
    final senderId =
        currentUser?.username ?? currentUser?.id.toString() ?? 'me';
    final timestamp = DateTime.now();
    final tempId = 'temp_voice_${timestamp.millisecondsSinceEpoch}';

    final fileInfoJson = jsonEncode({
      'type': 'voice',
      'file_id': '',
      'duration': duration,
      'mime_type': 'audio/wav',
      'local_path': path,
    });

    await _localChatRepo.saveMessage(
      MessagesCompanion(
        serverMessageId: Value(tempId),
        chatId: Value(localId),
        senderId: Value(senderId),
        textContent: Value(fileInfoJson),
        timestamp: Value(timestamp),
        fileUrl: Value(fileInfoJson),
        messageType: const Value('voice'),
      ),
    );

    _messagesToAnimate.add(tempId);
    if (mounted) {
      setState(() {
        _limit++;
        _updateStream();
      });
    }

    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }

    // Обновляем превью чата
    final updatedChat = ChatModel(
      id: widget.chat.id,
      name: widget.chat.name,
      avatar: widget.chat.avatar,
      avatarGradient: widget.chat.avatarGradient,
      lastMessage: (AppLocalizations.of(context)?.golosovoeSoobschenie_4a85 ??
          'Fallback'),
      lastMessageTime: timestamp,
      unreadCount: 0,
      isGroup: widget.chat.isGroup,
      isChannel: widget.chat.isChannel,
      isPersonal: widget.chat.isPersonal,
      isFavorites: widget.chat.isFavorites,
      otherUser: _otherUser,
      isEncrypted: false,
      isArchived: widget.chat.isArchived,
      archivedAt: widget.chat.archivedAt,
      lastMessageType: 'voice',
    );
    await _localChatRepo.saveChat(updatedChat);

    return tempId;
  }

  Future<void> _uploadAndSendVoiceMessage(String path, int duration,
      [String? tempId]) async {
    try {
      final file = File(path);
      if (!await file.exists()) return;

      final filename = path.split('/').last;

      final formData = FormData.fromMap({
        'file_type': 'voice',
        'chat_id': widget.chat.id,
        'file': await MultipartFile.fromFile(
          file.path,
          filename: filename,
        ),
        'mime_type': 'audio/wav',
      });

      final apiClient = context.read<ApiClient>();

      final response = await apiClient.post(
        '/files/upload/',
        data: formData,
      );

      if (response.statusCode == 201 && response.data['success'] == true) {
        final fileId = response.data['file_id'] as String;

        // Связываем temp-сообщение и локальный файл с реальным file_id,
        // чтобы эхо сервера схлопнулось в уже показанное сообщение.
        if (tempId != null) {
          _pendingVoiceTempIds[fileId] = tempId;
          _pendingVoiceLocalPaths[fileId] = path;
        }

        final cryptoService = context.read<CryptoService>();

        final voiceMetadata = jsonEncode({
          'type': 'voice',
          'file_id': fileId,
          'duration': duration,
          'mime_type': 'audio/wav',
        });

        final encryptedText =
            await cryptoService.encryptMessage(voiceMetadata, widget.chat.id);

        if (encryptedText != null) {
          await _chatWebSocketService.send({
            'type': 'voice_message',
            'file_id': fileId,
            'duration': duration,
            'chat_id': widget.chat.id,
            'encrypted_text': encryptedText,
          });
        } else {
          debugPrint('Failed to encrypt voice metadata');
        }
      } else {
        throw Exception('Failed to upload file to backend');
      }
    } catch (e) {
      debugPrint('Error uploading/sending voice: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.voiceMessage ?? 'Voice message'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Widget _buildRecordingTimer(TextStyle style) {
    return ValueListenableBuilder<int>(
      valueListenable: _recordingElapsed,
      builder: (context, seconds, _) =>
          Text(_formatRecordingDuration(seconds), style: style),
    );
  }

  Widget _buildRecordingDragHint({required Widget child}) {
    return ValueListenableBuilder<double>(
      valueListenable: _recordingDrag,
      child: child,
      builder: (context, offset, child) =>
          Transform.translate(offset: Offset(offset, 0), child: child),
    );
  }

  String _formatRecordingDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _applyFormatting(
      String prefix, String suffix, EditableTextState editableTextState) {
    final value = editableTextState.textEditingValue;
    final text = value.text;
    final selection = value.selection;

    if (!selection.isValid || selection.isCollapsed) return;

    final selectedText = selection.textInside(text);
    final newText = text.replaceRange(
        selection.start, selection.end, '$prefix$selectedText$suffix');

    final newSelection = TextSelection(
      baseOffset: selection.start,
      extentOffset: selection.end + prefix.length + suffix.length,
    );

    _messageController.value = TextEditingValue(
      text: newText,
      selection: newSelection,
    );

    editableTextState.hideToolbar();
  }

  void _toggleEmojiPicker() {
    if (_isEmojiPickerVisible) {
      setState(() => _isEmojiPickerVisible = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _messageFocusNode.requestFocus();
      });
      return;
    }

    final selection = _messageController.selection;
    _emojiInsertionSelection = selection.isValid
        ? selection
        : TextSelection.collapsed(offset: _messageController.text.length);

    final media = MediaQuery.of(context);
    final keyboardHeight = media.viewInsets.bottom;
    _emojiPickerHeight = keyboardHeight >= 200
        ? keyboardHeight.clamp(260.0, 360.0)
        : (media.size.height * 0.38).clamp(280.0, 340.0);

    _messageFocusNode.unfocus();
    setState(() => _isEmojiPickerVisible = true);
  }

  void _closeEmojiPicker() {
    if (_isEmojiPickerVisible) {
      setState(() => _isEmojiPickerVisible = false);
    }
  }

  void _insertEmoji(String emoji) {
    final value = _messageController.value;
    final selection = value.selection.isValid
        ? value.selection
        : _emojiInsertionSelection.isValid
            ? _emojiInsertionSelection
            : TextSelection.collapsed(offset: value.text.length);
    final start = selection.start.clamp(0, value.text.length);
    final end = selection.end.clamp(start, value.text.length);
    final nextSelection = TextSelection.collapsed(offset: start + emoji.length);

    _messageController.value = value.copyWith(
      text: value.text.replaceRange(start, end, emoji),
      selection: nextSelection,
      composing: TextRange.empty,
    );
    _emojiInsertionSelection = nextSelection;
  }

  DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AuthProvider>().user;
    final xbPeer = widget.chat.isPersonal ? xbPeerId(_otherUser) : null;
    final xbDio = context.read<ApiClient>().dio;

    final chat = Provider<ChatWebSocketService>.value(
      value: _chatWebSocketService,
      child: PopScope(
        canPop: widget.onClose == null && !_isEmojiPickerVisible,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (_isEmojiPickerVisible) {
            _closeEmojiPicker();
          } else {
            (widget.onBack ?? widget.onClose)?.call();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ChatBackdrop(),
            if (xbPeer != null)
              RepaintBoundary(
                child: XbPeerDecoration(
                  dio: xbDio,
                  userId: xbPeer,
                  viewerId: currentUser?.id.toString(),
                  cache: _xbAppearanceCache,
                  onChatStyle: (value) {
                    if (mounted && xbPeerId(_otherUser) == xbPeer) {
                      setState(() => _xbCustomChat = (xbPeer, value));
                    }
                  },
                ),
              ),
            ChatScaffold(
              appBar: _buildAppBar(context),
              composer: ChatComposerDock(
                emojiVisible: _isEmojiPickerVisible,
                emojiHeight: _emojiPickerHeight,
                emojiPanelBuilder: (context) => EmojiPickerPanel(
                  isDark: context.isDarkTheme,
                  onEmojiSelected: _insertEmoji,
                  xbDio: FeatureFlags.xbSubscriptionEnabled ? xbDio : null,
                ),
                composer: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildAttachmentsPreviewPanel(),
                    _buildBottomBar(context),
                  ],
                ),
              ),
              body: Selector<PlaybackProvider, bool>(
                selector: (_, playback) => playback.showPlayerControls,
                builder: (context, playerVisible, player) {
                  final padding = MediaQuery.paddingOf(context);
                  final insets = EdgeInsets.only(
                    top: padding.top +
                        (playerVisible ? TopChatAudioMiniPlayer.height : 0),
                    bottom: padding.bottom,
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: _isLoading
                            ? Padding(
                                padding: insets,
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: context.xaneoTextMuted,
                                  ),
                                ),
                              )
                            : _buildMessagesList(currentUser, insets),
                      ),
                      Positioned(
                        top: padding.top,
                        left: 0,
                        right: 0,
                        child: player!,
                      ),
                      if (_isRecordingVideo &&
                          _cameraController != null &&
                          _cameraController!.value.isInitialized)
                        _buildVideoRecordingOverlay(),
                    ],
                  );
                },
                child: _buildMiniPlayer(),
              ),
            ),
          ],
        ),
      ),
    );

    // Route changes affect scroll affordances, but can keep this child intact.
    return Builder(
      builder: (routeContext) {
        _chatRoute = ModalRoute.of(routeContext);
        return chat;
      },
    );
  }

  Widget _buildVideoRecordingOverlay() {
    return Positioned.fill(
      child: Stack(
        children: [
          // 1. Background dimmer & preview circle - ignores pointer events to prevent blocking input gestures underneath
          IgnorePointer(
            ignoring: true,
            child: Container(
              color: Colors.black54,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 260,
                      height: 260,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3.5),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 15,
                            spreadRadius: 2,
                          )
                        ],
                      ),
                      child: ClipOval(
                        child: AspectRatio(
                          aspectRatio: 1.0,
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: 260,
                              height:
                                  260 * _cameraController!.value.aspectRatio,
                              child: CameraPreview(_cameraController!),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: _buildRecordingTimer(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      (AppLocalizations.of(context)
                              ?.uderzhivayteKnopkuDlyaZapisi_a762 ??
                          'Fallback'),
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 2. Interactive overlay controls - positioned to be clickable without overlapping the record button
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.of(context).size.height / 2 + 180,
            child: Center(
              child: GestureDetector(
                onTap: _toggleCamera,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.flip_camera_ios,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniPlayer() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Consumer<PlaybackProvider>(
        builder: (context, playbackProvider, child) {
          final isVisible = playbackProvider.showPlayerControls;

          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (widget, animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.6),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(
                      parent: animation, curve: Curves.easeOutCubic)),
                  child: widget,
                ),
              );
            },
            child: isVisible
                ? TopChatAudioMiniPlayer(
                    playbackProvider: playbackProvider,
                    onTapTitle: () => _showMusicPlaylistModal(context),
                  )
                : const SizedBox.shrink(key: ValueKey('mini_player_hidden')),
          );
        },
      ),
    );
  }

  Map<String, dynamic>? _getAttachmentData(Message msg) {
    if (msg.fileUrl != null && msg.fileUrl!.isNotEmpty) {
      try {
        final decoded = jsonDecode(msg.fileUrl!);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
      } catch (_) {}
    }
    return null;
  }

  List<PlaybackItem> _getMusicPlaylistFromChat() {
    final playlist = <PlaybackItem>[];
    final uri = Uri.parse(AppConfig.apiBaseUrl);
    final hostUrl =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ":${uri.port}" : ""}';
    final tokenToUse = _jwtToken;

    for (final msg in _loadedMessages) {
      final fileData = _getAttachmentData(msg);
      if (fileData == null) continue;
      final type = fileData['type']?.toString().toLowerCase() ?? '';
      if (type == 'voice' || type == 'video_message') continue;

      final fileName = fileData['file_name']?.toString() ??
          fileData['name']?.toString() ??
          (AppLocalizations.of(context)?.audiozapis_867d ?? 'Fallback');
      final lowerName = fileName.toLowerCase();
      final mime = fileData['mime_type']?.toString().toLowerCase() ??
          fileData['type']?.toString().toLowerCase() ??
          '';

      final isAudioMusic = type == 'audio' ||
          (mime.startsWith('audio/') &&
              !lowerName.contains('voice') &&
              !lowerName.endsWith('.ogg') &&
              !lowerName.endsWith('.opus')) ||
          lowerName.endsWith('.mp3') ||
          lowerName.endsWith('.wav') ||
          lowerName.endsWith('.m4a') ||
          lowerName.endsWith('.flac') ||
          lowerName.endsWith('.aac') ||
          lowerName.endsWith('.wma');

      if (isAudioMusic) {
        final fileUrlSuffix = fileData['file_url']?.toString() ??
            fileData['url']?.toString() ??
            '';
        String absoluteUrl = '';
        if (fileUrlSuffix.startsWith('http')) {
          absoluteUrl =
              '$fileUrlSuffix${tokenToUse != null ? (fileUrlSuffix.contains('?') ? "&token=$tokenToUse" : "?token=$tokenToUse") : ""}';
        } else {
          final prefix = fileUrlSuffix.startsWith('/') ? '' : '/';
          absoluteUrl =
              '$hostUrl$prefix$fileUrlSuffix${tokenToUse != null ? "?token=$tokenToUse" : ""}';
        }
        final coverUriStr = audioTrackCoverUri(fileData);
        final artUri = coverUriStr != null && coverUriStr.isNotEmpty
            ? Uri.tryParse(coverUriStr.startsWith('http')
                ? coverUriStr
                : '$hostUrl${coverUriStr.startsWith('/') ? '' : '/'}$coverUriStr')
            : null;

        final trackDurationSec = audioTrackDuration(fileData);
        final localPath = fileData['local_path']?.toString();
        playlist.add(PlaybackItem(
          url: localPath != null && localPath.isNotEmpty
              ? localPath
              : absoluteUrl,
          title: audioTrackTitle(fileData, fileName),
          subtitle: audioTrackArtist(fileData, fileName),
          mimeType: mime,
          duration:
              trackDurationSec > 0 ? Duration(seconds: trackDurationSec) : null,
          artUri: artUri,
          payload: fileData,
        ));
      }
    }
    return playlist;
  }

  void _showMusicPlaylistModal(BuildContext context) {
    final playbackProvider = context.read<PlaybackProvider>();
    MusicPlaylistModal.show(
      context,
      chatServerId: widget.chat.id,
      initialMessages: _loadedMessages,
      initialPlaylist: playbackProvider.playlist,
      jwtToken: _jwtToken,
    );
  }

  Widget _buildHeaderDroplet({
    required Widget child,
    VoidCallback? onTap,
    bool isCircle = true,
  }) {
    final body = Align(
      alignment: isCircle ? Alignment.center : Alignment.centerLeft,
      child: child,
    );
    return ChatGlassSurface(
      radius: 22,
      child: SizedBox(
        width: isCircle ? 44 : double.infinity,
        height: 44,
        child: onTap == null ? body : InkWell(onTap: onTap, child: body),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final displayName = widget.discussion != null
        ? 'Комментарии'
        : widget.chat.isFavorites
            ? localizedChatName(context, widget.chat)
            : (_chatName ?? widget.chat.name);
    final headerAvatar = _otherUser?['avatar_url']?.toString() ??
        _otherUser?['avatar']?.toString() ??
        widget.chat.avatar;
    final headerAvatarGradient = _otherUser?['avatar_gradient']?.toString() ??
        widget.chat.avatarGradient;

    return PreferredSize(
      preferredSize: const Size.fromHeight(64),
      child: AppBar(
        forceMaterialTransparency: true,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 64,
        automaticallyImplyLeading: false,
        leadingWidth: 56,
        leading: widget.showBackButton ? Center(
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: _buildHeaderDroplet(
              isCircle: true,
              onTap: _closeChat,
              child: Icon(
                Icons.arrow_back_rounded,
                color: context.xaneoTextPrimary,
                size: 21,
              ),
            ),
          ),
        ) : null,
        centerTitle: false,
        titleSpacing: widget.showBackButton ? 8 : 12,
        title: _buildHeaderDroplet(
          isCircle: false,
          onTap: widget.discussion != null
              ? null
              : () async {
                  final currentChat = widget.chat.copyWith(
                    name: displayName,
                    avatar: headerAvatar,
                    avatarGradient: headerAvatarGradient,
                    otherUser: _otherUser,
                    raw: {
                      ...widget.chat.raw,
                      if (widget.chat.isChannel) 'settings_access': _channelAccess.toJson(),
                    },
                  );
                  final targetMsgId = await ChatInfoScreen.open(
                    context,
                    currentChat,
                    appearanceCache: _xbAppearanceCache,
                    viewerId: context.read<AuthProvider>().user?.id.toString(),
                    onOpenSettings: widget.chat.isGroup || widget.chat.isChannel
                        ? () async {
                            if (mounted) await _openCommunitySettings();
                          }
                        : null,
                  );
                  if (targetMsgId != null && mounted) {
                    _scrollToMessage(targetMsgId);
                  }
                },
          child: Padding(
            padding: widget.discussion == null
                ? const EdgeInsets.fromLTRB(6, 0, 14, 0)
                : const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.discussion == null) ...[
                  ChatInfoScreen.avatarHero(
                    widget.chat.id,
                    AvatarWidget(
                      username: displayName,
                      avatar: headerAvatar,
                      avatarGradient: headerAvatarGradient,
                      hasAvatar:
                          headerAvatar != null && headerAvatar.trim().isNotEmpty,
                      size: 30,
                      icon: widget.chat.isFavorites
                          ? FontAwesomeIcons.solidBookmark
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  fit: FlexFit.loose,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      XbDisplayName(
                        displayName,
                        dio: context.read<ApiClient?>()?.dio,
                        person: widget.chat.isPersonal ? _otherUser : null,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppStyles.bodyMedium.copyWith(
                          color: context.xaneoTextPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      if (widget.discussion == null) _buildAppBarSubtitle(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (widget.chat.isChannel && _canOpenCommunitySettings) ...[
            Center(
              child: Tooltip(
                message: CommunitySettingsLocalizations.of(context)
                    .text('messenger.editChat.settingsChannel'),
                child: _buildHeaderDroplet(
                  isCircle: true,
                  onTap: _openCommunitySettings,
                  child: Icon(
                    Icons.settings_outlined,
                    color: context.xaneoTextPrimary,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (_canCall()) ...[
            Center(
              child: _buildHeaderDroplet(
                isCircle: true,
                onTap: _showCallTypeMenu,
                child: Icon(
                  Icons.phone_outlined,
                  color: context.xaneoTextPrimary,
                  size: 20,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Center(
            child: _buildHeaderDroplet(
              isCircle: true,
              onTap: _showCurrentChatContextMenu,
              child: Icon(
                Icons.more_vert_rounded,
                color: context.xaneoTextPrimary,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }

  bool _isDeleted() {
    final name = widget.chat.name.toLowerCase();
    if (name.contains(
            (AppLocalizations.of(context)?.udalennyy_40c6 ?? 'Fallback')) ||
        name.contains(
            (AppLocalizations.of(context)?.udalennyy_c2c8 ?? 'Fallback')) ||
        name.contains('deleted')) {
      return true;
    }
    if (_otherUser != null) {
      final other = _otherUser!;
      if (other['is_deleted'] == true ||
          other['deleted'] == true ||
          other['status'] == 'deleted') {
        return true;
      }
    }
    return false;
  }

  bool _isBot() {
    if (_otherUser != null) {
      final other = _otherUser!;
      if (other['is_bot'] == true || other['bot'] == true) {
        return true;
      }
      final username = other['username']?.toString().toLowerCase() ?? '';
      if (username == 'bot_constructor' ||
          username.startsWith('bot_') ||
          username.endsWith('bot')) {
        return true;
      }
    }
    if (widget.chat.name.toLowerCase().endsWith('bot')) {
      return true;
    }
    return false;
  }

  String? _botUsername() {
    if (!widget.chat.isPersonal || !_isBot()) return null;
    final username = _otherUser?['username']?.toString().trim() ?? '';
    return username.isEmpty ? null : username;
  }

  Future<void> _loadBotCommands() async {
    final username = _botUsername();
    if (username == null) return;

    final cached = _botCommandsCache[username];
    if (cached != null) {
      if (mounted) setState(() => _botCommands = cached);
      return;
    }

    final commands = await _chatService.getBotCommands(username);
    _botCommandsCache[username] = commands;
    if (mounted && _botUsername() == username) {
      setState(() => _botCommands = commands);
    }
  }

  void _sendBotCommand(String command) {
    _messageController.text = '/$command';
    _messageController.selection = TextSelection.collapsed(
      offset: _messageController.text.length,
    );
    _sendMessage();
  }

  Future<void> _showBotCommandsMenu() async {
    if (_botCommands.isEmpty) return;
    final commands = List.of(_botCommands);
    final command = await BaseCustomModal.showContent<String>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobileModalHeader(
            title: Text(RuntimeTranslations.instance.resolveByText('Команды')),
            trailing: const MobileModalCloseButton(),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: commands.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final name = commands[index]['command'] ?? '';
                final description = commands[index]['description'] ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('/$name'),
                  subtitle: description.isEmpty
                      ? null
                      : Text(
                          description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).listTileTheme.subtitleTextStyle,
                        ),
                  onTap: () => Navigator.of(context).pop(name),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (mounted && command != null) _sendBotCommand(command);
  }

  bool _canCall() {
    if (widget.discussion != null) return false;
    final chat = widget.chat;

    // 1. Избранное -> звонки запрещены
    if (chat.isFavorites) return false;

    // 2. Каналы -> звонки запрещены
    if (chat.isChannel) return false;

    // 3. Личные чаты (собеседники)
    if (chat.isPersonal) {
      if (_isBot() || _isDeleted()) return false;

      // Проверяем настройки приватности с бэка в Map otherUser
      final other = _otherUser;
      if (other != null) {
        if (other['allow_calls'] == false ||
            other['can_call'] == false ||
            other['calls_allowed'] == false ||
            other['calls_enabled'] == false) {
          return false;
        }
      }
      return true;
    }

    // 4. Группы
    if (chat.isGroup) {
      final currentValue = _otherUser?['group_calls_enabled'];
      if (currentValue != null) {
        return currentValue == true ||
            currentValue == 1 ||
            currentValue.toString().toLowerCase() == 'true';
      }
      return widget.chat.groupCallsEnabled;
    }

    return false;
  }

  Future<void> _initiateCall(String callType) async {
    final hasMic = await Permission.microphone.request().isGranted;
    final hasCam = callType == 'video'
        ? await Permission.camera.request().isGranted
        : true;

    if (!hasMic || !hasCam) {
      if (mounted) {
        CustomToast.show(
          context,
          (AppLocalizations.of(context)
                  ?.neobhodimyRazresheniyaNaMikrofonI_224b ??
              'Fallback'),
          type: ToastType.warning,
        );
      }
      return;
    }

    final callManager = context.read<CallManager>();
    final authProvider = context.read<AuthProvider>();

    if (widget.chat.isGroup) {
      final groupId =
          widget.chat.id.toString().replaceAll(RegExp(r'[^0-9]'), '');
      await callManager.startOutgoingGroupCall(
        groupId: groupId,
        groupName: widget.chat.name,
        groupAvatar: widget.chat.avatar,
        groupGradient: widget.chat.avatarGradient,
        callType: callType,
      );

      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => const ActiveCallScreen(),
          ),
        );
      }
      return;
    }

    String targetId = widget.chat.id.toString();
    if (widget.chat.isPersonal && _otherUser != null) {
      targetId = _otherUser!['id']?.toString() ?? targetId;
    }

    await callManager.startOutgoingCall(
      targetUserId: targetId,
      targetName: widget.chat.name,
      targetAvatar: preferredAvatar([
        _otherUser?['avatar_url'],
        _otherUser?['avatar'],
        widget.chat.avatar,
      ]),
      targetGradient: widget.chat.avatarGradient,
      callerName: authProvider.user?.username ?? 'User',
      callType: callType,
    );

    if (mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const ActiveCallScreen(),
        ),
      );
    }
  }

  String _pluralizeParticipants(int count) {
    return AppLocalizations.of(context)?.membersCount(count) ??
        '$count members';
  }

  String _formatSubscribers(int count) {
    return AppLocalizations.of(context)?.subscribersCount(count) ??
        '$count subscribers';
  }

  String _formatDecimal(double value) {
    if (value == value.toInt().toDouble()) {
      return value.toInt().toString();
    }
    return value.toStringAsFixed(1);
  }

  String _formatUserStatus(Map<String, dynamic>? otherUser) {
    if (otherUser == null) return '';

    if (otherUser['is_online'] == true || otherUser['online'] == true) {
      return (AppLocalizations.of(context)?.vSeti_d902 ?? 'Fallback');
    }

    final lastSeenVal = otherUser['last_seen'] ??
        otherUser['last_login'] ??
        otherUser['last_activity'];
    if (lastSeenVal == null)
      return (AppLocalizations.of(context)?.bylANedavno_168d ?? 'Fallback');

    DateTime? lastSeen;
    if (lastSeenVal is String) {
      lastSeen = DateTime.tryParse(lastSeenVal);
    } else if (lastSeenVal is int) {
      lastSeen = DateTime.fromMillisecondsSinceEpoch(lastSeenVal);
    } else if (lastSeenVal is DateTime) {
      lastSeen = lastSeenVal;
    }

    if (lastSeen == null)
      return (AppLocalizations.of(context)?.bylANedavno_168d ?? 'Fallback');

    final now = DateTime.now();
    final difference = now.difference(lastSeen);

    if (difference.inMinutes < 1) {
      return (AppLocalizations.of(context)?.bylATolkoChto_9ac0 ?? 'Fallback');
    }

    if (difference.inMinutes < 60) {
      return AppLocalizations.of(context)?.lastSeenRecently ??
          'last seen recently';
    }

    final today = DateTime(now.year, now.month, now.day);
    final lastSeenDay = DateTime(lastSeen.year, lastSeen.month, lastSeen.day);

    final hour = lastSeen.hour.toString().padLeft(2, '0');
    final minute = lastSeen.minute.toString().padLeft(2, '0');

    if (lastSeenDay == today) {
      return '${AppLocalizations.of(context)?.today ?? 'Today'} • $hour:$minute';
    }

    final yesterday = today.subtract(const Duration(days: 1));
    if (lastSeenDay == yesterday) {
      return '${AppLocalizations.of(context)?.yesterday ?? 'Yesterday'} • $hour:$minute';
    }

    final day = lastSeen.day.toString().padLeft(2, '0');
    final month = lastSeen.month.toString().padLeft(2, '0');
    return '$day.$month.${lastSeen.year} • $hour:$minute';
  }

  final _xbAppearanceCache = XbPeerAppearanceCache();
  (String, XbChatStyle?)? _xbCustomChat;
  XbChatStyle? get _xbChatStyle {
    final id = widget.chat.isPersonal ? xbPeerId(_otherUser) : null;
    return _xbCustomChat?.$1 == id ? _xbCustomChat?.$2 : null;
  }

  void _updateGroupTypingStatus() {
    _typingStatus.value = _typingUsers.isEmpty
        ? null
        : (
            text: _typingUsers.values.join(', '),
            animation: _typingLottiePaths.values.firstOrNull,
          );
  }

  Widget _buildAppBarSubtitle() {
    return ValueListenableBuilder(
      valueListenable: _typingStatus,
      builder: (context, typing, _) => _buildPresenceLabel(typing),
    );
  }

  Widget _buildPresenceLabel(({String text, String? animation})? typing) {
    if (widget.chat.isFavorites || _isDeleted()) {
      return const SizedBox.shrink();
    }

    String statusText = '';
    dynamic icon;
    Color color = context.xaneoTextMuted;
    String? lottiePath;

    if (widget.chat.isPersonal) {
      if (_isBot()) {
        statusText = (AppLocalizations.of(context)?.bot_2712 ?? 'Fallback');
        icon = FontAwesomeIcons.robot;
      } else {
        if (typing != null) {
          statusText = _xbChatStyle?.text('typing') ?? typing.text;
          color = const Color(0xFF38BDF8);
          lottiePath = typing.animation;
        } else {
          statusText = _formatUserStatus(_otherUser);
          final online = statusText == (AppLocalizations.of(context)?.vSeti_d902 ?? 'Fallback');
          if (online) color = const Color(0xE64ADE80);
          statusText = _xbChatStyle?.text(online ? 'status_online' : 'status_offline') ?? statusText;
        }
      }
    } else if (widget.chat.isGroup) {
      if (typing != null) {
        statusText = typing.text;
        color = const Color(0xFF38BDF8);
        lottiePath = typing.animation;
      } else {
        final rawMem = _otherUser?['members_count'];
        final membersCount = rawMem is int
            ? rawMem
            : (rawMem is num
                ? rawMem.toInt()
                : int.tryParse(rawMem?.toString() ?? '') ?? 0);
        final rawOnline = _otherUser?['online_count'];
        final onlineCount = rawOnline is int
            ? rawOnline
            : (rawOnline is num
                ? rawOnline.toInt()
                : int.tryParse(rawOnline?.toString() ?? '') ?? 0);

        statusText = _pluralizeParticipants(membersCount);
        if (onlineCount > 0) {
          statusText +=
              ' • $onlineCount ${AppLocalizations.of(context)?.online ?? 'online'}';
        }
      }
      icon = FontAwesomeIcons.users;
    } else if (widget.chat.isChannel) {
      final rawSub = _otherUser?['subscribers_count'];
      final subscribersCount = rawSub is int
          ? rawSub
          : (rawSub is num
              ? rawSub.toInt()
              : int.tryParse(rawSub?.toString() ?? '') ?? 0);
      statusText = _formatSubscribers(subscribersCount);
      icon = FontAwesomeIcons.bullhorn;
    }

    if (statusText.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (lottiePath != null) ...[
            SizedBox(
              height: 14,
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                child: Lottie.asset(
                  lottiePath,
                  fit: BoxFit.contain,
                  animate: !MediaQuery.disableAnimationsOf(context),
                ),
              ),
            ),
            const SizedBox(width: 4),
          ] else if (icon != null) ...[
            FaIcon(
              icon,
              size: 11,
              color: color,
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              statusText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessagesList(
    UserModel? currentUser,
    EdgeInsets overlayInsets,
  ) {
    if (_localChatId == null) {
      return Padding(
        padding: overlayInsets,
        child: Center(
          child: Text(
            AppLocalizations.of(context)?.chatNeNayden_ba4f ?? 'Fallback',
            style: TextStyle(color: context.xaneoTextPrimary),
          ),
        ),
      );
    }

    return ChatMessageTimeline(
      messages: _messagesStream,
      controller: _scrollController,
      overlayInsets: overlayInsets,
      loadingHistory: _isHistoryLoading,
      hasMoreMessages: _hasMoreMessages,
      onMessagesChanged: _onTimelineMessagesChanged,
      isRouteCurrent: () => _chatRoute?.isCurrent != false,
      formatDate: _formatDateSeparator,
      emptyBuilder: _buildEmptyTimeline,
      messageBuilder: (context, message) =>
          _buildMessageRow(context, message, currentUser),
    );
  }

  void _onTimelineMessagesChanged(List<Message> messages) {
    _loadedMessages = messages;
    _scheduleStructuredConfirmationCheck();
    if (!_isInitialLoadDone && messages.isNotEmpty) {
      _initialMessageIds.addAll(
        messages.map((message) => message.serverMessageId),
      );
      _isInitialLoadDone = true;
    }
  }

  void _scheduleStructuredConfirmationCheck() {
    _structuredConfirmationTimer?.cancel();
    final now = DateTime.now();
    DateTime? next;
    for (final message in _loadedMessages) {
      if (!isPendingStructuredMessage(message.serverMessageId)) continue;
      final deadline = message.timestamp.add(structuredConfirmationTimeout);
      if (deadline.isAfter(now) && (next == null || deadline.isBefore(next))) {
        next = deadline;
      }
    }
    if (next == null) return;
    _structuredConfirmationTimer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _syncLatestMessages();
      _scheduleStructuredConfirmationCheck();
    });
  }

  Widget _buildEmptyTimeline(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaIcon(
            FontAwesomeIcons.lockOpen,
            size: 40,
            color: context.xaneoOverlay(0.2),
          ),
          SizedBox(height: 12),
          Text(
            _xbChatStyle?.text('empty_title') ??
                (AppLocalizations.of(
                      context,
                    )?.napishitePervoeSoobschenie_8260 ??
                    'Fallback'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _xbChatStyle?.color('text') ?? context.xaneoTextMuted,
              fontSize: 14,
            ),
          ),
          if (_xbChatStyle?.text('empty_description') case final String detail)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 5),
              child: Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _xbChatStyle?.color('muted') ?? context.xaneoTextMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMessageRow(
    BuildContext context,
    Message msg,
    UserModel? currentUser,
  ) {
    final discussion = _discussionTargetForMessage(msg);
    final isOrigin =
        widget.discussion != null &&
        msg.serverMessageId == widget.discussion!.postId.toString();
    final isChannelPostInGroup =
        isOrigin ||
        (widget.chat.isGroup && msg.messageType == 'channel_post_mirror');
    final isMe = isOrigin
        ? false
        : isChannelPostInGroup ||
              (!widget.chat.isChannel &&
                  (msg.senderId == currentUser?.username ||
                      msg.senderId == currentUser?.id.toString() ||
                      msg.senderId == 'me'));
    final mirrorChannelName = isChannelPostInGroup
        ? _channelNameForMirror(msg, isOrigin: isOrigin)
        : null;
    final myName =
        (currentUser?.firstName != null && currentUser!.firstName!.isNotEmpty)
        ? currentUser.firstName!
        : (AppLocalizations.of(context)?.vy_0101 ?? 'Fallback');
    final otherFirstName =
        widget.chat.otherUser?['first_name']?.toString() ??
        widget.chat.otherUser?['firstName']?.toString() ??
        widget.chat.otherUser?['name']?.toString();
    final otherName = (otherFirstName != null && otherFirstName.isNotEmpty)
        ? otherFirstName
        : widget.chat.name;

    final senderProfile = _userProfiles[msg.senderId];
    final senderFirstName = senderProfile?['first_name']?.toString();
    final senderAvatar = senderProfile?['avatar']?.toString();
    final senderGradient = senderProfile?['avatar_gradient']?.toString();

    final senderRealName =
        mirrorChannelName ??
        ((isMe || widget.chat.isFavorites)
            ? myName
            : (widget.chat.isGroup
                  ? ((senderFirstName != null && senderFirstName.isNotEmpty)
                        ? senderFirstName
                        : msg.senderId)
                  : otherName));

    final bool isNewMessage = _messagesToAnimate.contains(msg.serverMessageId);
    final isHighlighted = msg.serverMessageId == _highlightedMessageId;

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      color: isHighlighted
          ? Colors.indigo.withOpacity(0.24)
          : Colors.transparent,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: NewMessageAnimator(
        key: ValueKey('anim_${msg.id}'),
        animate: isNewMessage,
        animateSize: msg.replyMarkup == null || msg.replyMarkup!.isEmpty,
        onStartAnimating: isNewMessage
            ? () {
                _messagesToAnimate.remove(msg.serverMessageId);
                _animatedMessageIds.add(msg.serverMessageId);
              }
            : null,
        child: MessageBubble(
          key: ValueKey('msg_${msg.id}'),
          message: msg,
          outgoingAttachments: _outgoingTransfers[msg.serverMessageId],
          isMe: isMe,
          xbChatStyle: _xbChatStyle,
          isGroup: widget.chat.isGroup,
          isChannel: widget.chat.isChannel || isOrigin,
          isChannelMirror: isChannelPostInGroup,
          channelName: mirrorChannelName ?? widget.chat.name,
          currentUser: currentUser,
          jwtToken: _jwtToken,
          senderRealName: senderRealName,
          senderPerson: senderProfile?['name_emojis'] != null
              ? senderProfile
              : _storedNamePerson(msg.messageData, '_server_name_author'),
          senderAvatar: senderAvatar,
          senderGradient: senderGradient,
          reactions: _messageReactions[msg.serverMessageId] ?? [],
          myId: currentUser?.id?.toString(),
          onToggleReaction: !isOrigin && _messageAllowsUserActions(msg)
              ? (emoji) => _toggleReaction(msg, emoji)
              : null,
          onLongPress: !isOrigin && _messageAllowsUserActions(msg)
              ? (messageToOptions) => _showMessageContextMenu(messageToOptions)
              : null,
          onReply:
              widget.discussion == null &&
                  !isOrigin &&
                  _messageAllowsUserActions(msg)
              ? (messageToReply) {
                  setState(() {
                    _replyingToMessage = messageToReply;
                  });
                }
              : null,
          suppressReplyQuote:
              widget.discussion != null &&
              (msg.replyToId == widget.discussion!.postId.toString() ||
                  (msg.replyToId != null &&
                      msg.replyToId == _discussionMirrorId?.toString())),
          onTapReplyQuote: (replyServerId) {
            _scrollToReplyMessage(replyServerId);
          },
          onPlayMusicRequested: (selectedUrl) =>
              context.read<PlaybackProvider>().playFromPlaylist(
                _getMusicPlaylistFromChat(),
                selectedUrl: selectedUrl,
              ),
          onInlineButtonTap: (buttonId, tappedMessage) async {
            final serverId = int.tryParse(tappedMessage.serverMessageId);
            if (serverId == null) return 'Сообщение ещё не отправлено';
            return _chatService.activateBotCallback(serverId, buttonId);
          },
          commentFooter: !widget.chat.isChannel || discussion == null
              ? null
              : ChannelCommentFooter(
                  summary: _commentSummaries[discussion.postId] ?? discussion.summary,
                  onOpen: () =>
                      _openDiscussion(discussion.channelId, discussion.postId),
                ),
        ),
      ),
    );
  }

  void _applyDiscussionBinding(Map source) {
    if (!widget.chat.isChannel) return;
    final binding = channelDiscussionMetadata(source);
    if (binding.isEmpty ||
        channelDiscussionBinding(binding) == channelDiscussionBinding(_otherUser)) {
      return;
    }
    _commentSummaryTimer?.cancel();
    _pendingCommentSummaryIds.clear();
    _requestedCommentSummaryIds.clear();
    setState(() {
      _commentSummaries.clear();
      _otherUser = {...?_otherUser, ...binding};
    });
  }

  ({int channelId, int postId, Map<String, dynamic>? summary})?
      _discussionTargetForMessage(Message message) {
    if (!widget.chat.isChannel) return null;
    final channelId = int.tryParse(widget.chat.id.replaceFirst('channel_', ''));
    final postId = int.tryParse(message.serverMessageId);
    if (channelId == null || postId == null || postId <= 0) return null;
    final binding = channelDiscussionBinding(_otherUser);
    final metadata = xbTodoMap(xbTodoMap(message.messageData)['channel_discussion']);
    if (!channelPostSupportsComments(
      groupId: binding.groupId,
      attachedAt: binding.attachedAt,
      postedAt: message.timestamp,
      messageType: message.messageType ?? '',
      metadata: metadata,
    )) return null;
    return (
      channelId: channelId,
      postId: postId,
      summary: metadata['group_id'] == binding.groupId ? metadata : null,
    );
  }

  void _queueCommentSummary(int postId) {
    if (channelDiscussionBinding(_otherUser).groupId == null ||
        _requestedCommentSummaryIds.contains(postId)) return;
    _requestedCommentSummaryIds.add(postId);
    _pendingCommentSummaryIds.add(postId);
    _commentSummaryTimer?.cancel();
    _commentSummaryTimer = Timer(
      const Duration(milliseconds: 40),
      _loadCommentSummaries,
    );
  }

  Future<void> _loadCommentSummaries() async {
    final channelId = int.tryParse(widget.chat.id.replaceFirst('channel_', ''));
    final binding = channelDiscussionBinding(_otherUser);
    if (channelId == null || binding.groupId == null ||
        _pendingCommentSummaryIds.isEmpty) return;
    final ids = _pendingCommentSummaryIds.take(100).toList();
    _pendingCommentSummaryIds.removeAll(ids);
    try {
      final response = await context.read<ApiClient>().get(
        '/channels/$channelId/comments/summaries/',
        queryParameters: {'post_ids': ids.join(',')},
      );
      if (!mounted || binding != channelDiscussionBinding(_otherUser)) return;
      final payload = Map<String, dynamic>.from(response.data as Map);
      final summaries = Map<String, dynamic>.from(
        payload['summaries'] as Map? ?? {},
      );
      setState(() {
        for (final id in ids) {
          final summary = summaries['$id'];
          if (summary is Map) {
            _commentSummaries[id] = Map<String, dynamic>.from(summary);
          }
        }
      });
    } catch (error) {
      debugPrint('Failed to load comment summaries: $error');
      if (binding != channelDiscussionBinding(_otherUser)) return;
      _requestedCommentSummaryIds.removeAll(ids);
    }
    if (_pendingCommentSummaryIds.isNotEmpty) _loadCommentSummaries();
  }

  String _channelNameForMirror(Message message, {required bool isOrigin}) {
    if (isOrigin) return _discussionChannelName ?? 'Канал';
    try {
      final metadata = jsonDecode(message.messageData ?? '{}');
      if (metadata is Map) {
        final name = metadata['channel_name']?.toString().trim();
        if (name != null && name.isNotEmpty) return name;
      }
    } catch (_) {}
    return 'Канал';
  }

  Future<void> _openDiscussion(int channelId, int postId) async {
    final groupId = widget.chat.isGroup
        ? int.tryParse(widget.chat.id.replaceFirst('group_', ''))
        : channelDiscussionBinding(_otherUser).groupId;
    if (groupId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
          chat: ChatModel(
            id: 'group_$groupId',
            name: 'Комментарии',
            isGroup: true,
            otherUser: const {'is_member': false},
          ),
          discussion: ChannelDiscussion(
            channelId: channelId,
            postId: postId,
            channelName: widget.chat.name,
          ),
        ),
      ),
    );
    if (mounted) {
      _requestedCommentSummaryIds.remove(postId);
      _queueCommentSummary(postId);
    }
  }

  void _scrollToReplyMessage(String replyServerId) async {
    setState(() {
      _highlightedMessageId = replyServerId;
    });
    final idx = await _localChatRepo.getMessageIndexByServerId(
        widget.chat.id, replyServerId);
    if (idx != null && _scrollController.hasClients) {
      _scrollController.animateTo(
        idx * 65.0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
      );
    }
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightedMessageId == replyServerId) {
        setState(() {
          _highlightedMessageId = null;
        });
      }
    });
  }

  Widget _buildReplyPreviewBar(BuildContext context) {
    if (_replyingToMessage == null) return const SizedBox.shrink();

    final currentUser = context.read<AuthProvider>().user;
    final isMe = _replyingToMessage!.senderId == currentUser?.id?.toString() ||
        _replyingToMessage!.senderId == currentUser?.username;
    final senderName = isMe
        ? (AppLocalizations.of(context)?.vy_0101 ?? 'Fallback')
        : (widget.chat.isPersonal
            ? widget.chat.name
            : _replyingToMessage!.senderId);

    String textPreview = _replyingToMessage!.textContent;
    if (textPreview.trim().startsWith('{')) {
      try {
        final parsed = jsonDecode(textPreview);
        if (parsed is Map) {
          if (parsed['type'] == 'voice')
            textPreview =
                (AppLocalizations.of(context)?.golosovoeSoobschenie_4a85 ??
                    'Fallback');
          else if (parsed['type'] == 'video_message')
            textPreview =
                (AppLocalizations.of(context)?.videosoobschenie_57f1 ??
                    'Fallback');
          else if (parsed['type'] == 'file')
            textPreview =
                '📁 ${AppLocalizations.of(context)?.file ?? 'File'}: ${parsed['file_name'] ?? ''}';
          else if (parsed['type'] == 'todo_list')
            textPreview =
                (AppLocalizations.of(context)?.spisokZadach_cfa4 ?? 'Fallback');
          else if (parsed['type'] == 'poll')
            textPreview =
                (AppLocalizations.of(context)?.opros_5902 ?? 'Fallback');
        }
      } catch (_) {}
    }
    if (textPreview.isEmpty && _replyingToMessage!.fileUrl != null) {
      textPreview =
          (AppLocalizations.of(context)?.vlozhenie_2474 ?? 'Fallback');
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: const Border(
          left: BorderSide(color: Color(0xFF3B82F6), width: 4),
        ),
      ),
      child: Row(
        children: [
          const FaIcon(FontAwesomeIcons.reply,
              size: 14, color: Color(0xFF3B82F6)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                XbDisplayName(
                  '${AppLocalizations.of(context)?.reply ?? 'Reply'}: $senderName',
                  dio: context.read<ApiClient?>()?.dio,
                  person: isMe ? currentUser?.toJson() : _userProfiles[_replyingToMessage!.senderId]
                      ?? _storedNamePerson(_replyingToMessage!.messageData, '_server_name_author'),
                  style: const TextStyle(
                    color: Color(0xFF60A5FA),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  textPreview,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              setState(() {
                _replyingToMessage = null;
              });
            },
            child: const Padding(
              padding: EdgeInsets.all(4.0),
              child: Icon(Icons.close, color: Colors.white54, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    if (widget.chat.isChannel && !_mayPublish) {
      return _isMember
          ? _buildChannelSubscribedBar(context)
          : _buildJoinButton(context);
    }
    if (widget.chat.isGroup && !_isMember) return _buildJoinButton(context);

    if (_replyingToMessage != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildReplyPreviewBar(context),
          _buildInputArea(context),
        ],
      );
    }

    return _buildInputArea(context);
  }

  Widget _buildJoinButton(BuildContext context) {
    final String label = widget.chat.isChannel
        ? (AppLocalizations.of(context)?.prisoedinitsyaKKanalu_f863 ??
            'Fallback')
        : (AppLocalizations.of(context)?.prisoedinitsyaKGruppe_eb45 ??
            'Fallback');

    return Container(
      width: double.infinity,
      height: 52,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withOpacity(0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: _isJoining ? null : _handleJoinGroupOrChannel,
          child: Center(
            child: _isJoining
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const FaIcon(
                        FontAwesomeIcons.userPlus,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFamily: null,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildChannelSubscribedBar(BuildContext context) {
    final strings = AppLocalizations.of(context);
    const color = Colors.redAccent;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1B22),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: .12)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          const FaIcon(
            FontAwesomeIcons.bullhorn,
            color: Colors.white54,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              strings?.vyPodpisany_5fb9 ?? 'You are subscribed',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: TextButton.icon(
              onPressed: _isJoining ? null : _handleUnsubscribeChannel,
              style: TextButton.styleFrom(
                foregroundColor: color,
                backgroundColor: color.withValues(alpha: .15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: color.withValues(alpha: .3)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              icon: _isJoining
                  ? const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(color: color, strokeWidth: 2),
                    )
                  : const FaIcon(FontAwesomeIcons.arrowRightFromBracket, size: 13),
              label: Text(
                strings?.otpisatsya_ee2d ?? 'Unsubscribe',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleJoinGroupOrChannel() async {
    if (_isJoining) return;
    setState(() {
      _isJoining = true;
    });

    try {
      final apiClient = context.read<ApiClient>();
      final groupChannelService = GroupChannelService(apiClient: apiClient);
      bool success = false;

      if (widget.chat.isGroup) {
        final groupId = int.tryParse(widget.chat.id.replaceFirst('group_', ''));
        if (groupId != null) {
          success = await groupChannelService.joinGroup(groupId);
        }
      } else if (widget.chat.isChannel) {
        final channelId =
            int.tryParse(widget.chat.id.replaceFirst('channel_', ''));
        if (channelId != null) {
          success = await groupChannelService
              .toggleChannelSubscription(channelId, subscribe: true);
        }
      }

      if (success) {
        if (widget.discussion != null) {
          if (mounted)
            setState(() {
              _isMember = true;
              _isJoining = false;
            });
          await _chatWebSocketService.connect(widget.chat.id);
          await _loadDiscussion();
          return;
        }
        await _ensureChatSavedLocally();
        if (mounted) {
          setState(() {
            _isMember = true;
            _isJoining = false;
          });
          _fetchChatDetails();
          // Загружаем сообщения, так как мы только что вступили
          _loadMoreMessages();
          if (_localChatId != null) {
            _sweepEncryptedMessages(_localChatId!);
          }
          CustomToast.show(
            context,
            widget.chat.isChannel
                ? (AppLocalizations.of(context)
                        ?.vyUspeshnoPodpisalisNaKanal_9c99 ??
                    'Fallback')
                : (AppLocalizations.of(context)
                        ?.vyUspeshnoVstupiliVGruppu_61a1 ??
                    'Fallback'),
            type: ToastType.success,
            duration: const Duration(seconds: 2),
          );
        }
      } else {
        if (mounted) {
          setState(() {
            _isJoining = false;
          });
          CustomToast.show(
            context,
            (AppLocalizations.of(context)
                    ?.neUdalosPrisoedinitsyaPoprobuyteEsche_bce5 ??
                'Fallback'),
            type: ToastType.error,
          );
        }
      }
    } catch (e) {
      debugPrint('Error joining chat: $e');
      if (mounted) {
        setState(() {
          _isJoining = false;
        });
      }
    }
  }

  Future<void> _handleUnsubscribeChannel() async {
    if (_isJoining) return;
    setState(() {
      _isJoining = true;
    });

    try {
      final apiClient = context.read<ApiClient>();
      final groupChannelService = GroupChannelService(apiClient: apiClient);
      final channelId =
          int.tryParse(widget.chat.id.replaceFirst('channel_', ''));
      bool success = false;

      if (channelId != null) {
        success = await groupChannelService.toggleChannelSubscription(channelId,
            subscribe: false);
      }

      if (success) {
        if (mounted) {
          setState(() {
            _isMember = false;
            _isJoining = false;
          });
          CustomToast.show(
            context,
            (AppLocalizations.of(context)?.vyOtpisalisOtKanala_7698 ??
                'Fallback'),
            type: ToastType.success,
            duration: Duration(seconds: 2),
          );
        }
      } else {
        if (mounted) {
          setState(() {
            _isJoining = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error unsubscribing channel: $e');
      if (mounted) {
        setState(() {
          _isJoining = false;
        });
      }
    }
  }

  int get _slowModeRemainingSeconds {
    final endsAt = _slowModeEndsAt;
    if (endsAt == null) return 0;
    final milliseconds = endsAt.difference(DateTime.now()).inMilliseconds;
    if (milliseconds <= 0) return 0;
    return (milliseconds / 1000).ceil();
  }

  bool get _isSlowModeActive => _slowModeRemainingSeconds > 0;

  String get _slowModeTimeLabel {
    return _formatSlowModeTime(_slowModeRemainingSeconds);
  }

  String _formatSlowModeTime(int remaining) {
    final minutes = remaining ~/ 60;
    final seconds = remaining % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _startSlowModeTimer(dynamic rawDurationSeconds) {
    final durationSeconds = rawDurationSeconds is num
        ? rawDurationSeconds.toInt()
        : int.tryParse(rawDurationSeconds?.toString() ?? '') ?? 0;

    _slowModeTimer?.cancel();
    if (durationSeconds <= 0) {
      if (mounted) setState(() => _slowModeEndsAt = null);
      return;
    }

    if (!mounted) return;
    _slowModeCountdown.value = durationSeconds;
    setState(() {
      _slowModeEndsAt = DateTime.now().add(Duration(seconds: durationSeconds));
    });

    _slowModeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = _slowModeRemainingSeconds;
      if (remaining == 0) {
        timer.cancel();
        setState(() => _slowModeEndsAt = null);
      } else {
        _slowModeCountdown.value = remaining;
      }
    });
  }

  void _showSlowModeBlockedMessage() {
    if (!mounted) return;
    CustomToast.show(
      context,
      CommunitySettingsLocalizations.of(context).text(
        'messenger.errors.slowModeWait',
        params: {'time': _slowModeTimeLabel},
      ),
      type: ToastType.warning,
      duration: const Duration(seconds: 2),
    );
  }

  Widget _buildSlowModeIndicator() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const FaIcon(
            FontAwesomeIcons.clock,
            size: 11,
            color: Colors.white,
          ),
          const SizedBox(width: 4),
          ValueListenableBuilder<int>(
            valueListenable: _slowModeCountdown,
            builder: (context, remaining, _) => Text(
              _formatSlowModeTime(remaining),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputArea(BuildContext context) {
    return DraftLinkPreviewComposer(
      preview: _draftLinkPreview, textController: _messageController, scope: _draftPreviewScope,
      foreground: context.xaneoTextPrimary, background: context.xaneoSurface,
      child: _buildInputAreaBody(context),
    );
  }

  Widget _buildInputAreaBody(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: _buildDraftField(context)),
        const SizedBox(width: 6),
        SizedBox.square(
          dimension: 48,
          child: Center(child: _buildSendOrRecordButton()),
        ),
      ],
    );
  }

  Widget _buildDraftField(BuildContext context) {
    return ChatGlassSurface(
      radius: 28,
      border: false,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerLeft,
        children: [
          TextField(
            controller: _messageController,
            focusNode: _messageFocusNode,
            onTap: _closeEmojiPicker,
            style: TextStyle(
              color: context.xaneoTextPrimary,
              fontSize: 15,
              height: 1.3,
            ),
            maxLines: 3,
            minLines: 1,
            textInputAction: TextInputAction.newline,
            contextMenuBuilder: (context, editableText) {
              final strings = AppLocalizations.of(context);
              final selection = editableText.textEditingValue.selection;
              return XaneoTextSelectionMenu(
                editableText: editableText,
                extraActions: !selection.isValid || selection.isCollapsed
                    ? const []
                    : [
                        (
                          icon: Icons.format_bold,
                          label: strings?.zhirnyy_7774 ?? 'Bold',
                          onPressed: () =>
                              _applyFormatting('**', '**', editableText),
                        ),
                        (
                          icon: Icons.format_italic,
                          label: strings?.kursiv_e0b1 ?? 'Italic',
                          onPressed: () =>
                              _applyFormatting('*', '*', editableText),
                        ),
                        (
                          icon: Icons.code,
                          label: strings?.kod_3f34 ?? 'Code',
                          onPressed: () =>
                              _applyFormatting('`', '`', editableText),
                        ),
                        (
                          icon: Icons.strikethrough_s,
                          label: strings?.zacherknut_02fc ?? 'Strikethrough',
                          onPressed: () =>
                              _applyFormatting('~~', '~~', editableText),
                        ),
                      ],
              );
            },
            decoration: InputDecoration(
              hintText:
                  _xbChatStyle?.text('input_placeholder') ??
                  (AppLocalizations.of(context)?.soobschenie_8b9b ??
                      'Fallback'),
              hintStyle: TextStyle(color: context.xaneoTextMuted, fontSize: 15),
              filled: true,
              fillColor: Colors.transparent,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 14,
                horizontal: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(color: context.xaneoDivider, width: 1),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(color: context.xaneoDivider, width: 1),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(
                  color: context.xaneoOverlay(0.23),
                  width: 1,
                ),
              ),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 8, right: 4, bottom: 2),
                child: Align(
                  alignment: Alignment.center,
                  widthFactor: 1.0,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: _toggleEmojiPicker,
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        child: FaIcon(
                          _isEmojiPickerVisible
                              ? FontAwesomeIcons.keyboard
                              : FontAwesomeIcons.faceSmile,
                          key: ValueKey(_isEmojiPickerVisible),
                          color: context.xaneoTextSecondary,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isSlowModeActive) ...[
                    _buildSlowModeIndicator(),
                    const SizedBox(width: 4),
                  ],
                  if (_botCommands.isNotEmpty) ...[
                    Tooltip(
                      message: 'Команды бота',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: _showBotCommandsMenu,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Transform.rotate(
                              angle: pi / 6,
                              child: FaIcon(
                                FontAwesomeIcons.slash,
                                color: context.xaneoTextSecondary,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                  ],
                  Tooltip(
                    message: AppLocalizations.of(context)?.addAttachment ??
                        'Add attachment',
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: _isSlowModeActive
                            ? _showSlowModeBlockedMessage
                            : _showAttachmentMenu,
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: FaIcon(
                            FontAwesomeIcons.plus,
                            color: _isSlowModeActive
                                ? context.xaneoTextMuted
                                : context.xaneoTextSecondary,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              suffixIconConstraints: BoxConstraints(
                minWidth: 42,
                minHeight: 44,
              ),
            ),
          ),
          if (_isRecording)
            Positioned(
              left: 4,
              top: 4,
              bottom: 4,
              right: 42,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  color: const Color(0xFF161618),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      const _BlinkingRedDot(),
                      const SizedBox(width: 10),
                      _buildRecordingTimer(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      _buildRecordingDragHint(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chevron_left,
                              color: Colors.white.withValues(alpha: 0.5),
                              size: 16,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              (AppLocalizations.of(
                                    context,
                                  )?.smahniteDlyaOtmeny_e976 ??
                                  'Fallback'),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.5),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_isRecordingVideo)
            Positioned(
              left: 4,
              top: 4,
              bottom: 4,
              right: 42,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  color: const Color(0xFF161618),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      const _BlinkingRedDot(),
                      const SizedBox(width: 10),
                      _buildRecordingTimer(
                        const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      _buildRecordingDragHint(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.chevron_left,
                              color: Colors.white.withValues(alpha: 0.5),
                              size: 16,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              (AppLocalizations.of(
                                    context,
                                  )?.smahniteDlyaOtmeny_e976 ??
                                  'Fallback'),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.5),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSendOrRecordButton() {
    return ValueListenableBuilder<bool>(
      valueListenable: _canSendDraft,
      builder: (context, value, child) {
        final hasText = value || _attachments.isNotEmpty;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (Widget child, Animation<double> animation) {
            return ScaleTransition(scale: animation, child: child);
          },
          child: hasText
              ? GestureDetector(
                  key: const ValueKey('send'),
                  onLongPress: _showScheduledMenu,
                  onSecondaryTap: _showScheduledMenu,
                  onTap: _isSlowModeActive
                      ? _showSlowModeBlockedMessage
                      : _sendMessage,
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _isSlowModeActive
                          ? context.xaneoOverlay(0.12)
                          : Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: FaIcon(
                        FontAwesomeIcons.arrowUp,
                        color: _isSlowModeActive
                            ? Colors.white.withValues(alpha: 0.3)
                            : Colors.black,
                        size: 19,
                      ),
                    ),
                  ),
                )
              : GestureDetector(
                  key: const ValueKey('mic_video_toggle'),
                  onSecondaryTap: _showScheduledMenu,
                  onLongPressStart: _isSlowModeActive
                      ? null
                      : (_) async {
                          _isHoldingButton = true;
                          if (_isVoiceMode) {
                            await _startRecording();
                          } else {
                            await _startVideoRecording();
                          }
                        },
                  onLongPressMoveUpdate: _isSlowModeActive
                      ? null
                      : (details) {
                          if (_isVoiceMode && _isRecording) {
                            _recordingDrag.value = details.offsetFromOrigin.dx
                                .clamp(-120.0, 0.0);
                            if (_recordingDrag.value < -100) {
                              _isHoldingButton = false;
                              _cancelRecording();
                            }
                          } else if (!_isVoiceMode && _isRecordingVideo) {
                            _recordingDrag.value = details.offsetFromOrigin.dx
                                .clamp(-120.0, 0.0);
                            if (_recordingDrag.value < -100) {
                              _isHoldingButton = false;
                              _cancelVideoRecording();
                            }
                          }
                        },
                  onLongPressEnd: _isSlowModeActive
                      ? null
                      : (_) async {
                          _isHoldingButton = false;
                          if (_isVoiceMode && _isRecording) {
                            await _stopAndSendRecording();
                          } else if (!_isVoiceMode && _isRecordingVideo) {
                            await _stopAndSendVideoRecording();
                          }
                        },
                  onLongPressCancel: _isSlowModeActive
                      ? null
                      : () async {
                          _isHoldingButton = false;
                          if (_isVoiceMode) {
                            await _cancelRecording();
                          } else {
                            await _cancelVideoRecording();
                          }
                        },
                  onTap: () {
                    if (_isSlowModeActive) {
                      _showSlowModeBlockedMessage();
                      return;
                    }
                    setState(() {
                      _isVoiceMode = !_isVoiceMode;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: (_isRecording || _isRecordingVideo) ? 48 : 44,
                    height: (_isRecording || _isRecordingVideo) ? 48 : 44,
                    decoration: BoxDecoration(
                      color: _isSlowModeActive
                          ? context.xaneoOverlay(0.06)
                          : (_isRecording || _isRecordingVideo)
                          ? Colors.red
                          : context.xaneoOverlay(0.10),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder:
                            (Widget child, Animation<double> animation) {
                              return RotationTransition(
                                turns: child.key == const ValueKey('mic')
                                    ? Tween<double>(
                                        begin: 0.15,
                                        end: 0.0,
                                      ).animate(animation)
                                    : Tween<double>(
                                        begin: -0.15,
                                        end: 0.0,
                                      ).animate(animation),
                                child: ScaleTransition(
                                  scale: animation,
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                ),
                              );
                            },
                        child: FaIcon(
                          _isVoiceMode
                              ? FontAwesomeIcons.microphone
                              : FontAwesomeIcons.video,
                          key: ValueKey(_isVoiceMode ? 'mic' : 'video'),
                          color: _isRecording || _isRecordingVideo
                              ? Colors.white
                              : (_isSlowModeActive
                                    ? context.xaneoTextMuted
                                    : context.xaneoTextPrimary),
                          size: (_isRecording || _isRecordingVideo) ? 18 : 16,
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Future<void> _fetchChatDetails() async {
    if (widget.chat.isFavorites || widget.chat.isPersonal) {
      return;
    }

    try {
      final apiClient = context.read<ApiClient>();
      final String endpoint;
      if (widget.chat.isGroup) {
        final groupId = widget.chat.id.replaceFirst('group_', '');
        endpoint = '/groups/$groupId/';
      } else if (widget.chat.isChannel) {
        final channelId = widget.chat.id.replaceFirst('channel_', '');
        endpoint = '/channels/$channelId/';
      } else {
        return;
      }

      final response = await apiClient.get(endpoint);
      if (response.statusCode == 200 && response.data != null) {
        final data = response.data;
        if (data is Map<String, dynamic>) {
          final fetchedGradient = data['avatar_gradient']?.toString() ??
              data['gradient']?.toString();
          final fetchedAvatar =
              data['avatar']?.toString() ?? data['avatar_url']?.toString();
          final fetchedName =
              data['name']?.toString() ?? data['title']?.toString();

          if (data['members'] is List) {
            for (final m in (data['members'] as List)) {
              if (m is Map) {
                final username = m['username']?.toString();
                final firstName = m['first_name']?.toString();
                final avatar =
                    m['avatar']?.toString() ?? m['avatar_url']?.toString();
                final gradient = m['avatar_gradient']?.toString();

                if (username != null && username.isNotEmpty) {
                  _userProfiles[username] = {
                    'first_name': (firstName != null && firstName.isNotEmpty)
                        ? firstName
                        : username,
                    'avatar': avatar,
                    'avatar_gradient': gradient,
                  };
                }
              }
            }
          }

          final isOwner =
              data['is_creator'] == true || data['is_owner'] == true;
          final isCommunityAdmin = data['is_admin'] == true;
          final isMember = data['is_member'] == true ||
              data['is_joined'] == true ||
              data['is_subscribed'] == true ||
              isOwner;

          final serverPermission = data['can_post'];
          final legacyPermissions = data['admin_permissions'];
          final bool canWrite = data['is_banned'] != true &&
              (serverPermission is bool
                  ? serverPermission
                  : isOwner || (isCommunityAdmin && legacyPermissions is Map &&
                      legacyPermissions['post-messages'] == true));

          final existingOtherUser =
              Map<String, dynamic>.from(widget.chat.otherUser ?? {})
                ..remove('can_write');
          existingOtherUser['user_profiles'] = _userProfiles;
          existingOtherUser['is_member'] = isMember;
          existingOtherUser['avatar_url'] = fetchedAvatar;
          existingOtherUser['avatar_gradient'] = fetchedGradient;
          if (data['group_calls_enabled'] != null) {
            existingOtherUser['group_calls_enabled'] =
                data['group_calls_enabled'];
          }
          if (data['description'] != null) {
            existingOtherUser['description'] = data['description'];
          }
          if (widget.chat.isChannel && mounted) {
            _applyDiscussionBinding(data);
            existingOtherUser.addAll(channelDiscussionMetadata(_otherUser ?? {}));
          }
          if (data['username'] != null) {
            existingOtherUser['username'] = data['username'];
          }
          if (data['members_count'] != null) {
            existingOtherUser['members_count'] = data['members_count'];
          }
          if (data['subscribers_count'] != null) {
            existingOtherUser['subscribers_count'] = data['subscribers_count'];
          } else if (data['subscribersCount'] != null) {
            existingOtherUser['subscribers_count'] = data['subscribersCount'];
          }

          final updatedChat = widget.chat.copyWith(
            name: (fetchedName != null && fetchedName.isNotEmpty)
                ? fetchedName
                : widget.chat.name,
            avatar: fetchedAvatar ?? widget.chat.avatar,
            avatarGradient: fetchedGradient ?? widget.chat.avatarGradient,
            otherUser: existingOtherUser,
          );

          if (!mounted) return;
          final channelAccess = ChannelSettingsAccess.fromApi(data);
          if (widget.chat.isChannel) {
            _localChatRepo.setChannelPostingPermission(widget.chat.id, canWrite);
            _localChatRepo.setChannelSettingsAccess(widget.chat.id, channelAccess);
          }
          setState(() {
            _otherUser = existingOtherUser;
            _channelAccess = channelAccess;
            _isOwner = isOwner;
            _isCommunityAdmin = isCommunityAdmin;
            _isMember = isMember;
            _canWrite = canWrite;
            _isEphemeralPreview = !isMember;
            if (fetchedName != null && fetchedName.isNotEmpty) {
              _chatName = fetchedName;
            }
          });
          await _localChatRepo.saveChat(updatedChat);
        }
      }
    } catch (e) {
      debugPrint('Error fetching chat details: $e');
      bool shouldDelete = false;
      if (e is DioException) {
        final statusCode = e.response?.statusCode;
        if (statusCode == 403 || statusCode == 404) {
          shouldDelete = true;
        }
      } else if (e.toString().contains('403') || e.toString().contains('404')) {
        shouldDelete = true;
      }

      if (shouldDelete) {
        if (!_isEphemeralPreview) {
          await _localChatRepo.deleteChatByServerId(widget.chat.id);
        }
        if (widget.chat.isChannel) {
          _localChatRepo.setChannelSettingsAccess(
            widget.chat.id, const ChannelSettingsAccess(),
          );
        }
        if (mounted) {
          setState(() {
            _channelAccess = const ChannelSettingsAccess();
            _isEphemeralPreview = true;
            _localChatId = null;
            _isMember = false;
          });
        }
      }
    }
  }

  Future<void> _showCurrentChatContextMenu() async {
    final action = await ChatContextMenu.show(
      context: context,
      isPinned: _isChatPinned,
      isArchived: widget.chat.isArchived,
      isMuted: _isChatMuted,
      canDelete: !widget.chat.isFavorites,
      canEditCommunity: _canOpenCommunitySettings,
      isGroup: widget.chat.isGroup,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case ChatContextAction.settings:
        await _openCommunitySettings();
      case ChatContextAction.pin:
        await _setCurrentChatPinned(!_isChatPinned);
      case ChatContextAction.archive:
        await _setCurrentChatArchived(!widget.chat.isArchived);
      case ChatContextAction.mute:
        await _setCurrentChatMuted(!_isChatMuted);
      case ChatContextAction.clearHistory:
        await _confirmClearHistory();
      case ChatContextAction.delete:
        await _confirmDeleteChat();
    }
  }

  Future<void> _setCurrentChatPinned(bool isPinned) async {
    final id = widget.chat.id;
    final success = await _localChatRepo.setChatSettings(
      id,
      isPinned: isPinned,
      sync: () => _chatService.pinChat(id, isPinned),
    );
    if (!mounted) return;
    if (success) {
      setState(() => _isChatPinned = isPinned);
    } else {
      _showCurrentChatActionError();
    }
  }

  Future<void> _setCurrentChatMuted(bool isMuted) async {
    final id = widget.chat.id;
    final success = await _localChatRepo.setChatSettings(
      id,
      isMuted: isMuted,
      sync: () => _chatService.muteChat(id, isMuted),
    );
    if (!mounted) return;
    if (success) {
      setState(() => _isChatMuted = isMuted);
    } else {
      _showCurrentChatActionError();
    }
  }

  Future<void> _setCurrentChatArchived(bool isArchived) async {
    final id = widget.chat.id;
    final success = await _localChatRepo.setChatArchived(
      id,
      isArchived,
      sync: (archived) => _chatService.archiveChat(id, archived),
      optimistic: false,
    );
    if (!mounted) return;
    if (success) {
      _closeChat();
    } else {
      _showCurrentChatActionError();
    }
  }

  void _closeChat() {
    final close = widget.onClose;
    if (close == null) {
      Navigator.of(context).pop();
    } else {
      close();
    }
  }

  void _showCurrentChatActionError() {
    CustomToast.show(
      context,
      AppLocalizations.of(context)?.serverError ?? 'Server error',
      type: ToastType.error,
    );
  }

  List<PopupMenuEntry<String>> _buildMenuItems() {
    final List<PopupMenuEntry<String>> items = [];

    PopupMenuItem<String> buildItem({
      required String value,
      required FaIconData icon,
      required String text,
      bool isDanger = false,
    }) {
      return PopupMenuItem<String>(
        value: value,
        height: 44,
        child: Row(
          children: [
            FaIcon(
              icon,
              size: 16,
              color: isDanger ? Colors.redAccent : Colors.white70,
            ),
            const SizedBox(width: 12),
            Text(
              text,
              style: TextStyle(
                fontSize: 14,
                color: isDanger ? Colors.redAccent : Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (widget.chat.isPersonal) {
      items.add(buildItem(
        value: 'search',
        icon: FontAwesomeIcons.magnifyingGlass,
        text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
      ));
      items.add(buildItem(
        value: 'clear',
        icon: FontAwesomeIcons.trash,
        text:
            (AppLocalizations.of(context)?.ochistitIstoriyu_837a ?? 'Fallback'),
      ));
      if (!_isBot() && !_isDeleted()) {
        items.add(buildItem(
          value: 'delete',
          icon: FontAwesomeIcons.trashCan,
          text: (AppLocalizations.of(context)?.udalitChat_4b2b ?? 'Fallback'),
          isDanger: true,
        ));
      }
    } else if (widget.chat.isFavorites) {
      items.add(buildItem(
        value: 'search',
        icon: FontAwesomeIcons.magnifyingGlass,
        text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
      ));
      items.add(buildItem(
        value: 'clear',
        icon: FontAwesomeIcons.trash,
        text:
            (AppLocalizations.of(context)?.ochistitIstoriyu_837a ?? 'Fallback'),
      ));
    } else if (widget.chat.isChannel) {
      if (_canOpenCommunitySettings) {
        items.add(buildItem(
          value: 'edit',
          icon: FontAwesomeIcons.pen,
          text: CommunitySettingsLocalizations.of(
            context,
          ).text('messenger.editChat.settingsChannel'),
        ));
      }
      if (_isOwner || _isCommunityAdmin) {
        items.add(buildItem(
          value: 'clear',
          icon: FontAwesomeIcons.trash,
          text: (AppLocalizations.of(context)?.ochistitIstoriyu_837a ??
              'Fallback'),
        ));
        items.add(buildItem(
          value: 'search',
          icon: FontAwesomeIcons.magnifyingGlass,
          text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
        ));
        items.add(buildItem(
          value: 'delete',
          icon: FontAwesomeIcons.trashCan,
          text: (AppLocalizations.of(context)?.udalitKanal_482f ?? 'Fallback'),
          isDanger: true,
        ));
      } else {
        items.add(buildItem(
          value: 'search',
          icon: FontAwesomeIcons.magnifyingGlass,
          text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
        ));
        items.add(buildItem(
          value: 'report',
          icon: FontAwesomeIcons.flag,
          text:
              (AppLocalizations.of(context)?.pozhalovatsya_a7d9 ?? 'Fallback'),
        ));
      }
    } else if (widget.chat.isGroup) {
      if (_isOwner || _isCommunityAdmin) {
        items.add(buildItem(
          value: 'edit',
          icon: FontAwesomeIcons.pen,
          text: (AppLocalizations.of(context)?.redaktirovatGruppu_e40a ??
              'Fallback'),
        ));
        items.add(buildItem(
          value: 'search',
          icon: FontAwesomeIcons.magnifyingGlass,
          text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
        ));
        items.add(buildItem(
          value: 'clear',
          icon: FontAwesomeIcons.trash,
          text: (AppLocalizations.of(context)?.ochistitIstoriyu_837a ??
              'Fallback'),
        ));
        items.add(buildItem(
          value: 'delete',
          icon: FontAwesomeIcons.trashCan,
          text: (AppLocalizations.of(context)?.udalitGruppu_dff8 ?? 'Fallback'),
          isDanger: true,
        ));
        items.add(buildItem(
          value: 'leave',
          icon: FontAwesomeIcons.rightFromBracket,
          text:
              (AppLocalizations.of(context)?.pokinutGruppu_e6ce ?? 'Fallback'),
          isDanger: true,
        ));
      } else {
        items.add(buildItem(
          value: 'search',
          icon: FontAwesomeIcons.magnifyingGlass,
          text: (AppLocalizations.of(context)?.poisk_bfc9 ?? 'Fallback'),
        ));
        items.add(buildItem(
          value: 'clear',
          icon: FontAwesomeIcons.trash,
          text: (AppLocalizations.of(context)?.ochistitIstoriyu_837a ??
              'Fallback'),
        ));
        items.add(buildItem(
          value: 'report',
          icon: FontAwesomeIcons.flag,
          text:
              (AppLocalizations.of(context)?.pozhalovatsya_a7d9 ?? 'Fallback'),
        ));
        items.add(buildItem(
          value: 'leave',
          icon: FontAwesomeIcons.rightFromBracket,
          text:
              (AppLocalizations.of(context)?.pokinutGruppu_e6ce ?? 'Fallback'),
          isDanger: true,
        ));
      }
    }

    return items;
  }

  Future<void> _toggleReaction(Message message, String emoji) async {
    if (!_messageAllowsUserActions(message)) return;
    final currentUser = context.read<AuthProvider>().user;
    final myId = currentUser?.id;
    if (currentUser == null || myId == null) return;

    final key = message.serverMessageId;
    final reactions = List<dynamic>.from(_messageReactions[key] ?? []);
    final existingIndex = reactions.indexWhere((r) {
      final rUserId = r['user_id'] is int
          ? r['user_id']
          : int.tryParse(r['user_id']?.toString() ?? '');
      return rUserId == myId && r['emoji'] == emoji;
    });

    final isRemove = existingIndex != -1;

    final parsedServerMsgId = int.tryParse(message.serverMessageId);
    final msgId = parsedServerMsgId ?? message.id;
    final chatIdParsed = int.tryParse(widget.chat.id);

    final sent = await _chatWebSocketService.send({
      'type': isRemove ? 'remove_reaction' : 'add_reaction',
      'action': isRemove ? 'remove' : 'add',
      'message_id': msgId,
      'chat_id': chatIdParsed ?? widget.chat.id,
      'emoji': emoji,
    });
    if (!sent && mounted) {
      CustomToast.show(
        context,
        'Не удалось отправить реакцию.',
        type: ToastType.error,
      );
    }
  }

  Set<String> _getMyReactionEmojis(Message message) {
    final currentUser = context.read<AuthProvider>().user;
    final myId = currentUser?.id;
    if (myId == null) return {};

    final key = message.serverMessageId;
    final reactions = List<dynamic>.from(_messageReactions[key] ?? []);
    final myReactionEmojis = <String>{};

    for (final r in reactions) {
      if (r is Map) {
        final uId = r['user_id'] is int
            ? r['user_id']
            : int.tryParse(r['user_id']?.toString() ?? '');
        if (uId == myId) {
          final emoji = r['emoji']?.toString();
          if (emoji != null) myReactionEmojis.add(emoji);
        }
      }
    }
    return myReactionEmojis;
  }

  void _showMessageContextMenu(Message message) {
    if (!_messageAllowsUserActions(message)) return;
    final myReactionEmojis = _getMyReactionEmojis(message);

    ChatMessageContextMenuModal.show(
      context: context,
      message: message,
      myReactionEmojis: myReactionEmojis,
      canReply: widget.discussion == null,
      onEdit: _canEditStructured(message) ? () => _editStructuredMessage(message) : null,
      onSelectEmoji: (emoji) => _toggleReaction(message, emoji),
      onReply: (msg) {
        setState(() {
          _replyingToMessage = msg;
        });
      },
      onForward: (msg) => Future<void>.delayed(
        Duration.zero,
        () => _showForwardMessageModal(msg),
      ),
      onShowFullEmojiPicker: (msg) => _showFullEmojiPicker(msg),
    );
  }

  bool _canEditStructured(Message message) {
    if (!isStructuredMessageType(message.messageType) ||
        !_isMember ||
        widget.discussion != null ||
        int.tryParse(message.serverMessageId) == null) return false;
    final user = context.read<AuthProvider>().user;
    return user != null &&
        (message.senderId == user.id.toString() || message.senderId == user.username);
  }

  Uri _structuredEndpoint(ApiClient api, int id) =>
      Uri.parse(api.dio.options.baseUrl).resolve('/api/v1/structured-messages/$id/');

  Future<Map<String, dynamic>> _getStructuredSnapshot(ApiClient api, int id) async {
    final response = await api.dio.getUri(_structuredEndpoint(api, id));
    return xbTodoMap(response.data);
  }

  Future<void> _applyStructuredSnapshot(
    Map<String, dynamic> snapshot, {
    String? plaintext,
  }) async {
    final source = xbTodoMap(snapshot['message']);
    final id = source['id']?.toString();
    final uuid = source['message_id']?.toString();
    final type = source['message_type'];
    final version = snapshot['version']?.toString();
    final incomingVersion = DateTime.tryParse(version ?? '');
    final chatId = widget.chat.id;
    final localId = _localChatId;
    if (!mounted || localId == null || id == null || !isStructuredMessageType(type) ||
        incomingVersion == null || !_areSameChat(source['chat_id']?.toString(), chatId)) return;

    final crypto = context.read<CryptoService>();
    final repo = _localChatRepo;
    Future<Message?> findCurrent() async {
      final messages = await repo.getMessagesByServerIds([id]);
      if (messages.isNotEmpty) return messages.first;
      return uuid == null ? null : repo.getMessageByMessageId(uuid);
    }

    bool canApply(Message? current) {
      if (!mounted || current?.chatId != localId || current?.messageType != type ||
          !_areSameChat(chatId, widget.chat.id)) return false;
      final cachedVersion = _storedStructuredVersion(current);
      return cachedVersion == null || incomingVersion.isAfter(cachedVersion);
    }

    if (!canApply(await findCurrent())) return;
    final encrypted = (source['encrypted_content'] ?? source['encrypted_text'])?.toString();
    if (plaintext == null && encrypted != null) {
      plaintext = await crypto.decryptChatMessage(encrypted, chatId, message: source);
    }
    if (xbTodoMap(plaintext)['type'] != type) return;

    // Recheck the cached version after decrypting and only update an existing row.
    final current = await findCurrent();
    if (!canApply(current)) return;
    final completion = source['completion_status'];
    final counts = _pollCounts(source);
    await repo.updateMessageCompanion(MessagesCompanion(
      id: Value(current!.id),
      textContent: Value(plaintext!),
      fileUrl: Value(current.fileUrl == null ? null : plaintext),
      messageData: Value(_formatMessageData({...source, 'updated_at': version})),
      completionStatus: completion is Map ? Value(jsonEncode(completion)) : const Value.absent(),
      votesByOption: counts == null ? const Value.absent() : Value(counts),
      userVotes: _pollSelection(source),
    ));
  }

  Future<void> _editStructuredMessage(Message message) async {
    if (!mounted || _editingStructuredMessage || !_canEditStructured(message)) return;
    _editingStructuredMessage = true;
    final api = context.read<ApiClient>();
    final crypto = context.read<CryptoService>();
    final chatId = widget.chat.id;
    final id = int.parse(message.serverMessageId);
    final genericError = structuredMessageText(context, 'structuredEdit.error');
    final conflict = structuredMessageText(context, 'structuredEdit.conflict');
    final voted = structuredMessageText(context, 'structuredEdit.voted');

    try {
      final snapshot = await _getStructuredSnapshot(api, id);
      final source = xbTodoMap(snapshot['message']);
      final version = snapshot['version']?.toString();
      final type = message.messageType;
      if (snapshot['can_edit'] != true || version == null ||
          source['id']?.toString() != '$id' || source['message_type'] != type ||
          !_areSameChat(source['chat_id']?.toString(), chatId)) {
        throw StateError('Cannot edit structured message');
      }
      final encrypted = (source['encrypted_content'] ?? source['encrypted_text'])?.toString();
      if (encrypted == null) throw StateError('Missing encrypted content');
      final plaintext = await crypto.decryptChatMessage(encrypted, chatId, message: source);
      final content = xbTodoMap(plaintext);
      if (content['type'] != type) throw StateError('Cannot decrypt structured message');
      if (!mounted || !_areSameChat(chatId, widget.chat.id) ||
          ModalRoute.of(context)?.isCurrent == false) return;

      Future<String?> save(String heading, Map<String, dynamic> content,
          String configKey, Map<String, dynamic> config) async {
        try {
          final plaintext = jsonEncode(content);
          final body = await crypto.encryptMessage(plaintext, chatId);
          final encryptedHeading = await crypto.encryptMessage(heading, chatId);
          if (body == null || encryptedHeading == null) return genericError;
          final response = await api.dio.postUri(_structuredEndpoint(api, id), data: {
            'version': version,
            'encrypted_content': body,
            'encrypted_heading': encryptedHeading,
            configKey: config,
          });
          final updated = xbTodoMap(response.data);
          if (updated['message'] is! Map || updated['version'] == null) return genericError;
          if (mounted) await _applyStructuredSnapshot(updated, plaintext: plaintext);
          return null;
        } on DioException catch (error) {
          final code = xbTodoMap(error.response?.data)['code'];
          if (code == 'structured_conflict') return conflict;
          if (code == 'structured_poll_voted') return voted;
          return genericError;
        } catch (_) {
          return genericError;
        }
      }

      if (type == 'poll') {
        final pollState = xbTodoMap(source['poll_state']);
        final draft = PollDraft.fromContent(content, state: pollState);
        final counts = xbTodoMap(pollState['votes_by_option'] ?? source['votes_by_option']);
        await CreatePollModal.show(
          context,
          initial: draft,
          hasVotes: counts.values.any((count) => count is num && count > 0),
          onSave: (draft) => save(draft.question, draft.toContent(), 'poll_config', draft.toConfig()),
        );
      } else {
        final draft = XbTodoDraft.fromContent(content, xbTodoMap(source['todo_assignees']));
        await showXbTodoComposer(
          context, api.dio, chatId,
          supportsAssignment: _supportsTodoAssignment,
          initial: draft,
          onSave: (draft) => save(draft.title, xbTodoPayload(draft), 'todo_config', draft.toConfig()),
        );
      }
    } catch (_) {
      if (mounted) CustomToast.show(context, genericError, type: ToastType.error);
    } finally {
      _editingStructuredMessage = false;
    }
  }

  Future<List<Map<String, dynamic>>> _loadForwardTargets() async {
    final response = await context.read<ApiClient>().get(
          '/chats/',
          queryParameters: const {'purpose': 'forward', 'limit': 100},
          options: Options(
              validateStatus: (status) => status != null && status < 500),
        );
    if (response.statusCode != 200 || response.data is! Map) {
      throw StateError('forward_targets_failed');
    }
    final rawTargets = (response.data as Map)['chats'];
    if (rawTargets is! List) return const [];
    return rawTargets
        .whereType<Map>()
        .map((target) => Map<String, dynamic>.from(target))
        .toList();
  }

  Future<void> _showForwardMessageModal(Message message) async {
    if (!_messageAllowsUserActions(message)) return;

    if (!mounted) return;
    await ForwardMessageModal.show(
      context: context,
      loadTargets: _loadForwardTargets,
      onForward: (target, showAttribution) =>
          _forwardMessage(message, target, showAttribution),
    );
  }

  Future<void> _forwardMessage(
    Message message,
    Map<String, dynamic> target,
    bool showAttribution,
  ) async {
    final messageId = message.serverMessageId;
    final targetChatId = target['chat_id']?.toString() ?? '';
    if (messageId.isEmpty || targetChatId.isEmpty) {
      throw StateError('invalid_forward_target');
    }

    final api = context.read<ApiClient>();
    final crypto = context.read<CryptoService>();
    final sourceResponse = await api.get(
      '/messages/forward/',
      queryParameters: {'message_id': messageId},
      options:
          Options(validateStatus: (status) => status != null && status < 500),
    );
    if (sourceResponse.statusCode != 200 || sourceResponse.data is! Map) {
      throw StateError('forward_source_failed');
    }
    final source = Map<String, dynamic>.from(sourceResponse.data as Map);
    var plaintext = source['bot_plaintext']?.toString() ?? message.textContent;
    if (plaintext.isEmpty &&
        source['attached_file'] is Map &&
        (source['images'] is! List || (source['images'] as List).isEmpty)) {
      final file = Map<String, dynamic>.from(source['attached_file'] as Map);
      plaintext = jsonEncode({
        'type': 'file',
        'file_id': file['file_id'],
        'file_type': file['file_type'],
        'file_name': file['file_name'],
        'file_size': file['file_size'],
        'duration': file['duration'],
        'mime_type': file['mime_type'],
        'uploaded_at': file['uploaded_at'],
      });
    }

    Future<({String encryptedText, int? epochId})> encryptTarget() async {
      int? epochId;
      if (targetChatId.startsWith('group_') ||
          targetChatId.startsWith('channel_')) {
        crypto.invalidateChatKey(targetChatId);
        final epochResponse = await api.get(
          '/xsec2/group/$targetChatId/epoch/current/',
          options: Options(
              validateStatus: (status) => status != null && status < 500),
        );
        if (epochResponse.statusCode != 200 || epochResponse.data is! Map) {
          throw StateError('missing_target_epoch');
        }
        final epoch = Map<String, dynamic>.from(epochResponse.data as Map);
        final rawId = epoch['epoch_id'] ?? epoch['id'] ?? epoch['epoch_number'];
        epochId = int.tryParse(rawId?.toString() ?? '');
      }
      final encryptedText =
          await crypto.encryptMessage(plaintext, targetChatId);
      if (encryptedText == null) throw StateError('missing_target_key');
      return (encryptedText: encryptedText, epochId: epochId);
    }

    var encrypted = await encryptTarget();
    var signature = await crypto.signMessage(encrypted.encryptedText);
    Future<Response<dynamic>> send() => api.post(
          '/messages/forward/',
          data: {
            'message_id': messageId,
            'target_chat_id': targetChatId,
            'show_attribution': showAttribution,
            'encrypted_text': encrypted.encryptedText,
            'signature': signature,
            'target_epoch_id': encrypted.epochId,
          },
          options: Options(
              validateStatus: (status) => status != null && status < 500),
        );

    var response = await send();
    if (response.statusCode == 409) {
      encrypted = await encryptTarget();
      signature = await crypto.signMessage(encrypted.encryptedText);
      response = await send();
    }
    if (response.statusCode == null ||
        response.statusCode! < 200 ||
        response.statusCode! >= 300) {
      throw StateError('forward_failed');
    }
  }

  void _showFullEmojiPicker(Message message) {
    if (!_messageAllowsUserActions(message)) return;
    final myReactionEmojis = _getMyReactionEmojis(message);

    FullEmojiPickerModal.show(
      context: context,
      dio: context.read<ApiClient>().dio,
      myReactionEmojis: myReactionEmojis,
      onSelectEmoji: (emoji) => _toggleReaction(message, emoji),
    );
  }

  void _handleMenuAction(String value) {
    switch (value) {
      case 'search':
        CustomToast.show(
          context,
          (AppLocalizations.of(context)
                  ?.poiskSoobscheniyVremennoNedostupenV_4443 ??
              'Fallback'),
          type: ToastType.warning,
        );
        break;
      case 'clear':
        _confirmClearHistory();
        break;
      case 'delete':
        _confirmDeleteChat();
        break;
      case 'report':
        CustomToast.show(
          context,
          (AppLocalizations.of(context)?.zhalobaOtpravlenaModeratoram_4547 ??
              'Fallback'),
          type: ToastType.success,
        );
        break;
      case 'edit':
        _openCommunitySettings();
        break;
      case 'leave':
        _confirmLeaveGroup();
        break;
    }
  }

  Future<void> _openCommunitySettings() async {
    final service = GroupChannelService(apiClient: context.read<ApiClient>());
    final result = widget.chat.isGroup
        ? await EditGroupModal.show(
            context: context,
            groupChannelService: service,
            localChatRepo: _localChatRepo,
            chat: widget.chat,
          )
        : await EditChannelModal.show(
            context: context,
            groupChannelService: service,
            localChatRepo: _localChatRepo,
            chat: widget.chat,
          );
    if (!mounted || result == null) return;
    _applyDiscussionBinding(result);
    setState(() {
      _chatName = result['name']?.toString() ?? _chatName;
      _otherUser = {
        ...?_otherUser,
        'description': result['description'],
        'username': result['username'],
        'group_calls_enabled': result['group_calls_enabled'],
        'discussion_group_name': result['discussion_group_name'],
        'avatar_url': result['avatar_url'] ?? result['avatar'],
        'avatar_gradient': result['avatar_gradient'],
      };
    });
    await _fetchChatDetails();
  }

  Future<void> _confirmClearHistory() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await ChatActionConfirmationModal.confirm(
      context: context,
      title: l10n.clearHistory,
      message: l10n.vyUverenyChtoHotiteOchistit_7c3a,
      confirmLabel: l10n.ochistit_7074,
    );

    if (confirmed) {
      await _clearHistory();
    }
  }

  Future<void> _clearHistory() async {
    try {
      final String chatType;
      if (widget.chat.isFavorites) {
        chatType = 'favorites';
      } else if (widget.chat.isChannel) {
        chatType = 'channel';
      } else if (widget.chat.isGroup) {
        chatType = 'group';
      } else {
        chatType = 'personal';
      }

      var chatId = widget.chat.id;
      if (chatId == 'favorites') {
        final userId = context.read<AuthProvider>().user?.id;
        if (userId != null) chatId = 'favorites_user_$userId';
      }
      final success = await _chatService.clearChatHistory(
        chatId,
        chatType,
      );

      if (!success) {
        if (mounted) _showCurrentChatActionError();
        return;
      }

      final localId = _localChatId;
      if (localId != null) {
        await _localChatRepo.deleteMessagesForChat(localId);
      }

      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.clearHistory ?? 'Clear history'}: "${localizedChatName(context, widget.chat)}"',
          type: ToastType.success,
        );
      }
    } catch (e) {
      debugPrint('Error clearing chat history: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.clearHistory ?? 'Clear history'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _confirmDeleteChat() async {
    final String titleText;
    final String contentText;
    if (widget.chat.isChannel) {
      titleText =
          (AppLocalizations.of(context)?.udalitKanal_482f ?? 'Fallback');
      contentText =
          '$titleText "${localizedChatName(context, widget.chat)}". ${AppLocalizations.of(context)?.irreversibleAction ?? 'Irreversible action'}.';
    } else if (widget.chat.isGroup) {
      titleText =
          (AppLocalizations.of(context)?.udalitGruppu_dff8 ?? 'Fallback');
      contentText =
          '$titleText "${localizedChatName(context, widget.chat)}". ${AppLocalizations.of(context)?.irreversibleAction ?? 'Irreversible action'}.';
    } else {
      titleText = (AppLocalizations.of(context)?.udalitChat_4b2b ?? 'Fallback');
      contentText =
          '$titleText "${localizedChatName(context, widget.chat)}". ${AppLocalizations.of(context)?.irreversibleAction ?? 'Irreversible action'}.';
    }

    final confirmed = await ChatActionConfirmationModal.confirm(
      context: context,
      title: titleText,
      message: contentText,
      confirmLabel: (AppLocalizations.of(context)?.udalit_ed2b ?? 'Delete'),
    );

    if (confirmed) {
      await _deleteChatAction();
    }
  }

  Future<void> _deleteChatAction() async {
    try {
      final success = await _chatService.deleteChat(widget.chat.id);
      if (!success) {
        if (mounted) _showCurrentChatActionError();
        return;
      }
      await _localChatRepo.deleteChatByServerId(widget.chat.id);

      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.deleteChat ?? 'Delete chat'}: "${localizedChatName(context, widget.chat)}"',
          type: ToastType.success,
        );
        _closeChat();
      }
    } catch (e) {
      debugPrint('Error deleting chat: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.deleteChat ?? 'Delete chat'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _confirmLeaveGroup() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await ChatActionConfirmationModal.confirm(
      context: context,
      title: l10n?.pokinutGruppu_e6ce ?? 'Leave group',
      message:
          '${l10n?.leaveGroup ?? 'Leave group'}: "${localizedChatName(context, widget.chat)}"?',
      confirmLabel: l10n?.vyyti_0f05 ?? 'Leave',
    );

    if (confirmed == true) {
      await _leaveGroupAction();
    }
  }

  Future<void> _leaveGroupAction() async {
    try {
      final apiClient = context.read<ApiClient>();
      final groupId = widget.chat.id.replaceFirst('group_', '');

      final response = await apiClient.post('/groups/$groupId/leave/');

      if (response.statusCode == 200) {
        await _localChatRepo.deleteChatByServerId(widget.chat.id);

        if (mounted) {
          CustomToast.show(
            context,
            '${AppLocalizations.of(context)?.leaveGroup ?? 'Leave group'}: "${localizedChatName(context, widget.chat)}"',
            type: ToastType.success,
          );
          _closeChat();
        }
      }
    } catch (e) {
      debugPrint('Error leaving group: $e');
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.leaveGroup ?? 'Leave group'}: $e',
          type: ToastType.error,
        );
      }
    }
  }
}

class FormattedTextEditingController extends TextEditingController {
  FormattedTextEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final List<TextSpan> children = [];
    final RegExp regExp = RegExp(
      r'(\*\*(.*?)\*\*)|(\*(.*?)\*)|(__(.*?)__)|(_(.*?)_)|(`(.*?)`)|(~~(.*?)~~)|([^\*_`~]+|[\*_`~])',
    );

    final Iterable<Match> matches = regExp.allMatches(text);

    final invisibleStyle = (style ?? const TextStyle()).copyWith(
      color: Colors.transparent,
      fontSize: 0.1,
    );

    for (final Match match in matches) {
      final String fullMatch = match.group(0) ?? '';

      // Match bold: **text**
      if (match.group(2) != null) {
        final content = match.group(2)!;
        children.add(TextSpan(text: '**', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(fontWeight: FontWeight.bold) ??
              const TextStyle(fontWeight: FontWeight.bold),
        ));
        children.add(TextSpan(text: '**', style: invisibleStyle));
      }
      // Match italic: *text*
      else if (match.group(4) != null) {
        final content = match.group(4)!;
        children.add(TextSpan(text: '*', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(fontStyle: FontStyle.italic) ??
              const TextStyle(fontStyle: FontStyle.italic),
        ));
        children.add(TextSpan(text: '*', style: invisibleStyle));
      }
      // Match underline: __text__
      else if (match.group(6) != null) {
        final content = match.group(6)!;
        children.add(TextSpan(text: '__', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(decoration: TextDecoration.underline) ??
              const TextStyle(decoration: TextDecoration.underline),
        ));
        children.add(TextSpan(text: '__', style: invisibleStyle));
      }
      // Match italic: _text_
      else if (match.group(8) != null) {
        final content = match.group(8)!;
        children.add(TextSpan(text: '_', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(fontStyle: FontStyle.italic) ??
              const TextStyle(fontStyle: FontStyle.italic),
        ));
        children.add(TextSpan(text: '_', style: invisibleStyle));
      }
      // Match code: `text`
      else if (match.group(10) != null) {
        final content = match.group(10)!;
        children.add(TextSpan(text: '`', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(
                fontFamily: 'monospace',
                backgroundColor: Colors.white.withOpacity(0.1),
              ) ??
              TextStyle(
                fontFamily: 'monospace',
                backgroundColor: Colors.white.withOpacity(0.1),
              ),
        ));
        children.add(TextSpan(text: '`', style: invisibleStyle));
      }
      // Match strikethrough: ~~text~~
      else if (match.group(12) != null) {
        final content = match.group(12)!;
        children.add(TextSpan(text: '~~', style: invisibleStyle));
        children.add(TextSpan(
          text: content,
          style: style?.copyWith(decoration: TextDecoration.lineThrough) ??
              const TextStyle(decoration: TextDecoration.lineThrough),
        ));
        children.add(TextSpan(text: '~~', style: invisibleStyle));
      }
      // Plain text
      else {
        children.add(TextSpan(text: fullMatch, style: style));
      }
    }

    return TextSpan(style: style, children: children);
  }
}

class FormattedText extends StatelessWidget {
  final String content;
  final TextStyle baseStyle;
  final Map<String, dynamic>? linkPreview;
  final bool markdown;
  final String? messageId;

  const FormattedText({
    super.key,
    required this.content,
    required this.baseStyle,
    this.linkPreview,
    this.markdown = false,
    this.messageId,
  });

  static final RegExp _regExp = RegExp(
    r'(\*\*(.*?)\*\*)|(\*(.*?)\*)|(__(.*?)__)|(_(.*?)_)|(`(.*?)`)|(~~(.*?)~~)|([^\*_`~]+|[\*_`~])',
  );

  // Simple check: if the text has no formatting markers at all, skip regex
  static final RegExp _hasMarkers = RegExp(r'[*_`~]');

  // Cached code-highlight background color
  static const _codeBg = Color(0x1FFFFFFF); // ~0.12 white
  static const _codeColor = Color(0xFF4ADE80);

  // ── Static memoization cache ────────────────────────────────────
  // Key includes the style: the same message can be rebuilt with a different
  // XNX font, size or color without reusing spans from the previous theme.
  // Avoids re-running regex on every build frame during scroll.
  // Bounded to last 200 messages to prevent unbounded memory growth.
  static final Map<(String, TextStyle), TextSpan> _cache = {};
  static const _maxCacheSize = 200;

  TextSpan _buildSpans() {
    final key = (content, baseStyle);
    // Check cache first
    final cached = _cache[key];
    if (cached != null) return cached;

    final rootStyle = baseStyle;

    // Fast path: plain text (most messages)
    if (!_hasMarkers.hasMatch(content)) {
      final span = TextSpan(text: content, style: rootStyle);
      _addToCache(key, span);
      return span;
    }

    // Pre-compute style variants once (not per-match)
    final boldStyle = rootStyle.copyWith(fontWeight: FontWeight.bold);
    final italicStyle = rootStyle.copyWith(fontStyle: FontStyle.italic);
    final underlineStyle =
        rootStyle.copyWith(decoration: TextDecoration.underline);
    final codeStyle = rootStyle.copyWith(
      fontFamily: 'monospace',
      backgroundColor: _codeBg,
      color: _codeColor,
    );
    final strikeStyle =
        rootStyle.copyWith(decoration: TextDecoration.lineThrough);

    final List<TextSpan> spans = [];
    final matches = _regExp.allMatches(content);

    for (final Match match in matches) {
      final String fullMatch = match.group(0) ?? '';

      if (match.group(2) != null) {
        spans.add(TextSpan(text: match.group(2), style: boldStyle));
      } else if (match.group(4) != null) {
        spans.add(TextSpan(text: match.group(4), style: italicStyle));
      } else if (match.group(6) != null) {
        spans.add(TextSpan(text: match.group(6), style: underlineStyle));
      } else if (match.group(8) != null) {
        spans.add(TextSpan(text: match.group(8), style: italicStyle));
      } else if (match.group(10) != null) {
        spans.add(TextSpan(text: match.group(10), style: codeStyle));
      } else if (match.group(12) != null) {
        spans.add(TextSpan(text: match.group(12), style: strikeStyle));
      } else {
        spans.add(TextSpan(text: fullMatch, style: rootStyle));
      }
    }

    final result = TextSpan(style: rootStyle, children: spans);
    _addToCache(key, result);
    return result;
  }

  static void _addToCache((String, TextStyle) key, TextSpan value) {
    if (_cache.length >= _maxCacheSize) {
      // Evict oldest entries (first 50)
      final keysToRemove = _cache.keys.take(50).toList();
      for (final k in keysToRemove) {
        _cache.remove(k);
      }
    }
    _cache[key] = value;
  }

  @override
  Widget build(BuildContext context) {
    final dio = messageId == null ? null : context.read<ApiClient?>()?.dio;
    List<InlineSpan> format(String value, TextStyle style) {
      final span = FormattedText(content: value, baseStyle: style)._buildSpans();
      return span.children ?? [span];
    }
    final text = markdown
        ? XbMarkdownText(text: content, style: baseStyle, dio: dio, messageId: messageId)
        : LinkedMessageText(content: content, baseStyle: baseStyle,
            format: (value, style) => dio == null
                ? format(value, style)
                : xbMessageSpans(value, style, dio, messageId, format));
    if (linkPreview == null) {
      return text;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
      children: [text, MessageLinkPreview(data: linkPreview, foreground: baseStyle.color ?? Colors.black)]);
  }
}

class NewMessageAnimator extends StatefulWidget {
  final Widget child;
  final bool animate;
  final bool animateSize;
  final VoidCallback? onStartAnimating;

  const NewMessageAnimator({
    super.key,
    required this.child,
    required this.animate,
    this.animateSize = true,
    this.onStartAnimating,
  });

  @override
  State<NewMessageAnimator> createState() => _NewMessageAnimatorState();
}

class _NewMessageAnimatorState extends State<NewMessageAnimator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _sizeAnimation;
  late final Animation<Offset> _slideAnimation;
  bool _motionInitialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.8, curve: Curves.easeOut),
    );

    _sizeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0.0, 0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
    ));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || !widget.animate) {
      _controller.value = 1;
    } else if (!_motionInitialized) {
      _controller.forward();
      if (widget.onStartAnimating != null) {
        // Run after current frame layout pass is finished to avoid triggering setState warnings
        WidgetsBinding.instance.addPostFrameCallback((_) {
          widget.onStartAnimating!();
        });
      }
    }
    _motionInitialized = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animatedChild = FadeTransition(
      opacity: _fadeAnimation,
      child: SlideTransition(
        position: _slideAnimation,
        child: widget.child,
      ),
    );

    if (!widget.animateSize) return animatedChild;

    return SizeTransition(
      sizeFactor: _sizeAnimation,
      alignment: Alignment.bottomCenter,
      child: animatedChild,
    );
  }
}

class MessageBubble extends StatelessWidget {
  static const int _decodedJsonCacheLimit = 256;
  static final Map<String, Map<String, dynamic>?> _decodedJsonCache = {};
  static const double _collageWidth = 250;
  static const double _photoWidth = 260;
  static const double _fileWidth = 280;

  final Message message;
  final List<AttachmentComposition>? outgoingAttachments;
  final bool isMe;
  final XbChatStyle? xbChatStyle;
  final bool isGroup;
  final bool isChannel;
  final bool isChannelMirror;
  final String? channelName;
  final UserModel? currentUser;
  final String? jwtToken;
  final String senderRealName;
  final Map<String, dynamic>? senderPerson;
  final String? senderAvatar;
  final String? senderGradient;
  final void Function(Message)? onReply;
  final void Function(String replyToId)? onTapReplyQuote;
  final List<dynamic> reactions;
  final String? myId;
  final void Function(String emoji)? onToggleReaction;
  final void Function(Message message)? onLongPress;
  final Future<void> Function(String selectedUrl)? onPlayMusicRequested;
  final Future<String?> Function(String buttonId, Message message)?
      onInlineButtonTap;
  final Widget? commentFooter;
  final bool suppressReplyQuote;

  const MessageBubble({
    super.key,
    required this.message,
    this.outgoingAttachments,
    required this.isMe,
    this.xbChatStyle,
    this.isGroup = false,
    this.isChannel = false,
    this.isChannelMirror = false,
    this.channelName,
    required this.currentUser,
    required this.jwtToken,
    required this.senderRealName,
    this.senderPerson,
    this.senderAvatar,
    this.senderGradient,
    this.onReply,
    this.onTapReplyQuote,
    this.reactions = const [],
    this.myId,
    this.onToggleReaction,
    this.onLongPress,
    this.onPlayMusicRequested,
    this.onInlineButtonTap,
    this.commentFooter,
    this.suppressReplyQuote = false,
  });

  static Map<String, dynamic>? _decodeJsonMap(String raw) {
    if (_decodedJsonCache.containsKey(raw)) {
      return _decodedJsonCache[raw];
    }

    Map<String, dynamic>? parsedMap;
    try {
      final parsed = jsonDecode(raw);
      if (parsed is Map) {
        parsedMap = Map<String, dynamic>.from(parsed);
      }
    } catch (_) {}

    if (_decodedJsonCache.length >= _decodedJsonCacheLimit) {
      _decodedJsonCache.remove(_decodedJsonCache.keys.first);
    }
    _decodedJsonCache[raw] = parsedMap;
    return parsedMap;
  }

  Map<String, dynamic>? _forwardedFrom() {
    final raw = message.messageData;
    if (raw == null || raw.trim().isEmpty) return null;
    final messageData = _decodeJsonMap(raw);
    final forwarded = messageData?['forwarded_from'];
    if (forwarded is! Map) return null;
    return Map<String, dynamic>.from(forwarded);
  }

  Map<String, dynamic>? _messageLinkPreviewData() {
    final raw = message.messageData;
    if (raw == null || raw.isEmpty) return null;
    final metadata = _decodeJsonMap(raw);
    return matchingMessageLinkPreview(
      metadata?['link_preview'],
      message.textContent,
    );
  }

  Widget _buildForwardedHeader(
    BuildContext context,
    String authorName,
    Map<String, dynamic>? person,
    Color foreground,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            ForwardModalStrings.of(context).forwardedFrom,
            style: TextStyle(
              color: foreground.withValues(alpha: 0.78),
              fontSize: 11,
              fontWeight: FontWeight.w500,
              height: 1.1,
              fontFamily: null,
            ),
          ),
          const SizedBox(height: 2),
          XbDisplayName(
            authorName,
            dio: context.read<ApiClient?>()?.dio,
            person: person,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: foreground,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              height: 1.15,
              fontFamily: null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePlaceholder(
    BuildContext context, {
    String? blurHash,
    double? width,
    double? height,
  }) {
    return SizedBox(
      width: width,
      height: height,
      child: BlurHashPlaceholder(
        hash: blurHash,
        fallbackColor: context.isDarkTheme
            ? const Color(0xFF242428)
            : const Color(0xFFE8E8EC),
        iconColor: context.isDarkTheme ? Colors.white30 : Colors.black26,
      ),
    );
  }

  Widget _buildReplyQuote(BuildContext context) {
    final replyAuthor = message.replyAuthorName ??
        (AppLocalizations.of(context)?.soobschenie_3715 ?? 'Fallback');
    String replyText = message.replyText ?? '';

    if (replyText.trim().startsWith('{')) {
      final parsed = _decodeJsonMap(replyText);
      if (parsed?['type'] == 'voice')
        replyText = (AppLocalizations.of(context)?.golosovoeSoobschenie_4a85 ??
            'Fallback');
      else if (parsed?['type'] == 'video_message')
        replyText =
            (AppLocalizations.of(context)?.videosoobschenie_57f1 ?? 'Fallback');
      else if (parsed?['type'] == 'file')
        replyText =
            '📁 ${AppLocalizations.of(context)?.file ?? 'File'}: ${parsed?['file_name'] ?? ''}';
      else if (parsed?['type'] == 'todo_list')
        replyText =
            (AppLocalizations.of(context)?.spisokZadach_cfa4 ?? 'Fallback');
      else if (parsed?['type'] == 'poll')
        replyText = (AppLocalizations.of(context)?.opros_5902 ?? 'Fallback');
    }
    if (replyText.isEmpty)
      replyText = (AppLocalizations.of(context)?.vlozhenie_ef44 ?? 'Fallback');

    return GestureDetector(
      onTap: () {
        if (message.replyToId != null && message.replyToId!.isNotEmpty) {
          onTapReplyQuote?.call(message.replyToId!);
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.15)
              : Colors.black.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border(
            left: BorderSide(
              color: isMe ? Colors.white70 : const Color(0xFF60A5FA),
              width: 3,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            XbDisplayName(
              replyAuthor,
              dio: context.read<ApiClient?>()?.dio,
              person: _storedNamePerson(message.messageData, '_server_reply_author'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: isMe ? Colors.white : const Color(0xFF60A5FA),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              replyText,
              style: TextStyle(
                fontSize: 11.5,
                color: isMe ? Colors.white70 : Colors.white60,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _fitReplyBubbleToContent({
    required bool enabled,
    required Widget child,
  }) {
    return enabled ? IntrinsicWidth(child: child) : child;
  }

  Widget _buildCollageWidget(BuildContext context, List<dynamic> filesList,
      String hostUrl, String? tokenToUse) {
    final List<Map<String, dynamic>> files = [];
    for (final item in filesList) {
      if (item is Map) {
        files.add(Map<String, dynamic>.from(item));
      }
    }

    if (files.isEmpty) return const SizedBox.shrink();

    // 1. Separate media and documents
    bool isMediaFile(Map<String, dynamic> fileData) {
      final fileName = (fileData['file_name'] ?? fileData['name'] ?? '')
          .toString()
          .toLowerCase();
      final mime = (fileData['mime_type'] ?? fileData['type'] ?? '')
          .toString()
          .toLowerCase();

      final isImage = mime.startsWith('image/') ||
          fileName.endsWith('.jpg') ||
          fileName.endsWith('.jpeg') ||
          fileName.endsWith('.png') ||
          fileName.endsWith('.gif') ||
          fileName.endsWith('.webp') ||
          fileName.endsWith('.bmp') ||
          fileName.endsWith('.svg');

      final isVideo = mime.startsWith('video/') ||
          fileName.endsWith('.mp4') ||
          fileName.endsWith('.avi') ||
          fileName.endsWith('.mov') ||
          fileName.endsWith('.wmv') ||
          fileName.endsWith('.flv') ||
          fileName.endsWith('.webm') ||
          fileName.endsWith('.mkv') ||
          fileName.endsWith('.loc_3gp') ||
          fileName.endsWith('.ogv') ||
          fileName.endsWith('.m4v');

      return isImage || isVideo;
    }

    final List<Map<String, dynamic>> mediaFiles = [];
    final List<Map<String, dynamic>> documentFiles = [];
    for (final item in files) {
      if (isMediaFile(item)) {
        mediaFiles.add(item);
      } else {
        documentFiles.add(item);
      }
    }

    // Helper to build document download card
    Widget buildDocumentCard(Map<String, dynamic> fileData) {
      final fileId = fileData['file_id']?.toString() ?? '';
      final fileName = fileData['file_name'] ?? fileData['name'] ?? 'file';
      final fileSize =
          fileData['file_size'] as int? ?? fileData['size'] as int? ?? 0;
      String fileUrlSuffix = fileData['file_url']?.toString() ?? '';
      if (fileUrlSuffix.isEmpty) {
        fileUrlSuffix = '/api/files/download/$fileId/';
      }

      String absoluteUrl = '';
      if (fileUrlSuffix.startsWith('http')) {
        absoluteUrl =
            '$fileUrlSuffix${tokenToUse != null ? (fileUrlSuffix.contains('?') ? "&token=$tokenToUse" : "?token=$tokenToUse") : ""}';
      } else {
        final prefix = fileUrlSuffix.startsWith('/') ? '' : '/';
        absoluteUrl =
            '$hostUrl$prefix$fileUrlSuffix${tokenToUse != null ? "?token=$tokenToUse" : ""}';
      }

      return GestureDetector(
        onTap: () => _downloadFileSilent(context, absoluteUrl, fileName),
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white10),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const FaIcon(FontAwesomeIcons.fileLines,
                    color: Colors.white70, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileName,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatFileSize(fileSize, fileName),
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 10),
                    ),
                  ],
                ),
              ),
              const FaIcon(FontAwesomeIcons.download,
                  color: Colors.white54, size: 14),
            ],
          ),
        ),
      );
    }

    Widget? collageWidget;
    if (mediaFiles.isNotEmpty) {
      final displayedFiles = mediaFiles.take(4).toList();
      final remainingCount = mediaFiles.length - displayedFiles.length;

      Widget buildMediaItem(Map<String, dynamic> fileData,
          {bool isLastWithOverlay = false}) {
        final fileId = fileData['file_id']?.toString() ?? '';
        final fileName = fileData['file_name'] ?? fileData['name'] ?? '';
        final mime = (fileData['mime_type'] ?? fileData['type'] ?? '')
            .toString()
            .toLowerCase();
        String fileUrlSuffix = fileData['file_url']?.toString() ?? '';
        if (fileUrlSuffix.isEmpty) {
          fileUrlSuffix = '/api/files/download/$fileId/';
        }

        String absoluteUrl = '';
        if (fileUrlSuffix.startsWith('http')) {
          absoluteUrl =
              '$fileUrlSuffix${tokenToUse != null ? (fileUrlSuffix.contains('?') ? "&token=$tokenToUse" : "?token=$tokenToUse") : ""}';
        } else {
          final prefix = fileUrlSuffix.startsWith('/') ? '' : '/';
          absoluteUrl =
              '$hostUrl$prefix$fileUrlSuffix${tokenToUse != null ? "?token=$tokenToUse" : ""}';
        }
        final localPath = fileData['local_path']?.toString();
        final localFile =
            localPath == null || localPath.isEmpty ? null : File(localPath);
        final hasLocalFile = localFile?.existsSync() == true;
        final mediaSource = hasLocalFile ? localPath! : absoluteUrl;

        final isVideo = mime.startsWith('video/') ||
            fileName.toLowerCase().endsWith('.mp4') ||
            fileName.toLowerCase().endsWith('.mov') ||
            fileName.toLowerCase().endsWith('.avi');

        Widget mediaWidget;
        if (isVideo) {
          mediaWidget = Stack(
            alignment: Alignment.center,
            children: [
              VideoThumbnailWidget(
                videoUrl: mediaSource,
                jwtToken: tokenToUse,
                width: 300,
                height: 300,
                borderRadius: BorderRadius.circular(8),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: Colors.black26,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(8),
                child: const FaIcon(FontAwesomeIcons.play,
                    color: Colors.white, size: 16),
              ),
            ],
          );
        } else {
          mediaWidget = hasLocalFile
              ? Image.file(
                  localFile!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stackTrace) =>
                      _buildImagePlaceholder(
                    context,
                    blurHash: fileData['blur_hash']?.toString(),
                  ),
                )
              : Image.network(
                  absoluteUrl,
                  key: ValueKey('${absoluteUrl}_${tokenToUse ?? ""}'),
                  headers: tokenToUse != null
                      ? {'Authorization': 'Bearer $tokenToUse'}
                      : null,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stackTrace) => Container(
                    color: Colors.black12,
                    child: const Center(
                      child: Icon(Icons.broken_image,
                          color: Colors.white54, size: 24),
                    ),
                  ),
                  frameBuilder:
                      (context, child, frame, wasSynchronouslyLoaded) {
                    if (wasSynchronouslyLoaded || frame != null) return child;
                    return _buildImagePlaceholder(
                      context,
                      blurHash: fileData['blur_hash']?.toString(),
                    );
                  },
                );
        }

        return GestureDetector(
          onTap: () {
            if (isVideo) {
              _showFullScreenVideo(
                context,
                mediaSource,
                senderRealName,
                message.timestamp,
                fileName: fileName,
                downloadUrl: absoluteUrl,
              );
            } else {
              _showFullScreenImage(
                context,
                mediaSource,
                senderRealName,
                message.timestamp,
                fileName: fileName,
                downloadUrl: absoluteUrl,
              );
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              mediaWidget,
              if (isLastWithOverlay && remainingCount > 0)
                Container(
                  color: Colors.black54,
                  child: Center(
                    child: Text(
                      '+$remainingCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      }

      final count = displayedFiles.length;
      double collageHeight = 200;
      if (count == 1) {
        collageHeight = 180;
      } else if (count == 2) {
        collageHeight = 120;
      } else {
        collageHeight = 220;
      }

      Widget grid;
      if (count == 1) {
        grid = ClipRRect(
          borderRadius: isMe ? _myCorners : _otherCorners,
          child: buildMediaItem(displayedFiles[0]),
        );
      } else if (count == 2) {
        grid = ClipRRect(
          borderRadius: isMe ? _myCorners : _otherCorners,
          child: Row(
            children: [
              Expanded(child: buildMediaItem(displayedFiles[0])),
              const SizedBox(width: 4),
              Expanded(child: buildMediaItem(displayedFiles[1])),
            ],
          ),
        );
      } else if (count == 3) {
        grid = ClipRRect(
          borderRadius: isMe ? _myCorners : _otherCorners,
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: buildMediaItem(displayedFiles[0]),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    Expanded(child: buildMediaItem(displayedFiles[1])),
                    const SizedBox(height: 4),
                    Expanded(child: buildMediaItem(displayedFiles[2])),
                  ],
                ),
              ),
            ],
          ),
        );
      } else {
        grid = ClipRRect(
          borderRadius: isMe ? _myCorners : _otherCorners,
          child: GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
            physics: const NeverScrollableScrollPhysics(),
            shrinkWrap: true,
            children: [
              buildMediaItem(displayedFiles[0]),
              buildMediaItem(displayedFiles[1]),
              buildMediaItem(displayedFiles[2]),
              buildMediaItem(displayedFiles[3], isLastWithOverlay: true),
            ],
          ),
        );
      }

      collageWidget = Container(
        width: _collageWidth,
        height: collageHeight,
        margin: const EdgeInsets.only(bottom: 6),
        child: grid,
      );
    }

    if (collageWidget != null && documentFiles.isEmpty) {
      return collageWidget;
    } else if (collageWidget == null && documentFiles.isNotEmpty) {
      return Container(
        width: _collageWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: documentFiles.map((doc) => buildDocumentCard(doc)).toList(),
        ),
      );
    } else if (collageWidget != null && documentFiles.isNotEmpty) {
      return Container(
        width: _collageWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            collageWidget,
            const SizedBox(height: 4),
            ...documentFiles.map((doc) => buildDocumentCard(doc)),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  // ── Pre-cached constants ─────────────────────────────────────────
  static const _systemIconColor = Color(0xB34ADE80); // ~0.7 green
  static const _checkColor = Color(0x4DFFFFFF); // ~0.3 white
  static const _checkReadColor = Color(0xFF4ADE80);

  static const _myCorners = BorderRadius.only(
    topLeft: Radius.circular(16),
    topRight: Radius.circular(16),
    bottomLeft: Radius.circular(16),
    bottomRight: Radius.circular(5),
  );

  static const _otherCorners = BorderRadius.only(
    topLeft: Radius.circular(16),
    topRight: Radius.circular(16),
    bottomLeft: Radius.circular(5),
    bottomRight: Radius.circular(16),
  );

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _buildMessageStatusIcon(Message message,
      {Color? color, Color? readColor}) {
    final isPending = message.serverMessageId.startsWith('temp_');
    if (isPending) {
      final confirmationExpired = isPendingStructuredMessage(message.serverMessageId) &&
          DateTime.now().difference(message.timestamp) >= structuredConfirmationTimeout;
      return FaIcon(
        confirmationExpired ? FontAwesomeIcons.circleExclamation : FontAwesomeIcons.clock,
        size: 10,
        color: color ?? _checkColor,
      );
    }
    return FaIcon(
      message.isRead ? FontAwesomeIcons.checkDouble : FontAwesomeIcons.check,
      size: 10,
      color: message.isRead
          ? (readColor ?? _checkReadColor)
          : (color ?? _checkColor),
    );
  }

  Widget _buildOutgoingTransferStatus(BuildContext context,
      List<AttachmentComposition> attachments, Color foreground) {
    final preparing = attachments.any((item) => item.status == 'preparing');
    final progress =
        attachments.fold<int>(0, (sum, item) => sum + item.progress) /
            attachments.length /
            100;
    final label = preparing
        ? (AppLocalizations.of(context)?.podgotovkaKZagruzke_a5c7 ??
            'Preparing upload')
        : (AppLocalizations.of(context)?.otpravkaFaylov_aaca ??
            'Sending files');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label • ${(progress * 100).round()}%',
              style: TextStyle(color: foreground, fontSize: 11)),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: preparing ? null : progress,
            minHeight: 3,
            color: foreground,
            backgroundColor: foreground.withValues(alpha: 0.2),
          ),
        ],
      ),
    );
  }

  String _formatFileSize(int bytes, [String? fileName]) {
    String extensionPrefix = '';
    if (fileName != null &&
        fileName.contains('.') &&
        !fileName.startsWith('.')) {
      final ext = fileName.split('.').last.trim().toUpperCase();
      if (ext.isNotEmpty && ext.length <= 12) {
        extensionPrefix = '$ext • ';
      }
    }
    if (bytes <= 0) return '${extensionPrefix}0 B';
    var suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    double size = bytes.toDouble();
    while (size >= 1024 && i < suffixes.length - 1) {
      size /= 1024;
      i++;
    }
    return '$extensionPrefix${size.toStringAsFixed(1)} ${suffixes[i]}';
  }

  Widget _buildDroplet({
    required Widget child,
    VoidCallback? onTap,
    bool isCircle = true,
  }) {
    final borderRadius = isCircle ? null : BorderRadius.circular(20);
    return Container(
      width: isCircle ? 40 : null,
      height: isCircle ? 40 : null,
      decoration: BoxDecoration(
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: borderRadius,
        color: Colors.white.withOpacity(0.08),
        border: Border.all(
          color: Colors.white.withOpacity(0.12),
          width: 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: isCircle ? const CircleBorder() : null,
          borderRadius: borderRadius,
          onTap: onTap,
          child: Padding(
            padding: isCircle
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: isCircle ? Center(child: child) : child,
          ),
        ),
      ),
    );
  }

  Future<void> _showMediaActions(
    BuildContext context, {
    required String downloadUrl,
    required String fileName,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    await ChatActionSheet.show(context, actions: [
      ChatSheetAction(
        icon: Icons.download_rounded,
        title: l10n.downloadVersion,
        onSelected: () => _downloadFileSilent(context, downloadUrl, fileName),
      ),
      ChatSheetAction(
        icon: Icons.link_rounded,
        title: l10n.copy,
        onSelected: () => Clipboard.setData(ClipboardData(text: downloadUrl)),
      ),
    ]);
  }

  void _showFullScreenImage(
    BuildContext context,
    String imageUrl,
    String senderName,
    DateTime timestamp, {
    required String fileName,
    required String downloadUrl,
  }) {
    final localImage = File(imageUrl);
    final hasLocalImage = localImage.existsSync();
    final timeStr = _formatTime(timestamp);
    final months = [
      (AppLocalizations.of(context)?.yanvarya_d861 ?? 'Fallback'),
      (AppLocalizations.of(context)?.fevralya_fcf9 ?? 'Fallback'),
      (AppLocalizations.of(context)?.marta_bb77 ?? 'Fallback'),
      (AppLocalizations.of(context)?.aprelya_2b5a ?? 'Fallback'),
      (AppLocalizations.of(context)?.maya_4dbb ?? 'Fallback'),
      (AppLocalizations.of(context)?.iyunya_adcb ?? 'Fallback'),
      (AppLocalizations.of(context)?.iyulya_3236 ?? 'Fallback'),
      (AppLocalizations.of(context)?.avgusta_e3aa ?? 'Fallback'),
      (AppLocalizations.of(context)?.sentyabrya_a146 ?? 'Fallback'),
      (AppLocalizations.of(context)?.oktyabrya_7abd ?? 'Fallback'),
      (AppLocalizations.of(context)?.noyabrya_6e78 ?? 'Fallback'),
      (AppLocalizations.of(context)?.dekabrya_29cc ?? 'Fallback')
    ];
    final dateStr =
        '${timestamp.day} ${months[timestamp.month - 1]} • $timeStr';

    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (viewerContext, animation, secondaryAnimation) =>
            _FullScreenImageViewer(
          imageUrl: imageUrl,
          localImage: hasLocalImage ? localImage : null,
          jwtToken: jwtToken,
          senderName: senderName,
          dateText: dateStr,
          routeAnimation: animation,
          onShowMenu: (context) => _showMediaActions(
            context,
            downloadUrl: downloadUrl,
            fileName: fileName,
          ),
        ),
      ),
    );
  }

  Future<void> _downloadFileSilent(
    BuildContext context,
    String url,
    String fileName, {
    ValueChanged<double>? onProgress,
  }) async {
    final progress = ValueNotifier<double?>(null);
    final downloadLabel =
        AppLocalizations.of(context)?.zagruzkaFayla_f817 ?? 'Downloading file';
    final toast = CustomToast.showContent(
      context,
      ValueListenableBuilder<double?>(
        valueListenable: progress,
        builder: (context, value, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '$downloadLabel $fileName${value == null ? '' : ' • ${(value * 100).round()}%'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: value),
          ],
        ),
      ),
    );
    var downloadFinished = false;
    var toastClosed = false;
    void disposeWhenFinished() {
      if (downloadFinished && toastClosed) progress.dispose();
    }

    toast.closed.then((_) {
      toastClosed = true;
      disposeWhenFinished();
    });
    try {
      Directory? dir;
      try {
        if (Platform.isAndroid) {
          try {
            dir = Directory('/storage/emulated/0/Download/Xaneo');
            if (!await dir.exists()) {
              await dir.create(recursive: true);
            }
          } catch (_) {
            final extDir = await getExternalStorageDirectory();
            if (extDir != null) {
              dir = Directory('${extDir.path}/Xaneo');
              if (!await dir.exists()) {
                await dir.create(recursive: true);
              }
            }
          }
        } else {
          final downloadsDir = await getDownloadsDirectory();
          if (downloadsDir != null) {
            dir = Directory('${downloadsDir.path}/Xaneo');
            if (!await dir.exists()) {
              await dir.create(recursive: true);
            }
          }
        }
      } catch (_) {}

      dir ??= await getApplicationDocumentsDirectory();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final savePath = '${dir.path}/$fileName';
      final dio = Dio();
      if (jwtToken != null && jwtToken!.isNotEmpty) {
        dio.options.headers['Authorization'] = 'Bearer $jwtToken';
      }
      await dio.download(
        url,
        savePath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            final value = (received / total).clamp(0.0, 1.0).toDouble();
            progress.value = value;
            onProgress?.call(value);
          }
        },
      );
      onProgress?.call(1.0);
      toast.close();

      if (context.mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.faylZagruzhenIPrikreplen_dc24 ?? 'File saved'}: $savePath',
          type: ToastType.success,
        );
      }
    } catch (e) {
      toast.close();
      if (context.mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.oshibkaSkachivaniyaFayla_34ac ?? 'Download error'}: $e',
          type: ToastType.error,
        );
      }
    } finally {
      downloadFinished = true;
      disposeWhenFinished();
    }
  }

  void _showFullScreenVideo(
    BuildContext context,
    String videoUrl,
    String senderName,
    DateTime timestamp, {
    required String fileName,
    required String downloadUrl,
  }) {
    final timeStr = _formatTime(timestamp);
    final months = [
      (AppLocalizations.of(context)?.yanvarya_d861 ?? 'Fallback'),
      (AppLocalizations.of(context)?.fevralya_fcf9 ?? 'Fallback'),
      (AppLocalizations.of(context)?.marta_bb77 ?? 'Fallback'),
      (AppLocalizations.of(context)?.aprelya_2b5a ?? 'Fallback'),
      (AppLocalizations.of(context)?.maya_4dbb ?? 'Fallback'),
      (AppLocalizations.of(context)?.iyunya_adcb ?? 'Fallback'),
      (AppLocalizations.of(context)?.iyulya_3236 ?? 'Fallback'),
      (AppLocalizations.of(context)?.avgusta_e3aa ?? 'Fallback'),
      (AppLocalizations.of(context)?.sentyabrya_a146 ?? 'Fallback'),
      (AppLocalizations.of(context)?.oktyabrya_7abd ?? 'Fallback'),
      (AppLocalizations.of(context)?.noyabrya_6e78 ?? 'Fallback'),
      (AppLocalizations.of(context)?.dekabrya_29cc ?? 'Fallback')
    ];
    final dateStr =
        '${timestamp.day} ${months[timestamp.month - 1]} • $timeStr';

    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (context, animation, secondaryAnimation) => Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              // Video Player Viewer
              Center(
                child: FullScreenVideoPlayer(
                    videoUrl: videoUrl, jwtToken: jwtToken),
              ),

              // Animated UI elements
              FadeTransition(
                opacity: animation,
                child: Stack(
                  children: [
                    // Top Left: Back Button Droplet
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 16,
                      left: 16,
                      child: _buildDroplet(
                        isCircle: true,
                        onTap: () => Navigator.pop(context),
                        child: const Icon(Icons.arrow_back,
                            color: Colors.white, size: 22),
                      ),
                    ),

                    // Top Right: Context Menu Droplet
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 16,
                      right: 16,
                      child: _buildDroplet(
                        isCircle: true,
                        onTap: () => _showMediaActions(
                          context,
                          downloadUrl: downloadUrl,
                          fileName: fileName,
                        ),
                        child: const Icon(Icons.more_vert,
                            color: Colors.white, size: 22),
                      ),
                    ),

                    // Bottom Center: Sender & Date Droplet
                    Positioned(
                      bottom: MediaQuery.paddingOf(context).bottom + 24,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: _buildDroplet(
                          isCircle: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                senderName,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                dateStr,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openUrl(BuildContext context, String url, String fileId) async {
    try {
      String finalUrl = url;
      // Если токен отсутствует в URL, попробуем получить новый токен доступа через API
      if (!url.contains('token=')) {
        try {
          final apiClient = context.read<ApiClient>();
          final response = await apiClient
              .post('/files/share/$fileId/', data: {'expires_in_days': 0});
          if (response.statusCode == 200 || response.statusCode == 201) {
            final token = response.data['token']?.toString();
            if (token != null) {
              final uri = Uri.parse(url);
              finalUrl = uri.replace(queryParameters: {
                ...uri.queryParameters,
                'token': token,
              }).toString();
            }
          }
        } catch (e) {
          // Игнорируем ошибку и пробуем открыть оригинальный URL
          debugPrint('Ошибка при получении токена доступа к файлу: $e');
        }
      }

      final uri = Uri.parse(finalUrl);
      final launched =
          await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        throw '${AppLocalizations.of(context)?.oshibkaSkachivaniyaFayla_34ac ?? 'Unable to open file'}: $finalUrl';
      }
    } catch (e) {
      if (context.mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.oshibkaSkachivaniyaFayla_34ac ?? 'Unable to open file'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final usesMyStyle = isMe;
    final appearance = context.select(
      (AppearanceProvider provider) => (
        color: usesMyStyle
            ? provider.myMessageColor
            : provider.otherMessageColor,
        xnxTheme: provider.interfaceXnxTheme,
        isDarkMode: provider.isDarkMode,
        chatFontSize: provider.chatFontSize,
        fontFamily: provider.fontFamily,
        accent: provider.xnxColor('accent'),
      ),
    );
    final bubbleResolution = appearance.color.resolve(
      solidPresets: usesMyStyle
          ? kMyMessageSolidPresets
          : kOtherMessageSolidPresets,
      gradientPresets: usesMyStyle
          ? kMyMessageGradientPresets
          : kOtherMessageGradientPresets,
      defaultCustomSolid: usesMyStyle
          ? kMyMessageDefaultCustomSolid
          : kOtherMessageDefaultCustomSolid,
    );
    final defaultBubble = bubbleResolution.isDefault;
    final xbDirection = usesMyStyle ? 'outgoing' : 'incoming';
    final xnxBubble = xbChatStyle?.color('${xbDirection}_bg') ?? appearance.xnxTheme?.messageColor(
      outgoing: usesMyStyle,
      text: false,
      dark: appearance.isDarkMode,
    );
    final xnxText = xbChatStyle?.color('${xbDirection}_text') ?? appearance.xnxTheme?.messageColor(
      outgoing: usesMyStyle,
      text: true,
      dark: appearance.isDarkMode,
    );
    final bubbleForeground = xnxText ??
        (xnxBubble != null
            ? (ThemeData.estimateBrightnessForColor(xnxBubble) ==
                    Brightness.dark
                ? Colors.white
                : Colors.black)
            : (defaultBubble && !context.isDarkTheme
                ? context.xaneoTextPrimary
                : Colors.white));
    final forwardedFrom = _forwardedFrom();
    final forwardedAuthorName =
        forwardedFrom?['original_author_name']?.toString().trim() ?? '';
    final showsForwardedFrom = forwardedFrom?['show_attribution'] == true &&
        forwardedAuthorName.isNotEmpty;
    final bodyStyle = TextStyle(
      color: bubbleForeground,
      fontSize: appearance.chatFontSize,
      height: 1.35,
      fontFamily: appearance.fontFamily,
    );
    final timeStyle = TextStyle(
      fontSize: 9.5,
      color: xnxBubble != null
          ? bubbleForeground.withValues(alpha: 0.62)
          : (defaultBubble
                ? context.xaneoTextSecondary.withValues(alpha: 0.8)
                : Colors.white60),
      fontFamily: null,
    );
    final readStatusColor = appearance.accent ?? _checkReadColor;
    const systemTypes = {
      'system',
      'user_joined',
      'user_left',
      'user_joined_group',
      'user_left_group',
      'user_invited_group',
      'user_invited_channel',
      'user_subscribed_channel',
      'user_unsubscribed_channel'
    };
    if (message.senderId == 'system' ||
        systemTypes.contains(message.messageType)) {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: context.xaneoOverlay(0.03),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.xaneoDivider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FaIcon(FontAwesomeIcons.shield,
                  color: _systemIconColor, size: 11),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message.textContent,
                  style: TextStyle(
                    fontSize: 11,
                    color: context.xaneoTextMuted,
                    height: 1.3,
                    fontFamily: null,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      );
    }

    Map<String, dynamic>? fileData;
    final markdown = _decodeJsonMap(message.messageData ?? '')?['_server_content_format'] == 'markdown';
    String displayContent = message.textContent;

    final isPoll = message.messageType == 'poll';
    final isTodo = message.messageType == 'todo_list';
    final isCall = message.messageType == 'call';
    final hasFile = message.fileUrl != null && message.fileUrl!.isNotEmpty;

    if (isPoll || isTodo || isCall || hasFile) {
      if (hasFile) {
        fileData = _decodeJsonMap(message.fileUrl!);
        if (fileData != null) {
          if (isCall) {
            displayContent = '';
          } else if (message.textContent.trim().startsWith('{')) {
            final textParsed = _decodeJsonMap(message.textContent);
            if (textParsed != null &&
                (textParsed['type'] == 'file' ||
                    textParsed['type'] == 'voice' ||
                    textParsed['type'] == 'video_message' ||
                    textParsed['type'] == 'collage' ||
                    isStructuredMessageType(textParsed['type']))) {
              displayContent = '';
            }
          }
        }
      } else {
        // 1. Попытка распарсить JSON из textContent (для todo/poll)
        if (message.textContent.trim().startsWith('{')) {
          final parsed = _decodeJsonMap(message.textContent);
          if (parsed != null) {
            final type = parsed['type']?.toString();
            if (type == 'todo_list' || type == 'poll') {
              fileData = parsed;
              displayContent = '';
            }
          }
        }
      }
    }

    Widget? attachmentWidget;
    double? attachmentWidth;
    bool isOnlyFile = false;
    bool isOnlyMedia = false;
    if (fileData != null) {
      if (fileData['type'] == 'collage') {
        final uri = Uri.parse(AppConfig.apiBaseUrl);
        final hostUrl =
            '${uri.scheme}://${uri.host}${uri.hasPort ? ":${uri.port}" : ""}';
        final tokenToUse = fileData['access_token']?.toString() ?? jwtToken;
        final filesList = fileData['files'] as List<dynamic>? ?? [];

        isOnlyFile = displayContent.isEmpty;
        isOnlyMedia =
            false; // Коллаж всегда рендерится внутри bubble-контейнера с общим временем
        attachmentWidth = _collageWidth;
        attachmentWidget =
            _buildCollageWidget(context, filesList, hostUrl, tokenToUse);
      } else if (message.messageType == 'call') {
        attachmentWidget = _buildCallWidget(context, fileData, isMe);
      } else {
        final fileId = fileData['file_id']?.toString() ?? '';
        final fileName = fileData['file_name']?.toString() ?? 'file';
        final fileSize = fileData['file_size'] as int? ?? 0;
        String mime = (fileData['mime_type'] ?? '').toString().toLowerCase();
        final accessToken = fileData['access_token']?.toString();

        final lowerName = fileName.toLowerCase();
        if (mime.isEmpty) {
          if (lowerName.endsWith('.wav'))
            mime = 'audio/wav';
          else if (lowerName.endsWith('.mp3'))
            mime = 'audio/mp3';
          else if (lowerName.endsWith('.ogg'))
            mime = 'audio/ogg';
          else if (lowerName.endsWith('.webm'))
            mime = 'audio/webm';
          else if (lowerName.endsWith('.m4a')) mime = 'audio/m4a';
        }

        final isImage = mime.startsWith('image/') ||
            lowerName.endsWith('.jpg') ||
            lowerName.endsWith('.jpeg') ||
            lowerName.endsWith('.png') ||
            lowerName.endsWith('.gif') ||
            lowerName.endsWith('.webp') ||
            lowerName.endsWith('.bmp') ||
            lowerName.endsWith('.svg');

        final isVideo = mime.startsWith('video/') ||
            lowerName.endsWith('.mp4') ||
            lowerName.endsWith('.avi') ||
            lowerName.endsWith('.mov') ||
            lowerName.endsWith('.wmv') ||
            lowerName.endsWith('.flv') ||
            lowerName.endsWith('.webm') ||
            lowerName.endsWith('.mkv') ||
            lowerName.endsWith('.loc_3gp') ||
            lowerName.endsWith('.ogv') ||
            lowerName.endsWith('.m4v');

        // Формируем абсолютную ссылку для скачивания с JWT или access токеном
        final uri = Uri.parse(AppConfig.apiBaseUrl);
        final hostUrl =
            '${uri.scheme}://${uri.host}${uri.hasPort ? ":${uri.port}" : ""}';
        String fileUrlSuffix = fileData['file_url']?.toString() ?? '';
        if (fileUrlSuffix.isEmpty) {
          fileUrlSuffix = '/api/files/download/$fileId/';
        }
        String absoluteUrl = '';
        final tokenToUse = accessToken ?? jwtToken;
        if (fileUrlSuffix.startsWith('http')) {
          absoluteUrl =
              '$fileUrlSuffix${tokenToUse != null ? (fileUrlSuffix.contains('?') ? "&token=$tokenToUse" : "?token=$tokenToUse") : ""}';
        } else {
          final prefix = fileUrlSuffix.startsWith('/') ? '' : '/';
          absoluteUrl =
              '$hostUrl$prefix$fileUrlSuffix${tokenToUse != null ? "?token=$tokenToUse" : ""}';
        }
        final localPath = fileData['local_path']?.toString();
        final localFile =
            localPath == null || localPath.isEmpty ? null : File(localPath);
        final hasLocalFile = localFile?.existsSync() == true;
        final mediaSource = hasLocalFile ? localPath! : absoluteUrl;

        final isVoice = fileData['type'] == 'voice' ||
            message.messageType == 'voice' ||
            (mime.startsWith('audio/') &&
                (fileData['type'] == 'voice' ||
                    lowerName.contains('voice') ||
                    lowerName.startsWith('voice_')));

        final isAudioMusic = !isVoice &&
            (fileData['type'] == 'audio' ||
                fileData['type'] == 'music' ||
                message.messageType == 'audio' ||
                message.messageType == 'music' ||
                mime.startsWith('audio/') ||
                lowerName.endsWith('.mp3') ||
                lowerName.endsWith('.wav') ||
                lowerName.endsWith('.m4a') ||
                lowerName.endsWith('.flac') ||
                lowerName.endsWith('.aac') ||
                lowerName.endsWith('.wma') ||
                lowerName.endsWith('.ogg') ||
                lowerName.endsWith('.opus') ||
                lowerName.endsWith('.aiff') ||
                lowerName.endsWith('.alac'));

        final isVideoMessage = fileData['type'] == 'video_message';

        isOnlyFile = displayContent.isEmpty;
        final hasReply = _parseReplyField(message.replyToId) != null ||
            _parseReplyField(message.replyText) != null ||
            _parseReplyField(message.replyAuthorName) != null;
        isOnlyMedia = isOnlyFile &&
            !hasReply &&
            !showsForwardedFrom &&
            (isImage || isVideo || isVideoMessage);

        if (fileData['type'] == 'todo_list') {
          attachmentWidth = TodoListWidget.preferredWidth;
          attachmentWidget = TodoListWidget(
            message: message,
            dio: context.read<ApiClient>().dio,
            selfId: myId,
            localChatRepo: context.watch<LocalChatRepository>(),
            onStateChanged: () {},
            foregroundColor: bubbleForeground,
          );
        } else if (fileData['type'] == 'poll') {
          attachmentWidth = PollWidget.preferredWidth;
          attachmentWidget = PollWidget(
            message: message,
            dio: context.read<ApiClient>().dio,
            localChatRepo: context.watch<LocalChatRepository>(),
            foregroundColor: bubbleForeground,
          );
        } else if (isVideoMessage) {
          attachmentWidth = VideoMessagePlayer.previewDiameter;
          final duration = fileData['duration'] is num
              ? (fileData['duration'] as num).toDouble()
              : double.tryParse(fileData['duration']?.toString() ?? '') ?? 0.0;
          final localPath = fileData['local_path']?.toString();

          final videoWidget = VideoMessagePlayer(
            videoUrl: absoluteUrl,
            jwtToken: jwtToken,
            duration: duration,
            localPath: localPath,
            senderName: isChannel
                ? ((channelName != null && channelName!.isNotEmpty)
                    ? channelName!
                    : senderRealName)
                : (isMe
                    ? (AppLocalizations.of(context)?.vy_0101 ?? 'Fallback')
                    : senderRealName),
            messageId: message.serverMessageId,
          );

          attachmentWidget = Stack(
            alignment: Alignment.center,
            children: [
              videoWidget,
              if (isOnlyMedia)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTime(message.timestamp),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w500),
                        ),
                        if (isMe) ...[
                          const SizedBox(width: 4),
                          _buildMessageStatusIcon(message,
                              color: Colors.white, readColor: readStatusColor),
                        ]
                      ],
                    ),
                  ),
                ),
            ],
          );
        } else if (isVoice) {
          attachmentWidth = VoiceMessagePlayer._previewWidth;
          final duration = fileData['duration'] is num
              ? (fileData['duration'] as num).toInt()
              : int.tryParse(fileData['duration']?.toString() ?? '') ?? 0;
          // Если есть локальный путь (только что записанное наше ГС) — играем из него,
          // не дожидаясь скачивания. Иначе — обычная ссылка на скачивание.
          final localPath = fileData['local_path']?.toString();
          final voiceSource = (localPath != null && localPath.isNotEmpty)
              ? localPath
              : absoluteUrl;
          attachmentWidget = VoiceMessagePlayer(
            audioUrl: voiceSource,
            duration: duration,
            jwtToken: jwtToken,
            isMe: isMe,
            foregroundColor:
                appearance.xnxTheme == null ? null : bubbleForeground,
            mimeType: fileData['mime_type']?.toString() ?? mime,
            senderName: senderRealName,
          );
        } else if (isAudioMusic) {
          attachmentWidth = MusicMessagePlayer._previewWidth;
          final duration = audioTrackDuration(fileData);
          final localPath = fileData['local_path']?.toString();
          final audioSource = (localPath != null && localPath.isNotEmpty)
              ? localPath
              : absoluteUrl;
          final coverUriStr = audioTrackCoverUri(fileData);
          final artUri = coverUriStr != null && coverUriStr.isNotEmpty
              ? Uri.tryParse(coverUriStr.startsWith('http')
                  ? coverUriStr
                  : '$hostUrl${coverUriStr.startsWith('/') ? '' : '/'}$coverUriStr')
              : null;
          final fileMap = fileData;
          final titleStr =
              fileMap != null ? audioTrackTitle(fileMap, fileName) : fileName;
          final artistStr =
              fileMap != null ? audioTrackArtist(fileMap, fileName) : '';
          final mimeStr =
              (fileMap != null ? fileMap['mime_type']?.toString() : null) ??
                  mime;
          attachmentWidget = MusicMessagePlayer(
            audioUrl: audioSource,
            title: titleStr,
            artist: artistStr,
            duration: duration,
            mimeType: mimeStr,
            artUri: artUri,
            onPlayRequested: onPlayMusicRequested == null
                ? null
                : () => onPlayMusicRequested!(audioSource),
            onDownload: (onProgress) => _downloadFileSilent(
              context,
              absoluteUrl,
              fileName,
              onProgress: onProgress,
            ),
          );
        } else if (isImage) {
          double? mediaDimension(dynamic value) {
            if (value is num && value > 0) return value.toDouble();
            final parsed = double.tryParse(value?.toString() ?? '');
            return parsed != null && parsed > 0 ? parsed : null;
          }

          final sourceWidth = mediaDimension(fileData['width']);
          final sourceHeight = mediaDimension(fileData['height']);
          final hasDimensions = sourceWidth != null && sourceHeight != null;
          final aspectRatio =
              hasDimensions ? sourceWidth / sourceHeight : 26 / 15;
          var previewWidth = _photoWidth;
          var previewHeight = previewWidth / aspectRatio;
          if (previewHeight > 280) {
            previewHeight = 280;
            previewWidth = previewHeight * aspectRatio;
          }
          attachmentWidth = isOnlyMedia && reactions.isEmpty
              ? previewWidth
              : max(previewWidth, 180.0);
          final blurHash = fileData['blur_hash']?.toString();
          attachmentWidget = GestureDetector(
            onTap: () => _showFullScreenImage(
              context,
              mediaSource,
              senderRealName,
              message.timestamp,
              fileName: fileName,
              downloadUrl: absoluteUrl,
            ),
            child: Container(
              margin: isOnlyMedia
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(bottom: 8),
              width: previewWidth,
              height: previewHeight,
              decoration: isOnlyMedia
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
              child: ClipRRect(
                borderRadius: isOnlyMedia
                    ? (isMe ? _myCorners : _otherCorners)
                    : BorderRadius.circular(11),
                child: Stack(
                  children: [
                    Hero(
                      tag: mediaSource,
                      child: hasLocalFile
                          ? Image.file(
                              localFile!,
                              width: previewWidth,
                              height: previewHeight,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  _buildImagePlaceholder(
                                context,
                                blurHash: blurHash,
                                width: previewWidth,
                                height: previewHeight,
                              ),
                            )
                          : Image.network(
                              absoluteUrl,
                              key: ValueKey('${absoluteUrl}_${jwtToken ?? ""}'),
                              headers: jwtToken != null
                                  ? {'Authorization': 'Bearer $jwtToken'}
                                  : null,
                              width: previewWidth,
                              height: previewHeight,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                debugPrint(
                                    'IMAGE PREVIEW LOAD ERROR: ${error.runtimeType}');
                                return _buildImagePlaceholder(
                                  context,
                                  blurHash: blurHash,
                                  width: previewWidth,
                                  height: previewHeight,
                                );
                              },
                              frameBuilder: (context, child, frame,
                                  wasSynchronouslyLoaded) {
                                if (wasSynchronouslyLoaded || frame != null) {
                                  return child;
                                }
                                return _buildImagePlaceholder(
                                  context,
                                  blurHash: blurHash,
                                  width: previewWidth,
                                  height: previewHeight,
                                );
                              },
                            ),
                    ),
                    if (isOnlyMedia)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _formatTime(message.timestamp),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500),
                              ),
                              if (isMe) ...[
                                const SizedBox(width: 4),
                                _buildMessageStatusIcon(message,
                                    color: Colors.white,
                                    readColor: readStatusColor),
                              ]
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        } else if (isVideo) {
          attachmentWidth = _fileWidth;
          attachmentWidget = GestureDetector(
            onTap: () => _showFullScreenVideo(
              context,
              mediaSource,
              senderRealName,
              message.timestamp,
              fileName: fileName,
              downloadUrl: absoluteUrl,
            ),
            child: Container(
              margin: isOnlyMedia
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(bottom: 8),
              constraints: const BoxConstraints(maxHeight: 280),
              decoration: isOnlyMedia
                  ? null
                  : BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
              child: ClipRRect(
                borderRadius: isOnlyMedia
                    ? (isMe ? _myCorners : _otherCorners)
                    : BorderRadius.circular(11),
                child: Stack(
                  children: [
                    VideoThumbnailWidget(
                      videoUrl: mediaSource,
                      jwtToken: jwtToken,
                      width: _fileWidth,
                      height: 200,
                      borderRadius: isOnlyMedia
                          ? (isMe ? _myCorners : _otherCorners)
                          : BorderRadius.circular(11),
                    ),
                    Container(
                      height: 200,
                      width: _fileWidth,
                      color: Colors.black26,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: const BoxDecoration(
                            color: Colors.black45,
                            shape: BoxShape.circle,
                          ),
                          child: const FaIcon(FontAwesomeIcons.play,
                              color: Colors.white, size: 24),
                        ),
                      ),
                    ),
                    if (isOnlyMedia)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _formatTime(message.timestamp),
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500),
                              ),
                              if (isMe) ...[
                                const SizedBox(width: 4),
                                _buildMessageStatusIcon(message,
                                    color: Colors.white,
                                    readColor: readStatusColor),
                              ]
                            ],
                          ),
                        ),
                      )
                    else
                      Positioned(
                        bottom: 8,
                        left: 8,
                        right: 8,
                        child: Row(
                          children: [
                            const FaIcon(FontAwesomeIcons.video,
                                color: Colors.white70, size: 10),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                fileName,
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 10),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              _formatFileSize(fileSize, fileName),
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        } else {
          // Обычные файлы (документы, архивы и др.)
          attachmentWidth = _fileWidth;
          attachmentWidget = GestureDetector(
            onTap: () => _downloadFileSilent(context, absoluteUrl, fileName),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.04),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white10),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const FaIcon(FontAwesomeIcons.fileLines,
                        color: Colors.white70, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatFileSize(fileSize, fileName),
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  const FaIcon(FontAwesomeIcons.download,
                      color: Colors.white54, size: 14),
                ],
              ),
            ),
          );
        }
      }
    }

    final effectiveIsMe = isChannel ? false : isMe;
    final standardPrivateBubble =
        !isGroup &&
        !isChannel &&
        !isChannelMirror &&
        appearance.xnxTheme == null &&
        xnxBubble == null &&
        defaultBubble;
    final privateBubbleColor = context.isDarkTheme
        ? (effectiveIsMe ? const Color(0xFF29332F) : const Color(0xFF242426))
        : (effectiveIsMe ? const Color(0xFFDDE9E2) : const Color(0xFFECECEF));
    final showGroupSenderInfo = !effectiveIsMe && isGroup && !isChannel;
    final showChannelSenderHeader = isChannelMirror;
    final displayName = isChannel || isChannelMirror
        ? ((channelName != null && channelName!.isNotEmpty)
            ? channelName!
            : senderRealName)
        : senderRealName;
    final senderNameColor = isChannel || isChannelMirror
        ? const Color(0xFF60A5FA)
        : _getSenderNameColor(senderRealName, senderGradient);
    final showsReplyQuote = !suppressReplyQuote &&
        !isStructuredMessageSelfReference(
          message.messageType, message.replyToId, message.messageId,
        ) &&
        (_parseReplyField(message.replyToId) != null ||
            _parseReplyField(message.replyText) != null ||
            _parseReplyField(message.replyAuthorName) != null);

    final pendingStructured = isPendingStructuredMessage(message.serverMessageId);
    final timestampLabel = pendingStructured
        ? structuredMessageText(
            context,
            DateTime.now().difference(message.timestamp) >= structuredConfirmationTimeout
                ? 'message.unconfirmed'
                : 'message.pending',
          )
        : _formatTime(message.timestamp);

    final blockMarkdown = markdown && hasXbMarkdownBlocks(displayContent);
    final bubblePadding = isOnlyMedia
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: 12, vertical: 7);
    final bubbleBorder = isOnlyMedia || standardPrivateBubble
        ? null
        : Border.all(color: context.xaneoDivider);
    final paneWidth = MediaQuery.sizeOf(context).width;
    final relativeBubbleWidth =
        paneWidth * (commentFooter == null ? 0.70 : 0.78);
    // Keep full-width rows (timestamps, captions and transfers) inside the
    // attachment's preferred width even when the chat pane gets wider.
    final maxBubbleWidth = attachmentWidth == null
        ? relativeBubbleWidth
        : min(
            relativeBubbleWidth,
            attachmentWidth +
                bubblePadding.horizontal +
                (bubbleBorder?.dimensions.horizontal ?? 0),
          );

    return Align(
      alignment: effectiveIsMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 12),
        // Клавиатура бота — отдельный блок ПОД баблом (Column), а не внутри
        // декорированного контейнера самого бабла (см. Row ниже).
        child: Column(
          crossAxisAlignment:
              effectiveIsMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: effectiveIsMe
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (showGroupSenderInfo) ...[
                  AvatarWidget(
                    username: senderRealName,
                    avatar: senderAvatar,
                    avatarGradient: senderGradient,
                    size: 32,
                  ),
                  const SizedBox(width: 6),
                ],
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                  child: _fitReplyBubbleToContent(
                    enabled: blockMarkdown ||
                        (showsReplyQuote && attachmentWidget == null) ||
                        commentFooter != null,
                    child: GestureDetector(
                      onTap: () => onReply?.call(message),
                      onLongPress: () => onLongPress?.call(message),
                      child: Container(
                        padding: bubblePadding,
                        decoration: BoxDecoration(
                          color: isOnlyMedia ||
                                  (xnxBubble == null &&
                                      bubbleResolution.gradient != null)
                              ? Colors.transparent
                              : (xnxBubble ??
                                    bubbleResolution.solidColor ??
                                    (standardPrivateBubble
                                        ? privateBubbleColor
                                        : context.xaneoOverlay(
                                            effectiveIsMe ? 0.12 : 0.04,
                                          ))),
                          gradient: isOnlyMedia || xnxBubble != null
                              ? null
                              : bubbleResolution.gradient,
                          borderRadius: effectiveIsMe
                              ? _myCorners
                              : _otherCorners,
                          border: bubbleBorder,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showsForwardedFrom)
                              _buildForwardedHeader(
                                context,
                                forwardedAuthorName,
                                xbForwardedPerson(forwardedFrom),
                                bubbleForeground,
                              ),
                            if (showGroupSenderInfo ||
                                showChannelSenderHeader) ...[
                              XbDisplayName(
                                displayName,
                                dio: context.read<ApiClient?>()?.dio,
                                person: showGroupSenderInfo && !isChannelMirror ? senderPerson : null,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: senderNameColor,
                                ),
                              ),
                              const SizedBox(height: 3),
                            ],
                            if (showsReplyQuote)
                              _buildReplyQuote(context),
                            if (attachmentWidget != null) attachmentWidget,
                            if (isMe &&
                                outgoingAttachments != null &&
                                outgoingAttachments!.isNotEmpty &&
                                outgoingAttachments!.any((attachment) =>
                                    attachment.status != 'success'))
                              _buildOutgoingTransferStatus(context,
                                  outgoingAttachments!, bubbleForeground),
                            if (reactions.isNotEmpty) ...[
                              _fitReplyBubbleToContent(
                                enabled: !blockMarkdown,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (displayContent.isNotEmpty)
                                      FormattedText(
                                        content: displayContent,
                                        markdown: markdown,
                                        messageId: int.tryParse(message.serverMessageId) != null
                                            ? message.serverMessageId : null,
                                        linkPreview: _messageLinkPreviewData(),
                                        baseStyle: bodyStyle,
                                      ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Flexible(
                                          child: _buildReactionsRow(context),
                                        ),
                                        const SizedBox(width: 8),
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(bottom: 1),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                _formatTime(message.timestamp),
                                                style: timeStyle,
                                              ),
                                              if (effectiveIsMe &&
                                                  !isChannel &&
                                                  !isChannelMirror) ...[
                                                const SizedBox(width: 4),
                                                _buildMessageStatusIcon(message,
                                                    color: timeStyle.color,
                                                    readColor: readStatusColor),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              if (attachmentWidget == null &&
                                  !showGroupSenderInfo &&
                                  !showChannelSenderHeader &&
                                  !showsReplyQuote &&
                                  !blockMarkdown &&
                                  displayContent.isNotEmpty &&
                                  !isOnlyMedia)
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.end,
                                  children: [
                                    FormattedText(
                                      content: displayContent,
                                        markdown: markdown,
                                        messageId: int.tryParse(message.serverMessageId) != null
                                            ? message.serverMessageId : null,
                                        linkPreview: _messageLinkPreviewData(),
                                      baseStyle: bodyStyle,
                                    ),
                                    const SizedBox(width: 8),
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 1),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _formatTime(message.timestamp),
                                            style: timeStyle,
                                          ),
                                          if (effectiveIsMe &&
                                              !isChannel &&
                                              !isChannelMirror) ...[
                                            const SizedBox(width: 4),
                                            _buildMessageStatusIcon(message,
                                                color: timeStyle.color,
                                                readColor: readStatusColor),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                )
                              else ...[
                                if (displayContent.isNotEmpty)
                                  FormattedText(
                                    content: displayContent,
                                        markdown: markdown,
                                        messageId: int.tryParse(message.serverMessageId) != null
                                            ? message.serverMessageId : null,
                                        linkPreview: _messageLinkPreviewData(),
                                    baseStyle: bodyStyle,
                                  ),
                                if (!isOnlyMedia)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Text(
                                          timestampLabel,
                                          style: timeStyle,
                                        ),
                                        if (pendingStructured ||
                                            (effectiveIsMe && !isChannel && !isChannelMirror)) ...[
                                          const SizedBox(width: 4),
                                          _buildMessageStatusIcon(message,
                                              color: timeStyle.color,
                                              readColor: readStatusColor),
                                        ],
                                      ],
                                    ),
                                  ),
                              ],
                            ],
                            if (commentFooter != null)
                              IconTheme(
                                data: IconThemeData(color: bubbleForeground),
                                child: commentFooter!,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (message.replyMarkup != null && message.replyMarkup!.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: _BotInlineKeyboard(
                  message: message,
                  onButtonTap: onInlineButtonTap,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReactionsRow(BuildContext context) {
    if (reactions.isEmpty) return const SizedBox.shrink();

    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (var r in reactions) {
      if (r is Map<String, dynamic>) {
        final emoji = r['emoji']?.toString() ?? '👍';
        grouped.putIfAbsent(emoji, () => []).add(r);
      }
    }

    if (grouped.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.zero,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: grouped.entries.map((entry) {
          final emoji = entry.key;
          final users = entry.value;
          final count = users.length;

          final hasMyReaction = myId != null &&
              users.any((u) {
                final uId = u['user_id']?.toString();
                return uId == myId;
              });

          final String userNames = users.map((u) {
            final name = u['user_first_name']?.toString();
            return (name != null && name.isNotEmpty)
                ? name
                : (u['user_username']?.toString() ?? '');
          }).join(', ');

          return Tooltip(
            message: userNames,
            child: InkWell(
              onTap: () => onToggleReaction?.call(emoji),
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: hasMyReaction ? Colors.white : const Color(0x99000000),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasMyReaction
                        ? const Color(0x66C8C8C8)
                        : const Color(0xB3000000),
                    width: 1,
                  ),
                  boxShadow: hasMyReaction
                      ? [
                          BoxShadow(
                            color: Colors.white.withOpacity(0.3),
                            blurRadius: 6,
                            spreadRadius: 1,
                          )
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (users.isNotEmpty) ...[
                      SizedBox(
                        height: 16,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children:
                              users.take(3).toList().asMap().entries.map((e) {
                            final idx = e.key;
                            final u = e.value;
                            final avatarUrl = u['user_avatar']?.toString();
                            final avatarGradient =
                                u['user_avatar_gradient']?.toString();
                            final name = u['user_first_name']?.toString() ??
                                u['user_username']?.toString() ??
                                'U';
                            return Transform.translate(
                              offset: Offset(-4.0 * idx, 0),
                              child: Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: hasMyReaction
                                        ? Colors.black.withOpacity(0.2)
                                        : Colors.white.withOpacity(0.4),
                                    width: 1,
                                  ),
                                ),
                                child: AvatarWidget(
                                  username: name,
                                  avatar: avatarUrl,
                                  avatarGradient: avatarGradient,
                                  size: 16,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      SizedBox(
                        width: (4 - (users.take(3).length - 1) * 4).toDouble(),
                      ),
                    ],
                    XbReactionGlyph(
                      dio: context.read<ApiClient>().dio,
                      emoji: emoji,
                      size: 13,
                      messageId: message.serverMessageId,
                    ),
                    if (count > 1) ...[
                      const SizedBox(width: 4),
                      Text(
                        count.toString(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: hasMyReaction ? Colors.black : Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// Получить цвет имени отправителя в групповом чате (первый цвет градиента или вычисленный акцентный цвет)
  Color _getSenderNameColor(String senderName, String? senderGradient) {
    if (senderGradient != null && senderGradient.isNotEmpty) {
      try {
        String clean = senderGradient;
        if (clean.contains('linear-gradient')) {
          final match = RegExp(r'#(?:[0-9a-fA-F]{3,8})').firstMatch(clean);
          if (match != null) {
            clean = match.group(0)!.substring(1);
          }
        }
        final firstPart = clean.split(RegExp(r'[,|]')).first.trim();
        var colorStr =
            firstPart.startsWith('#') ? firstPart.substring(1) : firstPart;
        if (colorStr.length == 3) {
          colorStr = colorStr.split('').map((c) => '$c$c').join();
        }
        if (colorStr.length == 6) {
          colorStr = 'FF$colorStr';
        }
        if (colorStr.length == 8) {
          final val = int.tryParse(colorStr, radix: 16);
          if (val != null) return Color(val);
        }
      } catch (_) {}
    }

    final code = senderName.codeUnits.fold<int>(0, (prev, elem) => prev + elem);
    final colors = [
      const Color(0xFF38BDF8), // Sky Blue
      const Color(0xFFF472B6), // Pink
      const Color(0xFF34D399), // Emerald
      const Color(0xFFFBBF24), // Amber
      const Color(0xFFA78BFA), // Purple
      const Color(0xFFF87171), // Rose
      const Color(0xFF60A5FA), // Light Blue
      const Color(0xFFFB923C), // Orange
    ];
    return colors[code % colors.length];
  }

  Widget _buildCallWidget(
      BuildContext context, Map<String, dynamic> fileData, bool isMe) {
    final status = fileData['status']?.toString();
    final duration = fileData['duration'] as int? ?? 0;
    final callType = fileData['call_type']?.toString() ?? 'audio';

    final isVideo = callType == 'video';
    FaIconData callIcon =
        isVideo ? FontAwesomeIcons.video : FontAwesomeIcons.phone;
    Color iconColor = Colors.grey;
    Color iconBg = Colors.grey.withValues(alpha: 0.15);
    String callTitle = '';
    String callSubtext = '';

    if (isMe) {
      // Outgoing
      callTitle =
          (AppLocalizations.of(context)?.ishodyaschiyZvonok_8381 ?? 'Fallback');
      if (status == 'connected') {
        iconColor = const Color(0xFF10B981);
        iconBg = const Color(0xFF10B981).withValues(alpha: 0.15);
        final mins = duration ~/ 60;
        final secs = duration % 60;
        if (mins > 0) {
          callSubtext =
              '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
        } else {
          callSubtext = '00:${secs.toString().padLeft(2, '0')}';
        }
      } else {
        iconColor = const Color(0xFF9CA3AF);
        iconBg = const Color(0xFF9CA3AF).withValues(alpha: 0.15);
        callSubtext =
            (AppLocalizations.of(context)?.razgovorNeSostoyalsya_67fb ??
                'Fallback');
      }
    } else {
      // Incoming
      if (status == 'connected') {
        callTitle = (AppLocalizations.of(context)?.vhodyaschiyZvonok_5ce9 ??
            'Fallback');
        iconColor = const Color(0xFF10B981);
        iconBg = const Color(0xFF10B981).withValues(alpha: 0.15);
        final mins = duration ~/ 60;
        final secs = duration % 60;
        if (mins > 0) {
          callSubtext =
              '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
        } else {
          callSubtext = '00:${secs.toString().padLeft(2, '0')}';
        }
      } else if (status == 'rejected') {
        callTitle = (AppLocalizations.of(context)?.otklonennyyZvonok_d499 ??
            'Fallback');
        iconColor = const Color(0xFFEF4444);
        iconBg = const Color(0xFFEF4444).withValues(alpha: 0.15);
        callIcon =
            isVideo ? FontAwesomeIcons.videoSlash : FontAwesomeIcons.phoneSlash;
        callSubtext =
            (AppLocalizations.of(context)?.vyOtkloniliVyzov_8d1d ?? 'Fallback');
      } else {
        callTitle = (AppLocalizations.of(context)?.propuschennyyZvonok_e98d ??
            'Fallback');
        iconColor = const Color(0xFFEF4444);
        iconBg = const Color(0xFFEF4444).withValues(alpha: 0.15);
        callIcon =
            isVideo ? FontAwesomeIcons.videoSlash : FontAwesomeIcons.phoneSlash;
        callSubtext = (AppLocalizations.of(context)?.vyPropustiliVyzov_f17a ??
            'Fallback');
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: FaIcon(
                callIcon,
                color: iconColor,
                size: 14,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                callTitle,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                callSubtext,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Inline-клавиатура бота под сообщением (Telegram-style callback/url кнопки).
/// Отдельный StatefulWidget, чтобы держать локальное состояние "кнопка нажата,
/// ждём ответ сервера" без превращения MessageBubble в StatefulWidget.
class _BotInlineKeyboard extends StatefulWidget {
  final Message message;
  final Future<String?> Function(String buttonId, Message message)? onButtonTap;

  const _BotInlineKeyboard({required this.message, this.onButtonTap});

  @override
  State<_BotInlineKeyboard> createState() => _BotInlineKeyboardState();
}

class _BotInlineKeyboardState extends State<_BotInlineKeyboard> {
  final Set<String> _pendingIds = {};
  late List<List<Map<String, dynamic>>> _rows;

  @override
  void initState() {
    super.initState();
    _decodeRows();
  }

  @override
  void didUpdateWidget(covariant _BotInlineKeyboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message.replyMarkup != widget.message.replyMarkup) {
      _decodeRows();
    }
  }

  void _decodeRows() {
    final raw = widget.message.replyMarkup;
    if (raw == null || raw.isEmpty) {
      _rows = const [];
      return;
    }

    try {
      final decoded = jsonDecode(raw);
      final replyMarkup = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : const <String, dynamic>{};
      final rawRows = replyMarkup['inline_keyboard'] as List? ?? const [];
      _rows = rawRows
          .whereType<List>()
          .map((row) => row
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList())
          .where((row) => row.isNotEmpty)
          .toList();
    } catch (_) {
      _rows = const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: _rows.map<Widget>((row) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                for (int i = 0; i < row.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _buildButton(
                      context,
                      row[i],
                    ),
                  ),
                ],
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildButton(BuildContext context, Map<String, dynamic> item) {
    final text = item['text']?.toString() ?? '';
    final buttonId = item['id']?.toString();
    final action = item['action']?.toString();
    if (text.isEmpty || buttonId == null) return const SizedBox.shrink();

    final bgColor =
        _parseHexColor(item['color']?.toString()) ?? const Color(0xFF426B63);
    final fgColor =
        bgColor.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    final isPending = _pendingIds.contains(buttonId);

    return SizedBox(
      height: 40,
      child: ElevatedButton(
        onPressed: isPending
            ? null
            : () => _handleTap(context, item, buttonId, action),
        style: ElevatedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          disabledBackgroundColor: bgColor.withOpacity(0.7),
          disabledForegroundColor: fgColor.withOpacity(0.7),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          elevation: 0,
        ),
        child: isPending
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: fgColor,
                ),
              )
            : Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }

  Future<void> _handleTap(
    BuildContext context,
    Map<String, dynamic> item,
    String buttonId,
    String? action,
  ) async {
    if (action == 'url') {
      final urlStr = item['url']?.toString();
      Uri? uri;
      if (urlStr != null) {
        try {
          uri = Uri.parse(urlStr);
        } catch (_) {
          uri = null;
        }
      }
      if (uri == null || uri.scheme != 'https') {
        _showError(context, 'Ссылка недоступна');
        return;
      }
      final confirmed = await ConfirmActionModal.confirm(
        context: context,
        title: 'Перейти по ссылке?',
        message: uri.host,
        confirmLabel: 'Перейти',
      );
      if (confirmed) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    if (action != 'callback' || widget.onButtonTap == null) return;

    setState(() => _pendingIds.add(buttonId));
    try {
      final error = await widget.onButtonTap!(buttonId, widget.message);
      if (error != null && mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _pendingIds.remove(buttonId));
    }
  }

  void _showError(BuildContext context, String message) {
    CustomToast.show(
      context,
      message,
      type: ToastType.error,
    );
  }

  Color? _parseHexColor(String? hex) {
    if (hex == null) return null;
    final match = RegExp(r'^#([0-9A-Fa-f]{6})$').firstMatch(hex);
    if (match == null) return null;
    return Color(int.parse('FF${match.group(1)}', radix: 16));
  }
}

class _FullScreenImageViewer extends StatefulWidget {
  const _FullScreenImageViewer({
    required this.imageUrl,
    required this.localImage,
    required this.jwtToken,
    required this.senderName,
    required this.dateText,
    required this.routeAnimation,
    required this.onShowMenu,
  });

  final String imageUrl;
  final File? localImage;
  final String? jwtToken;
  final String senderName;
  final String dateText;
  final Animation<double> routeAnimation;
  final void Function(BuildContext context) onShowMenu;

  @override
  State<_FullScreenImageViewer> createState() => _FullScreenImageViewerState();
}

class _FullScreenImageViewerState extends State<_FullScreenImageViewer> {
  bool _showUi = true;

  void _toggleUi() {
    final showUi = !_showUi;
    setState(() => _showUi = showUi);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        showUi ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      ),
    );
  }

  @override
  void dispose() {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  Widget _buildDroplet({
    required Widget child,
    required VoidCallback onTap,
    bool isCircle = true,
  }) {
    final borderRadius = isCircle ? null : BorderRadius.circular(20);
    return Container(
      width: isCircle ? 40 : null,
      height: isCircle ? 40 : null,
      decoration: BoxDecoration(
        shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: borderRadius,
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: isCircle ? const CircleBorder() : null,
          borderRadius: borderRadius,
          onTap: onTap,
          child: Padding(
            padding: isCircle
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: isCircle ? Center(child: child) : child,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleUi,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Hero(
                  tag: widget.imageUrl,
                  child: widget.localImage != null
                      ? Image.file(widget.localImage!, fit: BoxFit.contain)
                      : Image.network(
                          widget.imageUrl,
                          headers: widget.jwtToken != null
                              ? {'Authorization': 'Bearer ${widget.jwtToken}'}
                              : null,
                          fit: BoxFit.contain,
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return const Center(
                              child: CircularProgressIndicator(
                                color: Colors.white,
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) => Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.broken_image,
                                  color: Colors.white54,
                                  size: 64,
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  AppLocalizations.of(context)
                                          ?.neUdalosZagruzitIzobrazhenie_3fa0 ??
                                      'Не удалось загрузить изображение',
                                  style: const TextStyle(color: Colors.white54),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: !_showUi,
              child: AnimatedOpacity(
                opacity: _showUi ? 1 : 0,
                duration: animationsDisabled
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: FadeTransition(
                  opacity: widget.routeAnimation,
                  child: Stack(
                    children: [
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 16,
                        left: 16,
                        child: _buildDroplet(
                          onTap: () => Navigator.of(context).pop(),
                          child: const Icon(
                            Icons.arrow_back,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                      Positioned(
                        top: MediaQuery.paddingOf(context).top + 16,
                        right: 16,
                        child: _buildDroplet(
                          onTap: () => widget.onShowMenu(context),
                          child: const Icon(
                            Icons.more_vert,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: MediaQuery.paddingOf(context).bottom + 24,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: _buildDroplet(
                            isCircle: false,
                            onTap: () {},
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.senderName,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  widget.dateText,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FullScreenVideoPlayer extends StatefulWidget {
  final String videoUrl;
  final String? jwtToken;
  const FullScreenVideoPlayer({Key? key, required this.videoUrl, this.jwtToken})
      : super(key: key);

  @override
  State<FullScreenVideoPlayer> createState() => _FullScreenVideoPlayerState();
}

class _FullScreenVideoPlayerState extends State<FullScreenVideoPlayer> {
  late VideoPlayerController _videoPlayerController;
  bool _isLoading = true;
  double _downloadProgress = 0.0;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    try {
      final sourceFile = File(widget.videoUrl);
      late final File tempFile;
      if (await sourceFile.exists()) {
        tempFile = sourceFile;
      } else {
        final hash = widget.videoUrl.hashCode.toString();
        final tempDir = await getTemporaryDirectory();
        tempFile = File('${tempDir.path}/video_cache_$hash.mp4');

        if (!await tempFile.exists()) {
          final dio = Dio();
          if (widget.jwtToken != null) {
            dio.options.headers['Authorization'] = 'Bearer ${widget.jwtToken}';
          }
          await dio.download(
            widget.videoUrl,
            tempFile.path,
            onReceiveProgress: (count, total) {
              if (total != -1 && mounted) {
                setState(() {
                  _downloadProgress = count / total;
                });
              }
            },
          );
        }
      }

      _videoPlayerController = VideoPlayerController.file(tempFile);
      await _videoPlayerController.initialize();
      _videoPlayerController.addListener(_onVideoEvent);

      if (mounted) {
        setState(() {
          _isLoading = false;
        });
        _videoPlayerController.play();
        _startHideTimer();
      }
    } catch (e) {
      debugPrint('Video init error: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _onVideoEvent() {
    if (mounted) setState(() {});
  }

  void _startHideTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _videoPlayerController.value.isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _togglePlay() {
    if (_videoPlayerController.value.isPlaying) {
      _videoPlayerController.pause();
      setState(() => _showControls = true);
      _hideControlsTimer?.cancel();
    } else {
      _videoPlayerController.play();
      setState(() => _showControls = true);
      _startHideTimer();
    }
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _videoPlayerController.removeListener(_onVideoEvent);
    _videoPlayerController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.toString();
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _buildProgressBar() {
    final position = _videoPlayerController.value.position;
    final duration = _videoPlayerController.value.duration;
    final remaining = duration - position;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Text(_formatDuration(position),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500)),
          const SizedBox(width: 8),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: position.inMilliseconds.toDouble(),
                max: duration.inMilliseconds.toDouble() > 0
                    ? duration.inMilliseconds.toDouble()
                    : 1.0,
                onChanged: (v) {
                  _videoPlayerController
                      .seekTo(Duration(milliseconds: v.toInt()));
                  _startHideTimer();
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text('-${_formatDuration(remaining)}',
              style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            if (_downloadProgress > 0) ...[
              const SizedBox(height: 16),
              Text(
                '${AppLocalizations.of(context)?.preparingDownload ?? 'Downloading'} ${(_downloadProgress * 100).toInt()}%',
                style: const TextStyle(color: Colors.white70),
              ),
            ]
          ],
        ),
      );
    } else if (_videoPlayerController.value.isInitialized) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: _videoPlayerController.value.aspectRatio,
              child: VideoPlayer(_videoPlayerController),
            ),
          ),
          GestureDetector(
            onTap: _togglePlay,
            behavior: HitTestBehavior.opaque,
            child: Container(
              color: Colors.transparent,
              child: Center(
                child: AnimatedOpacity(
                  opacity: _showControls ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 300),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: const BoxDecoration(
                      color: Colors.black45,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _videoPlayerController.value.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                      color: Colors.white,
                      size: 48,
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 300),
            bottom: _showControls
                ? MediaQuery.paddingOf(context).bottom + 90
                : -100,
            left: 24,
            right: 24,
            child: AnimatedOpacity(
              opacity: _showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 300),
              child: _buildProgressBar(),
            ),
          ),
        ],
      );
    } else {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: Colors.white54, size: 64),
            SizedBox(height: 16),
            Text(
                (AppLocalizations.of(context)?.oshibkaVosproizvedeniya_ac8a ??
                    'Fallback'),
                style: TextStyle(color: Colors.white54)),
          ],
        ),
      );
    }
  }
}

class VoiceMessagePlayer extends StatefulWidget {
  static const double _previewWidth = 240;

  final String audioUrl;
  final int duration;
  final String? jwtToken;
  final bool isMe;
  final Color? foregroundColor;
  final String? mimeType;
  final String senderName;

  const VoiceMessagePlayer({
    super.key,
    required this.audioUrl,
    required this.duration,
    required this.jwtToken,
    required this.isMe,
    this.foregroundColor,
    this.mimeType,
    required this.senderName,
  });

  @override
  State<VoiceMessagePlayer> createState() => _VoiceMessagePlayerState();
}

class _VoiceMessagePlayerState extends State<VoiceMessagePlayer> {
  String _formatDuration(Duration d) {
    final s = d.inSeconds % 60;
    final m = d.inMinutes;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final isMe = widget.isMe;
    final foreground = widget.foregroundColor;
    final playBtnColor = foreground?.withValues(alpha: 0.12) ??
        (isMe ? const Color(0xFF4ADE80) : Colors.white);
    final iconColor = foreground ?? Colors.black;
    final activeTrackColor =
        foreground ?? (isMe ? const Color(0xFF4ADE80) : Colors.white);
    final inactiveTrackColor =
        (foreground ?? Colors.white).withValues(alpha: 0.2);

    return Selector<PlaybackProvider, _VoicePlaybackState>(
      selector: (_, provider) => _VoicePlaybackState(
        currentAudioUrl: provider.currentAudioUrl,
        isPlaying: provider.isPlaying,
        isInitialized: provider.isInitialized,
        isLoading: provider.isLoading,
        downloadProgress: provider.downloadProgressFor(widget.audioUrl),
        position: provider.position,
        duration: provider.duration,
      ),
      shouldRebuild: (prev, next) {
        // Ребилдим только если это наш audioUrl и состояние изменилось
        final isCurrent = next.currentAudioUrl == widget.audioUrl;
        final wasCurrent = prev.currentAudioUrl == widget.audioUrl;

        if (!isCurrent && !wasCurrent) {
          return prev.downloadProgress != next.downloadProgress;
        }

        // Наш audio - проверяем значимые изменения
        return prev != next;
      },
      builder: (context, state, child) {
        final audioUrl = widget.audioUrl;
        final isCurrent = state.currentAudioUrl == audioUrl;
        final isPlaying = isCurrent && state.isPlaying;
        final isInitialized = isCurrent && state.isInitialized;
        final isLoading = isCurrent && state.isLoading;

        final position = isCurrent ? state.position : Duration.zero;
        final durationVal =
            isCurrent && state.isInitialized && state.duration > Duration.zero
                ? state.duration
                : Duration(seconds: widget.duration);

        final displayDuration =
            isPlaying || (isCurrent && position > Duration.zero)
                ? position
                : durationVal;

        return Container(
          constraints:
              const BoxConstraints(maxWidth: VoiceMessagePlayer._previewWidth),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Play/Pause circular button
              GestureDetector(
                onTap: () {
                  if (isLoading) return;
                  final playbackProvider = context.read<PlaybackProvider>();
                  playbackProvider.play(
                    audioUrl,
                    (AppLocalizations.of(context)?.golosovoeSoobschenie_33d5 ??
                        'Fallback'),
                    isMe
                        ? (AppLocalizations.of(context)?.vy_0101 ?? 'Fallback')
                        : widget.senderName,
                    mimeType: widget.mimeType,
                    duration: Duration(seconds: widget.duration),
                  );
                },
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: playBtnColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: playBtnColor.withValues(alpha: 0.2),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: isLoading
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                  iconColor.withValues(alpha: 0.5)),
                            ),
                          )
                        : Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: iconColor,
                            size: 26,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              // Progress & Duration column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Waveform Slider
                    VoiceWaveformSlider(
                      position: position,
                      duration: durationVal,
                      isActive: isCurrent && isInitialized,
                      // Финальный seek — один раз, когда палец отпущен.
                      // Тяжёлая операция: пересоздаёт AudioSource.
                      onSeek: isCurrent && isInitialized
                          ? (newPosition) {
                              context
                                  .read<PlaybackProvider>()
                                  .seek(newPosition);
                            }
                          : null,
                      // Превью во время драга — на каждое движение пальца.
                      // Лёгкая операция: просто двигает позицию в UI,
                      // не трогает плеер. Без этого guard _isSeeking в
                      // провайдере отбрасывал бы почти все промежуточные
                      // вызовы seek(), и слайдер выглядел нерабочим.
                      onSeekPreview: isCurrent && isInitialized
                          ? (newPosition) {
                              context
                                  .read<PlaybackProvider>()
                                  .seekPreview(newPosition);
                            }
                          : null,
                      activeColor: activeTrackColor,
                      inactiveColor: inactiveTrackColor,
                    ),
                    const SizedBox(height: 2),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        _formatDuration(displayDuration),
                        style: TextStyle(
                          color: (foreground ?? Colors.white)
                              .withValues(alpha: 0.5),
                          fontSize: 10.5,
                          fontFamily: null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class MusicMessagePlayer extends StatefulWidget {
  static const double _previewWidth = 270;

  final String audioUrl;
  final String title;
  final String artist;
  final int duration;
  final String? mimeType;
  final Uri? artUri;
  final Future<void> Function()? onPlayRequested;
  final Future<void> Function(ValueChanged<double> onProgress)? onDownload;

  const MusicMessagePlayer({
    super.key,
    required this.audioUrl,
    required this.title,
    required this.artist,
    required this.duration,
    this.mimeType,
    this.artUri,
    this.onPlayRequested,
    this.onDownload,
  });

  @override
  State<MusicMessagePlayer> createState() => _MusicMessagePlayerState();
}

class _MusicMessagePlayerState extends State<MusicMessagePlayer> {
  double? _dragValue;
  bool _isStartingPlayback = false;
  bool _isDownloading = false;
  double _downloadProgress = 0.0;

  Future<void> _handlePlay(
    BuildContext context,
    bool isLoading,
    Duration totalDuration,
  ) async {
    if (isLoading || _isStartingPlayback || _isDownloading) return;
    setState(() => _isStartingPlayback = true);
    try {
      if (widget.onPlayRequested != null) {
        await widget.onPlayRequested!();
        return;
      }
      await context.read<PlaybackProvider>().play(
            widget.audioUrl,
            widget.title,
            widget.artist,
            mimeType: widget.mimeType,
            duration: totalDuration > Duration.zero ? totalDuration : null,
            artUri: widget.artUri,
          );
    } finally {
      if (mounted) setState(() => _isStartingPlayback = false);
    }
  }

  Future<void> _handleDownload() async {
    if (_isDownloading || _isStartingPlayback || widget.onDownload == null) {
      return;
    }
    setState(() {
      _isDownloading = true;
      _downloadProgress = 0.0;
    });
    try {
      await widget.onDownload!((progress) {
        if (!mounted) return;
        setState(
          () => _downloadProgress = progress.clamp(0.0, 1.0).toDouble(),
        );
      });
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    const foregroundColor = Colors.white;
    const mutedColor = Colors.white60;
    final fallbackDuration = Duration(seconds: widget.duration);

    return Selector<PlaybackProvider, _VoicePlaybackState>(
      selector: (_, provider) => _VoicePlaybackState(
        currentAudioUrl: provider.currentAudioUrl,
        isPlaying: provider.isPlaying,
        isInitialized: provider.isInitialized,
        isLoading: provider.isLoading,
        downloadProgress: provider.downloadProgressFor(widget.audioUrl),
        position: provider.position,
        duration: provider.duration,
      ),
      shouldRebuild: (prev, next) {
        final isCurrent = next.currentAudioUrl == widget.audioUrl;
        final wasCurrent = prev.currentAudioUrl == widget.audioUrl;
        if (!isCurrent && !wasCurrent) {
          return prev.downloadProgress != next.downloadProgress;
        }
        return prev != next;
      },
      builder: (context, state, child) {
        final audioUrl = widget.audioUrl;
        final isCurrent = state.currentAudioUrl == audioUrl;
        final isPlaying = isCurrent && state.isPlaying;
        final isInitialized = isCurrent && state.isInitialized;
        final isLoading = isCurrent && state.isLoading;
        final activeDownloadProgress = _isDownloading
            ? _downloadProgress
            : state.downloadProgress.clamp(0.0, 1.0).toDouble();
        final downloadComplete =
            _downloadProgress >= 1.0 || state.downloadProgress >= 1.0;
        final showPlayProgress =
            (isLoading || _isStartingPlayback || _isDownloading) &&
                !downloadComplete;

        final position = isCurrent ? state.position : Duration.zero;
        final totalDuration =
            isCurrent && state.isInitialized && state.duration > Duration.zero
                ? state.duration
                : fallbackDuration;

        final currentSliderPos = _dragValue ??
            (totalDuration > Duration.zero
                ? (position.inMilliseconds / totalDuration.inMilliseconds)
                    .clamp(0.0, 1.0)
                : 0.0);
        final displayPosition =
            _dragValue != null && totalDuration > Duration.zero
                ? Duration(
                    milliseconds:
                        (_dragValue! * totalDuration.inMilliseconds).round(),
                  )
                : position;

        return Container(
          constraints:
              const BoxConstraints(maxWidth: MusicMessagePlayer._previewWidth),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 42,
                    height: 42,
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          child: InkResponse(
                            onTap: () =>
                                _handlePlay(context, isLoading, totalDuration),
                            radius: 20,
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: ClipOval(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    TrackArtwork(
                                      uri: widget.artUri,
                                      fallback: const ColoredBox(
                                        color: foregroundColor,
                                      ),
                                    ),
                                    if (widget.artUri != null)
                                      ColoredBox(
                                        color: Colors.black
                                            .withValues(alpha: 0.38),
                                      ),
                                    Center(
                                      child: showPlayProgress
                                          ? SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                value: activeDownloadProgress,
                                                strokeWidth: 2.3,
                                                backgroundColor: Colors.white24,
                                                color: widget.artUri != null
                                                    ? Colors.white
                                                    : Colors.black87,
                                              ),
                                            )
                                          : Icon(
                                              isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: widget.artUri != null
                                                  ? Colors.white
                                                  : Colors.black,
                                              size: 23,
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (widget.onDownload != null && !downloadComplete)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: InkResponse(
                              onTap: showPlayProgress ? null : _handleDownload,
                              radius: 12,
                              child: Container(
                                width: 18,
                                height: 18,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.42),
                                  border: Border.all(color: Colors.white54),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.download_rounded,
                                  color: Colors.white,
                                  size: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: const TextStyle(
                            color: foregroundColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 1),
                        if (isCurrent)
                          SizedBox(
                            height: 16,
                            child: SliderTheme(
                              data: const SliderThemeData(
                                trackHeight: 2,
                                thumbShape: RoundSliderThumbShape(
                                    enabledThumbRadius: 4),
                                overlayShape:
                                    RoundSliderOverlayShape(overlayRadius: 10),
                                activeTrackColor: foregroundColor,
                                inactiveTrackColor: Colors.white24,
                                thumbColor: foregroundColor,
                                overlayColor: Colors.white12,
                              ),
                              child: Slider(
                                value: currentSliderPos.clamp(0.0, 1.0),
                                onChanged: (val) {
                                  setState(() => _dragValue = val);
                                  if (isInitialized &&
                                      totalDuration > Duration.zero) {
                                    final targetMs =
                                        (val * totalDuration.inMilliseconds)
                                            .round();
                                    context
                                        .read<PlaybackProvider>()
                                        .seekPreview(
                                            Duration(milliseconds: targetMs));
                                  }
                                },
                                onChangeEnd: (val) {
                                  setState(() => _dragValue = null);
                                  if (totalDuration <= Duration.zero) return;
                                  context.read<PlaybackProvider>().seek(
                                        Duration(
                                          milliseconds: (val *
                                                  totalDuration.inMilliseconds)
                                              .round(),
                                        ),
                                      );
                                },
                              ),
                            ),
                          )
                        else
                          Text(
                            widget.artist.isNotEmpty
                                ? widget.artist
                                : (AppLocalizations.of(context)
                                        ?.audiozapis_867d ??
                                    'Audio'),
                            style: const TextStyle(
                              color: mutedColor,
                              fontSize: 10.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  const SizedBox(width: 45),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDuration(displayPosition),
                          style: const TextStyle(
                            color: mutedColor,
                            fontSize: 10,
                            fontFamily: null,
                          ),
                        ),
                        Text(
                          _formatDuration(totalDuration),
                          style: const TextStyle(
                            color: mutedColor,
                            fontSize: 10,
                            fontFamily: null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BlinkingRedDot extends StatefulWidget {
  const _BlinkingRedDot();

  @override
  State<_BlinkingRedDot> createState() => _BlinkingRedDotState();
}

class _BlinkingRedDotState extends State<_BlinkingRedDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller,
      child: Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
          color: Colors.red,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class TopChatAudioMiniPlayer extends StatelessWidget {
  static const double height = 52;

  final PlaybackProvider playbackProvider;
  final VoidCallback onTapTitle;

  const TopChatAudioMiniPlayer({
    super.key,
    required this.playbackProvider,
    required this.onTapTitle,
  });

  @override
  Widget build(BuildContext context) {
    final playback = playbackProvider;
    final isPlaying = playback.isPlaying;
    final isLoading = playback.isLoading;
    final title = playback.title.isEmpty
        ? (AppLocalizations.of(context)?.golosovoeSoobschenie_33d5 ??
            'Fallback')
        : playback.title;
    final subtitle = playback.subtitle;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTapTitle,
      child: Container(
        key: const ValueKey('mini_player_visible'),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: context.xaneoSurfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.xaneoDivider),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            GestureDetector(
              onTap: isPlaying || isLoading ? playback.pause : playback.resume,
              child: SizedBox(
                width: 36,
                height: 36,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TrackArtwork(
                        uri: playback.currentArtUri,
                        fallback: const ColoredBox(color: Color(0xFF27272A)),
                      ),
                      ColoredBox(color: Colors.black.withValues(alpha: 0.28)),
                      if (isLoading)
                        Center(
                          child: SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.xaneoTextPrimary,
                            ),
                          ),
                        )
                      else
                        Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: context.xaneoTextPrimary,
                          size: 24,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTapTitle,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.xaneoTextPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFamily: null,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.xaneoTextSecondary,
                          fontSize: 10.5,
                          fontFamily: null,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            IconButton(
              onPressed: playback.dismissPlayerControls,
              icon: Icon(
                Icons.close_rounded,
                color: context.xaneoTextMuted,
                size: 20,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            ),
          ],
        ),
      ),
    );
  }
}

class AttachmentComposition {
  File file;
  String status; // 'preparing', 'uploading', 'success', 'error'
  int progress = 0;
  String? fileId;
  String fileType; // 'image', 'video', 'audio', 'document'
  int fileSize;
  final String fileName;
  Future<void>? uploadFuture;

  AttachmentComposition({
    required this.file,
    this.status = 'uploading',
    this.fileId,
    required this.fileType,
    required this.fileSize,
    required this.fileName,
  });
}

class ChatMessageContextMenuModal extends BaseCustomModal {
  final Message message;
  final Set<String> myReactionEmojis;
  final void Function(String emoji) onSelectEmoji;
  final void Function(Message message) onReply;
  final void Function(Message message) onForward;
  final void Function(Message message) onShowFullEmojiPicker;
  final bool canReply;
  final VoidCallback? onEdit;

  const ChatMessageContextMenuModal({
    super.key,
    required this.message,
    required this.myReactionEmojis,
    required this.onSelectEmoji,
    required this.onReply,
    required this.onForward,
    required this.onShowFullEmojiPicker,
    this.canReply = true,
    this.onEdit,
  });

  static Future<void> show({
    required BuildContext context,
    required Message message,
    required Set<String> myReactionEmojis,
    required void Function(String emoji) onSelectEmoji,
    required void Function(Message message) onReply,
    required void Function(Message message) onForward,
    required void Function(Message message) onShowFullEmojiPicker,
    bool canReply = true,
    VoidCallback? onEdit,
  }) {
    return BaseCustomModal.show<void>(
      context: context,
      enableDrag: true,
      child: ChatMessageContextMenuModal(
        message: message,
        myReactionEmojis: myReactionEmojis,
        onSelectEmoji: onSelectEmoji,
        onReply: onReply,
        onForward: onForward,
        onShowFullEmojiPicker: onShowFullEmojiPicker,
        canReply: canReply,
        onEdit: onEdit,
      ),
    );
  }

  @override
  State<ChatMessageContextMenuModal> createState() =>
      _ChatMessageContextMenuModalState();
}

class _ChatMessageContextMenuModalState
    extends BaseCustomModalState<ChatMessageContextMenuModal> {
  static const popularEmojis = [
    '👍',
    '❤️',
    '🔥',
    '😂',
    '😮',
    '😢',
    '🤡',
    '👏',
    '🎉',
    '💩'
  ];

  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ...popularEmojis.map((emoji) {
                final hasMyReaction = widget.myReactionEmojis.contains(emoji);

                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () {
                      Navigator.pop(context);
                      widget.onSelectEmoji(emoji);
                    },
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: hasMyReaction
                            ? context.xaneoAccent.withValues(alpha: 0.25)
                            : context.xaneoOverlay(0.06),
                        shape: BoxShape.circle,
                        border: hasMyReaction
                            ? Border.all(
                                color: context.xaneoAccent, width: 1.5)
                            : null,
                      ),
                      child: Center(
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                    ),
                  ),
                );
              }),
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  widget.onShowFullEmojiPicker(widget.message);
                },
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: context.xaneoOverlay(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.circlePlus,
                      size: 20,
                      color: context.xaneoAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Divider(color: context.xaneoDivider, height: 1),
        const SizedBox(height: 8),
        if (widget.canReply)
          ListTile(
            leading: FaIcon(
              FontAwesomeIcons.reply,
              size: 16,
              color: context.xaneoTextSecondary,
            ),
            title: Text(
              AppLocalizations.of(context)?.reply ??
                  RuntimeTranslations.instance.resolveByText('Ответить'),
              style: TextStyle(color: context.xaneoTextPrimary, fontSize: 15),
            ),
            onTap: () {
              Navigator.pop(context);
              widget.onReply(widget.message);
            },
          ),
        if (widget.onEdit != null)
          ListTile(
            leading: Icon(Icons.edit_outlined, size: 18, color: context.xaneoTextSecondary),
            title: Text(AppLocalizations.of(context)?.edit ?? 'Edit'),
            onTap: () {
              final edit = widget.onEdit!;
              Navigator.pop(context);
              edit();
            },
          ),
        ListTile(
          leading: FaIcon(
            FontAwesomeIcons.share,
            size: 16,
            color: context.xaneoTextSecondary,
          ),
          title: Text(
            AppLocalizations.of(context)?.forward ??
                RuntimeTranslations.instance.resolveByText('Переслать'),
            style: TextStyle(color: context.xaneoTextPrimary, fontSize: 15),
          ),
          onTap: () {
            Navigator.pop(context);
            widget.onForward(widget.message);
          },
        ),
        if (widget.message.textContent.isNotEmpty)
          ListTile(
            leading: FaIcon(
              FontAwesomeIcons.copy,
              size: 16,
              color: context.xaneoTextSecondary,
            ),
            title: Text(
              AppLocalizations.of(context)?.copy ??
                  RuntimeTranslations.instance.resolveByText('Копировать'),
              style: TextStyle(color: context.xaneoTextPrimary, fontSize: 15),
            ),
            onTap: () {
              Navigator.pop(context);
              Clipboard.setData(
                  ClipboardData(text: widget.message.textContent));
            },
          ),
      ],
    );
  }
}

class FullEmojiPickerModal extends BaseCustomModal {
  final Dio dio;
  final Set<String> myReactionEmojis;
  final void Function(String emoji) onSelectEmoji;

  const FullEmojiPickerModal({
    super.key,
    required this.dio,
    required this.myReactionEmojis,
    required this.onSelectEmoji,
  });

  static Future<void> show({
    required BuildContext context,
    required Dio dio,
    required Set<String> myReactionEmojis,
    required void Function(String emoji) onSelectEmoji,
  }) {
    return BaseCustomModal.show<void>(
      context: context,
      enableDrag: true,
      child: FullEmojiPickerModal(
        dio: dio,
        myReactionEmojis: myReactionEmojis,
        onSelectEmoji: onSelectEmoji,
      ),
    );
  }

  @override
  State<FullEmojiPickerModal> createState() => _FullEmojiPickerModalState();
}

class _FullEmojiPickerModalState
    extends BaseCustomModalState<FullEmojiPickerModal> {
  static const Map<String, List<String>> _emojiCategories = {
    'Эмоции': [
      '😀',
      '😃',
      '😄',
      '😁',
      '😆',
      '😅',
      '🤣',
      '😂',
      '🙂',
      '🙃',
      '😉',
      '😊',
      '😇',
      '🥰',
      '😍',
      '🤩',
      '😘',
      '😗',
      '😚',
      '😋',
      '😛',
      '😜',
      '🤪',
      '😝',
      '🤑',
      '🤗',
      '🤭',
      '🤫',
      '🤔',
      '🤐',
      '🤨',
      '😐',
      '😑',
      '😶',
      '😏',
      '😒',
      '🙄',
      '😬',
      '🤥',
      '😌',
      '😔',
      '😪',
      '🤤',
      '😴',
      '😷',
      '🤒',
      '🤕',
      '🤢',
      '🤮',
      '🤧',
      '🥵',
      '🥶',
      '🥴',
      '😵',
      '🤯',
      '🤠',
      '🥳',
      '😎',
      '🤓',
      '🧐',
      '😕',
      '😟',
      '🙁',
      '😮',
      '😯',
      '😲',
      '😳',
      '🥺',
      '😦',
      '😧',
      '😨',
      '😰',
      '😥',
      '😢',
      '😭',
      '😱',
      '😖',
      '😣',
      '😞',
      '😓',
      '😩',
      '😫',
      '🥱',
      '😤',
      '😡',
      '😠',
      '🤬',
      '😈',
      '👿',
      '💀',
      '☠️',
      '💩',
      '🤡',
      '👹',
      '👺',
      '👻',
      '👽',
      '👾',
      '🤖'
    ],
    'Жесты и тело': [
      '👋',
      '🤚',
      '🖐️',
      '✋',
      '🖖',
      '👌',
      '🤏',
      '✌️',
      '🤞',
      '🤟',
      '🤘',
      '🤙',
      '👈',
      '👉',
      '👆',
      '🖕',
      '👇',
      '☝️',
      '👍',
      '👎',
      '✊',
      '👊',
      '🤛',
      '🤜',
      '👏',
      '🙌',
      '👐',
      '🤲',
      '🤝',
      '🙏',
      '✍️',
      '💅',
      '🤳',
      '💪',
      '🦾',
      '🦿',
      '🦵',
      '🦶',
      '👂',
      '🦻',
      '👃',
      '🧠',
      '🫀',
      '🫁',
      '🦷',
      '🦴',
      '👀',
      '👁️',
      '👅',
      '👄'
    ],
    'Сердца и символы': [
      '❤️',
      '🧡',
      '💛',
      '💚',
      '💙',
      '💜',
      '🖤',
      '🤍',
      '🤎',
      '💔',
      '❣️',
      '💕',
      '💞',
      '💓',
      '💗',
      '💖',
      '💘',
      '💝',
      '💟',
      '☮️',
      '✝️',
      '☪️',
      '🕉️',
      '☸️',
      '✡️',
      '🔯',
      '🕎',
      '☯️',
      '☦️',
      '🛐',
      '⛎',
      '♈',
      '♉',
      '♊',
      '♋',
      '♌',
      '♍',
      '♎',
      '♏',
      '♐',
      '♑',
      '♒',
      '♓',
      '🎯',
      '💯',
      '🔥',
      '💥',
      '✨',
      '⚡',
      '🌟',
      '💫',
      '⭐️'
    ],
    'Еда и предметы': [
      '🍏',
      '🍎',
      '🍐',
      '🍊',
      '🍋',
      '🍌',
      '🍉',
      '🍇',
      '🍓',
      '🫐',
      '🍈',
      '🍒',
      '🍑',
      '🥭',
      '🍍',
      '🥥',
      '🥝',
      '🍅',
      '🍆',
      '🥑',
      '🥦',
      '🥬',
      '🥒',
      '🌶️',
      '🫑',
      '🌽',
      '🥕',
      '🫒',
      '🧄',
      '🧅',
      '🥔',
      '🍠',
      '🥐',
      '🥯',
      '🍞',
      '🥖',
      '🥨',
      '🧀',
      '🍳',
      '🥞',
      '🧇',
      '🥓',
      '🥩',
      '🍗',
      '🍖',
      '🌭',
      '🍔',
      '🍟',
      '🍕',
      '🥪',
      '🥙',
      '🧆',
      '🌮',
      '🌯',
      '🥗',
      '🥘',
      '🍝',
      '🍜',
      '🍲',
      '🍛',
      '🍣',
      '🍱',
      '🥟',
      '🍤',
      '🍙',
      '🍧',
      '🍨',
      '🍦',
      '🥧',
      '🧁',
      '🍰',
      '🎂',
      '🍮',
      '🍭',
      '🍬',
      '🍫',
      '🍿',
      '🍩'
    ],
  };

  String _searchQuery = '';

  @override
  double get initialExtent => 0.70;
  @override
  double get minExtent => 0.40;
  @override
  double get maxExtent => 0.90;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MobileModalHeader(
title: Text(RuntimeTranslations.instance.resolveByText('Все реакции')),
trailing: const MobileModalCloseButton(),
),
        const SizedBox(height: 10),
        TextField(
          onChanged: (val) {
            setState(() {
              _searchQuery = val.trim();
            });
          },
          style: TextStyle(fontSize: 14, color: context.xaneoTextPrimary),
          decoration: InputDecoration(
            hintText:
                RuntimeTranslations.instance.resolveByText('Поиск эмодзи...'),
            prefixIcon: Icon(
              Icons.search,
              size: 18,
              color: context.xaneoTextMuted,
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextButton(
          onPressed: () async {
            final emoji = await chooseXbReaction(context, widget.dio);
            if (emoji != null && mounted) {
              Navigator.pop(this.context);
              widget.onSelectEmoji(emoji);
            }
          },
          child: const Text('Кастомные реакции XB'),
        ),
        Expanded(
          child: ListView.builder(
            controller: scrollController,
            itemCount: _emojiCategories.length,
            itemBuilder: (context, catIdx) {
              final entry = _emojiCategories.entries.elementAt(catIdx);
              final categoryTitle = entry.key;
              final emojis = entry.value
                  .where(
                      (e) => _searchQuery.isEmpty || e.contains(_searchQuery))
                  .toList();

              if (emojis.isEmpty) return const SizedBox.shrink();

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      RuntimeTranslations.instance.resolveByText(categoryTitle),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: context.xaneoTextSecondary,
                      ),
                    ),
                  ),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1,
                    ),
                    itemCount: emojis.length,
                    itemBuilder: (context, emojiIdx) {
                      final emoji = emojis[emojiIdx];
                      final hasMyReaction =
                          widget.myReactionEmojis.contains(emoji);

                      return InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          widget.onSelectEmoji(emoji);
                        },
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          decoration: BoxDecoration(
                            color: hasMyReaction
                                ? context.xaneoAccent
                                    .withValues(alpha: 0.25)
                                : context.xaneoOverlay(0.06),
                            shape: BoxShape.circle,
                            border: hasMyReaction
                                ? Border.all(
                                    color: context.xaneoAccent, width: 1.5)
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 20),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
