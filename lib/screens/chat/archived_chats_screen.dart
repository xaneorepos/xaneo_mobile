import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../models/chat/chat_model.dart';
import '../../services/api/api_client.dart';
import '../../services/chat/chat_service.dart';
import '../../services/chat/chat_local_repository.dart';
import '../../styles/app_styles.dart';
import '../../utils/chat_name_localizer.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../widgets/common/chat_context_menu.dart';
import 'chat_screen.dart';
import '../../widgets/common/premium_page_route.dart';
import '../../widgets/xb_display_name.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../widgets/common/custom_toast.dart';

class ArchivedChatsScreen extends StatefulWidget {
  const ArchivedChatsScreen({
    super.key,
    this.onOpenChat,
    this.onBack,
    this.onChatRemoved,
    this.selectedChatId,
  });

  final bool Function(ChatModel)? onOpenChat;
  final VoidCallback? onBack;
  final ValueChanged<String>? onChatRemoved;
  final String? selectedChatId;

  @override
  State<ArchivedChatsScreen> createState() => _ArchivedChatsScreenState();
}

class _ArchivedChatsScreenState extends State<ArchivedChatsScreen> {
  late final ChatService _chatService;
  late final LocalChatRepository _localChatRepo;
  late final Stream<List<ChatModel>> _archivedChats;
  Timer? _relativeTimeTimer;

  // Поиск
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  bool _isSearching = false;

  bool _isTransitioning = true;

