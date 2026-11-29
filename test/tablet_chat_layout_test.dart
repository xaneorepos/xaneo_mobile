import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:xaneo/screens/chat/chat_screen.dart';
import 'package:xaneo/services/database/app_database.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import 'package:xaneo/models/auth/user_model.dart';
import 'package:xaneo/models/chat/chat_model.dart';
import 'package:xaneo/models/chat/channel_settings_access.dart';
import 'package:xaneo/providers/appearance_provider.dart';
import 'package:xaneo/providers/auth_provider.dart';
import 'package:xaneo/providers/locale_provider.dart';
import 'package:xaneo/providers/playback_provider.dart';
import 'package:xaneo/screens/main/main_screen.dart';
import 'package:xaneo/screens/main/settings_screen.dart';
import 'package:xaneo/services/api/api_client.dart';
import 'package:xaneo/services/chat/chat_local_repository.dart';
import 'package:xaneo/services/chat/presence_service.dart';
import 'package:xaneo/services/crypto/crypto_service.dart';
import 'package:xaneo/services/privacy_settings_state.dart';
import 'package:xaneo/services/webrtc/call_manager.dart';
import 'package:xaneo/screens/chat/chat_list_screen.dart';
import 'package:xaneo/screens/chat/archived_chats_screen.dart';
import 'package:xaneo/screens/contacts/contacts_screen.dart';
import 'package:xaneo/widgets/common/mobile_accounts_modal.dart';
import 'package:xaneo/widgets/common/global_search_modal.dart';
import 'package:xaneo/widgets/common/liquid_glass_nav_bar.dart';
import 'package:xaneo/widgets/common/mobile_settings_modals.dart';
import 'package:xaneo/widgets/common/mobile_xb_subscription_modal.dart';
import 'package:xaneo/widgets/common/xaneo_text_selection_menu.dart';
import 'package:xaneo/widgets/emoji_picker_panel.dart';

class _Auth extends ChangeNotifier implements AuthProvider {
  @override
  UserModel get user => UserModel(
        id: 1,
        username: 'demo',
        firstName: 'Алекс',
        email: 'demo@example.test',
        createdAt: DateTime.utc(2026),
      );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Api implements ApiClient {
  _Api({Future<void>? privacyResponse, this.xbResponse, this.channelDetails}) {
    dio.interceptors
        .add(InterceptorsWrapper(onRequest: (request, handler) async {
      if (request.path == '/user/privacy-settings/') {
        if (request.method == 'PATCH') {
          privacyUpdates.add(Map<String, dynamic>.from(request.data as Map));
        } else {
          await privacyResponse;
        }
        handler.resolve(Response(
          requestOptions: request,
          statusCode: 200,
          data: {
            'privacy_settings': {
              'who_can_call': 'contacts',
              if (request.method == 'GET') 'who_can_message': 'nobody',
            },
          },
        ));
      } else {
        handler
            .resolve(Response(requestOptions: request, data: {'contacts': []}));
      }
    }));
  }

  final privacyUpdates = <Map<String, dynamic>>[];
  final Future<Map<String, dynamic>?> Function()? xbResponse;
  final Future<Map<String, dynamic>>? channelDetails;
  int xbChecks = 0;
  int commentSummaryRequests = 0;

  @override
  Future<String?> refreshToken() async => null;
  @override
  Future<Response> post(String path,
          {dynamic data,
          Map<String, dynamic>? queryParameters,
          Options? options,
          ProgressCallback? onSendProgress}) async =>
      Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 200,
          data: path == '/security/tfa/send-code/' ? {'success': true} : {});

