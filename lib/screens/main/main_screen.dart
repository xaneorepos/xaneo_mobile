import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/account_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/playback_provider.dart';
import '../../styles/app_styles.dart';
import 'settings_screen.dart';
import '../../widgets/common/liquid_glass_nav_bar.dart';
import '../chat/chat_list_screen.dart';
import '../chat/archived_chats_screen.dart';
import '../chat/chat_screen.dart';
import '../contacts/contacts_screen.dart';
import '../../models/chat/chat_model.dart';
import '../chat/widgets/chat_surfaces.dart';
import '../../services/webrtc/call_manager.dart';
import '../../widgets/common/incoming_call_modal.dart';
import '../../providers/appearance_provider.dart';
import '../../widgets/common/music_playlist_modal.dart';
import '../../widgets/common/track_artwork.dart';
import '../../services/notifications/notification_service.dart';
import '../../services/update/update_service.dart';
import '../../services/api/api_client.dart';
import '../../services/crypto/crypto_service.dart';
import '../../services/chat/presence_service.dart';
import '../../models/update/app_version_info.dart';
import '../../widgets/common/custom_update_toast.dart';
import '../../widgets/common/device_auth_approval_modal.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../widgets/common/custom_toast.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/mobile_accounts_modal.dart';
import '../../styles/tablet_layout.dart';

enum _TabletSection { settings, contacts }

