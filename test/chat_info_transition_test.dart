import 'dart:async';
import 'dart:convert';
import 'dart:io';

// The cache manager returns a package:file File.
// ignore: depend_on_referenced_packages
import 'package:file/local.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:xaneo/l10n/app_localizations.dart';
import 'package:xaneo/models/chat/chat_model.dart';
import 'package:xaneo/providers/playback_provider.dart';
import 'package:xaneo/screens/chat/chat_info_screen.dart';
import 'package:xaneo/services/avatar_cache_service.dart';
import 'package:xaneo/services/chat/chat_local_repository.dart';
import 'package:xaneo/services/database/app_database.dart';
import 'package:xaneo/widgets/common/avatar_widget.dart';
import 'package:xaneo/widgets/common/track_artwork.dart';
import 'package:xaneo/widgets/voice_waveform_slider.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('the avatar moves to the profile before history loads', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 780);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.padding = const FakeViewPadding(top: 72);
    addTearDown(tester.view.resetPadding);
    final repository = _LocalChats();
    await tester.pumpWidget(_app(repository));
    final initial = tester.getRect(find.byType(AvatarWidget));

    await tester.tap(find.byType(AvatarWidget));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    final shuttle = find.byWidgetPredicate(
      (widget) =>
          widget is FittedBox &&
          widget.child is Material &&
          (widget.child! as Material).child is AvatarWidget,
    );
    expect(shuttle, findsOneWidget);
    final inFlight = tester.getRect(shuttle);
    expect(inFlight.center.dy, greaterThan(initial.center.dy));
    expect(inFlight.width, greaterThan(initial.width));
    expect(inFlight.width, lessThan(96));
    expect(repository.lookups, 0);
    expect(find.text('На связи после шести'), findsOneWidget);
    expect(find.text('@sasha_m'), findsOneWidget);

    await tester.pumpAndSettle();
    final destination = tester.getRect(find.byType(AvatarWidget));
    expect(destination.width, 96);
    final backButton = find.ancestor(
      of: find.byType(BackButtonIcon),
      matching: find.byType(IconButton),
    );
    expect(destination.top, tester.getRect(backButton).bottom);
    expect(
      destination.center.dx,
      tester.view.physicalSize.width / tester.view.devicePixelRatio / 2,
    );
    expect(destination.center.dy, greaterThan(inFlight.center.dy));
    expect(repository.lookups, 1);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(shuttle, findsOneWidget);
    expect(tester.getRect(shuttle).width, lessThan(destination.width));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(AvatarWidget)), initial);
  });

  testWidgets('tablet shows profile details beside shared materials', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1080, 680);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_app(_LocalChats(), reduceMotion: true));
    await tester.tap(find.byType(AvatarWidget));
    await tester.pumpAndSettle();

    final profile = find.text('@sasha_m');
    final tabs = find.byType(TabBar);
    expect(tester.getRect(profile).right, lessThan(tester.getRect(tabs).left));
    await tester.tap(find.text('Файлы'));
    await tester.pumpAndSettle();
    expect(DefaultTabController.of(tester.element(tabs)).index, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a loaded PNG stays visible throughout the avatar transition', (
    tester,
  ) async {
    const url = 'https://avatars.example.test/portrait.png';
    final folder = Directory.systemTemp.createTempSync('xaneo-avatar-test-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/portrait.png')
      ..writeAsBytesSync(base64Decode(_testPng));
    final files = _AvatarFiles(file.path);
    final cache = AvatarCacheService(cache: files);
    await tester.runAsync(() async {
      final stream = cache.imageFor(url).resolve(ImageConfiguration.empty);
      final loaded = Completer<void>();
      final listener = ImageStreamListener(
        (info, _) {
          info.dispose();
          loaded.complete();
        },
        onError: loaded.completeError,
      );
      stream.addListener(listener);
      try {
        await loaded.future;
      } finally {
        stream.removeListener(listener);
      }
    });
    await tester.pumpWidget(
      Provider<AvatarCacheService>.value(
        value: cache,
        child: _app(_LocalChats(), avatar: url),
      ),
    );

    void expectPhoto() {
      final images = tester.widgetList<RawImage>(find.byType(RawImage));
      expect(images.any((widget) => widget.image != null), isTrue);
      expect(find.text('С'), findsNothing);
      expect(files.reads, 1);
    }

    expectPhoto();
    await tester.tap(find.byType(AvatarWidget));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expectPhoto();
    await tester.pump(const Duration(milliseconds: 180));
    expectPhoto();
    await tester.pumpAndSettle();
    expectPhoto();

    await tester.tap(find.byType(BackButtonIcon));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expectPhoto();
    await tester.pumpAndSettle();
    expectPhoto();
  });

  testWidgets('shared materials tabs scroll and select on a narrow screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(_app(_LocalChats(), reduceMotion: true));
    await tester.tap(find.byType(AvatarWidget));
    await tester.pumpAndSettle();

    final tabs = find.byType(TabBar);
    expect(tester.widget<TabBar>(tabs).isScrollable, isTrue);
    expect(find.text('0'), findsNothing);
    await tester.drag(tabs, const Offset(-300, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ссылки'));
    await tester.pumpAndSettle();
    expect(DefaultTabController.of(tester.element(tabs)).index, 4);
  });

  testWidgets('media starts just below the tabs with a top safe inset', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 72);
    addTearDown(tester.view.resetPadding);
    final repository = _LocalChats(
      messages: [
        Message(
          id: 1,
          serverMessageId: '1',
          chatId: 1,
          senderId: 'contact',
          textContent: '',
          fileUrl:
              '{"file_name":"clip.mp4","file_id":"1","mime_type":"video/mp4"}',
          isRead: true,
          timestamp: DateTime.utc(2026),
        ),
      ],
    );
    await tester.pumpWidget(_app(repository, reduceMotion: true));
    await tester.tap(find.byType(AvatarWidget));
    final thumbnail = find.ancestor(
      of: find.byIcon(Icons.videocam_rounded),
      matching: find.byType(ClipRRect),
    );

    // Give history classification time to finish in its worker isolate.
    for (var i = 0; i < 30 && thumbnail.evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pump();
    expect(thumbnail, findsOneWidget);
    final tabBottom = tester.getRect(find.byType(TabBar)).bottom;
    expect(tester.getRect(thumbnail).top - tabBottom, closeTo(8, 1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shared material rows retain actions and use audio metadata', (
    tester,
  ) async {
    Message attachment(int id, Map<String, dynamic> data) => Message(
          id: id,
          serverMessageId: '$id',
          chatId: 1,
          senderId: 'me',
          textContent: '',
          fileUrl: jsonEncode({'file_id': '$id', ...data}),
          isRead: true,
          timestamp: DateTime.utc(2026),
        );
    final playback = _SharedPlayback();
    final repository = _LocalChats(messages: [
      attachment(1, {'file_name': 'Смета.pdf', 'mime_type': 'application/pdf'}),
      attachment(2, {
        'type': 'voice',
        'file_name': 'voice_1.wav',
        'mime_type': 'audio/wav',
        'duration': 24,
        'waveform': [0.2, 0.5, 1.0, 0.6],
      }),
      attachment(3, {
        'file_name': 'track.mp3',
        'mime_type': 'audio/mpeg',
        'audio_metadata': {
          'title': 'Тихий двор',
          'artist': 'Маяк',
          'duration': 209,
        },
      }),
    ]);
    await tester.pumpWidget(
      ChangeNotifierProvider<PlaybackProvider>.value(
        value: playback,
        child: _app(repository, reduceMotion: true),
      ),
    );
    await tester.tap(find.byType(AvatarWidget));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Файлы'));
    final fileName = find.text('Смета.pdf');
    for (var i = 0; i < 30 && fileName.evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    expect(fileName, findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsOneWidget);

    await tester.tap(find.text('Голос'));
    await tester.pump();
    expect(find.byType(VoiceWaveformSlider), findsOneWidget);
    expect(find.text('0:24'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(playback.lastDuration, const Duration(seconds: 24));

    final musicTab = find.text('Музыка');
    await tester.pumpAndSettle();
    await tester.ensureVisible(musicTab);
    await tester.pumpAndSettle();
    await tester.tap(musicTab);
    await tester.pumpAndSettle();
    expect(find.byType(TrackArtwork), findsOneWidget);
    expect(find.text('Тихий двор'), findsOneWidget);
    expect(find.text('Маяк'), findsOneWidget);
    expect(find.text('3:29'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    expect(playback.lastDuration, const Duration(seconds: 209));
    expect(playback.lastPlaylist?.map((item) => item.title), ['Тихий двор']);
    await tester.pumpWidget(const SizedBox.shrink());
    playback.dispose();
  });

  testWidgets('reduced motion opens chat info immediately', (tester) async {
    await tester.pumpWidget(_app(_LocalChats(), reduceMotion: true));
    await tester.tap(find.byType(AvatarWidget));
    await tester.pumpAndSettle();

    expect(find.byType(ChatInfoScreen), findsOneWidget);
    expect(tester.getSize(find.byType(AvatarWidget)).width, 96);
    expect(find.text('На связи после шести'), findsOneWidget);
  });
}

Widget _app(
  _LocalChats repository, {
  bool reduceMotion = false,
  String? avatar,
}) {
  final chat = ChatModel(
    id: 'profile-transition',
    name: 'Саша Морозова',
    avatar: avatar,
    isPersonal: true,
    otherUser: const {'username': 'sasha_m', 'bio': 'На связи после шести'},
  );
  return Provider<LocalChatRepository>.value(
    value: repository,
    child: MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            leading: GestureDetector(
              onTap: () => ChatInfoScreen.open(context, chat),
              child: Center(
                child: ChatInfoScreen.avatarHero(
                  chat.id,
                  AvatarWidget(
                      username: chat.name, avatar: chat.avatar, size: 30),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LocalChats implements LocalChatRepository {
  _LocalChats({this.messages});

  final List<Message>? messages;
  int lookups = 0;

  @override
  Future<int?> getLocalChatId(String serverChatId) async {
    lookups++;
    return messages == null ? null : 1;
  }

  @override
  Stream<List<Message>> watchMessagesForChat(int chatId) =>
      Stream.value(messages ?? const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _testPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGPY6Ni70bGXAUIBACqCBf24Fc5qAAAAAElFTkSuQmCC';

class _AvatarFiles implements BaseCacheManager {
  _AvatarFiles(this.path);

  final String path;
  int reads = 0;

  @override
  getSingleFile(
    String url, {
    String? key,
    Map<String, String>? headers,
  }) async {
    reads++;
    return const LocalFileSystem().file(path);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SharedPlayback extends ChangeNotifier implements PlaybackProvider {
  Duration? lastDuration;

  @override
  String? get currentAudioUrl => null;

  @override
  Future<void> play(
    String url,
    String title,
    String subtitle, {
    String? mimeType,
    Duration? duration,
    Uri? artUri,
  }) async {
    lastDuration = duration;
  }

  @override
  Future<void> playFromPlaylist(
    List<PlaybackItem> items, {
    required String selectedUrl,
  }) async {
    lastDuration =
        items.singleWhere((item) => item.url == selectedUrl).duration;
    lastPlaylist = items;
  }

  List<PlaybackItem>? lastPlaylist;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