  @override
  final dio = Dio();
  @override
  Future<Response> get(String path,
      {Map<String, dynamic>? queryParameters, Options? options}) async {
    if (path.endsWith('/comments/summaries/')) {
      commentSummaryRequests++;
    }
    if (path.startsWith('/channels/') && channelDetails != null) {
      return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: await channelDetails,
      );
    }
    if (path == '/xb/subscription/status/') {
      xbChecks++;
      return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: await xbResponse?.call(),
      );
    }
    return Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: path.contains('device-login')
            ? {'requests': []}
            : path == '/groups/design/'
                ? {'members_count': 6, 'online_count': 2, 'is_member': true}
                : {'chats': [], 'messages': []});
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Presence implements PresenceService {
  @override
  final isConnected = ValueNotifier(true);
  @override
  Stream<Map<String, dynamic>> get events => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Calls extends ChangeNotifier implements CallManager {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Playback extends ChangeNotifier implements PlaybackProvider {
  @override
  bool get showPlayerControls => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Crypto implements CryptoService {
  @override
  bool isEncryptedMessage(String text) => false;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Chats implements LocalChatRepository {
  _Chats({
    this.firstChatLocalId,
    this.withArchive = false,
    this.extraChats = const [],
    this.initialMessages,
  });

  final Future<int?>? firstChatLocalId;
  final bool withArchive;
  final List<ChatModel> extraChats;
  final List<Message>? initialMessages;
  final _channelPermissions = <String, bool>{};

  @override
  bool canPostToChannel(String chatId) => _channelPermissions[chatId] == true;

  @override
  void setChannelPostingPermission(String chatId, bool allowed) {
    _channelPermissions[chatId] = allowed;
  }

  final _settingsAccess = <String, ChannelSettingsAccess>{};

  @override
  ChannelSettingsAccess channelSettingsAccess(String chatId) =>
      _settingsAccess[chatId] ?? const ChannelSettingsAccess();

  @override
  void setChannelSettingsAccess(String chatId, ChannelSettingsAccess access) {
    _settingsAccess[chatId] = access;
  }

  @override
  Future<List<ChatModel>> getAllChats() async => _chats;

  final _now = DateTime.now();
  late final _chats = [
    ChatModel(
        id: 'group_design',
        name: 'Design team',
        isGroup: true,
        lastMessage: 'Meeting tomorrow',
        lastMessageTime: _now,
        otherUser: {'members_count': 6, 'is_member': true}),
    ChatModel(
        id: 'personal_maria',
        name: 'Maria',
        isPersonal: true,
        lastMessage: 'See you tomorrow',
        lastMessageTime: _now.subtract(const Duration(minutes: 3))),
    ...extraChats,
  ];

  @override
  Future<int> saveChat(ChatModel model) async => 1;
  late final messages = initialMessages ?? [
    Message(
        id: 1,
        serverMessageId: '1',
        chatId: 1,
        senderId: '1',
        textContent: 'Meeting tomorrow',
        isRead: true,
        timestamp: _now,
        messageType: 'text'),
  ];
  @override
  Stream<List<Message>> watchMessagesForServerChat(String serverChatId,
          {int? limit}) =>
      Stream.value(messages);
  @override
  Future<int?> getLocalChatId(String id) =>
      (id == 'group_design' ? firstChatLocalId : null) ?? Future.value(1);
  @override
  Future<int> getMessageCount(int id) async => messages.length;
  @override
  Future<List<Message>> getMessagesForChat(int id) async => [];
  @override
  Future<void> cleanupFakeFileMessages(int id) async {}
  @override
  Future<void> markChatRead(String serverChatId,
      {List<String> ownSenderIds = const []}) async {}
  @override
  Future<void> markMessagesAsReadInDb(int id,
      {List<String>? serverMessageIds}) async {}
  @override
  Stream<List<ChatModel>> watchAllChats() => Stream.value(_chats);
  @override
  Stream<List<ChatModel>> watchArchivedChats() => Stream.value([
        if (withArchive)
          ChatModel(
            id: 'old_chat',
            name: 'Old chat',
            isPersonal: true,
            isArchived: true,
          ),
      ]);
  @override
  int get chatSettingsRevision => 0;
  @override
  Future<void> syncChatsSnapshot(List<ChatModel> chats,
      {int? settingsRevision}) async {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('the channel composer uses the grant before details arrive',
      (tester) async {
    final delayedDetails = Completer<Map<String, dynamic>>();
    final chats = _Chats(extraChats: [
      ChatModel(
        id: 'channel_10',
        name: 'Read only channel',
        isChannel: true,
        otherUser: {'is_member': true, 'can_write': true},
      ),
      ChatModel.fromJson({
        'chat_id': 'channel_20',
        'chat_type': 'channel',
        'chat_display_name': 'Writable channel',
        'is_subscribed': true,
        'can_post': true,
        'settings_access': {'edit_info': true, 'manage_settings': false},
      }),
    ]);
    await _showMain(
      tester,
      const Size(1080, 680),
      repository: chats,
      api: _Api(channelDetails: delayedDetails.future),
    );
    final composer = find.descendant(
      of: find.byType(ChatScreen),
      matching: find.byType(TextField),
    );

    final settings = find.byTooltip('Channel settings');
    await tester.tap(_chatRow('Read only channel'));
    await tester.pump();
    expect(find.text('You are subscribed'), findsOneWidget);
    expect(composer, findsNothing);
    expect(settings, findsNothing);

    await tester.tap(_chatRow('Writable channel'));
    await tester.pump();
    expect(find.text('You are subscribed'), findsNothing);
    expect(composer, findsOneWidget);
    expect(settings, findsOneWidget);

    delayedDetails.complete({
      'is_subscribed': true,
      'is_admin': true,
      'can_post': false,
    });
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    expect(find.text('You are subscribed'), findsOneWidget);
    expect(composer, findsNothing);
  });

  testWidgets('channel comments use cached discussion data before details arrive',
      (tester) async {
    final details = Completer<Map<String, dynamic>>();
    final api = _Api(channelDetails: details.future);
    final repository = _Chats(
      extraChats: [
        ChatModel.fromJson({
          'chat_id': 'channel_31',
          'chat_type': 'channel',
          'chat_display_name': 'Linked channel',
          'is_subscribed': true,
          'discussion_group_id': 20,
          'discussion_group_attached_at': '2026-09-10T12:00:00Z',
        }),
        ChatModel.fromJson({
          'chat_id': 'channel_32',
          'chat_type': 'channel',
          'chat_display_name': 'Unlinked channel',
          'is_subscribed': true,
          'discussion_group_id': null,
        }),
      ],
      initialMessages: [
        Message(
          id: 1,
          serverMessageId: '10',
          chatId: 1,
          senderId: '1',
          textContent: 'Channel post',
          isRead: true,
          timestamp: DateTime.utc(2026, 9, 9),
          messageType: 'regular',
          messageData: '{"channel_discussion":{"group_id":20,'
              '"has_thread":true,"count":7,"recent_commenters":[]}}',
        ),
      ],
    );
    await _showMain(tester, const Size(1080, 680),
        repository: repository, api: api);

    await tester.tap(_chatRow('Linked channel'));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelCommentFooter), findsOneWidget);
    expect(find.text('7 комментариев'), findsOneWidget);

    await tester.tap(_chatRow('Unlinked channel'));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelCommentFooter), findsNothing);
    expect(api.commentSummaryRequests, 0);
  });

  testWidgets('reaction settings are usable in a narrow channel modal',
      (tester) async {
    final channel = <String, dynamic>{
      'chat_id': 'channel_15',
      'chat_type': 'channel',
      'chat_display_name': 'Reaction channel',
      'is_subscribed': true,
      'can_post': false,
      'settings_access': {'edit_info': false, 'manage_settings': true},
      'advanced_settings': {
        'reactions_enabled': true,
        'allowed_reactions': ['👍', '❤️', '😂', '😮', '🔥', '🎉', '✨', '🙌'],
      },
    };
    await _showMain(
      tester,
      const Size(335, 670),
      repository: _Chats(extraChats: [ChatModel.fromJson(channel)]),
      api: _Api(channelDetails: Future.value(channel)),
    );
    await tester.tap(_chatRow('Reaction channel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Channel settings'));
    await tester.pumpAndSettle();
    expect(find.text('Message reactions'), findsOneWidget);
    final selector = find.widgetWithText(ExpansionTile, 'Choose available reactions');
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    final picker = find.byType(EmojiPickerPanel);
    expect(picker, findsOneWidget);
    expect(tester.getSize(picker).width, lessThan(335));
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens and switches chats beside the list on a tablet',
      (tester) async {
    await _showMain(tester, const Size(1080, 680));
    expect(find.text('Select a chat to start messaging'), findsOneWidget);
    final list = find.byType(ChatListScreen);
    final detail = find.byType(ChatScreen);
    final nav = find.byType(LiquidGlassNavBar);

    await tester.tap(_chatRow('Design team'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChatScreen>(detail).chat.id, 'group_design');
    expect(
        tester.getRect(detail).left, greaterThan(tester.getRect(list).right));
    expect(nav, findsNothing);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    expect(tester.getRect(find.text('@demo')).right,
        lessThanOrEqualTo(tester.getRect(list).right));
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);

    await tester.tap(_chatRow('Maria'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChatScreen>(detail).chat.id, 'personal_maria');
    expect(find.byType(MainScreen), findsOneWidget);
    expect(find.text('Design team'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the archive in place and keeps both panes resizable',
      (tester) async {
    await _showMain(tester, const Size(1080, 680),
        repository: _Chats(withArchive: true));
    final list = find.byType(ChatListScreen);
    final oldWidth = tester.getSize(list).width;
    await tester.drag(
        find.byKey(const ValueKey('tablet-chat-divider')), const Offset(92, 0));
    await tester.pumpAndSettle();
    final resizedWidth = tester.getSize(list).width;
    expect(resizedWidth, greaterThan(oldWidth + 40));
    expect(
        (await SharedPreferences.getInstance())
            .getDouble('tablet_chat_list_width'),
        resizedWidth);

    await tester.tap(_chatRow('Archived chats'));
    await tester.pumpAndSettle();
    final archive = find.byType(ArchivedChatsScreen);
    expect(tester.getSize(archive).width, resizedWidth);
    await tester.tap(_chatRow('Old chat'));
    await tester.pumpAndSettle();
    final detail = find.byType(ChatScreen);
    expect(tester.widget<ChatScreen>(detail).chat.id, 'old_chat');
    expect(
        tester.getRect(archive).right, lessThan(tester.getRect(detail).left));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(archive, findsNothing);
    expect(list, findsOneWidget);
    expect(detail, findsOneWidget);
  });

  testWidgets(
      'opens separate settings and contacts routes and a floating account dialog',
      (tester) async {
    await _showMain(tester, const Size(1080, 680));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('@demo'));
    await tester.pumpAndSettle();
    expect(find.byType(MobileAccountsModal), findsOneWidget);
    final surface = tester.getRect(find
        .descendant(
          of: find.byType(Dialog),
          matching: find.byType(Material),
        )
        .first);
    expect(surface.width, 440);
    expect(surface.center, const Offset(540, 340));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('resizes the same chat and keeps the composer above the keyboard',
      (tester) async {
    await _showMain(tester, const Size(800, 1040));
    await tester.tap(_chatRow('Design team'));
    await tester.pumpAndSettle();

    final detail = find.byType(ChatScreen);
    final field = find.descendant(of: detail, matching: find.byType(TextField));
    await tester.enterText(field, 'A tablet draft');
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(tester.getRect(field).bottom, lessThan(760));

    tester.view.viewInsets = FakeViewPadding.zero;
    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(tester.getSize(detail).width, 390);
    expect(find.byType(ChatListScreen), findsNothing);
    expect(tester.widget<TextField>(field).controller?.text, 'A tablet draft');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(find.byType(ChatListScreen), findsOneWidget);
  });

  testWidgets('a modal opened from the sidebar uses the full tablet viewport',
      (tester) async {
    await _showMain(tester, const Size(1080, 680));
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(find.byType(GlobalSearchModal), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(GlobalSearchModal),
      matching: find.byType(TextField),
    );
    expect(tester.getRect(field).bottom, lessThan(400));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('the security code menu shows only editing actions and can paste',
      (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      if (call.method == 'Clipboard.getData') return {'text': '123456'};
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.processText,
        (call) async {
      if (call.method == 'ProcessText.queryTextActions') {
        return {'third.party.action': 'Ask an external app'};
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.processText, null));
    await _showMain(tester, const Size(1080, 800));
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Security'));
    await tester.pumpAndSettle();
    final modal = find.byType(MobileSecurityModal);
    await tester.tap(find.descendant(of: modal, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    final field = find.descendant(of: modal, matching: find.byType(TextField));
    await tester.enterText(field, '654321');
    await tester.pumpAndSettle();
    await _longPressText(tester, field);

    final menu = find.byType(XaneoTextSelectionMenu);
    expect(menu, findsOneWidget);
    final editable = tester.state<EditableTextState>(
        find.descendant(of: field, matching: find.byType(EditableText)));
    expect(editable.contextMenuButtonItems.map((item) => item.label),
        contains('Ask an external app'));
    expect(
        find.descendant(of: menu, matching: find.text('Cut')), findsOneWidget);
    expect(
        find.descendant(of: menu, matching: find.text('Copy')), findsOneWidget);
    expect(
        find.descendant(of: menu, matching: find.text('Share')), findsNothing);
    expect(
        find.descendant(of: menu, matching: find.text('Ask an external app')),
        findsNothing);
    expect(
        find.descendant(of: menu, matching: find.text('Bold')), findsNothing);
    await tester.tap(find.descendant(of: menu, matching: find.text('Paste')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, '123456');
    expect(menu, findsNothing);
  });

  testWidgets('the narrow chat composer keeps formatting above the keyboard',
      (tester) async {
    await _showMain(tester, const Size(390, 820));
    await tester.tap(_chatRow('Design team'));
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: find.byType(ChatScreen), matching: find.byType(TextField));
    await tester.enterText(field, 'Xaneo draft');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await _longPressText(tester, field);

    final menu = find.byType(XaneoTextSelectionMenu);
    final panel =
        find.descendant(of: menu, matching: find.byType(Material)).first;
    final rect = tester.getRect(panel);
    expect(rect.left, greaterThanOrEqualTo(8));
    expect(rect.right, lessThanOrEqualTo(382));
    expect(rect.bottom, lessThan(tester.getRect(field).top));
    expect(rect.bottom, lessThan(540));
    expect(find.descendant(of: menu, matching: find.text('Select all')),
        findsOneWidget);
    await tester.tap(find.descendant(of: menu, matching: find.text('Bold')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller?.text, '**Xaneo** draft');
    expect(menu, findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(1080, 800)]) {
    testWidgets(
        'privacy expands inline and saves the choice at ${size.width} dp',
        (tester) async {
      final serverResponse = Completer<void>();
      final api = _Api(privacyResponse: serverResponse.future);
      await tester.runAsync(() async {
        final font = FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Medium.ttf'));
        await font.load();
      });
      await _showMain(tester, size, api: api, fontFamily: 'Inter');
      final cache = PrivacySettingsState(api.dio.options.baseUrl, '1')
        ..applySnapshot({'who_can_message': 'all'});
      await cache.writeCache();
      if (size.width > 760) {
        await tester.tap(find.byIcon(Icons.menu_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Settings'));
      } else {
        await tester.tap(find.descendant(
          of: find.byType(LiquidGlassNavBar),
          matching: find.text('Settings'),
        ));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy'));
      await tester.pumpAndSettle();

      final modal = find.byType(MobilePrivacyModal);
      final save = find.descendant(
          of: modal, matching: find.widgetWithText(FilledButton, 'Save'));
      final write = _privacyTrigger('Who can write');
      final call = _privacyTrigger('Who can call');
      expect(find.descendant(of: write, matching: find.text('All')),
          findsOneWidget);
      expect(
          find.descendant(of: call, matching: find.text('—')), findsOneWidget);
      final saveRect = tester.getRect(save);
      final callTop = tester.getTopLeft(call).dy;
      await tester.tap(write);
      await tester.pumpAndSettle();
      final contacts = find.descendant(
        of: modal,
        matching: find.widgetWithText(TextButton, 'Contacts'),
      );
      final nobody = find.descendant(
        of: modal,
        matching: find.widgetWithText(TextButton, 'Nobody'),
      );
      expect(contacts, findsOneWidget);
      expect(tester.getTopLeft(contacts).dy,
          greaterThan(tester.getRect(write).bottom));
      expect(tester.getCenter(contacts).dy, tester.getCenter(nobody).dy);
      expect(tester.getTopLeft(call).dy, greaterThan(callTop));
      expect(tester.getRect(save), saveRect);
      expect(find.byType(DropdownButton<String>), findsNothing);
      await tester.tap(contacts);
      await tester.pumpAndSettle();
      expect(contacts, findsNothing);
      expect(find.descendant(of: write, matching: find.text('Contacts')),
          findsOneWidget);
      expect(api.privacyUpdates, isEmpty);
      serverResponse.complete();
      await tester.pumpAndSettle();
      expect(find.descendant(of: call, matching: find.text('Contacts')),
          findsOneWidget);
      expect(find.descendant(of: write, matching: find.text('Contacts')),
          findsOneWidget);

      final online = _privacyTrigger('Online time');
      await tester.ensureVisible(online);
      await tester.tap(online);
      await tester.pumpAndSettle();
      expect(nobody.hitTestable(), findsOneWidget);
      expect(tester.getRect(save), saveRect);
      await tester.tap(nobody);
      await tester.pumpAndSettle();
      expect(tester.getRect(save), saveRect);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.privacyUpdates.single, {
        'who_can_message': 'contacts',
        'who_sees_online_time': 'nobody',
      });
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pumpAndSettle();
      expect(modal, findsNothing);
    });
  }

  testWidgets('ignores an earlier chat load after switching to another chat',
      (tester) async {
    final firstChat = Completer<int?>();
    await _showMain(
      tester,
      const Size(1080, 680),
      repository: _Chats(firstChatLocalId: firstChat.future),
    );
    await tester.tap(_chatRow('Design team'));
    await tester.pump();
    await tester.tap(_chatRow('Maria'));
    await tester.pumpAndSettle();
    firstChat.complete(1);
    await tester.pumpAndSettle();
    expect(tester.widget<ChatScreen>(find.byType(ChatScreen)).chat.id,
        'personal_maria');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Markdown stays in the attachment menu regardless of XB status',
      (tester) async {
    final response = Completer<Map<String, dynamic>?>();
    var firstRequest = true;
    var active = false;
    final api = _Api(xbResponse: () async {
      if (firstRequest) {
        firstRequest = false;
        return response.future;
      }
      return {
        'is_active': active,
        'checkout_available': false,
        if (active) 'active_until': '2099-01-01T00:00:00Z',
      };
    });
    await _showMain(tester, const Size(390, 844), api: api);
    await tester.tap(_chatRow('Design team'));
    await tester.pumpAndSettle();

    final strings = lookupAppLocalizations(const Locale('en'));
    final attachment = find.byTooltip(strings.addAttachment);
    final markdown = find.text('Markdown · XB');
    await tester.tap(attachment);
    await tester.pumpAndSettle();
    expect(markdown.hitTestable(), findsOneWidget);
    expect(api.xbChecks, 0);
    await tester.tap(markdown);
    await tester.pumpAndSettle();
    expect(api.xbChecks, 1);
    response.complete(null);
    await tester.pumpAndSettle();
    expect(find.text(strings.connectionError), findsOneWidget);

    await tester.tap(attachment);
    await tester.pumpAndSettle();
    expect(markdown.hitTestable(), findsOneWidget);
    await tester.tap(markdown);
    await tester.pumpAndSettle();
    final subscription = find.byType(MobileXbSubscriptionModal);
    expect(subscription, findsOneWidget);
    Navigator.of(tester.element(subscription)).pop();
    await tester.pumpAndSettle();

    active = true;
    await tester.tap(attachment);
    await tester.pumpAndSettle();
    expect(markdown.hitTestable(), findsOneWidget);
    await tester.tap(markdown);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Предпросмотр'), findsOneWidget);
  });

  testWidgets('opens a regular chat route in a short landscape phone window',
      (tester) async {
    await _showMain(tester, const Size(852, 430));
    expect(find.byType(LiquidGlassNavBar), findsOneWidget);
    await tester.tap(_chatRow('Design team'));
    await tester.pumpAndSettle();

    final detail = find.byType(ChatScreen);
    expect(tester.getSize(detail).width, 852);
    expect(ModalRoute.of(tester.element(detail))?.settings.name,
        'chat_group_design');
    expect(find.byType(ChatListScreen), findsNothing);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(find.byType(ChatListScreen), findsOneWidget);
  });
}

Finder _chatRow(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;

Finder _privacyTrigger(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      matching: find.byType(OutlinedButton),
    );

Future<void> _longPressText(WidgetTester tester, Finder field) async {
  final edit = tester.state<EditableTextState>(
      find.descendant(of: field, matching: find.byType(EditableText)));
  final render = edit.renderEditable;
  final point =
      render.getLocalRectForCaret(const TextPosition(offset: 2)).center;
  await tester.longPressAt(render.localToGlobal(point));
  await tester.pumpAndSettle();
}

Future<void> _showMain(WidgetTester tester, Size size,
    {_Chats? repository, _Api? api, String? fontFamily}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);
  SharedPreferences.setMockInitialValues({'mobile_animations': false});
  FlutterSecureStorage.setMockInitialValues({});
  final messages = tester.binding.defaultBinaryMessenger;
  const record = MethodChannel('com.llfbandit.record/messages');
  messages.setMockMethodCallHandler(record, (_) async => null);

  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
      ChangeNotifierProvider<AppearanceProvider>(
          create: (_) => AppearanceProvider()),
      ChangeNotifierProvider<LocaleProvider>(create: (_) => LocaleProvider()),
      ChangeNotifierProvider<PlaybackProvider>(create: (_) => _Playback()),
      ChangeNotifierProvider<CallManager>(create: (_) => _Calls()),
      Provider<ApiClient>(create: (_) => api ?? _Api()),
      Provider<PresenceService>(create: (_) => _Presence()),
      Provider<LocalChatRepository>(create: (_) => repository ?? _Chats()),
      Provider<CryptoService>(create: (_) => _Crypto()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(brightness: Brightness.dark, fontFamily: fontFamily),
      home: const MainScreen(),
    ),
  ));
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    messages.setMockMethodCallHandler(record, null);
  });
  await tester.pumpAndSettle();
}
