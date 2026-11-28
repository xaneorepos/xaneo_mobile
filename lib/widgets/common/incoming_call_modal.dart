import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/webrtc/call_manager.dart';
import '../../styles/app_styles.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../screens/webrtc/active_call_screen.dart';
import '../../services/api/api_client.dart';
import '../xb_display_name.dart';
import 'base_custom_modal.dart';
import 'mobile_modal_style.dart';
import 'package:xaneo/l10n/app_localizations.dart';

class IncomingCallModal extends BaseCustomModal {
  const IncomingCallModal({super.key});

  static void show(BuildContext context) async {
    final callManager = context.read<CallManager>();
    final result = await BaseCustomModal.show<bool>(
      context: context,
      enableDrag: true,
      child: const IncomingCallModal(),
    );

    // Если закрыли модалку свайпом, тапом вне или крестиком (результат не true),
    // и звонок всё еще во входящем состоянии — отклоняем его.
    if (result != true) {
      if (callManager.state == CallState.incoming) {
        callManager.rejectIncomingCall();
      }
    }
  }

  @override
  State<IncomingCallModal> createState() => _IncomingCallModalState();
}

class _IncomingCallModalState extends BaseCustomModalState<IncomingCallModal> {
  @override
  bool get fitContent => true;

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final callManager = Provider.of<CallManager>(context);

    // Если звонок сброшен или завершен (перешел в idle), закрываем модалку
    if (callManager.state == CallState.idle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = ModalRoute.of(context);
        if (route != null && route.isCurrent) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }

    final isVideo = callManager.callType == 'video';
    final l10n = AppLocalizations.of(context);

    return SingleChildScrollView(
      controller: scrollController,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MobileModalHeader(
            title: Text(isVideo
                ? l10n?.vhodyaschiyVideozvonok_14d4 ?? 'Incoming video call'
                : l10n?.vhodyaschiyZvonok_5ce9 ?? 'Incoming call'),
            leading: AvatarWidget(
              avatar: callManager.targetAvatar,
              avatarGradient: callManager.targetGradient,
              hasAvatar: callManager.targetAvatar?.isNotEmpty == true,
              username: callManager.targetName ?? 'User',
              size: 44,
            ),
          ),
          const SizedBox(height: 8),
          XbCallDisplayName(
            callManager.targetName ?? l10n?.neizvestnyy_be89 ?? 'Unknown',
            dio: context.read<ApiClient?>()?.dio,
            userId: callManager.targetUserId,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: context.xaneoTextSecondary,
                ),
          ),
          const SizedBox(height: 16),
          MobileModalFooter(
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(l10n?.otklonit_8b0d ?? 'Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      navigator.pop(true);
                      navigator.push(
                        MaterialPageRoute(
                          builder: (_) => const ActiveCallScreen(),
                        ),
                      );
                      await callManager.acceptIncomingCall();
                    },
                    child: Text(l10n?.prinyat_5dc5 ?? 'Accept'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
