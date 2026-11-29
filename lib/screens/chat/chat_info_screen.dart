import '../../models/chat/channel_settings_access.dart';
import 'dart:async';
import '../../widgets/xb_todos.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:drift/drift.dart' show Value;
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import '../../models/chat/chat_model.dart';
import '../../utils/message_links.dart';
import '../../utils/audio_metadata.dart';
import 'chat_screen.dart' show FullScreenVideoPlayer;
import '../../services/database/app_database.dart';
import '../../services/chat/chat_local_repository.dart';
import '../../services/auth/token_storage.dart';
import '../../config/app_config.dart';
import '../../services/crypto/crypto_service.dart';
import '../../services/api/api_client.dart';
import '../../services/chat/chat_service.dart';
import '../../providers/playback_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/chat_name_localizer.dart';
import '../../widgets/xb_personalization.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/chat_action_sheet.dart';
import '../../widgets/common/track_artwork.dart';
import '../../widgets/voice_waveform_slider.dart';
import 'widgets/chat_surfaces.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../l10n/community_settings_localizations.dart';
import '../../services/runtime_translations.dart';
import '../../styles/app_styles.dart';
import '../../styles/tablet_layout.dart';
import '../../widgets/xb_display_name.dart';
import '../../widgets/common/custom_toast.dart';

class ChatInfoScreen extends StatefulWidget {
  const ChatInfoScreen({
    super.key,
    required this.chat,
    this.appearanceCache,
    this.viewerId,
    this.onOpenSettings,
  });

  final ChatModel chat;
  final XbPeerAppearanceCache? appearanceCache;
  final String? viewerId;
  final Future<void> Function()? onOpenSettings;

  static Future<String?> open(
    BuildContext context,
    ChatModel chat, {
    Future<void> Function()? onOpenSettings,
    XbPeerAppearanceCache? appearanceCache,
    String? viewerId,
  }) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Navigator.of(context).push(
      _ChatInfoRoute(
        reduceMotion: reduceMotion,
        page: ChatInfoScreen(
          chat: chat,
          appearanceCache: appearanceCache,
          viewerId: viewerId,
          onOpenSettings: onOpenSettings,
        ),
      ),
    );
  }

  static Widget avatarHero(String chatId, Widget avatar) {
    return Hero(
      tag: 'chat_avatar_$chatId',
      createRectTween: (begin, end) => RectTween(begin: begin, end: end),
      flightShuttleBuilder: (_, __, ___, ____, destination) => FittedBox(
        child: Material(
          type: MaterialType.transparency,
          child: (destination.widget as Hero).child,
        ),
      ),
      child: avatar,
    );
  }

  @override
  State<ChatInfoScreen> createState() => _ChatInfoScreenState();
}

Color _chatInfoBackground(BuildContext context) {
  final theme = Theme.of(context);
  return theme.brightness == Brightness.dark &&
          theme.scaffoldBackgroundColor == Colors.black
      ? const Color(0xFF0D0D0F)
      : theme.scaffoldBackgroundColor;
}

class _ChatInfoRoute extends PageRouteBuilder<String> {
  _ChatInfoRoute({required Widget page, required bool reduceMotion})
      : super(
          transitionDuration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 360),
          reverseTransitionDuration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 280),
          pageBuilder: (_, __, ___) => page,
          transitionsBuilder: (context, animation, _, child) => Stack(
            fit: StackFit.expand,
            children: [
              FadeTransition(
                opacity:
                    animation.drive(CurveTween(curve: Curves.easeOutCubic)),
                child: ColoredBox(color: _chatInfoBackground(context)),
              ),
              FadeTransition(
                opacity: animation.drive(
                  CurveTween(
                      curve:
                          const Interval(0.38, 1, curve: Curves.easeOutCubic)),
                ),
                child: child,
              ),
            ],
          ),
        );

  // Hero lays out the route offstage with a synthetic completed animation.
  // Use the real controller to start work after the visible transition.
  Animation<double>? get openingAnimation => controller;
}

class _ChatInfoScreenState extends State<ChatInfoScreen> {
  static const double _toolbarHeight = 56;
  static const double _backButtonSize = 44;

  Animation<double>? _routeAnimation;
  Timer? _historySync;
  bool _startedLoading = false;

  int _selectedTabIndex = 0;
  int? _localChatId;
  bool _loadingChatId = true;
  late bool _canEditCommunity = widget.chat.isChannel &&
      ChannelSettingsAccess.fromApi(widget.chat.raw).canOpen;
  String? _accessToken;

