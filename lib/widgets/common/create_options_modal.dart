import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/chat/chat_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/chat/chat_local_repository.dart';
import '../../services/chat/chat_service.dart';
import '../../services/chat/group_channel_service.dart';
import 'base_custom_modal.dart';
import 'mobile_modal_style.dart';
import 'create_channel_modal.dart';
import 'create_group_modal.dart';
import 'global_search_modal.dart';
import 'package:xaneo/l10n/app_localizations.dart';

/// Легковесное модальное окно выбора варианта создания (Личный чат, Группа, Канал)
class CreateOptionsModal extends BaseCustomModal {
  final ChatService chatService;
  final GroupChannelService groupChannelService;
  final LocalChatRepository localChatRepo;
  final bool Function(ChatModel)? onOpenChat;

  const CreateOptionsModal({
    super.key,
    required this.chatService,
    required this.groupChannelService,
    required this.localChatRepo,
    this.onOpenChat,
  });

  static Future<void> show({
    required BuildContext context,
    required ChatService chatService,
    required GroupChannelService groupChannelService,
    required LocalChatRepository localChatRepo,
    bool Function(ChatModel)? onOpenChat,
  }) async {
    await BaseCustomModal.show<void>(
      context: context,
      child: CreateOptionsModal(
        chatService: chatService,
        groupChannelService: groupChannelService,
        localChatRepo: localChatRepo,
        onOpenChat: onOpenChat,
      ),
    );
  }

  @override
  State<CreateOptionsModal> createState() => _CreateOptionsModalState();
}

class _CreateOptionsModalState
    extends BaseCustomModalState<CreateOptionsModal> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final options = widget;
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      controller: scrollController,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobileModalHeader(
            title: Text(l10n?.sozdatNovyyChat_fd41 ?? 'New chat'),
            trailing: const MobileModalCloseButton(),
          ),
          const SizedBox(height: 8),
          _buildOptionItem(
            icon: Icons.chat_bubble_outline_rounded,
            title:
                (AppLocalizations.of(context)?.lichnyyChat_cbec ?? 'Fallback'),
            subtitle: (AppLocalizations.of(context)
                    ?.nachatObschenieSPolzovatelem_0578 ??
                'Fallback'),
            onTap: () async {
              final authProvider = context.read<AuthProvider>();
              final rootContext = Navigator.of(context).context;

              Navigator.of(context).pop();
              await Future.delayed(const Duration(milliseconds: 320));
              if (!rootContext.mounted) return;

              GlobalSearchModal.show(
                context: rootContext,
                chatService: options.chatService,
                localChatRepo: options.localChatRepo,
                onOpenChat: options.onOpenChat,
                authProvider: authProvider,
              );
            },
          ),

          const Divider(height: 1),

          // Вариант 2: Создать группу
          _buildOptionItem(
            icon: Icons.groups_outlined,
            title:
                (AppLocalizations.of(context)?.sozdatGruppu_459f ?? 'Fallback'),
            subtitle: (AppLocalizations.of(context)
                    ?.gruppovoyChatDlyaObscheniyaS_01ba ??
                'Fallback'),
            onTap: () async {
              final rootContext = Navigator.of(context).context;

              Navigator.of(context).pop();
              await Future.delayed(const Duration(milliseconds: 320));
              if (!rootContext.mounted) return;

              CreateGroupModal.show(
                context: rootContext,
                groupChannelService: options.groupChannelService,
                localChatRepo: options.localChatRepo,
                onOpenChat: options.onOpenChat,
              );
            },
          ),

          const Divider(height: 1),

          // Вариант 3: Создать канал
          _buildOptionItem(
            icon: Icons.campaign_outlined,
            title:
                (AppLocalizations.of(context)?.sozdatKanal_9022 ?? 'Fallback'),
            subtitle: (AppLocalizations.of(context)
                    ?.kanalDlyaShirokoyAuditorii_9dba ??
                'Fallback'),
            onTap: () async {
              final rootContext = Navigator.of(context).context;

              Navigator.of(context).pop();
              await Future.delayed(const Duration(milliseconds: 320));
              if (!rootContext.mounted) return;

              CreateChannelModal.show(
                context: rootContext,
                groupChannelService: options.groupChannelService,
                localChatRepo: options.localChatRepo,
                onOpenChat: options.onOpenChat,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildOptionItem({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, size: 21),
        title: Text(title),
        subtitle: Text(subtitle,
            style: Theme.of(context).listTileTheme.subtitleTextStyle),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: onTap,
      );
}