/// Главный экран приложения (после авторизации)
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  static const _sidebarWidthKey = 'tablet_chat_list_width';
  static const _minSidebarWidth = 280.0;
  static const _maxSidebarWidth = 500.0;
  double _sidebarWidth = 320;
  bool _sidebarResized = false;
  bool _viewingArchive = false;
  int _currentIndex = 0;
  late final PageController _pageController;
  ({int? userId, ChatModel chat})? _openChat;
  Timer? _deviceAuthTimer;
  StreamSubscription<Map<String, dynamic>>? _presenceEventsSubscription;
  PresenceService? _presenceService;
  final Set<String> _handledDeviceAuthRequests = {};
  bool _deviceAuthDialogOpen = false;
  AppVersionInfo? _pendingUpdate;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _currentIndex);
    unawaited(_restoreSidebarWidth());

    // Подписываемся на CallManager для отслеживания входящих вызовов
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<CallManager>().addListener(_handleCallStateChanged);

        // Помечаем, что приложение готово, и проверяем наличие отложенных звонков
        NotificationService.isAppReady = true;
        NotificationService.checkPendingCallPayload();

        _presenceService = context.read<PresenceService>();
        _presenceEventsSubscription = _presenceService!.events.listen(
          _handlePresenceEvent,
        );
        _presenceService!.isConnected.addListener(
          _handlePresenceConnectionChanged,
        );
        _checkAppUpdate();
        _checkPendingDeviceAuth();
        _deviceAuthTimer = Timer.periodic(
          const Duration(seconds: 60),
          (_) => _checkPendingDeviceAuth(),
        );
      }
    });
  }

  Future<void> _checkAppUpdate() async {
    final update = await UpdateService().checkForUpdates(force: true);
    if (update != null && mounted) {
      setState(() {
        _pendingUpdate = update;
      });
    }
  }

  @override
  void dispose() {
    NotificationService.isAppReady = false;
    _deviceAuthTimer?.cancel();
    _presenceService?.isConnected.removeListener(
      _handlePresenceConnectionChanged,
    );
    _presenceEventsSubscription?.cancel();
    try {
      context.read<CallManager>().removeListener(_handleCallStateChanged);
    } catch (_) {}
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _checkPendingDeviceAuth() async {
    if (!mounted || _deviceAuthDialogOpen) return;
    try {
      final response =
          await context.read<ApiClient>().get('/auth/device-login/pending/');
      final data = Map<String, dynamic>.from(response.data as Map);
      final requests = data['requests'];
      if (requests is! List) return;
      for (final raw in requests) {
        if (raw is! Map) continue;
        final request = Map<String, dynamic>.from(raw);
        if (!await _handleDeviceAuthRequest(request)) continue;
        break;
      }
    } catch (_) {}
  }

  void _handlePresenceConnectionChanged() {
    if (_presenceService?.isConnected.value == true) {
      unawaited(_checkPendingDeviceAuth());
    }
  }

  void _handlePresenceEvent(Map<String, dynamic> event) {
    if (event['type']?.toString() == 'device_auth_request') {
      unawaited(_handleDeviceAuthRequest(event));
    }
  }

  Future<bool> _handleDeviceAuthRequest(
    Map<String, dynamic> request,
  ) async {
    if (!mounted || _deviceAuthDialogOpen) return false;
    final challenge = request['challenge_id']?.toString();
    if (challenge == null ||
        challenge.isEmpty ||
        _handledDeviceAuthRequests.contains(challenge)) {
      return false;
    }

    _handledDeviceAuthRequests.add(challenge);
    final handled = await _showDeviceAuthApproval(request);
    if (!handled) {
      _handledDeviceAuthRequests.remove(challenge);
    } else if (mounted) {
      unawaited(_checkPendingDeviceAuth());
    }
    return true;
  }

  Future<bool> _showDeviceAuthApproval(Map<String, dynamic> request) async {
    if (!mounted) return false;
    _deviceAuthDialogOpen = true;
    final challenge = request['challenge_id']?.toString() ?? '';
    final device = request['device_name']?.toString();
    final client = request['client_type']?.toString() ?? 'устройство';
    final api = context.read<ApiClient>();
    final crypto = context.read<CryptoService>();
    final approved = await DeviceAuthApprovalModal.confirm(
      context: context,
      deviceName: device?.isNotEmpty == true ? device! : 'Новое устройство',
      clientName: _deviceAuthClientName(client),
      ipAddress: request['ip_address']?.toString().trim().isNotEmpty == true
          ? request['ip_address'].toString()
          : 'Не определён',
    );
    try {
      Map<String, dynamic>? transfer;
      if (approved == true) {
        final publicKey = request['recipient_public_key']?.toString();
        if (publicKey != null) {
          transfer = await crypto.createQrTransferPayload(publicKey, challenge);
        }
      }
      await api.post('/auth/device-login/decision/', data: {
        'challenge_id': challenge,
        'confirmed': approved == true,
        if (transfer != null) 'transfer_payload': transfer,
        if (approved == true && transfer == null) 'no_keys': true,
      });
      return true;
    } catch (_) {
      if (mounted) {
        CustomToast.show(
          context,
          'Не удалось обработать запрос на вход',
          type: ToastType.error,
        );
      }
      return false;
    } finally {
      _deviceAuthDialogOpen = false;
    }
  }

  String _deviceAuthClientName(String client) {
    switch (client.toLowerCase()) {
      case 'web':
        return 'Веб-версия Xaneo';
      case 'pc':
        return 'Xaneo PC';
      case 'mobile':
        return 'Xaneo Mobile';
      default:
        return client.isEmpty ? 'Неизвестный клиент' : client;
    }
  }

  void _handleCallStateChanged() {
    if (!mounted) return;
    final callManager = context.read<CallManager>();
    if (callManager.state == CallState.incoming) {
      IncomingCallModal.show(context);
    }
  }

  bool _showChatInPane(ChatModel chat, int? expectedUserId) {
    if (!mounted) return true;
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != expectedUserId) return true;
    if (!TabletLayout.fits(MediaQuery.sizeOf(context))) return false;
    if (_openChat?.userId == userId && _openChat?.chat.id == chat.id) {
      return true;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _openChat = (userId: userId, chat: chat));
    return true;
  }

  Future<void> _restoreSidebarWidth() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble(_sidebarWidthKey);
    if (!mounted || _sidebarResized || saved == null || !saved.isFinite) return;
    setState(
        () => _sidebarWidth = saved.clamp(_minSidebarWidth, _maxSidebarWidth));
  }

  Future<void> _saveSidebarWidth() async {
    final width = _sidebarWidth;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_sidebarWidthKey, width);
  }

  Future<void> _showTabletMenu(
    BuildContext anchorContext,
    int? activeUserId,
  ) async {
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final anchor = anchorContext.findRenderObject()! as RenderBox;
    final origin = anchor.localToGlobal(Offset.zero, ancestor: overlay);
    final menuOrigin = origin + Offset(0, anchor.size.height + 6);
    final strings = AppLocalizations.of(context)!;
    final section = await showMenu<_TabletSection>(
      context: context,
      color: context.xaneoSurfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.xaneoRadius(16)),
        side: BorderSide(color: context.xaneoDivider),
      ),
      position: RelativeRect.fromSize(
        menuOrigin & Size(anchor.size.width, 0),
        overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: _TabletSection.settings,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.settings_outlined),
            title: Text(strings.settings),
          ),
        ),
        PopupMenuItem(
          value: _TabletSection.contacts,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.people_outline_rounded),
            title: Text(strings.contacts),
          ),
        ),
      ],
    );
    if (!mounted || section == null) return;

    final showSettings = section == _TabletSection.settings;
    await navigator.push<void>(
      MaterialPageRoute(
        builder: (sectionContext) {
          final strings = AppLocalizations.of(sectionContext)!;
          return Scaffold(
            appBar: AppBar(
              title: Text(showSettings ? strings.settings : strings.contacts),
              centerTitle: false,
            ),
            body: showSettings
                ? const SettingsScreen(showTitle: false, tablet: true)
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ContactsScreen(
                        showTitle: false,
                        onOpenChat: (chat) {
                          if (!_showChatInPane(chat, activeUserId)) {
                            return false;
                          }
                          Navigator.of(sectionContext).pop();
                          return true;
                        },
                      ),
                    ),
                  ),
          );
        },
      ),
    );
  }

  void _closeChatPane(String chatId) {
    if (_openChat?.chat.id != chatId) return;
    setState(() => _openChat = null);
  }

  @override
  Widget build(BuildContext context) {
    // Account-scoped screens cache repositories, streams and other state in
    // their State objects. Recreate that subtree when quick login activates a
    // different user so it cannot keep using the Drift connection that the
    // LocalChatRepository ProxyProvider has just closed.
    final activeUserId = context.select<AuthProvider, int?>(
      (auth) => auth.user?.id,
    );
    if (_openChat != null && _openChat?.userId != activeUserId) {
      _openChat = null;
      _viewingArchive = false;
    }
    final chat = _openChat?.chat;
    final wide = TabletLayout.fits(MediaQuery.sizeOf(context));
    final showCompactChat = !wide && chat != null;

    return Scaffold(
      // The chat scaffold already keeps its composer above the keyboard.
      resizeToAvoidBottomInset: chat == null,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        top: false,
        bottom: false,
        left: wide,
        right: wide,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final limit =
                (width - 380).clamp(_minSidebarWidth, _maxSidebarWidth);
            final sidebar =
                wide ? _sidebarWidth.clamp(_minSidebarWidth, limit) : width;
            return Stack(
              children: [
                PositionedDirectional(
                  start: 0,
                  width: sidebar,
                  top: 0,
                  bottom: 0,
                  child: Offstage(
                    offstage: showCompactChat,
                    child: ExcludeFocus(
                      excluding: showCompactChat,
                      child: _withPaneWidth(
                        context,
                        sidebar,
                        wide
                            ? _buildTabletSidebar(activeUserId, chat?.id)
                            : _buildMainPages(context, activeUserId, chat?.id),
                      ),
                    ),
                  ),
                ),
                if (wide)
                  PositionedDirectional(
                    start: sidebar,
                    top: 0,
                    bottom: 0,
                    width: 1,
                    child: ColoredBox(color: context.xaneoDivider),
                  ),
                if (wide || chat != null)
                  PositionedDirectional(
                    key: const ValueKey('chat-pane'),
                    start: wide ? sidebar + 1 : 0,
                    end: 0,
                    top: 0,
                    bottom: 0,
                    child: _withPaneWidth(
                      context,
                      wide ? width - sidebar - 1 : width,
                      chat == null
                          ? const _EmptyChatPane()
                          : ChatScreen(
                              key: ValueKey((activeUserId, chat.id)),
                              chat: chat,
                              showBackButton: !wide,
                              onClose: () => _closeChatPane(chat.id),
                              onBack: wide && _viewingArchive
                                  ? () =>
                                      setState(() => _viewingArchive = false)
                                  : null,
                            ),
                    ),
                  ),
                if (wide)
                  PositionedDirectional(
                    start: sidebar - 11,
                    width: 23,
                    top: 0,
                    bottom: 0,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeLeftRight,
                      child: GestureDetector(
                        key: const ValueKey('tablet-chat-divider'),
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (details) {
                          final sign =
                              Directionality.of(context) == TextDirection.rtl
                                  ? -1
                                  : 1;
                          setState(() {
                            _sidebarResized = true;
                            _sidebarWidth =
                                (_sidebarWidth.clamp(_minSidebarWidth, limit) +
                                        details.delta.dx * sign)
                                    .clamp(_minSidebarWidth, limit);
                          });
                        },
                        onHorizontalDragEnd: (_) =>
                            unawaited(_saveSidebarWidth()),
                        child: Center(
                          child: Container(
                            width: 4,
                            height: 36,
                            decoration: BoxDecoration(
                              color: context.xaneoTextMuted,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _withPaneWidth(BuildContext context, double width, Widget child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(size: Size(width, media.size.height)),
      child: child,
    );
  }

  Widget _buildTabletSidebar(int? activeUserId, String? selectedChatId) {
    bool openChat(ChatModel chat) => _showChatInPane(chat, activeUserId);
    void closeArchive() => setState(() => _viewingArchive = false);
    return Column(
      key: ValueKey('tablet-sidebar-$activeUserId'),
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: _viewingArchive,
                child: ExcludeFocus(
                  excluding: _viewingArchive,
                  child: ChatListScreen(
                    selectedChatId: selectedChatId,
                    onOpenChat: openChat,
                    onChatRemoved: _closeChatPane,
                    onOpenMenu: (anchor) =>
                        _showTabletMenu(anchor, activeUserId),
                    onOpenArchive: () => setState(() => _viewingArchive = true),
                  ),
                ),
              ),
              if (_viewingArchive)
                PopScope(
                  canPop: selectedChatId != null,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop && selectedChatId == null) closeArchive();
                  },
                  child: ArchivedChatsScreen(
                    selectedChatId: selectedChatId,
                    onOpenChat: openChat,
                    onBack: closeArchive,
                    onChatRemoved: _closeChatPane,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: _buildWideMediaBar(),
        ),
        if (_pendingUpdate case final update?)
          CustomUpdateToast(
            updateInfo: update,
            onDismiss: () => setState(() => _pendingUpdate = null),
          ),
        const _TabletAccountTile(),
      ],
    );
  }

  Widget _buildMainPages(
    BuildContext context,
    int? activeUserId,
    String? selectedChatId,
  ) {
    final appearance = context.watch<AppearanceProvider>();
    bool openChat(ChatModel chat) => _showChatInPane(chat, activeUserId);

    return Stack(
      children: [
        // Анимация скольжения экранов
        PageView(
          key: ValueKey('account-pages-$activeUserId'),
          controller: _pageController,
          physics:
              const NeverScrollableScrollPhysics(), // Блокируем свайп руками для точной синхронизации с панелью
          children: [
            ChatListScreen(
              key: ValueKey('chats-$activeUserId'),
              selectedChatId: selectedChatId,
              onOpenChat: openChat,
              onChatRemoved: _closeChatPane,
            ),
            ContactsScreen(
              key: ValueKey('contacts-$activeUserId'),
              onOpenChat: openChat,
            ),
            SettingsScreen(key: ValueKey('settings-$activeUserId')),
          ],
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 84, // Above the navigation bar
          child: _buildWideMediaBar(),
        ),
        if (_pendingUpdate != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 84,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: CustomUpdateToast(
                updateInfo: _pendingUpdate!,
                onDismiss: () {
                  setState(() {
                    _pendingUpdate = null;
                  });
                },
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: LiquidGlassNavBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (index) {
              if (_currentIndex != index) {
                setState(() {
                  _currentIndex = index;
                });
                if (appearance.animationsEnabled) {
                  _pageController.animateToPage(
                    index,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                  );
                } else {
                  _pageController.jumpToPage(index);
                }
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _buildWideMediaBar() {
    return Consumer<PlaybackProvider>(
      builder: (context, playbackProvider, child) {
        final isVisible = playbackProvider.showPlayerControls;

        // AnimatedSwitcher хранит предыдущий виджет во время исчезновения,
        // поэтому содержимое (title/subtitle) не «прыгает» в пустоту при stop().
        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (widget, animation) {
            return SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: animation, child: widget),
            );
          },
          // Уникальный ключ заставляет AnimatedSwitcher переключаться,
          // когда плеер появляется/исчезает. Пока виден — один и тот же ключ,
          // и контент обновляется на месте без пересоздания.
          child: isVisible
              ? const _MediaBarContent(key: ValueKey('media_bar_visible'))
              : const SizedBox.shrink(key: ValueKey('media_bar_hidden')),
        );
      },
    );
  }
}

/// Содержимое плавающего медиа-бара. Вынесено в отдельный виджет, чтобы
/// AnimatedSwitcher сохранял его целиком (со всеми последними значениями)
/// во время анимации исчезновения.
class _TabletAccountTile extends StatelessWidget {
  const _TabletAccountTile();

  @override
  Widget build(BuildContext context) {
    final user = context.select((AuthProvider auth) => auth.user);
    if (user == null) return const SizedBox.shrink();
    final name = user.firstName?.trim();
    final displayName = name == null || name.isEmpty ? user.username : name;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: ChatGlassSurface(
          radius: context.xaneoRadius(16),
          child: Tooltip(
            message: AccountLocalizations.of(context).text('title'),
            child: InkWell(
              onTap: () => MobileAccountsModal.show(context),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    AvatarWidget(
                      avatar: user.avatar,
                      avatarGradient: user.avatarGradient,
                      hasAvatar: user.avatar?.isNotEmpty == true,
                      username: displayName,
                      size: 36,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '@${user.username}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: context.xaneoTextSecondary,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.unfold_more_rounded,
                        size: 18, color: context.xaneoTextSecondary),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyChatPane extends StatelessWidget {
  const _EmptyChatPane();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ChatBackdrop(),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.chat_bubble_outline_rounded,
                    size: 40, color: context.xaneoTextMuted),
                const SizedBox(height: 12),
                Text(
                  AppLocalizations.of(context)!.selectChatToStart,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.xaneoTextSecondary,
                      ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MediaBarContent extends StatelessWidget {
  const _MediaBarContent({super.key});

  @override
  Widget build(BuildContext context) {
    final playbackProvider = context.watch<PlaybackProvider>();
    final isPlaying = playbackProvider.isPlaying;
    final isLoading = playbackProvider.isLoading;
    final title = playbackProvider.title.isEmpty
        ? (AppLocalizations.of(context)?.audiozapis_867d ?? 'Аудиозапись')
        : playbackProvider.title;
    final subtitle = playbackProvider.subtitle;

    return Container(
      height: 52,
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
            behavior: HitTestBehavior.opaque,
            onTap: isPlaying || isLoading
                ? playbackProvider.pause
                : playbackProvider.resume,
            child: SizedBox(
              width: 36,
              height: 36,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TrackArtwork(
                      uri: playbackProvider.currentArtUri,
                      fallback: const ColoredBox(color: Color(0xFF27272A)),
                    ),
                    ColoredBox(
                      color: Colors.black.withValues(alpha: 0.28),
                    ),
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
              onTap: () => MusicPlaylistModal.show(
                context,
                initialPlaylist: playbackProvider.playlist,
              ),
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
            onPressed: playbackProvider.dismissPlayerControls,
            icon: Icon(
              Icons.close_rounded,
              color: context.xaneoTextMuted,
              size: 20,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(
              width: 36,
              height: 36,
            ),
          ),
        ],
      ),
    );
  }
}