  // Recompute the categories in the subscription when the message data changes.
  // The transition and tab selection reuse the most recent result.
  StreamSubscription<List<Message>>? _messagesSub;
  bool _sharedItemsReady = false;
  List<SharedFileItem> _mediaList = const [];
  List<SharedFileItem> _filesList = const [];
  List<SharedFileItem> _voiceList = const [];
  List<SharedFileItem> _musicList = const [];
  List<SharedLinkItem> _linksList = const [];
  int _sharedItemsGeneration = 0;
  final List<int> _visibleItemsByTab = [18, 30, 30, 30, 30];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startedLoading) return;
    final route = ModalRoute.of(context);
    final animation =
        route is _ChatInfoRoute ? route.openingAnimation : route?.animation;
    if (_routeAnimation != animation) {
      _routeAnimation?.removeStatusListener(_onRouteAnimation);
      _routeAnimation = animation;
      animation?.addStatusListener(_onRouteAnimation);
    }
    if (animation == null || animation.isCompleted) {
      _onRouteAnimation(AnimationStatus.completed);
    }
  }

  void _onRouteAnimation(AnimationStatus status) {
    if (_startedLoading || status != AnimationStatus.completed) return;
    _startedLoading = true;
    _routeAnimation?.removeStatusListener(_onRouteAnimation);
    _routeAnimation = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadData());
    });
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimation);
    _historySync?.cancel();
    _messagesSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final repo = context.read<LocalChatRepository>();
      final id = await repo.getLocalChatId(widget.chat.id);
      final token = await TokenStorage().getAccessToken();
      if (!mounted) return;
      setState(() {
        _localChatId = id;
        _accessToken = token;
        _loadingChatId = false;
      });
      unawaited(_loadCommunityPermissions());

      if (id != null) {
        _subscribeToMessages(repo, id);
        // Не запускаем дешифровку 300 сообщений в тот же кадр,
        // когда первый раз строится локальный контент.
        _historySync = Timer(const Duration(milliseconds: 500), () {
          if (mounted) unawaited(_syncHistoryFromServer(id));
        });
      }
    } catch (e) {
      debugPrint('Error loading chat info data: $e');
      if (mounted) {
        setState(() {
          _loadingChatId = false;
        });
      }
    }
  }

  Future<void> _loadCommunityPermissions() async {
    if (!widget.chat.isGroup && !widget.chat.isChannel) return;
    final apiClient = context.read<ApiClient>();
    final resource = widget.chat.isGroup ? 'groups' : 'channels';
    final communityId =
        widget.chat.id.replaceFirst('group_', '').replaceFirst('channel_', '');
    try {
      final response = await apiClient.get('/$resource/$communityId/');
      final data = response.data;
      if (!mounted || data is! Map) return;
      setState(() {
        _canEditCommunity = widget.chat.isChannel
            ? ChannelSettingsAccess.fromApi(data).canOpen
            : data['is_creator'] == true || data['is_owner'] == true ||
                data['is_admin'] == true;
      });
    } catch (_) {}
  }

  /// Подписка на сообщения чата создаётся ровно один раз.
  /// Раньше watchMessagesForChat() вызывался прямо в build(), из-за чего на
  /// каждый кадр пересоздавался drift-стрим (новый запрос к БД + мигание
  /// ConnectionState.waiting).
  void _subscribeToMessages(LocalChatRepository repo, int localId) {
    _messagesSub?.cancel();
    _messagesSub = repo.watchMessagesForChat(localId).listen((messages) async {
      final generation = ++_sharedItemsGeneration;
      // JSON/ссылки во всей истории разбираем в фоновом isolate.
      final buckets = await compute(_computeSharedItemsInBackground, messages);
      if (!mounted || generation != _sharedItemsGeneration) return;
      setState(() {
        _mediaList = buckets.media;
        _filesList = buckets.files;
        _voiceList = buckets.voice;
        _musicList = buckets.music;
        _linksList = buckets.links;
        _sharedItemsReady = true;
      });
    }, onError: (Object e) {
      debugPrint('Error watching messages for chat info: $e');
      if (mounted) {
        setState(() => _sharedItemsReady = true);
      }
    });
  }

  /// Разбирает сообщения на категории вложений. Чистая функция — вызывается
  /// только при изменении данных, не при перерисовке.
  static _SharedItemsBuckets _computeSharedItemsInBackground(
      List<Message> messages) {
    final List<SharedFileItem> mediaList = [];
    final List<SharedFileItem> filesList = [];
    final List<SharedFileItem> voiceList = [];
    final List<SharedFileItem> musicList = [];
    final List<SharedLinkItem> linksList = [];

    for (final message in messages) {
      // Извлекаем файлы
      final files = _extractFileItemsInBackground(message);
      for (final file in files) {
        final isVoiceMsg = file.messageType == 'voice' ||
            file.messageType == 'video_message' ||
            file.fileName.startsWith('voice_') ||
            file.fileName.endsWith('.wav') ||
            file.fileName.endsWith('.ogg') ||
            file.fileName.endsWith('.amr') ||
            file.mimeType == 'audio/wav' ||
            file.mimeType == 'audio/ogg';

        if (isVoiceMsg) {
          voiceList.add(file);
        } else if (file.mimeType.startsWith('image/') ||
            file.mimeType.startsWith('video/')) {
          mediaList.add(file);
        } else if (file.mimeType.startsWith('audio/') ||
            _isMusicExtensionInBackground(file.fileName)) {
          musicList.add(file);
        } else {
          filesList.add(file);
        }
      }

      // Извлекаем ссылки
      final links = _extractLinksInBackground(message);
      linksList.addAll(links);
    }

    return _SharedItemsBuckets(
      media: mediaList,
      files: filesList,
      voice: voiceList,
      music: musicList,
      links: linksList,
    );
  }

  Future<void> _syncHistoryFromServer(int localId) async {
    try {
      final cryptoService = context.read<CryptoService>();
      final apiClient = context.read<ApiClient>();
      final chatService = ChatService(apiClient: apiClient);
      final localChatRepo = context.read<LocalChatRepository>();

      // Загружаем до 300 сообщений с сервера для извлечения всех вложений
      final response = await chatService.getEncryptedMessages(
        widget.chat.id,
        limit: 300,
        offset: 0,
      );

      if (response != null && mounted) {
        final results = response['results'] as List<dynamic>? ?? [];
        if (results.isEmpty) return;

        final List<MessagesCompanion> companions = [];
        final msgIds = results
            .map((item) => item['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty)
            .toList();

        final existingMessages =
            await localChatRepo.getMessagesByServerIds(msgIds);
        final existingMap = {
          for (final m in existingMessages) m.serverMessageId: m
        };

        for (final item in results) {
          final msgId = item['id']?.toString() ?? '';
          if (msgId.isEmpty) continue;

          final senderId = item['author_username']?.toString() ?? 'unknown';
          final encryptedText = item['encrypted_text']?.toString() ?? '';
          final timestamp =
              _parseDateTime(item['created_at']) ?? DateTime.now();

          String? decrypted;
          if (existingMap.containsKey(msgId)) {
            final existingMsg = existingMap[msgId]!;
            final existingText = existingMsg.textContent;
            if (cryptoService.isEncryptedMessage(existingText) &&
                encryptedText.isNotEmpty) {
              decrypted = await cryptoService.decryptChatMessage(
                  encryptedText, widget.chat.id);
              await Future.delayed(Duration.zero);
            } else {
              decrypted = existingText;
            }
          } else if (encryptedText.isNotEmpty) {
            decrypted = await cryptoService.decryptChatMessage(
                encryptedText, widget.chat.id);
            await Future.delayed(Duration.zero);
          }

          final fileInfoJson =
              _parseFileInfo(Map<String, dynamic>.from(item), decrypted);
          final messageType = item['message_type']?.toString();
          final messageId = item['message_id']?.toString();
          final completionStatusVal = item['completion_status'] != null
              ? jsonEncode(item['completion_status'])
              : null;
          final votesByOptionVal = item['votes_by_option'] != null
              ? jsonEncode(item['votes_by_option'])
              : null;

          final previousMetadata = xbTodoMap(existingMap[msgId]?.messageData);
          final author = xbMessagePerson(item);
          if (author?['name_emojis'] is List)
            previousMetadata['_server_name_author'] = author;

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
              messageData: previousMetadata.isEmpty
                  ? const Value.absent()
                  : Value(jsonEncode(previousMetadata)),
            ),
          );
        }

        if (companions.isNotEmpty) {
          await localChatRepo.saveMessagesBatch(companions);
        }
      }
    } catch (e) {
      debugPrint('Error syncing history from server: $e');
    }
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
        color: context.xaneoOverlay(0.08),
        border: Border.all(
          color: context.xaneoOverlay(0.12),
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
    required String url,
    required String fileName,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    await ChatActionSheet.show(context, actions: [
      ChatSheetAction(
        icon: Icons.download_rounded,
        title: l10n.downloadVersion,
        onSelected: () => _downloadFile(context, url, fileName),
      ),
      ChatSheetAction(
        icon: Icons.link_rounded,
        title: l10n.copy,
        onSelected: () => Clipboard.setData(ClipboardData(text: url)),
      ),
    ]);
  }

  void _openMediaViewer(BuildContext context, String url, bool isVideo,
      {SharedFileItem? item}) {
    String senderName = widget.chat.name;
    Map? senderPerson;
    String dateStr = '';
    if (item != null) {
      final timeStr =
          '${item.timestamp.hour.toString().padLeft(2, '0')}:${item.timestamp.minute.toString().padLeft(2, '0')}';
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
      dateStr =
          '${item.timestamp.day} ${months[item.timestamp.month - 1]} • $timeStr';

      final currentUser = context.read<AuthProvider>().user;
      final isMe = currentUser != null &&
          (item.senderId == currentUser.username ||
              item.senderId == currentUser.id.toString() ||
              item.senderId == 'me');
      final myName =
          (currentUser?.firstName != null && currentUser!.firstName!.isNotEmpty)
              ? currentUser.firstName!
              : (AppLocalizations.of(context)?.vy_0101 ?? 'Fallback');
      final otherFirstName = widget.chat.otherUser?['first_name']?.toString() ??
          widget.chat.otherUser?['firstName']?.toString() ??
          widget.chat.otherUser?['name']?.toString();
      final otherName = (otherFirstName != null && otherFirstName.isNotEmpty)
          ? otherFirstName
          : widget.chat.name;

      if (isMe || widget.chat.isFavorites) {
        senderName = myName;
        if (currentUser != null) {
          senderPerson = {
            'id': currentUser.id,
            'name_emojis': currentUser.nameEmojis
          };
        }
      } else if (widget.chat.isPersonal) {
        senderName = otherName;
        senderPerson = widget.chat.otherUser;
      } else {
        senderName =
            item.senderId.isNotEmpty ? item.senderId : widget.chat.name;
        senderPerson = item.senderPerson;
      }
    }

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
              Center(
                child: isVideo
                    ? FullScreenVideoPlayer(
                        videoUrl: url, jwtToken: _accessToken)
                    : InteractiveViewer(
                        minScale: 0.5,
                        maxScale: 4.0,
                        child: Hero(
                          tag: url,
                          child: Image.network(
                            url,
                            headers: _accessToken != null
                                ? {'Authorization': 'Bearer $_accessToken'}
                                : null,
                            fit: BoxFit.contain,
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return const Center(
                                child: CircularProgressIndicator(
                                    color: Colors.white),
                              );
                            },
                            errorBuilder: (context, error, stackTrace) {
                              debugPrint(
                                  'FULLSCREEN IMAGE LOAD ERROR: ${error.runtimeType}');
                              return Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.broken_image,
                                        color: Colors.white54, size: 64),
                                    SizedBox(height: 16),
                                    Text(
                                        (AppLocalizations.of(context)
                                                ?.neUdalosZagruzitIzobrazhenie_3fa0 ??
                                            'Fallback'),
                                        style:
                                            TextStyle(color: Colors.white54)),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
              ),
              FadeTransition(
                opacity: animation,
                child: Stack(
                  children: [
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
                    Positioned(
                      top: MediaQuery.paddingOf(context).top + 16,
                      right: 16,
                      child: _buildDroplet(
                        isCircle: true,
                        onTap: item == null
                            ? null
                            : () => _showMediaActions(
                                  context,
                                  url: url,
                                  fileName: item.fileName,
                                ),
                        child: const Icon(Icons.more_vert,
                            color: Colors.white, size: 22),
                      ),
                    ),
                    if (item != null && dateStr.isNotEmpty)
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
                                XbDisplayName(
                                  senderName,
                                  dio: context.read<ApiClient?>()?.dio,
                                  person: senderPerson,
                                  style: TextStyle(
                                      color: context.xaneoTextPrimary,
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

  Future<void> _downloadFile(
      BuildContext context, String url, String fileName) async {
    try {
      CustomToast.show(
        context,
        '${AppLocalizations.of(context)?.zagruzkaFayla_f817 ?? 'Downloading file'} $fileName',
        duration: const Duration(seconds: 1),
      );

      Directory? dir;
      if (Platform.isAndroid) {
        dir = Directory('/storage/emulated/0/Download/Xaneo');
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
      } else {
        dir = await getDownloadsDirectory();
        if (dir != null) {
          dir = Directory('${dir.path}/Xaneo');
          if (!await dir.exists()) {
            await dir.create(recursive: true);
          }
        } else {
          dir = await getApplicationDocumentsDirectory();
        }
      }

      final savePath = '${dir!.path}/$fileName';
      final dio = Dio();
      if (_accessToken != null) {
        dio.options.headers['Authorization'] = 'Bearer $_accessToken';
      }
      await dio.download(url, savePath);

      if (context.mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.faylZagruzhenIPrikreplen_dc24 ?? 'File saved'}: $savePath',
          type: ToastType.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.oshibkaSkachivaniyaFayla_34ac ?? 'Download error'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return null;
  }

  String? _parseFileInfo(Map<String, dynamic> item, String? decrypted) {
    if ((item['message_type'] == 'call' || item['type'] == 'call') &&
        item['message_data'] != null) {
      return jsonEncode(item['message_data']);
    }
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
                parsed['type'] == 'voice' ||
                parsed['type'] == 'video_message') &&
            parsed['file_id'] != null &&
            parsed['file_id'].toString().isNotEmpty) {
          final payload =
              audioPayloadWithMetadata(Map<String, dynamic>.from(parsed), item);
          return jsonEncode(payload);
        }
      } catch (_) {}
    }

    final imagesList = item['images'];
    if (imagesList is List && imagesList.isNotEmpty) {
      final List<Map<String, dynamic>> files = [];
      for (final img in imagesList) {
        if (img is Map) {
          final fId = img['file_id']?.toString();
          if (fId != null && fId.isNotEmpty) {
            final fName = img['name']?.toString() ??
                img['file_name']?.toString() ??
                'file';
            final fSize = img['size'] as int? ?? img['file_size'] as int? ?? 0;
            final fType = img['mime_type']?.toString() ??
                img['file_type']?.toString() ??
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
              'mime_type': fType,
              'file_url': fUrl,
              'blur_hash': img['blur_hash']?.toString(),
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
    }

    final fileId =
        item['attached_file_id']?.toString() ?? item['file_id']?.toString();
    if (fileId != null && fileId.isNotEmpty) {
      final fileName = item['attached_file_name']?.toString() ??
          item['file_name']?.toString() ??
          'file';
      final fileSize =
          item['attached_file_size'] as int? ?? item['file_size'] as int? ?? 0;
      final fileType = item['attached_file_type']?.toString() ??
          item['mime_type']?.toString() ??
          'application/octet-stream';
      String fileUrlSuffix = item['attached_file_url']?.toString() ??
          item['file_url']?.toString() ??
          '';
      if (fileUrlSuffix.isEmpty) {
        fileUrlSuffix = '/api/files/download/$fileId/';
      }
      return jsonEncode(audioPayloadWithMetadata({
        'file_id': fileId,
        'file_name': fileName,
        'file_size': fileSize,
        'mime_type': fileType,
        'file_url': fileUrlSuffix,
        if (item['waveform'] is List) 'waveform': item['waveform'],
      }, item));
    }

    return null;
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final profile = chat.isFavorites ? null : chat.otherUser;
    final username = profile?['username']?.toString();
    final phone = profile?['phone']?.toString();
    final bio =
        (profile?['bio'] ?? profile?['description'] ?? profile?['about'])
            ?.toString();
    final loadingShared =
        _loadingChatId || (_localChatId != null && !_sharedItemsReady);
    final hasDetails = [username, phone, bio].any(
      (value) => value != null && value.isNotEmpty,
    );

    final strings = AppLocalizations.of(context);
    final tabs = [
      (title: strings?.media_c247 ?? 'Media', count: _mediaList.length),
      (title: strings?.fayly_200c ?? 'Files', count: _filesList.length),
      (title: strings?.golos_2d89 ?? 'Voice', count: _voiceList.length),
      (title: strings?.muzyka_0660 ?? 'Music', count: _musicList.length),
      (title: strings?.ssylki_9f58 ?? 'Links', count: _linksList.length),
    ];

    final tablet = TabletLayout.fits(MediaQuery.sizeOf(context));
    final header = _buildProfileHeader(context);
    final details =
        hasDetails ? _buildDetailsSection(username, phone, bio) : null;
    final shared = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildSharedMediaTabsHeader(tabs),
        const SizedBox(height: 8),
        if (loadingShared)
          Padding(
            padding: EdgeInsets.symmetric(vertical: tablet ? 24 : 0),
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.xaneoTextMuted,
                ),
              ),
            ),
          )
        else if (_localChatId == null)
          _buildEmptyPlaceholder(
            Icons.cloud_off_rounded,
            strings?.netDannyh_dee9 ?? 'No data',
            strings?.istoriyaSoobscheniyPustaIliChat_2d07 ??
                'This chat has no local history.',
          )
        else
          _buildTabContentWithData(
            _selectedTabIndex,
            _mediaList,
            _filesList,
            _voiceList,
            _musicList,
            _linksList,
            tablet: tablet,
          ),
      ],
    );

    return Scaffold(
      backgroundColor: _chatInfoBackground(context),
      extendBodyBehindAppBar: !tablet,
      appBar: AppBar(
        title: tablet && chat.isPersonal
            ? Text(strings?.profile ?? 'Profile')
            : null,
        centerTitle: false,
        automaticallyImplyLeading: false,
        toolbarHeight: _toolbarHeight,
        forceMaterialTransparency: true,
        leadingWidth: 56,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: ChatGlassSurface(
              radius: _backButtonSize / 2,
              child: SizedBox.square(
                dimension: _backButtonSize,
                child: IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const BackButtonIcon(),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                ),
              ),
            ),
          ),
        ),
        actions: [
          if (_canEditCommunity && widget.onOpenSettings != null)
            IconButton(
              tooltip: _settingsLabel(context),
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings,
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        top: tablet,
        child: tablet
            ? LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1152),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 20, 28, 24),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: (constraints.maxWidth * .31)
                                .clamp(240.0, 320.0),
                            child: _buildInfoPanel(
                              context,
                              ListView(
                                primary: false,
                                shrinkWrap: true,
                                padding: const EdgeInsets.all(20),
                                children: [
                                  header,
                                  if (details != null) ...[
                                    const SizedBox(height: 20),
                                    details,
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: _buildInfoPanel(
                              context,
                              ListView(
                                primary: false,
                                padding: const EdgeInsets.all(20),
                                children: [shared],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  MediaQuery.paddingOf(context).top +
                      (_toolbarHeight + _backButtonSize) / 2,
                  20,
                  24,
                ),
                children: [
                  header,
                  const SizedBox(height: 24),
                  if (details != null) ...[
                    details,
                    const SizedBox(height: 24),
                  ],
                  shared,
                ],
              ),
      ),
    );
  }

  Widget _buildInfoPanel(BuildContext context, Widget child) {
    return Material(
      color: context.xaneoSurface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: context.xaneoDivider),
        borderRadius: BorderRadius.circular(context.xaneoRadius(24)),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  String _settingsLabel(BuildContext context) =>
      CommunitySettingsLocalizations.of(context).text(
        widget.chat.isGroup
            ? 'messenger.editChat.settingsGroup'
            : 'messenger.editChat.settingsChannel',
      );

  Future<void> _openSettings() async {
    final action = widget.onOpenSettings;
    final transition = ModalRoute.of(context)?.completed;
    Navigator.of(context).pop();
    await transition;
    await action?.call();
  }

  Widget _buildProfileHeader(BuildContext context) {
    final chat = widget.chat;
    final xbDio = context.read<ApiClient?>()?.dio;
    final xbPeer = chat.isPersonal ? xbPeerId(chat.otherUser) : null;
    final name = localizedChatName(context, chat);
    const avatarSize = 96.0;
    return Column(
      children: [
        SizedBox(
          height: avatarSize,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (xbPeer != null && xbDio != null)
                Positioned.fill(
                  left: 44,
                  right: 44,
                  child: XbPeerDecoration(
                    dio: xbDio,
                    userId: xbPeer,
                    viewerId: widget.viewerId,
                    cache: widget.appearanceCache,
                    cover: true,
                  ),
                ),
              Align(
                alignment: Alignment.center,
                child: ChatInfoScreen.avatarHero(
                  chat.id,
                  AvatarWidget(
                    avatar: chat.avatar,
                    avatarGradient: chat.avatarGradient,
                    hasAvatar: chat.avatar?.trim().isNotEmpty == true,
                    username: name,
                    size: avatarSize,
                    icon: chat.isFavorites
                        ? FontAwesomeIcons.solidBookmark
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        XbDisplayName(
          name,
          dio: xbDio,
          person: chat.isPersonal ? chat.otherUser : null,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.xaneoTextPrimary,
            fontSize: 23,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        _buildStatusWidget(),
      ],
    );
  }

  Widget _buildSharedMediaTabsHeader(
    List<({String title, int count})> tabs,
  ) {
    final foreground = context.xaneoTextPrimary;
    final secondary = context.xaneoTextSecondary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            AppLocalizations.of(context)?.obschieMaterialy_11e4 ??
                'Shared media',
            style: TextStyle(
              color: secondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        DefaultTabController(
          length: tabs.length,
          initialIndex: _selectedTabIndex,
          animationDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          child: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 10),
            labelColor: foreground,
            unselectedLabelColor: secondary,
            labelStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            indicator: UnderlineTabIndicator(
              borderSide: BorderSide(color: foreground, width: 2),
            ),
            indicatorSize: TabBarIndicatorSize.label,
            dividerColor: context.xaneoDivider,
            onTap: (index) {
              if (index != _selectedTabIndex) {
                setState(() => _selectedTabIndex = index);
              }
            },
            tabs: [
              for (final tab in tabs)
                Tab(
                  height: 44,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tab.title),
                      if (tab.count > 0) ...[
                        const SizedBox(width: 5),
                        Text(
                          '${tab.count}',
                          style: TextStyle(color: secondary, fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabContentWithData(
    int index,
    List<SharedFileItem> mediaList,
    List<SharedFileItem> filesList,
    List<SharedFileItem> voiceList,
    List<SharedFileItem> musicList,
    List<SharedLinkItem> linksList, {
    required bool tablet,
  }) {
    final visibleCount = _visibleItemsByTab[index];
    switch (index) {
      case 0:
        return _buildPaginatedTab(
          _buildMediaGrid(mediaList.take(visibleCount).toList(),
              tablet: tablet),
          shown: visibleCount,
          total: mediaList.length,
          tabIndex: index,
        );
      case 1:
        return _buildPaginatedTab(
          _buildFilesList(filesList.take(visibleCount).toList()),
          shown: visibleCount,
          total: filesList.length,
          tabIndex: index,
        );
      case 2:
        return _buildPaginatedTab(
          _buildVoiceAndVideoList(voiceList.take(visibleCount).toList()),
          shown: visibleCount,
          total: voiceList.length,
          tabIndex: index,
        );
      case 3:
        return _buildPaginatedTab(
          _buildMusicList(musicList.take(visibleCount).toList(), musicList),
          shown: visibleCount,
          total: musicList.length,
          tabIndex: index,
        );
      case 4:
        return _buildPaginatedTab(
          _buildLinksList(linksList.take(visibleCount).toList()),
          shown: visibleCount,
          total: linksList.length,
          tabIndex: index,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildPaginatedTab(
    Widget content, {
    required int shown,
    required int total,
    required int tabIndex,
  }) {
    if (shown >= total) return content;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        content,
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: TextButton.icon(
            onPressed: () {
              setState(() => _visibleItemsByTab[tabIndex] += 30);
            },
            icon: const Icon(Icons.expand_more_rounded),
            label: Text(
              '${RuntimeTranslations.instance.resolveByText("Показать ещё")} (${total - shown})',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMediaGrid(List<SharedFileItem> items, {required bool tablet}) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        Icons.image_rounded,
        (AppLocalizations.of(context)?.netMediafaylov_08d2 ?? 'Fallback'),
        (AppLocalizations.of(context)?.zdesBudutOtobrazhatsyaObschieFoto_9bc7 ??
            'Fallback'),
      );
    }

    return GridView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: tablet
          ? const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 156,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            )
          : const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isVideo = item.mimeType.startsWith('video/');
        final fileUrl = _getAbsoluteUrl(item.fileUrl);

        return GestureDetector(
          onTap: () => _openMediaViewer(context, fileUrl, isVideo, item: item),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              color: context.xaneoOverlay(0.04),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isVideo)
                    Center(
                      child: Icon(
                        Icons.videocam_rounded,
                        color: context.xaneoDivider,
                        size: 28,
                      ),
                    )
                  else
                    Image.network(
                      fileUrl,
                      headers: _accessToken != null
                          ? {'Authorization': 'Bearer $_accessToken'}
                          : null,
                      fit: BoxFit.cover,
                      cacheWidth: 320,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (context, error, stackTrace) {
                        return Center(
                          child: Icon(
                            Icons.image_rounded,
                            color: context.xaneoDivider,
                            size: 28,
                          ),
                        );
                      },
                    ),
                  if (isVideo)
                    Container(
                      color: Colors.black26,
                      child: Center(
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          color: context.xaneoTextPrimary,
                          size: 28,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFilesList(List<SharedFileItem> items) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        Icons.description_rounded,
        (AppLocalizations.of(context)?.netFaylov_e95e ?? 'Fallback'),
        (AppLocalizations.of(context)
                ?.zdesBudutOtobrazhatsyaOtpravlennyeFayly_f62c ??
            'Fallback'),
      );
    }

    return _buildMaterialList(items, (context, item) {
      return _SharedMaterialRow(
        leading: Icon(
          Icons.insert_drive_file_outlined,
          size: 21,
          color: context.xaneoTextSecondary,
        ),
        title: item.fileName,
        subtitle: _fileDetails(item),
        trailing: IconButton(
          tooltip: AppLocalizations.of(context)?.downloadVersion ?? 'Download',
          icon: const Icon(Icons.download_outlined, size: 21),
          onPressed: () => _downloadFile(
            context,
            _getAbsoluteUrl(item.fileUrl),
            item.fileName,
          ),
        ),
      );
    });
  }

  Widget _buildVoiceAndVideoList(List<SharedFileItem> items) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        Icons.mic_rounded,
        (AppLocalizations.of(context)?.netGolosovyhSoobscheniy_2427 ??
            'Fallback'),
        (AppLocalizations.of(context)?.zdesBudutOtobrazhatsyaGolosovyeI_0a73 ??
            'Fallback'),
      );
    }

    return _buildMaterialList(items, (context, item) {
      final url = _getAbsoluteUrl(item.fileUrl);
      final playback = context.select((PlaybackProvider player) {
        final current = player.currentAudioUrl == url;
        return (
          current: current,
          playing: current && player.isPlaying,
          loading: current && player.isLoading,
          position: current ? player.position : Duration.zero,
          duration: current && player.duration > Duration.zero
              ? player.duration
              : item.duration,
        );
      });
      final strings = AppLocalizations.of(context);
      final title = item.messageType == 'video_message'
          ? (strings?.videosoobschenie_2951 ?? 'Video message')
          : (strings?.golosovoeSoobschenie_33d5 ?? 'Voice message');
      final sender = _voiceSender(context, item);
      final openMessage = item.serverMessageId;
      final duration = playback.duration;
      final position = playback.position;
      final progress = duration.inMilliseconds > 0
          ? (position.inMilliseconds / duration.inMilliseconds)
              .clamp(0.0, 1.0)
              .toDouble()
          : 0.0;
      final accent = context.isDarkTheme
          ? const Color(0xFF91B6A6)
          : const Color(0xFF426B59);
      final trackColor = context.xaneoOverlay(0.24);

      return _SharedMaterialRow(
        leading: _SharedPlaybackButton(
          playing: playback.playing,
          loading: playback.loading,
          onPressed: () => context.read<PlaybackProvider>().play(
                url,
                title,
                _formatDate(item.timestamp),
                mimeType: item.mimeType,
                duration: item.duration > Duration.zero ? item.duration : null,
              ),
        ),
        title: item.messageType == 'video_message' ? title : sender ?? title,
        subtitle: _fileDetails(item),
        extra: item.waveform.isNotEmpty
            ? SizedBox(
                height: 14,
                child: VoiceWaveformSlider(
                  key: ObjectKey(item.waveform),
                  position: position,
                  duration: duration,
                  isActive: playback.current && duration > Duration.zero,
                  onSeek: context.read<PlaybackProvider>().seek,
                  activeColor: playback.current ? accent : trackColor,
                  inactiveColor: trackColor,
                  waveformData: item.waveform,
                ),
              )
            : duration > Duration.zero
                ? LinearProgressIndicator(
                    value: progress,
                    minHeight: 2,
                    color: accent,
                    backgroundColor: trackColor,
                  )
                : null,
        onTextTap: openMessage == null
            ? null
            : () => Navigator.of(context).pop(openMessage),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (duration > Duration.zero) _SharedMaterialDuration(duration),
            if (openMessage != null)
              IconButton(
                tooltip: RuntimeTranslations.instance
                    .resolveByText('Перейти к сообщению'),
                icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                onPressed: () => Navigator.of(context).pop(openMessage),
              ),
          ],
        ),
      );
    });
  }

  String? _voiceSender(BuildContext context, SharedFileItem item) {
    final user = context.read<AuthProvider?>()?.user;
    if (widget.chat.isFavorites ||
        item.senderId == 'me' ||
        item.senderId == user?.username ||
        item.senderId == user?.id.toString()) {
      return AppLocalizations.of(context)?.vy_0101 ?? 'You';
    }
    final profile = item.senderPerson ??
        (widget.chat.isPersonal ? widget.chat.otherUser : null);
    final name = (profile?['first_name'] ??
            profile?['firstName'] ??
            profile?['name'] ??
            profile?['username'])
        ?.toString()
        .trim();
    if (name != null && name.isNotEmpty) return name;
    if (widget.chat.isPersonal) return localizedChatName(context, widget.chat);
    if (item.senderId.trim().isEmpty || int.tryParse(item.senderId) != null)
      return null;
    return item.senderId;
  }

  String _fileDetails(SharedFileItem item) {
    final date = _formatDate(item.timestamp);
    return item.fileSize > 0 ? '${_formatBytes(item.fileSize)} · $date' : date;
  }

  Widget _buildMaterialList(
    List<SharedFileItem> items,
    Widget Function(BuildContext, SharedFileItem) row,
  ) {
    return ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (context, _) => Divider(
        height: 1,
        indent: _SharedMaterialRow.textInset,
        color: context.xaneoDivider,
      ),
      itemBuilder: (_, index) => Builder(
        builder: (context) => row(context, items[index]),
      ),
    );
  }

  Widget _buildLinksList(List<SharedLinkItem> items) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        Icons.link_rounded,
        (AppLocalizations.of(context)?.netSsylok_b0ec ?? 'Fallback'),
        (AppLocalizations.of(context)
                ?.zdesBudutOtobrazhatsyaObschieSsylki_6b61 ??
            'Fallback'),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        final dateStr = _formatDate(item.timestamp);

        return Container(
          decoration: BoxDecoration(
            color: context.xaneoOverlay(0.02),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: context.xaneoOverlay(0.04),
              width: 1,
            ),
          ),
          child: ListTile(
            leading: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.xaneoOverlay(0.05),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.link_rounded,
                color: Color(0xFF60A5FA),
                size: 20,
              ),
            ),
            title: Text(
              item.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Color(0xFF60A5FA),
                fontSize: 14,
                fontWeight: FontWeight.w500,
                decoration: TextDecoration.underline,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.text.trim() != item.url.trim()) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.xaneoTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  dateStr,
                  style: TextStyle(
                    color: context.xaneoTextMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            onTap: () {
              Clipboard.setData(ClipboardData(text: item.url));
              CustomToast.show(
                context,
                (AppLocalizations.of(context)?.ssylkaSkopirovanaVBufer_c16e ??
                    'Fallback'),
                type: ToastType.success,
                duration: const Duration(seconds: 1),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildMusicList(
    List<SharedFileItem> items,
    List<SharedFileItem> allTracks,
  ) {
    if (items.isEmpty) {
      return _buildEmptyPlaceholder(
        Icons.music_note_rounded,
        (AppLocalizations.of(context)?.netMuzyki_1ca3 ?? 'Fallback'),
        (AppLocalizations.of(context)
                ?.zdesBudutOtobrazhatsyaOtpravlennyeTreki_ea23 ??
            'Fallback'),
      );
    }

    final queue = [
      for (final track in allTracks)
        PlaybackItem(
          url: _getAbsoluteUrl(track.fileUrl),
          title: track.trackTitle ?? track.fileName,
          subtitle: track.artist ?? _fileDetails(track),
          mimeType: track.mimeType,
          duration: track.duration > Duration.zero ? track.duration : null,
          artUri: track.coverUrl == null
              ? null
              : Uri.tryParse(AppConfig.formatImageUrl(track.coverUrl) ?? ''),
        ),
    ];
    return _buildMaterialList(items, (context, item) {
      final url = _getAbsoluteUrl(item.fileUrl);
      final playback = context.select((PlaybackProvider player) {
        final current = player.currentAudioUrl == url;
        return (
          playing: current && player.isPlaying,
          loading: current && player.isLoading,
          duration: current && player.duration > Duration.zero
              ? player.duration
              : item.duration,
          artwork: current ? player.currentArtUri : null,
        );
      });
      final cover = AppConfig.formatImageUrl(item.coverUrl);
      final artwork =
          playback.artwork ?? (cover == null ? null : Uri.tryParse(cover));
      final title = item.trackTitle ?? item.fileName;
      final artist = item.artist ?? _fileDetails(item);
      return _SharedMaterialRow(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox.square(
            dimension: 36,
            child: TrackArtwork(
              uri: artwork,
              fallback: ColoredBox(
                color: context.xaneoOverlay(0.06),
                child: Icon(Icons.music_note_outlined,
                    color: context.xaneoTextSecondary, size: 18),
              ),
            ),
          ),
        ),
        title: title,
        subtitle: artist,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _SharedPlaybackButton(
              playing: playback.playing,
              loading: playback.loading,
              onPressed: () =>
                  context.read<PlaybackProvider>().playFromPlaylist(
                        queue,
                        selectedUrl: url,
                      ),
            ),
            if (playback.duration > Duration.zero)
              _SharedMaterialDuration(playback.duration),
          ],
        ),
      );
    });
  }

  Widget _buildEmptyPlaceholder(IconData icon, String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.xaneoOverlay(0.01),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: context.xaneoOverlay(0.02),
          width: 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: context.xaneoOverlay(0.03),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: context.xaneoOverlay(0.18),
              size: 24,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: context.xaneoTextSecondary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.xaneoOverlay(0.35),
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }

  String _getAbsoluteUrl(String fileUrlSuffix) {
    if (fileUrlSuffix.isEmpty) return '';
    if (fileUrlSuffix.startsWith('http')) {
      final token = _accessToken;
      return '$fileUrlSuffix${token != null ? (fileUrlSuffix.contains('?') ? "&token=$token" : "?token=$token") : ""}';
    }

    final uri = Uri.parse(AppConfig.apiBaseUrl);
    final hostUrl =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ":${uri.port}" : ""}';
    final prefix = fileUrlSuffix.startsWith('/') ? '' : '/';
    final token = _accessToken;

    return '$hostUrl$prefix$fileUrlSuffix${token != null ? "?token=$token" : ""}';
  }

  static List<SharedFileItem> _extractFileItemsInBackground(Message message) {
    if (message.fileUrl == null || message.fileUrl!.isEmpty) return [];
    try {
      final parsed = jsonDecode(message.fileUrl!);
      if (parsed is! Map) return [];
      final author = xbTodoMap(message.messageData)['_server_name_author'];
      final senderPerson =
          author is Map ? Map<String, dynamic>.from(author) : null;

      final items = parsed['type'] == 'collage' ? parsed['files'] : [parsed];
      if (items is! List) return [];
      final files = <SharedFileItem>[];
      for (final raw in items.whereType<Map>()) {
        final map = Map<String, dynamic>.from(raw);
        final fileId = map['file_id']?.toString() ?? '';
        final fileName = map['file_name']?.toString() ?? 'file';
        final mimeType =
            map['mime_type']?.toString() ?? 'application/octet-stream';
        final url = map['file_url']?.toString() ?? '';
        final messageType = map['type']?.toString() ?? message.messageType;
        final isAudio = mimeType.startsWith('audio/') ||
            _isMusicExtensionInBackground(fileName);
        final duration =
            isAudio || messageType == 'voice' || messageType == 'video_message'
                ? audioTrackDuration(map)
                : 0;
        final artist = isAudio ? audioTrackArtist(map, fileName) : '';
        files.add(SharedFileItem(
          fileId: fileId,
          fileName: fileName,
          fileSize: map['file_size'] as int? ?? 0,
          mimeType: mimeType,
          fileUrl: url.isNotEmpty || fileId.isEmpty
              ? url
              : '/api/files/download/$fileId/',
          timestamp: message.timestamp,
          senderId: message.senderId,
          senderPerson: senderPerson,
          messageType: messageType,
          serverMessageId: message.serverMessageId,
          duration: duration > 0 ? Duration(seconds: duration) : Duration.zero,
          waveform: _readWaveform(map['waveform']),
          trackTitle: isAudio ? audioTrackTitle(map, fileName) : null,
          artist: artist.isNotEmpty ? artist : null,
          coverUrl: isAudio ? audioTrackCoverUri(map) : null,
        ));
      }
      return files;
    } catch (_) {
      return [];
    }
  }

  static List<double> _readWaveform(Object? raw) {
    if (raw is! List) return const [];
    final samples = raw
        .whereType<num>()
        .where((value) => value.isFinite && value >= 0)
        .toList();
    if (samples.isEmpty) return const [];
    final peak = samples.fold<num>(
        1, (largest, value) => value > largest ? value : largest);
    final count = samples.length.clamp(1, 512);
    return List.generate(count, (index) {
      final sample = samples[index * samples.length ~/ count];
      return (sample / peak).toDouble();
    });
  }

  static List<SharedLinkItem> _extractLinksInBackground(Message message) {
    if (message.textContent.isEmpty) return [];
    if (message.textContent.trim().startsWith('{')) return [];

    final matches = findMessageLinks(message.textContent);
    if (matches.isEmpty) return [];

    return matches.map((match) {
      return SharedLinkItem(
        url: match.uri.toString(),
        text: message.textContent,
        timestamp: message.timestamp,
        senderId: message.senderId,
      );
    }).toList();
  }

  static bool _isMusicExtensionInBackground(String filename) {
    final lower = filename.toLowerCase();
    return lower.endsWith('.mp3') ||
        lower.endsWith('.wav') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.flac') ||
        lower.endsWith('.aac') ||
        lower.endsWith('.wma') ||
        lower.endsWith('.ogg');
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    double d = bytes.toDouble();
    while (d >= 1024 && i < suffixes.length - 1) {
      d /= 1024;
      i++;
    }
    return '${d.toStringAsFixed(1)} ${suffixes[i]}';
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month.${date.year}';
  }

  /// Возвращает статус (в сети, был в сети, участников, бот, избранное)
  Widget _buildStatusWidget() {
    final chat = widget.chat;
    String text = '';
    Color textColor = context.xaneoTextSecondary;
    IconData? icon;

    if (chat.isFavorites) {
      // Статус для "Избранного" не отображается
    } else if (_isDeleted()) {
      text =
          (AppLocalizations.of(context)?.udalennyyAkkaunt_ce47 ?? 'Fallback');
      textColor = context.xaneoTextMuted;
    } else if (chat.isPersonal) {
      if (_isBot()) {
        text = (AppLocalizations.of(context)?.bot_2712 ?? 'Fallback');
        textColor = const Color(0xFF60A5FA); // Blue
        icon = Icons.android_rounded;
      } else {
        text = _formatUserStatus(chat.otherUser);
        if (text == (AppLocalizations.of(context)?.vSeti_d902 ?? 'Fallback')) {
          textColor = const Color(0xFF4ADE80); // Green
        }
      }
    } else if (chat.isGroup) {
      final rawMem = chat.otherUser?['members_count'];
      final membersCount = rawMem is int
          ? rawMem
          : (rawMem is num
              ? rawMem.toInt()
              : int.tryParse(rawMem?.toString() ?? '') ?? 0);
      final rawOnline = chat.otherUser?['online_count'];
      final onlineCount = rawOnline is int
          ? rawOnline
          : (rawOnline is num
              ? rawOnline.toInt()
              : int.tryParse(rawOnline?.toString() ?? '') ?? 0);
      text = _pluralizeParticipants(membersCount);
      if (onlineCount > 0) {
        text +=
            ' • $onlineCount ${AppLocalizations.of(context)?.online ?? 'online'}';
      }
      textColor = context.xaneoTextMuted;
      icon = Icons.people_alt_rounded;
    } else if (chat.isChannel) {
      final rawSub = chat.otherUser?['subscribers_count'];
      final subscribersCount = rawSub is int
          ? rawSub
          : (rawSub is num
              ? rawSub.toInt()
              : int.tryParse(rawSub?.toString() ?? '') ?? 0);
      text = _formatSubscribers(subscribersCount);
      textColor = context.xaneoTextMuted;
      icon = Icons.campaign_rounded;
    }

    if (text.isEmpty) return const SizedBox.shrink();

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 14, color: textColor),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: textColor, fontSize: 13),
          ),
        ),
      ],
    );
  }

  /// Раздел подробностей (телефон, о себе, юзернейм)
  Widget _buildDetailsSection(String? username, String? phone, String? bio) {
    final hasBio = bio != null && bio.isNotEmpty;
    final hasPhone = phone != null && phone.isNotEmpty;
    final hasUsername = username != null && username.isNotEmpty;

    if (!hasBio && !hasPhone && !hasUsername) {
      return const SizedBox.shrink();
    }

    return Container(
      decoration: BoxDecoration(
        color: context.xaneoOverlay(0.02),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: context.xaneoOverlay(0.03),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          if (hasBio) ...[
            _buildInfoTile(
              icon: Icons.info_outline_rounded,
              value: bio,
              label: widget.chat.isGroup || widget.chat.isChannel
                  ? (AppLocalizations.of(context)?.opisanie_38ca ?? 'Fallback')
                  : (AppLocalizations.of(context)?.oSebe_0b3b ?? 'Fallback'),
            ),
            if (hasPhone || hasUsername) _buildDivider(),
          ],
          if (hasPhone) ...[
            _buildInfoTile(
              icon: Icons.phone_outlined,
              value: phone,
              label:
                  (AppLocalizations.of(context)?.mobilnyy_5ac7 ?? 'Fallback'),
            ),
            if (hasUsername) _buildDivider(),
          ],
          if (hasUsername) ...[
            _buildInfoTile(
              icon: Icons.alternate_email_rounded,
              value: username.startsWith('@') ? username : '@$username',
              label: (AppLocalizations.of(context)?.imyaPolzovatelya_6fd4 ??
                  'Fallback'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      color: context.xaneoOverlay(0.04),
      height: 1,
      indent: 52,
    );
  }

  Widget _buildInfoTile({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Clipboard.setData(ClipboardData(text: value));
          CustomToast.show(
            context,
            '${AppLocalizations.of(context)?.copied ?? 'Copied'}: "$value"',
            type: ToastType.success,
            duration: const Duration(seconds: 1),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.xaneoOverlay(0.04),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: context.xaneoTextSecondary, size: 18),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        color: context.xaneoTextPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      style: TextStyle(
                        color: context.xaneoTextMuted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Icon(
                  Icons.copy_rounded,
                  color: context.xaneoOverlay(0.2),
                  size: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isBot() {
    final otherUser = widget.chat.otherUser;
    if (otherUser == null) return false;
    final isBotVal = otherUser['is_bot'];
    if (isBotVal is bool) return isBotVal;
    if (isBotVal is String) return isBotVal.toLowerCase() == 'true';
    final username = otherUser['username']?.toString() ?? '';
    return username.toLowerCase().endsWith('bot');
  }

  bool _isDeleted() {
    final otherUser = widget.chat.otherUser;
    if (otherUser == null) return false;
    final isDeletedVal = otherUser['is_deleted'];
    if (isDeletedVal is bool) return isDeletedVal;
    if (isDeletedVal is String) return isDeletedVal.toLowerCase() == 'true';
    return false;
  }

  String _formatUserStatus(Map<String, dynamic>? otherUser) {
    if (otherUser == null)
      return (AppLocalizations.of(context)?.bylANedavno_168d ?? 'Fallback');

    final isOnlineVal = otherUser['is_online'] ?? otherUser['online'];
    if (isOnlineVal == true ||
        isOnlineVal?.toString().toLowerCase() == 'true') {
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

    if (difference.inMinutes < 5) {
      return (AppLocalizations.of(context)?.vSeti_d902 ?? 'Fallback');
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

  String _pluralizeParticipants(int count) {
    return AppLocalizations.of(context)?.membersCount(count) ??
        '$count members';
  }

  String _formatSubscribers(int count) {
    return AppLocalizations.of(context)?.subscribersCount(count) ??
        '$count subscribers';
  }
}

class _SharedMaterialRow extends StatelessWidget {
  const _SharedMaterialRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.extra,
    this.onTextTap,
  });

  static const double textInset = 52;

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget trailing;
  final Widget? extra;
  final VoidCallback? onTextTap;

  @override
  Widget build(BuildContext context) {
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.xaneoTextPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: context.xaneoTextSecondary, fontSize: 12),
        ),
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 58),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 44, child: Center(child: leading)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onTextTap != null)
                    InkWell(onTap: onTextTap, child: labels)
                  else
                    labels,
                  if (extra case final visual?) ...[
                    const SizedBox(height: 5),
                    visual,
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconTheme.merge(
              data: IconThemeData(color: context.xaneoTextSecondary),
              child: trailing,
            ),
          ],
        ),
      ),
    );
  }
}

class _SharedPlaybackButton extends StatelessWidget {
  const _SharedPlaybackButton({
    required this.playing,
    required this.loading,
    required this.onPressed,
  });

  final bool playing;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = RuntimeTranslations.instance.resolveByText(
      playing ? 'Пауза' : 'Воспроизвести',
    );
    return SizedBox.square(
      dimension: 44,
      child: loading
          ? Center(
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.xaneoTextSecondary,
                ),
              ),
            )
          : IconButton(
              onPressed: onPressed,
              tooltip: label,
              icon: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 22,
                color: context.xaneoTextPrimary,
              ),
            ),
    );
  }
}

class _SharedMaterialDuration extends StatelessWidget {
  const _SharedMaterialDuration(this.duration);

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    final text = hours == 0
        ? '$minutes:$seconds'
        : '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    return Text(
      text,
      style: TextStyle(color: context.xaneoTextSecondary, fontSize: 12),
    );
  }
}

