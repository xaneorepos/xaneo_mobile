import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:xaneo/providers/playback_provider.dart';
import 'package:xaneo/services/audio/xaneo_audio_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late _Handler handler;
  late PlaybackProvider playback;
  late List<PlaybackItem> tracks;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('xaneo-playback-test-');
    tracks = ['a', 'b', 'c']
        .map((title) => PlaybackItem(
              url: (File('${directory.path}/$title.mp3')..createSync()).path,
              title: title,
              subtitle: '',
            ))
        .toList();
    handler = _Handler();
    playback = PlaybackProvider(handler);
  });

  tearDown(() async {
    playback.dispose();
    await directory.delete(recursive: true);
  });

  test('selecting another loaded track seeks without rebuilding the queue',
      () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[0].url);
    expect(handler.playlistLoads, [0]);
    expect(playback.currentAudioUrl, tracks[0].url);

    await playback.playFromPlaylist(tracks, selectedUrl: tracks[2].url);
    expect(handler.playlistLoads, [0]);
    expect(handler.player.seeks, [2]);
    expect(playback.currentAudioUrl, tracks[2].url);
    expect(playback.isPlaying, isTrue);
    expect(playback.isLoading, isFalse);
  });

  test('a newer tap wins when the previous native load is still pending',
      () async {
    final gate = Completer<void>();
    handler.firstLoadGate = gate;
    final first = playback.playFromPlaylist(tracks, selectedUrl: tracks[0].url);
    await handler.loadStarted.future;
    final last = playback.playFromPlaylist(tracks, selectedUrl: tracks[1].url);
    expect(playback.currentAudioUrl, tracks[1].url);

    gate.complete();
    await Future.wait([first, last]);
    expect(handler.playlistLoads, [0, 1]);
    expect(handler.player.playedIndices, [1]);
    expect(playback.currentAudioUrl, tracks[1].url);
    expect(playback.isLoading, isFalse);
  });

  test('opening a standalone track discards the previous queue index',
      () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[2].url);
    final voice = (File('${directory.path}/voice.wav')..createSync()).path;
    await playback.play(voice, 'Voice message', '', mimeType: 'audio/wav');
    expect(handler.singleLoads, 1);
    expect(playback.currentAudioUrl, voice);
    expect(playback.currentIndex, -1);
    expect(playback.hasNext, isFalse);
  });
  test('buffering reports waiting and pause still works while buffering',
      () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[0].url);
    handler.player.setProcessingState(ProcessingState.buffering);
    expect(playback.isPlaying, isFalse);
    expect(playback.isLoading, isTrue);

    playback.pause();
    await Future<void>.delayed(Duration.zero);
    expect(handler.player.playing, isFalse);
    expect(playback.isLoading, isFalse);
  });

  test('an interruption reloads the same track at its last position', () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[1].url);
    await playback.seek(const Duration(seconds: 39));
    handler.player.fail();
    await handler.player.waitForPlayCalls(2);
    expect(handler.playlistLoads, [1, 1]);
    expect(playback.currentAudioUrl, tracks[1].url);
    expect(playback.position, const Duration(seconds: 39));
    expect(playback.isPlaying, isTrue);

    handler.player.fail();
    await Future<void>.delayed(Duration.zero);
    expect(handler.playlistLoads, [1, 1]);
    expect(playback.isPlaying, isFalse);
    expect(playback.isLoading, isFalse);
    expect(playback.currentAudioUrl, tracks[1].url);
  });

  test('a failed seek reloads and a later seek is still accepted', () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[0].url);
    handler.player.failNextSeek = true;
    await playback.seek(const Duration(seconds: 22));
    expect(handler.playlistLoads, [0, 0]);
    expect(playback.position, const Duration(seconds: 22));
    expect(playback.isPlaying, isTrue);

    await playback.seek(const Duration(seconds: 45));
    expect(playback.position, const Duration(seconds: 45));
  });

  test('seeking on a paused track leaves it paused', () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks[0].url);
    playback.pause();
    await Future<void>.delayed(Duration.zero);
    await playback.seek(const Duration(seconds: 20));
    expect(playback.position, const Duration(seconds: 20));
    expect(playback.isPlaying, isFalse);
    expect(handler.player.playedIndices, [0]);
  });

  test('after the last item ends, play starts at the beginning', () async {
    await playback.playFromPlaylist(tracks, selectedUrl: tracks.last.url);
    handler.player.setProcessingState(ProcessingState.completed);
    await Future<void>.delayed(Duration.zero);
    expect(playback.isPlaying, isFalse);
    expect(handler.player.playing, isFalse);
    expect(playback.position, handler.player.duration);

    playback.resume();
    await handler.player.waitForPlayCalls(2);
    expect(playback.position, Duration.zero);
    expect(playback.isPlaying, isTrue);
    expect(handler.playlistLoads, [2]);
  });
}

