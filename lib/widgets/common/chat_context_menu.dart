import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../l10n/community_settings_localizations.dart';
import '../../styles/app_styles.dart';

import 'base_custom_modal.dart';
import 'confirm_action_modal.dart';

enum ChatContextAction { settings, pin, archive, mute, clearHistory, delete }

class ChatContextMenu extends BaseCustomModal {
  const ChatContextMenu({
    super.key,
    required this.isPinned,
    required this.isArchived,
    required this.isMuted,
    required this.canDelete,
    required this.canEditCommunity,
    required this.isGroup,
  });

  final bool isPinned;
  final bool isArchived;
  final bool isMuted;
  final bool canDelete;
  final bool canEditCommunity;
  final bool isGroup;

  static Future<ChatContextAction?> show({
    required BuildContext context,
    required bool isPinned,
    required bool isArchived,
    required bool isMuted,
    required bool canDelete,
    bool canEditCommunity = false,
    bool isGroup = false,
  }) {
    return BaseCustomModal.show<ChatContextAction>(
      context: context,
      child: ChatContextMenu(
        isPinned: isPinned,
        isArchived: isArchived,
        isMuted: isMuted,
        canDelete: canDelete,
        canEditCommunity: canEditCommunity,
        isGroup: isGroup,
      ),
    );
  }

  @override
  State<ChatContextMenu> createState() => _ChatContextMenuState();
}

class _ChatContextMenuState extends BaseCustomModalState<ChatContextMenu> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final l10n = AppLocalizations.of(context)!;
    final actions = <_ChatMenuEntry>[
      if (widget.canEditCommunity)
        _ChatMenuEntry(
          action: ChatContextAction.settings,
          icon: FontAwesomeIcons.pen,
          label: CommunitySettingsLocalizations.of(context).text(
            widget.isGroup
                ? 'messenger.editChat.settingsGroup'
                : 'messenger.editChat.settingsChannel',
          ),
        ),
      if (!widget.isArchived)
        _ChatMenuEntry(
          action: ChatContextAction.pin,
          icon: FontAwesomeIcons.thumbtack,
          label: widget.isPinned ? l10n.unpinChat : l10n.pinChat,
        ),
      _ChatMenuEntry(
        action: ChatContextAction.archive,
        icon: widget.isArchived
            ? FontAwesomeIcons.boxOpen
            : FontAwesomeIcons.boxArchive,
        label: widget.isArchived ? l10n.unarchive : l10n.toArchive,
      ),
      _ChatMenuEntry(
        action: ChatContextAction.mute,
        icon:
            widget.isMuted ? FontAwesomeIcons.bell : FontAwesomeIcons.bellSlash,
        label:
            widget.isMuted ? l10n.unmuteNotifications : l10n.muteNotifications,
      ),
      _ChatMenuEntry(
        action: ChatContextAction.clearHistory,
        icon: FontAwesomeIcons.trash,
        label: l10n.clearHistory,
      ),
      if (widget.canDelete)
        _ChatMenuEntry(
          action: ChatContextAction.delete,
          icon: FontAwesomeIcons.trashCan,
          label: l10n.deleteChat,
          destructive: true,
        ),
    ];

    return ListView.separated(
      controller: scrollController,
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: actions.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final entry = actions[index];
        return _ChatMenuTile(
          entry: entry,
          onTap: () => Navigator.of(context).pop(entry.action),
        );
      },
    );
  }
}

class _ChatMenuEntry {
  const _ChatMenuEntry({
    required this.action,
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  final ChatContextAction action;
  final FaIconData icon;
  final String label;
  final bool destructive;
}

class _ChatMenuTile extends StatelessWidget {
  const _ChatMenuTile({required this.entry, required this.onTap});

  final _ChatMenuEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = entry.destructive
        ? Theme.of(context).colorScheme.error
        : context.xaneoTextSecondary;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: FaIcon(entry.icon, size: 18, color: color),
      title: Text(entry.label,
          style: entry.destructive ? TextStyle(color: color) : null),
      onTap: onTap,
    );
  }
}

class ChatActionConfirmationModal extends ConfirmActionModal {
  const ChatActionConfirmationModal({
    super.key,
    required super.title,
    required super.message,
    required super.confirmLabel,
  }) : super(destructive: true);

  static Future<bool> confirm({
    required BuildContext context,
    required String title,
    required String message,
    required String confirmLabel,
  }) async =>
      await BaseCustomModal.show<bool>(
        context: context,
        child: ChatActionConfirmationModal(
          title: title,
          message: message,
          confirmLabel: confirmLabel,
        ),
      ) ??
      false;
}