/// Результат разбора сообщений чата по категориям вложений.
class _SharedItemsBuckets {
  final List<SharedFileItem> media;
  final List<SharedFileItem> files;
  final List<SharedFileItem> voice;
  final List<SharedFileItem> music;
  final List<SharedLinkItem> links;

  const _SharedItemsBuckets({
    required this.media,
    required this.files,
    required this.voice,
    required this.music,
    required this.links,
  });
}

class SharedFileItem {
  final String fileId;
  final String fileName;
  final int fileSize;
  final String mimeType;
  final String fileUrl;
  final DateTime timestamp;
  final String senderId;
  final String? messageType;
  final Map<String, dynamic>? senderPerson;
  final String? serverMessageId;
  final Duration duration;
  final List<double> waveform;
  final String? trackTitle;
  final String? artist;
  final String? coverUrl;

  SharedFileItem({
    required this.fileId,
    required this.fileName,
    required this.fileSize,
    required this.mimeType,
    required this.fileUrl,
    required this.timestamp,
    required this.senderId,
    this.messageType,
    this.senderPerson,
    this.serverMessageId,
    this.duration = Duration.zero,
    this.waveform = const [],
    this.trackTitle,
    this.artist,
    this.coverUrl,
  });
}

class SharedLinkItem {
  final String url;
  final String text;
  final DateTime timestamp;
  final String senderId;

  SharedLinkItem({
    required this.url,
    required this.text,
    required this.timestamp,
    required this.senderId,
  });
}