class _Handler implements XaneoAudioHandler {
  @override
  final _Player player = _Player();
  final loadStarted = Completer<void>();
  final playlistLoads = <int>[];
  Completer<void>? firstLoadGate;
  int singleLoads = 0;

  @override
  Future<void> loadPlaylist({
    required List<AudioSource> sources,
    required List<MediaItem> items,
    required int initialIndex,
  }) async {
    playlistLoads.add(initialIndex);
    if (!loadStarted.isCompleted) {
      loadStarted.complete();
      await firstLoadGate?.future;
    }
    player.setIndex(initialIndex);
  }

  @override
  Future<void> loadSingle({
    required AudioSource source,
    required MediaItem item,
  }) async {
    singleLoads++;
    player.setIndex(0);
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {}

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {}

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() => player.pause();

  @override
  Future<void> disposeHandler() async {
    await player.pause();
    await player.indices.close();
    await player.states.close();
    await player.errors.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Player implements AudioPlayer {
  final indices = StreamController<int?>.broadcast(sync: true);
  final states = StreamController<PlayerState>.broadcast(sync: true);
  final errors = StreamController<PlayerException>.broadcast(sync: true);
  final seeks = <int>[];
  final playedIndices = <int>[];
  Completer<void>? _playingUntilPaused;
  int _index = 0;
  Duration _position = Duration.zero;
  bool failNextSeek = false;

  @override
  ProcessingState processingState = ProcessingState.ready;

  @override
  int get currentIndex => _index;

  @override
  Stream<PlayerException> get errorStream => errors.stream;

  void setProcessingState(ProcessingState value) {
    processingState = value;
    states.add(PlayerState(playing, value));
  }

  void fail() => errors.add(PlayerException(1, 'test interruption', _index));

  Future<void> waitForPlayCalls(int count) async {
    for (var i = 0; i < 100 && playedIndices.length < count; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(playedIndices.length, count);
  }

  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<int?> get currentIndexStream => indices.stream;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<LoopMode> get loopModeStream => const Stream.empty();
  @override
  Stream<bool> get shuffleModeEnabledStream => const Stream.empty();
  @override
  Duration? get duration => const Duration(minutes: 2);
  @override
  Duration get position => _position;
  @override
  bool get playing => _playingUntilPaused != null;

  void setIndex(int index) {
    _index = index;
    _position = Duration.zero;
    processingState = ProcessingState.ready;
    indices.add(index);
  }

  @override
  Future<void> play() {
    if (playing) return Future.value();
    final pending = _playingUntilPaused = Completer<void>();
    playedIndices.add(_index);
    states.add(PlayerState(true, processingState));
    return pending.future;
  }

  @override
  Future<void> pause() async {
    _playingUntilPaused?.complete();
    _playingUntilPaused = null;
    states.add(PlayerState(false, processingState));
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (failNextSeek) {
      failNextSeek = false;
      throw StateError('test seek error');
    }
    if (index != null) {
      seeks.add(index);
      setIndex(index);
    }
    _position = position ?? Duration.zero;
    if (processingState == ProcessingState.completed) {
      setProcessingState(ProcessingState.ready);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
