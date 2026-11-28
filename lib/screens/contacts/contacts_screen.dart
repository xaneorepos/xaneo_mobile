import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import '../../models/chat/chat_model.dart';
import '../../providers/auth_provider.dart';
import '../../utils/avatar_resolver.dart';
import '../../services/api/api_client.dart';
import '../../services/runtime_translations.dart';
import '../../services/webrtc/call_manager.dart';
import '../../widgets/common/avatar_widget.dart';
import '../../styles/app_styles.dart';
import '../../widgets/common/base_custom_modal.dart';
import '../../widgets/common/mobile_modal_style.dart';
import '../chat/chat_screen.dart';
import '../../widgets/xb_display_name.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import '../../widgets/common/custom_toast.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, this.onOpenChat, this.showTitle = true});

  final bool Function(ChatModel)? onOpenChat;
  final bool showTitle;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  List<dynamic> _contacts = [];
  bool _isLoading = false;
  String? _error;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _fetchContacts();
  }

  Future<void> _fetchContacts() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final apiClient = context.read<ApiClient>();
      final res = await apiClient.dio.get('/contacts/list/');
      final data = res.data is Map<String, dynamic>
          ? res.data as Map<String, dynamic>
          : {};
      final list = data['contacts'] is List ? data['contacts'] as List : [];
      if (mounted) {
        setState(() {
          _contacts = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error =
              (AppLocalizations.of(context)?.neUdalosZagruzitKontakty_02a3 ??
                  'Fallback');
        });
      }
    }
  }

  Future<void> _deleteContact(int contactUserId) async {
    try {
      final apiClient = context.read<ApiClient>();
      await apiClient.dio
          .post('/contacts/delete/', data: {'user_id': contactUserId});
      _fetchContacts();
    } catch (e) {
      if (mounted) {
        CustomToast.show(
          context,
          '${AppLocalizations.of(context)?.deleteContact ?? 'Delete contact'}: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _showAddContactModal() async {
    final added = await BaseCustomModal.show<bool>(
      context: context,
      child: const _AddContactModal(),
    );
    if (mounted && added == true) _fetchContacts();
  }

  void _startCall(dynamic contact) {
    final userId = contact['contact_user_id'] ?? 0;
    final username = contact['contact_user_username']?.toString() ?? '';
    final firstName = contact['contact_user_first_name']?.toString() ?? '';
    final customName = contact['custom_name']?.toString();
    final avatar = preferredAvatar([
      contact['custom_avatar'],
      contact['contact_user_avatar_url'],
      contact['contact_user_avatar'],
    ]);
    final gradient = contact['contact_user_avatar_gradient']?.toString();

    final displayName = (customName != null && customName.isNotEmpty)
        ? customName
        : (firstName.isNotEmpty ? firstName : username);

    final authUser = context.read<AuthProvider>().user;
    final callerName = authUser?.firstName ??
        authUser?.username ??
        (AppLocalizations.of(context)?.ya_feef ?? 'Fallback');

    final callManager = context.read<CallManager>();
    callManager.startOutgoingCall(
      targetUserId: userId.toString(),
      targetName: displayName,
      callerName: callerName,
      targetAvatar: avatar?.toString(),
      targetGradient: gradient,
      callType: 'audio',
    );
  }

  void _openChat(dynamic contact) {
    final userId = contact['contact_user_id'] ?? 0;
    final username = contact['contact_user_username']?.toString() ?? '';
    final firstName = contact['contact_user_first_name']?.toString() ?? '';
    final customName = contact['custom_name']?.toString();
    final avatar = contact['custom_avatar'] ?? contact['contact_user_avatar'];
    final gradient = contact['contact_user_avatar_gradient']?.toString();

    final displayName = (customName != null && customName.isNotEmpty)
        ? customName
        : (firstName.isNotEmpty ? firstName : username);

    final chatModel = ChatModel(
      id: userId.toString(),
      name: displayName,
      isPersonal: true,
      avatar: avatar?.toString(),
      avatarGradient: gradient,
      otherUser: {
        ...xbContactPerson(contact as Map),
        'username': username,
        'first_name': firstName,
      },
    );

    if (widget.onOpenChat?.call(chatModel) == true) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatScreen(chat: chatModel)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredContacts = _contacts.where((item) {
      if (_searchQuery.isEmpty) return true;
      final username =
          (item['contact_user_username'] ?? '').toString().toLowerCase();
      final firstName =
          (item['contact_user_first_name'] ?? '').toString().toLowerCase();
      final customName = (item['custom_name'] ?? '').toString().toLowerCase();
      final query = _searchQuery.toLowerCase();
      return username.contains(query) ||
          firstName.contains(query) ||
          customName.contains(query);
    }).toList();

    final addContact = IconButton(
      tooltip: AppLocalizations.of(context)?.addContact,
      icon: FaIcon(FontAwesomeIcons.userPlus,
          color: context.xaneoTextPrimary, size: 18),
      onPressed: _showAddContactModal,
    );

    return SafeArea(
      child: Column(
        children: [
          // Заголовок
          if (widget.showTitle)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Text(
                    (AppLocalizations.of(context)?.kontakty_7576 ?? 'Fallback'),
                    style: AppStyles.mainScreenTitle.copyWith(
                      color: context.xaneoTextPrimary,
                    ),
                  ),
                  const Spacer(),
                  addContact,
                ],
              ),
            ),

          // Поиск
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 20,
              vertical: widget.showTitle ? 4 : 16,
            ),
            child: Row(children: [
              Expanded(
                  child: TextField(
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(color: context.xaneoTextPrimary, fontSize: 14),
                decoration: InputDecoration(
                  hintText:
                      (AppLocalizations.of(context)?.poiskKontaktov_9a71 ??
                          'Fallback'),
                  hintStyle:
                      TextStyle(color: context.xaneoTextMuted, fontSize: 13),
                  prefixIcon: Icon(Icons.search_rounded,
                      color: context.xaneoTextMuted, size: 20),
                  filled: true,
                  fillColor: context.xaneoSurface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.xaneoDivider),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.xaneoDivider),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: context.xaneoTextMuted),
                  ),
                ),
              )),
              if (!widget.showTitle) ...[
                const SizedBox(width: 12),
                addContact,
              ],
            ]),
          ),

          const SizedBox(height: 8),

          // Список
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                        color: context.xaneoTextPrimary))
                : _error != null
                    ? Center(
                        child: Text(_error!,
                            style: const TextStyle(color: Colors.redAccent)),
                      )
                    : filteredContacts.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                FaIcon(
                                  FontAwesomeIcons.users,
                                  size: 48,
                                  color: context.xaneoOverlay(0.2),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _contacts.isEmpty
                                      ? (AppLocalizations.of(context)
                                              ?.spisokKontaktovPust_58c6 ??
                                          'Fallback')
                                      : (AppLocalizations.of(context)
                                              ?.kontaktyNeNaydeny_1b08 ??
                                          'Fallback'),
                                  style: TextStyle(
                                    color: context.xaneoTextMuted,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchContacts,
                            color: context.xaneoTextPrimary,
                            backgroundColor: context.xaneoSurface,
                            child: ListView.separated(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 8),
                              itemCount: filteredContacts.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = filteredContacts[index];
                                final userId = item['contact_user_id'] ?? 0;
                                final username =
                                    item['contact_user_username']?.toString() ??
                                        '';
                                final firstName =
                                    item['contact_user_first_name']
                                            ?.toString() ??
                                        '';
                                final customName =
                                    item['custom_name']?.toString();
                                final avatar = item['custom_avatar'] ??
                                    item['contact_user_avatar'];
                                final gradient =
                                    item['contact_user_avatar_gradient']
                                        ?.toString();

                                final displayName = (customName != null &&
                                        customName.isNotEmpty)
                                    ? customName
                                    : (firstName.isNotEmpty
                                        ? firstName
                                        : username);

                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: context.xaneoSurface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: context.xaneoDivider,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      // Аватарка
                                      AvatarWidget(
                                        avatar: avatar?.toString(),
                                        avatarGradient: gradient,
                                        hasAvatar: avatar != null &&
                                            avatar.toString().isNotEmpty,
                                        username: displayName,
                                        size: 48,
                                      ),
                                      const SizedBox(width: 14),
                                      // Имя и юзернейм
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            XbDisplayName(
                                              displayName,
                                              dio: context
                                                  .read<ApiClient?>()
                                                  ?.dio,
                                              person: xbContactPerson(item),
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: context.xaneoTextPrimary,
                                                fontFamily: null,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            if (username.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                '@$username',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: context.xaneoTextMuted,
                                                  fontFamily: null,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      // Действия: Позвонить, Написать, Вертикальное троеточие (⋮)
                                      IconButton(
                                        icon: const FaIcon(
                                            FontAwesomeIcons.phone,
                                            size: 15),
                                        color: context.xaneoTextSecondary,
                                        tooltip: (AppLocalizations.of(context)
                                                ?.pozvonit_ccfa ??
                                            'Fallback'),
                                        onPressed: () => _startCall(item),
                                      ),
                                      IconButton(
                                        icon: const FaIcon(
                                            FontAwesomeIcons.comment,
                                            size: 15),
                                        color: context.xaneoTextSecondary,
                                        tooltip: (AppLocalizations.of(context)
                                                ?.napisat_0144 ??
                                            'Fallback'),
                                        onPressed: () => _openChat(item),
                                      ),
                                      PopupMenuButton<String>(
                                        icon: FaIcon(
                                            FontAwesomeIcons.ellipsisVertical,
                                            size: 15,
                                            color: context.xaneoTextMuted),
                                        color: context.xaneoSurfaceElevated,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        onSelected: (val) {
                                          if (val == 'delete') {
                                            _deleteContact(userId);
                                          }
                                        },
                                        itemBuilder: (ctx) => [
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Row(
                                              children: [
                                                Icon(
                                                    Icons
                                                        .delete_outline_rounded,
                                                    size: 18,
                                                    color: Colors.redAccent),
                                                SizedBox(width: 8),
                                                Text(
                                                    (AppLocalizations.of(
                                                                context)
                                                            ?.udalitKontakt_065d ??
                                                        'Fallback'),
                                                    style: TextStyle(
                                                        color: Colors.redAccent,
                                                        fontSize: 13)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _AddContactModal extends BaseCustomModal {
  const _AddContactModal();

  @override
  State<_AddContactModal> createState() => _AddContactModalState();
}

class _AddContactModalState extends BaseCustomModalState<_AddContactModal> {
  final _username = TextEditingController();
  final _name = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  bool get fitContent => true;

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _username.text.trim().replaceAll('@', '');
    final name = _name.text.trim();
    if (_submitting || username.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await context.read<ApiClient>().dio.post('/contacts/create/', data: {
        'username': username,
        if (name.isNotEmpty) 'custom_name': name,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = AppLocalizations.of(context)?.neUdalosNaytiIliDobavit_649f ??
            'Could not find or add this contact.';
      });
    }
  }

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: !_submitting,
      child: SingleChildScrollView(
        controller: scrollController,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            MobileModalHeader(
              title: Text(l10n?.dobavitKontakt_2903 ?? 'Add contact'),
              trailing: MobileModalCloseButton(enabled: !_submitting),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _username,
              enabled: !_submitting,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: l10n?.nikneymPolzovatelyaUsername_a6ff ?? 'Username',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              enabled: !_submitting,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: l10n?.otobrazhaemoeImyaNeobyazatelno_340a ??
                    'Display name (optional)',
              ),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(error,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ],
            const SizedBox(height: 16),
            MobileModalFooter(
              child: FilledButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(RuntimeTranslations.instance.resolve(
                        'messenger.contacts.createTitle',
                        l10n?.dobavit_5eba ?? 'Add',
                      )),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