  @override
  void initState() {
    super.initState();
    _localChatRepo = context.read<LocalChatRepository>();
    _archivedChats = _localChatRepo.watchArchivedChats();
    _chatService = ChatService(apiClient: context.read<ApiClient>());

    if (widget.onBack != null) {
      _isTransitioning = false;
      _startRelativeTimeTicker();
      return;
    }
    // Defer rendering of complex UI and lists until route transition completes
    Future.delayed(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _isTransitioning = false;
        });
        _startRelativeTimeTicker();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _relativeTimeTimer?.cancel();
    super.dispose();
  }

  void _startRelativeTimeTicker() {
    _relativeTimeTimer?.cancel();
    _relativeTimeTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  Future<void> _unarchiveChat(ChatModel chat) async {
    final success = await _localChatRepo.setChatArchived(
      chat.id,
      false,
      sync: (archived) => _chatService.archiveChat(chat.id, archived),
      onLocalCommit: (undo) {
        if (!mounted) return;
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.unarchive ?? 'Unarchive'}: "${localizedChatName(context, chat)}"',
          type: ToastType.success,
          duration: const Duration(seconds: 2),
          actionLabel: AppLocalizations.of(context)?.otmena_987b ?? 'Fallback',
          onAction: () async {
            if (!await undo() && mounted) _showActionError();
          },
        );
      },
    );
    if (!success && mounted) {
      CustomToast.show(
        context,
        AppLocalizations.of(context)?.neUdalosRazarhivirovatChatNa_b6f6 ??
            'Fallback',
        type: ToastType.error,
      );
    }
  }

  Future<void> _showChatContextMenu(ChatModel chat) async {
    HapticFeedback.selectionClick();
    final action = await ChatContextMenu.show(
      context: context,
      isPinned: chat.isPinned,
      isArchived: true,
      isMuted: chat.isMuted,
      canDelete: !chat.isFavorites,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case ChatContextAction.settings:
        break;
      case ChatContextAction.archive:
        await _unarchiveChat(chat);
      case ChatContextAction.mute:
        final isMuted = !chat.isMuted;
        final success = await _localChatRepo.setChatSettings(
          chat.id,
          isMuted: isMuted,
          sync: () => _chatService.muteChat(chat.id, isMuted),
        );
        if (!success && mounted) _showActionError();
      case ChatContextAction.clearHistory:
        await _confirmClearHistory(chat);
      case ChatContextAction.delete:
        await _confirmDeleteChat(chat);
      case ChatContextAction.pin:
        break;
    }
  }

  String _chatType(ChatModel chat) {
    if (chat.isFavorites) return 'favorites';
    if (chat.isChannel) return 'channel';
    if (chat.isGroup) return 'group';
    return 'personal';
  }

  String _chatIdForDestructiveApi(ChatModel chat) {
    if (chat.id != 'favorites') return chat.id;
    final userId = context.read<AuthProvider>().user?.id;
    return userId == null ? chat.id : 'favorites_user_$userId';
  }

  Future<void> _confirmClearHistory(ChatModel chat) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await ChatActionConfirmationModal.confirm(
      context: context,
      title: l10n.clearHistory,
      message: '${l10n.clearHistory}: "${localizedChatName(context, chat)}"?',
      confirmLabel: l10n.clearHistory,
    );
    if (!confirmed || !mounted) return;
    final success = await _chatService.clearChatHistory(
      _chatIdForDestructiveApi(chat),
      _chatType(chat),
    );
    if (!success) {
      _showActionError();
      return;
    }
    await _localChatRepo.clearHistoryByServerChatId(chat.id);
  }

  Future<void> _confirmDeleteChat(ChatModel chat) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await ChatActionConfirmationModal.confirm(
      context: context,
      title: l10n.deleteChat,
      message: '${l10n.deleteChat}: "${localizedChatName(context, chat)}". '
          '${l10n.irreversibleAction}.',
      confirmLabel: l10n.delete,
    );
    if (!confirmed || !mounted) return;
    final success = await _chatService.deleteChat(chat.id);
    if (!success) {
      _showActionError();
      return;
    }
    await _localChatRepo.deleteChatByServerId(chat.id);
    if (mounted) widget.onChatRemoved?.call(chat.id);
  }

  void _showActionError() {
    if (!mounted) return;
    CustomToast.show(
      context,
      AppLocalizations.of(context)!.serverError,
      type: ToastType.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        children: [
          // 1. Список чатов (в фоне, скроллится под хедер)
          Positioned.fill(
            child: _buildContent(),
          ),

          // 2. Pinned Frosted Glass Header
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _buildPinnedGlassHeader(),
          ),
        ],
      ),
    );
  }

  Widget _buildPinnedGlassHeader() {
    final statusBarHeight = MediaQuery.of(context).padding.top;

    if (widget.onBack != null) {
      return Container(
        padding: EdgeInsets.fromLTRB(20, statusBarHeight + 14, 20, 12),
        decoration: BoxDecoration(
          color: context.xaneoSurface.withValues(alpha: .95),
          border: Border(bottom: BorderSide(color: context.xaneoDivider)),
        ),
        child: SizedBox(height: 44, child: _buildHeaderContent()),
      );
    }

    // BackdropFilter is extremely heavy during page transitions.
    // Use a solid color without blur while transitioning.
    if (_isTransitioning) {
      return Container(
        decoration: BoxDecoration(
          color: context.isDarkTheme
              ? Colors.black.withOpacity(0.85)
              : Colors.white.withOpacity(0.92),
          border: Border(
            bottom: BorderSide(
              color: context.xaneoDivider,
              width: 1,
            ),
          ),
        ),
        padding: EdgeInsets.only(
          top: statusBarHeight + 14,
          bottom: 12,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: SizedBox(
            height: 44,
            child: _buildHeaderContent(),
          ),
        ),
      );
    }

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            color: context.isDarkTheme
                ? Colors.black.withOpacity(0.75)
                : Colors.white.withOpacity(0.82),
            border: Border(
              bottom: BorderSide(
                color: context.xaneoDivider,
                width: 1,
              ),
            ),
          ),
          padding: EdgeInsets.only(
            top: statusBarHeight + 14,
            bottom: 12,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              height: 44,
              child: _buildHeaderContent(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderContent() {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Обычный заголовок с кнопкой назад
        AnimatedOpacity(
          opacity: _isSearching ? 0.0 : 1.0,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          child: IgnorePointer(
            ignoring: _isSearching,
            child: Row(
              children: [
                _buildHeaderButton(
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: context.xaneoTextPrimary,
                    size: 16,
                  ),
                  onTap: widget.onBack ?? () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
                Text(
                  (AppLocalizations.of(context)?.arhiv_56aa ?? 'Fallback'),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: context.xaneoTextPrimary,
                    fontFamily: null,
                    letterSpacing: -0.5,
                  ),
                ),
                const Spacer(),
                _buildHeaderButton(
                  child: FaIcon(
                    FontAwesomeIcons.magnifyingGlass,
                    color: context.xaneoTextPrimary,
                    size: 14,
                  ),
                  onTap: () {
                    setState(() {
                      _isSearching = true;
                    });
                    _searchFocusNode.requestFocus();
                  },
                ),
              ],
            ),
          ),
        ),

        // Поисковая строка
        AnimatedPositioned(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          left: _isSearching ? 0 : MediaQuery.of(context).size.width - 40,
          right: 0,
          top: 0,
          bottom: 0,
          child: AnimatedOpacity(
            opacity: _isSearching ? 1.0 : 0.0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
            child: IgnorePointer(
              ignoring: !_isSearching,
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: context.xaneoOverlay(0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: context.xaneoDivider,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: FaIcon(
                              FontAwesomeIcons.magnifyingGlass,
                              color: context.xaneoTextMuted,
                              size: 14,
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              focusNode: _searchFocusNode,
                              style: TextStyle(
                                color: context.xaneoTextPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                              cursorColor: context.xaneoTextPrimary,
                              decoration: InputDecoration(
                                hintText: (AppLocalizations.of(context)
                                        ?.poiskVArhive_c5d8 ??
                                    'Fallback'),
                                hintStyle: TextStyle(
                                  color: context.xaneoTextMuted,
                                  fontSize: 15,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding:
                                    EdgeInsets.symmetric(vertical: 11),
                              ),
                              onChanged: (val) {
                                setState(() {
                                  _searchQuery = val;
                                });
                              },
                            ),
                          ),
                          if (_searchQuery.isNotEmpty)
                            IconButton(
                              icon: Icon(Icons.clear_rounded,
                                  color: context.xaneoTextMuted, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                });
                              },
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                            ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildHeaderButton(
                    child: Icon(Icons.close_rounded,
                        color: context.xaneoTextPrimary, size: 20),
                    onTap: () {
                      _searchController.clear();
                      _searchFocusNode.unfocus();
                      setState(() {
                        _searchQuery = '';
                        _isSearching = false;
                      });
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderButton({
    required Widget child,
    required VoidCallback onTap,
  }) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.xaneoOverlay(0.05),
        border: Border.all(
          color: context.xaneoDivider,
          width: 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          splashColor: context.xaneoOverlay(0.08),
          highlightColor: context.xaneoOverlay(0.04),
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _buildContent() {
    final topOffset = MediaQuery.of(context).padding.top + 70.0;

    return StreamBuilder<List<ChatModel>>(
      stream: _archivedChats,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Padding(
            padding: EdgeInsets.only(top: topOffset),
            child: Center(
              child: CircularProgressIndicator(
                color: context.xaneoTextPrimary,
              ),
            ),
          );
        }

        final chats = snapshot.data ?? [];
        var filteredChats = chats;

        if (_searchQuery.isNotEmpty) {
          final query = _searchQuery.toLowerCase();
          filteredChats = filteredChats.where((c) {
            final nameMatch = c.name.toLowerCase().contains(query);
            final msgMatch =
                c.lastMessage?.toLowerCase().contains(query) ?? false;
            return nameMatch || msgMatch;
          }).toList();
        }

        if (filteredChats.isEmpty) {
          return Padding(
            padding: EdgeInsets.only(top: topOffset),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FaIcon(
                    FontAwesomeIcons.boxArchive,
                    size: 50,
                    color: context.xaneoTextMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _searchQuery.isNotEmpty
                        ? (AppLocalizations.of(context)
                                ?.nichegoNeNaydeno_8767 ??
                            'Fallback')
                        : (AppLocalizations.of(context)?.arhivPust_3e22 ??
                            'Fallback'),
                    style: AppStyles.titleLarge.copyWith(
                      color: context.xaneoTextMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _searchQuery.isNotEmpty
                        ? (AppLocalizations.of(context)
                                ?.poprobuyteIzmenitZapros_52ea ??
                            'Fallback')
                        : (AppLocalizations.of(context)
                                ?.zdesBudutNahoditsyaVashiArhivirovannye_7359 ??
                            'Fallback'),
                    style: AppStyles.bodyMedium.copyWith(
                      color: context.xaneoTextMuted,
                      fontSize: 14,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          );
        }

        return ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemExtent: 79.0, // Fixed height for O(1) layout
          padding: EdgeInsets.only(
            top: topOffset,
            bottom: 30,
          ),
          itemCount: filteredChats.length,
          itemBuilder: (context, index) {
            final chat = filteredChats[index];
            return Dismissible(
              key: ValueKey('archive_${chat.id}'),
              direction: DismissDirection.endToStart,
              confirmDismiss: (_) async {
                // The list stream removes the row on commit.
                await _unarchiveChat(chat);
                return false;
              },
              background: Container(
                color: Color(0xFF10B981), // Emerald/Premium green
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      (AppLocalizations.of(context)?.vernut_54aa ?? 'Fallback'),
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(width: 8),
                    Icon(
                      Icons.unarchive_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ],
                ),
              ),
              child: Column(
                children: [
                  _buildChatItemContent(chat),
                  Divider(
                    color: context.xaneoOverlay(0.04),
                    height: 1,
                    indent: 84,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildChatItemContent(ChatModel chat) {
    final selected = chat.id == widget.selectedChatId;
    return Material(
      color: selected ? context.xaneoOverlay(.06) : Colors.transparent,
      child: InkWell(
        onTap: () {
          if (widget.onOpenChat?.call(chat) == true) {
            if (widget.onBack == null) Navigator.of(context).pop();
            return;
          }
          Navigator.of(context).push(
            PremiumPageRoute(
              page: ChatScreen(chat: chat),
              transitionType: PremiumTransitionType.chatReveal,
              settings: RouteSettings(name: 'chat_${chat.id}'),
            ),
          );
        },
        onLongPress: () => _showChatContextMenu(chat),
        splashColor: context.xaneoOverlay(0.03),
        highlightColor: context.xaneoOverlay(0.01),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: IgnorePointer(
            child: Row(
              children: [
                _buildAvatar(chat),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (chat.isFavorites) ...[
                            FaIcon(
                              FontAwesomeIcons.solidBookmark,
                              size: 11,
                              color: context.xaneoTextMuted,
                            ),
                            const SizedBox(width: 5),
                          ] else if (chat.isGroup) ...[
                            FaIcon(
                              FontAwesomeIcons.users,
                              size: 11,
                              color: context.xaneoTextMuted,
                            ),
                            const SizedBox(width: 5),
                          ] else if (chat.isChannel) ...[
                            FaIcon(
                              FontAwesomeIcons.bullhorn,
                              size: 11,
                              color: context.xaneoTextMuted,
                            ),
                            const SizedBox(width: 5),
                          ] else if (chat.isPersonal) ...[
                            FaIcon(
                              FontAwesomeIcons.shieldHalved,
                              size: 11,
                              color: context.xaneoTextMuted,
                            ),
                            const SizedBox(width: 5),
                          ],
                          Expanded(
                            child: XbDisplayName(
                              localizedChatName(context, chat),
                              dio: context.read<ApiClient?>()?.dio,
                              person: chat.isPersonal ? chat.otherUser : null,
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: chat.unreadCount > 0
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: context.xaneoTextPrimary,
                                letterSpacing: -0.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _buildMessageText(chat),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (chat.lastMessageTime != null)
                      Text(
                        chat.formattedTime,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: chat.unreadCount > 0
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: chat.unreadCount > 0
                              ? context.xaneoTextPrimary
                              : context.xaneoTextMuted,
                        ),
                      ),
                    if (chat.unreadCount > 0) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        constraints: const BoxConstraints(
                          minWidth: 20,
                          minHeight: 20,
                        ),
                        decoration: BoxDecoration(
                          color: context.xaneoTextPrimary,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          chat.unreadCount > 99
                              ? '99+'
                              : chat.unreadCount.toString(),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).scaffoldBackgroundColor,
                          ),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 28),
                    ],
                  ],
                ),
              ],
            ),
          ), // Close IgnorePointer
        ),
      ),
    );
  }

  Widget _buildAvatar(ChatModel chat) {
    final hasRealAvatar = chat.avatar != null && chat.avatar!.isNotEmpty;

    final icon = chat.isFavorites ? FontAwesomeIcons.solidBookmark : null;

    return AvatarWidget(
      avatar: chat.avatar,
      avatarGradient: chat.avatarGradient,
      hasAvatar: hasRealAvatar,
      username: localizedChatName(context, chat),
      size: 50,
      icon: icon,
    );
  }

  Widget _buildMessageText(ChatModel chat) {
    // Сообщение считается зашифрованным для отображения замка, если:
    // 1. Оно помечено как зашифрованное
    // 2. И отображаемый текст это действительно "Зашифрованное сообщение"
    //    (а не конкретный тип вроде "📊 Опрос" или "✅ Список задач")
    final isEncrypted = chat.isEncryptedMessage &&
        chat.displayMessage ==
            (AppLocalizations.of(context)?.zashifrovannoeSoobschenie_c9ab ??
                'Fallback');

    return Row(
      children: [
        if (isEncrypted) ...[
          FaIcon(
            FontAwesomeIcons.lock,
            size: 10,
            color: context.xaneoTextMuted,
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(
            chat.displayMessage,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight:
                  chat.unreadCount > 0 ? FontWeight.w500 : FontWeight.w400,
              color: chat.unreadCount > 0
                  ? context.xaneoTextSecondary
                  : context.xaneoTextMuted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
