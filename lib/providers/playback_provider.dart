import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../services/audio/audio_track_cache.dart';
import '../services/audio/media_artwork_service.dart';
import '../services/audio/xaneo_audio_handler.dart';
import '../services/auth/token_storage.dart';
import '../utils/ssl_helper.dart';

class PlaybackItem {
  final String url;
  final String title;
  final String subtitle;
  final String? mimeType;
  final Duration? duration;
  final Uri? artUri;
  final Map<String, dynamic>? payload;

  PlaybackItem({
    required this.url,
    required this.title,
    required this.subtitle,
    this.mimeType,
    this.duration,
    this.artUri,
    this.payload,
  });
}

/// Глобальный провайдер воспроизведения музыки и голосовых сообщений.
class PlaybackProvider extends ChangeNotifier {
  PlaybackProvider(this._audioHandler) : _player = _audioHandler.player {
    _initializePlayerSubscriptions();
  }

  final XaneoAudioHandler _audioHandler;
  final AudioPlayer _player;
  AudioTrackCache? _trackCache;
  Object? _trackCacheDatabaseIdentity;
  StreamSubscription<Set<String>>? _cachedTracksSub;
  StreamSubscription? _playerStateSub;
  StreamSubscription? _positionSub;
  StreamSubscription? _durationSub;
  StreamSubscription? _currentIndexSub;
  StreamSubscription? _playbackEventSub;
  StreamSubscription<PlayerException>? _playerErrorSub;
  StreamSubscription? _loopModeSub;
  StreamSubscription? _shuffleModeSub;

  String? _currentAudioUrl;
  String _title = '';
  String _subtitle = '';
  Uri? _currentArtUri;
  bool _isPlaying = false;
  bool _isInitialized = false;
  Duration _position = Duration.zero;
  Duration _confirmedPosition = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isLoading = false;
  bool _isBuffering = false;
  bool _resumeAfterLoad = true;
  bool _needsReload = false;
  bool _retriedTrack = false;
  PlaybackItem? _activeAudioItem;
  Timer? _bufferTimeout;
  int _seekRequest = 0;
  final Map<String, double> _downloadProgressByUrl = <String, double>{};
  bool _isSeeking = false;
  bool _isVideo = false;
  bool _playerControlsDismissed = false;

  LoopMode _loopMode = LoopMode.off;
  LoopMode get loopMode => _loopMode;

  bool _isShuffle = false;
  bool get isShuffle => _isShuffle;

  Duration? _seekTargetPosition;
  DateTime? _seekCompletedAt;
  static const _seekSettleWindow = Duration(milliseconds: 600);

  String? get currentAudioUrl => _currentAudioUrl;
  String get title => _title;
  String get subtitle => _subtitle;
  Uri? get currentArtUri => _currentArtUri;
  bool get isPlaying => _isPlaying;
  bool get isInitialized => _isInitialized;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get isLoading => _isLoading || _isBuffering;
  double downloadProgressFor(String url) =>
      (_downloadProgressByUrl[_stableCacheKey(url)] ?? 0.0)
          .clamp(0.0, 1.0)
          .toDouble();
  bool get isVideo => _isVideo;
  bool get showPlayerControls =>
      _currentAudioUrl != null && !_playerControlsDismissed;

  void attachTrackCache(AudioTrackCache cache) {
    if (identical(_trackCacheDatabaseIdentity, cache.databaseIdentity)) return;
    _cachedTracksSub?.cancel();
    _trackCache = cache;
    _trackCacheDatabaseIdentity = cache.databaseIdentity;
    _downloadProgressByUrl.clear();
    _cachedTracksSub = cache.watchCachedSourceUrls().listen(
      (sourceUrls) {
        _downloadProgressByUrl.removeWhere(
          (url, progress) => progress >= 1.0 && !sourceUrls.contains(url),
        );
        for (final sourceUrl in sourceUrls) {
          _downloadProgressByUrl[sourceUrl] = 1.0;
        }
        notifyListeners();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (kDebugMode) {
          debugPrint('Audio cache state subscription failed: $error');
        }
      },
    );
  }

  List<PlaybackItem> _playlist = [];
  int _currentIndex = -1;
  List<PlaybackItem>? _loadedPlaylist;
  int _selection = 0;
  bool _disposed = false;
  Future<void> _playerCommands = Future<void>.value();

  bool _isCurrentSelection(int selection) =>
      !_disposed && selection == _selection;

  Future<void> _runPlayerCommand(
    int selection,
    Future<void> Function() command,
  ) {
    final result = _playerCommands.then((_) async {
      if (_isCurrentSelection(selection)) await command();
    });
    _playerCommands =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  List<String> _queue = [];
  int _queueIndex = -1;

  List<PlaybackItem> get playlist => List.unmodifiable(_playlist);
  int get currentIndex => _currentIndex;
  bool get hasNext =>
      _playlist.isNotEmpty &&
      (_loopMode == LoopMode.all ||
          (_currentIndex >= 0 && _currentIndex < _playlist.length - 1));
  bool get hasPrevious =>
      _playlist.isNotEmpty && (_loopMode == LoopMode.all || _currentIndex > 0);

  String _safeUrlForLog(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme) return '<local-file>';
    final port = uri.hasPort ? ':${uri.port}' : '';
    final queryMarker = uri.hasQuery ? '?<redacted>' : '';
    return '${uri.scheme}://${uri.host}$port${uri.path}$queryMarker';
  }

  void _initializePlayerSubscriptions() {
    _playbackEventSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stack) => _onAudioError(error),
    );
    _playerErrorSub = _player.errorStream.listen(_onAudioError);

    _playerStateSub = _player.playerStateStream.listen((state) {
      if (_isLoading || _isVideo || _currentAudioUrl == null || _needsReload) {
        return;
      }
      _syncAudioState(state);
      if (_isPlaying && !_isSeeking) _resumeAfterLoad = true;
      if (state.processingState == ProcessingState.completed) {
        if (_duration > Duration.zero) _position = _duration;
        if (state.playing && !_isSeeking) {
          unawaited(_completeTrack(_selection));
        }
      }
      notifyListeners();
    });

    _currentIndexSub = _player.currentIndexStream.listen((index) {
      final loaded = _loadedPlaylist;
      if (_isLoading ||
          loaded == null ||
          !_samePlaylist(loaded, _playlist) ||
          index == null ||
          index < 0 ||
          index >= loaded.length ||
          index == _currentIndex) {
        return;
      }
      final item = loaded[index];
      _activeAudioItem = item;
      _retriedTrack = false;
      _isSeeking = false;
      _seekRequest++;
      _seekTargetPosition = null;
      _seekCompletedAt = null;
      _currentIndex = index;
      _currentAudioUrl = item.url;
      _title = item.title;
      _subtitle = item.subtitle;
      _currentArtUri = item.artUri;
      _position = Duration.zero;
      _confirmedPosition = Duration.zero;
      _duration = item.duration ?? Duration.zero;
      notifyListeners();
      if (_player.playing) _cachePlayingTrack(item);
    });

    _positionSub = _player.positionStream.listen((pos) {
      if (_isSeeking ||
          _isLoading ||
          _isVideo ||
          _needsReload ||
          _currentAudioUrl == null) {
        return;
      }

      if (_seekTargetPosition != null && _seekCompletedAt != null) {
        final elapsed = DateTime.now().difference(_seekCompletedAt!);
        if (elapsed < _seekSettleWindow) {
          final drift = _seekTargetPosition! - pos;
          if (drift > const Duration(milliseconds: 300)) {
            return;
          }
        } else {
          _seekTargetPosition = null;
          _seekCompletedAt = null;
        }
      }

      if (_player.processingState == ProcessingState.completed &&
          _duration > Duration.zero) {
        return;
      }
      _confirmedPosition = pos;
      _position = pos;
      notifyListeners();
    });

    _durationSub = _player.durationStream.listen((dur) {
      if (_isLoading || _isVideo || _currentAudioUrl == null) return;
      if (dur != null && dur > Duration.zero && dur != _duration) {
        _duration = dur;
        notifyListeners();
      }
    });

    _loopModeSub = _player.loopModeStream.listen((mode) {
      if (_loopMode == mode) return;
      _loopMode = mode;
      notifyListeners();
    });

    _shuffleModeSub = _player.shuffleModeEnabledStream.listen((enabled) {
      if (_isShuffle == enabled) return;
      _isShuffle = enabled;
      notifyListeners();
    });
  }

  void setQueue(List<String> urls, int startIndex) {
    _queue = List<String>.from(urls);
    _queueIndex = startIndex;
  }

  final Map<String, Future<String>> _audioDownloads = {};

  Future<String> _ensureLocalFile(
    PlaybackItem item, {
    bool download = true,
  }) {
    if (!download || !item.url.startsWith('http')) {
      return _resolveLocalFile(item, download: download);
    }
    final key = _stableCacheKey(item.url);
    return _audioDownloads.putIfAbsent(
      key,
      () => _resolveLocalFile(item, download: true).whenComplete(() {
        _audioDownloads.remove(key);
      }),
    );
  }

  Future<String> _resolveLocalFile(
    PlaybackItem item, {
    required bool download,
  }) async {
    final metadata = _cacheMetadata(item);
    await _saveMetadata(metadata);
    File? partialDownload;
    try {
      if (!item.url.startsWith('http')) {
        final localFile = File(item.url);
        if (await localFile.exists() &&
            !await (_trackCache?.hasAudio(metadata.sourceUrl) ??
                Future<bool>.value(false))) {
          await _trackCache?.storeFile(metadata, localFile);
        }
        _setDownloadProgress(item.url, 1.0);
        return item.url;
      }

      final tempDir = await getTemporaryDirectory();
      String ext = '.mp3';
      if (item.mimeType != null) {
        final mime = item.mimeType!.toLowerCase();
        if (mime.contains('webm')) {
          ext = '.webm';
        } else if (mime.contains('ogg') || mime.contains('opus')) {
          ext = '.ogg';
        } else if (mime.contains('mp3')) {
          ext = '.mp3';
        } else if (mime.contains('wav')) {
          ext = '.wav';
        } else if (mime.contains('m4a') || mime.contains('aac')) {
          ext = '.m4a';
        } else if (mime.contains('flac')) {
          ext = '.flac';
        }
      }

      final restored = await _trackCache?.restoreFile(
        metadata.sourceUrl,
        tempDir,
        extension: ext,
      );
      if (restored != null && await restored.exists()) {
        _setDownloadProgress(item.url, 1.0);
        return restored.path;
      }

      final baseUrl = item.url.split('?').first;
      final safeName = baseUrl.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
      final shortName = safeName.length > 50
          ? safeName.substring(safeName.length - 50)
          : safeName;
      final localFilePath =
          '${tempDir.path}/audio_${metadata.sourceUrl.hashCode}_$shortName$ext';
      final file = File(localFilePath);

      if (await file.exists() && await file.length() > 0) {
        _setDownloadProgress(item.url, 1.0);
        await _trackCache?.storeFile(metadata, file);
        debugPrint(
            '📁 [Audio Cache] Found file (${await file.length()} bytes): $localFilePath');
        return localFilePath;
      }

      if (!download) return item.url;

      final freshToken = await TokenStorage().getAccessToken();
      Uri targetUri = Uri.parse(item.url);
      if (freshToken != null && freshToken.isNotEmpty) {
        final newParams = Map<String, String>.from(targetUri.queryParameters);
        newParams['token'] = freshToken;
        targetUri = targetUri.replace(queryParameters: newParams);
      }
      final downloadUrl = targetUri.toString();

      if (kDebugMode) {
        debugPrint(
          '⬇️ [Audio Download] ${_safeUrlForLog(downloadUrl)}',
        );
      }

      _setDownloadProgress(item.url, 0.0);

      final dio = Dio();
      (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        final client = HttpClient();
        client.badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
        return client;
      };

      partialDownload = File('$localFilePath.part');
      final response = await dio.download(
        downloadUrl,
        partialDownload.path,
        options: Options(
          headers: freshToken != null && freshToken.isNotEmpty
              ? {'Authorization': 'Bearer $freshToken'}
              : {},
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            _setDownloadProgress(
              item.url,
              received >= total ? 1.0 : received / total,
            );
          }
        },
      );

      final statusCode = response.statusCode ?? 0;
      if (statusCode >= 200 &&
          statusCode < 300 &&
          await partialDownload.length() > 0) {
        await partialDownload.rename(localFilePath);
        partialDownload = null;
        _setDownloadProgress(item.url, 1.0);
        await _trackCache?.storeFile(metadata, file);
        debugPrint(
            '✅ [Audio Download] Completed (${await file.length()} bytes): $localFilePath');
        return localFilePath;
      }
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint(
          '⚠️ [Audio Download Error] ${_safeUrlForLog(item.url)}: '
          '$e\n$stack',
        );
      }
    } finally {
      if (partialDownload != null) {
        try {
          if (await partialDownload.exists()) await partialDownload.delete();
        } catch (_) {}
      }
    }

    return item.url;
  }

  void _setDownloadProgress(String url, double progress) {
    if (_disposed) return;
    final cacheKey = _stableCacheKey(url);
    final normalized = progress.clamp(0.0, 1.0).toDouble();
    final previous = _downloadProgressByUrl[cacheKey];
    if (previous != null &&
        normalized < 1.0 &&
        (normalized - previous).abs() < 0.005) {
      return;
    }
    _downloadProgressByUrl[cacheKey] = normalized;
    notifyListeners();
  }

  AudioTrackMetadata _cacheMetadata(PlaybackItem item) => AudioTrackMetadata(
        sourceUrl: _stableCacheKey(item.url),
        title: item.title,
        artist: item.subtitle,
        album: item.payload?['album']?.toString() ?? '',
        mimeType: item.mimeType,
        duration: item.duration,
        artworkUri: item.artUri,
      );

  String _stableCacheKey(String sourceUrl) {
    final uri = Uri.tryParse(sourceUrl);
    if (uri == null || !uri.hasScheme) return sourceUrl;
    final query = Map<String, String>.from(uri.queryParameters)
      ..remove('token');
    return uri
        .replace(queryParameters: query.isEmpty ? null : query)
        .toString();
  }

  Future<void> _saveMetadata(AudioTrackMetadata metadata) async {
    try {
      await _trackCache?.saveMetadata(metadata);
    } catch (error, stack) {
      debugPrint('⚠️ [Audio Cache] Failed to save metadata: $error\n$stack');
    }
  }

  MediaItem _mediaItem(PlaybackItem item, {Uri? artwork}) => MediaItem(
        id: item.url,
        album: item.subtitle.isNotEmpty ? item.subtitle : 'Xaneo Music',
        title: item.title.isNotEmpty ? item.title : 'Аудиозапись',
        artist: item.subtitle.isNotEmpty ? item.subtitle : 'Xaneo',
        duration: item.duration,
        artUri: artwork ?? item.artUri,
      );

  Future<AudioSource> _createAudioSource(
    PlaybackItem item,
    MediaItem metadata, {
    required bool download,
  }) async {
    final path = await _ensureLocalFile(item, download: download);
    final uri = Uri.tryParse(path);
    if (uri != null &&
        (uri.scheme == 'http' ||
            uri.scheme == 'https' ||
            uri.scheme == 'file')) {
      return AudioSource.uri(uri, tag: metadata);
    }
    return AudioSource.file(path, tag: metadata);
  }

  int _beginSelection(PlaybackItem item, {required int index}) {
    final selection = ++_selection;
    _activeAudioItem = item;
    _needsReload = false;
    _retriedTrack = false;
    _resumeAfterLoad = true;
    _clearBuffering();
    _currentIndex = index;
    _currentAudioUrl = item.url;
    _title = item.title;
    _subtitle = item.subtitle;
    _currentArtUri = item.artUri;
    _position = Duration.zero;
    _confirmedPosition = Duration.zero;
    _duration = item.duration ?? Duration.zero;
    _isPlaying = false;
    _isInitialized = false;
    _isLoading = true;
    _isVideo = false;
    _isSeeking = false;
    _seekTargetPosition = null;
    _seekCompletedAt = null;
    _playerControlsDismissed = false;
    notifyListeners();
    return selection;
  }

  void _finishSelection(int selection, PlaybackItem item) {
    _isInitialized = true;
    _isLoading = false;
    _needsReload = false;
    _confirmedPosition = _player.position;
    _position = _confirmedPosition;
    final actual = _player.duration;
    if (actual != null && actual > Duration.zero) _duration = actual;
    _syncAudioState(PlayerState(_player.playing, _player.processingState));
    notifyListeners();
    if (!_isCurrentSelection(selection) ||
        _playerControlsDismissed ||
        !_resumeAfterLoad) {
      return;
    }
    _requestAudioPlay(selection);
    unawaited(_updateArtwork(selection, item));
    if (_loadedPlaylist != null) _cachePlayingTrack(item);
  }

  void _requestAudioPlay(int selection) {
    if (!_isCurrentSelection(selection) ||
        _playerControlsDismissed ||
        !_resumeAfterLoad) {
      return;
    }
    unawaited(_player.play().catchError((Object error, StackTrace stack) {
      if (_isCurrentSelection(selection)) _onAudioError(error, resume: true);
    }));
  }

  void _syncAudioState(PlayerState state) {
    _isPlaying =
        state.playing && state.processingState == ProcessingState.ready;
    final buffering = state.playing &&
        state.processingState != ProcessingState.ready &&
        state.processingState != ProcessingState.completed;
    if (buffering && !_isBuffering) {
      _isBuffering = true;
      final selection = _selection;
      _bufferTimeout = Timer(const Duration(seconds: 12), () {
        if (_isCurrentSelection(selection) && _isBuffering) {
          _onAudioError(TimeoutException('Audio buffering timed out'),
              resume: true);
        }
      });
    } else if (!buffering) {
      _clearBuffering();
    }
    if (_isPlaying && _playerControlsDismissed) {
      _playerControlsDismissed = false;
      _resumeAfterLoad = true;
    }
  }

  void _clearBuffering() {
    _isBuffering = false;
    _bufferTimeout?.cancel();
    _bufferTimeout = null;
  }

  Future<void> _completeTrack(int selection) async {
    try {
      await _runPlayerCommand(selection, () async {
        if (_player.processingState != ProcessingState.completed ||
            !_player.playing ||
            _isSeeking) {
          return;
        }
        await _audioHandler.pause();
      });
      if (!_isCurrentSelection(selection) ||
          _isSeeking ||
          _player.processingState != ProcessingState.completed ||
          _player.playing ||
          !_resumeAfterLoad) {
        return;
      }
      if (_loopMode == LoopMode.one) {
        await _seekAudio(Duration.zero, resumeAfterSeek: true);
      } else if (hasNext) {
        final next =
            _player.nextIndex ?? (_currentIndex + 1) % _playlist.length;
        await playItemAtIndex(next);
      }
    } catch (error) {
      if (_isCurrentSelection(selection)) _onAudioError(error, resume: false);
    }
  }

  void _onAudioError(Object error, {bool? resume}) {
    if (_isLoading || _isVideo || _activeAudioItem == null || _needsReload) {
      return;
    }
    if (error is PlayerException &&
        error.index != null &&
        error.index != _player.currentIndex) {
      return;
    }
    debugPrint('Audio playback was interrupted: $error');
    final shouldResume = _resumeAfterLoad &&
        (resume ?? (_player.playing || _isPlaying || _isBuffering));
    if (shouldResume && !_retriedTrack && !_playerControlsDismissed) {
      unawaited(_recoverAudio(
        _isSeeking ? _position : _confirmedPosition,
        resume: true,
      ));
    } else {
      _markAudioInterrupted(_selection);
    }
  }

  void _markAudioInterrupted(int selection) {
    if (!_isCurrentSelection(selection)) return;
    _needsReload = true;
    _isLoading = false;
    _isPlaying = false;
    _isSeeking = false;
    _resumeAfterLoad = false;
    _clearBuffering();
    notifyListeners();
    unawaited(_runPlayerCommand(selection, _audioHandler.pause)
        .catchError((Object _) {}));
  }

  Future<void> _recoverAudio(Duration position, {required bool resume}) async {
    final item = _activeAudioItem;
    if (item == null || _isVideo || _isLoading) return;
    final index = _currentIndex;
    final selection = ++_selection;
    _retriedTrack = true;
    _needsReload = false;
    _isLoading = true;
    _isPlaying = false;
    _isSeeking = false;
    _resumeAfterLoad = resume;
    _seekTargetPosition = null;
    _seekCompletedAt = null;
    _clearBuffering();
    notifyListeners();
    try {
      await _runPlayerCommand(selection, _audioHandler.pause);
      if (!_isCurrentSelection(selection)) return;
      if (index >= 0 && index < _playlist.length) {
        await _loadPlaylistSelection(selection, _playlist, index,
            position: position);
      } else {
        final metadata = _mediaItem(item);
        final source = await _createAudioSource(item, metadata, download: true);
        await _runPlayerCommand(selection, () async {
          await _audioHandler.loadSingle(source: source, item: metadata);
          await _finishAudioLoad(selection, item, position);
        });
      }
    } catch (error) {
      debugPrint('Audio recovery failed: $error');
      _markAudioInterrupted(selection);
    }
  }

  Future<void> _finishAudioLoad(
    int selection,
    PlaybackItem item,
    Duration position,
  ) async {
    if (!_isCurrentSelection(selection)) return;
    await _applyPlaybackModes();
    if (!_isCurrentSelection(selection)) return;
    if (position > Duration.zero) await _player.seek(position);
    if (_isCurrentSelection(selection)) _finishSelection(selection, item);
  }

  void _cachePlayingTrack(PlaybackItem item) {
    if (_trackCache == null || !item.url.startsWith('http')) return;
    unawaited(_ensureLocalFile(item));
  }

  Future<void> _updateArtwork(int selection, PlaybackItem item) async {
    try {
      final art = await MediaArtworkService.instance.artworkFor(
        trackId: item.url,
        title: item.title,
        source: item.artUri,
      );
      if (!_isCurrentSelection(selection) || _currentAudioUrl != item.url) {
        return;
      }
      _currentArtUri = art;
      _audioHandler.publishArtwork(item.url, art);
      notifyListeners();
    } catch (_) {
      // The track and its original artwork are already published.
    }
  }

  void _failSelection(int selection, Object error, StackTrace stack) {
    if (!_isCurrentSelection(selection)) return;
    debugPrint('Audio could not start: $error\n$stack');
    _loadedPlaylist = null;
    _currentIndex = -1;
    _activeAudioItem = null;
    _clearBuffering();
    _currentAudioUrl = null;
    _currentArtUri = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _isLoading = false;
    _isInitialized = false;
    _isPlaying = false;
    notifyListeners();
  }

  Future<void> play(
    String url,
    String title,
    String subtitle, {
    String? mimeType,
    Duration? duration,
    Uri? artUri,
  }) async {
    if (_currentAudioUrl == url && !_isVideo) {
      if (_isLoading) return;
      _playerControlsDismissed = false;
      _togglePlay();
      return;
    }

    final index = _playlist.indexWhere((item) => item.url == url);
    if (index >= 0) {
      await playItemAtIndex(index);
      return;
    }

    _playlist = [];
    _loadedPlaylist = null;
    final item = PlaybackItem(
      url: url,
      title: title,
      subtitle: subtitle,
      mimeType: mimeType,
      duration: duration,
      artUri: artUri,
    );
    final selection = _beginSelection(item, index: -1);
    try {
      await _runPlayerCommand(selection, _audioHandler.pause);
      if (!_isCurrentSelection(selection)) return;
      final metadata = _mediaItem(item);
      final source = await _createAudioSource(item, metadata, download: true);
      await _runPlayerCommand(selection, () async {
        await _audioHandler.loadSingle(source: source, item: metadata);
        await _finishAudioLoad(selection, item, Duration.zero);
      });
    } catch (error, stack) {
      _failSelection(selection, error, stack);
    }
  }

  void _togglePlay() {
    if (_isPlaying || _isBuffering) {
      pause();
    } else {
      resume();
    }
  }

  void pause() {
    _resumeAfterLoad = false;
    if (_isVideo) {
      _isPlaying = false;
      notifyListeners();
      return;
    }
    final selection = _selection;
    unawaited(_runPlayerCommand(selection, _audioHandler.pause)
        .catchError((Object error) {
      if (_isCurrentSelection(selection)) _onAudioError(error, resume: false);
    }));
  }

  void resume() {
    _resumeAfterLoad = true;
    if (_isVideo) {
      _isPlaying = true;
      notifyListeners();
      return;
    }
    if (_isLoading ||
        !_isInitialized ||
        _isSeeking ||
        _isPlaying ||
        _isBuffering) {
      return;
    }
    final atEnd = _player.processingState == ProcessingState.completed ||
        (_position >= _duration && _duration > Duration.zero);
    if (_needsReload || _player.processingState == ProcessingState.idle) {
      unawaited(_recoverAudio(atEnd ? Duration.zero : _position, resume: true));
    } else if (atEnd) {
      unawaited(_seekAudio(Duration.zero, resumeAfterSeek: true));
    } else {
      _requestAudioPlay(_selection);
    }
  }

  Future<void> playVideo(String url, String title, String subtitle,
      {Duration? duration}) async {
    if (_currentAudioUrl == url && _isVideo) {
      _togglePlay();
      return;
    }

    _playlist = [];
    _loadedPlaylist = null;
    final selection = _beginSelection(
      PlaybackItem(
          url: url, title: title, subtitle: subtitle, duration: duration),
      index: -1,
    );
    try {
      await _runPlayerCommand(selection, _audioHandler.stop);
      if (!_isCurrentSelection(selection)) return;
      _isVideo = true;
      _isPlaying = true;
      _isInitialized = true;
      _isLoading = false;
      notifyListeners();
    } catch (error, stack) {
      _failSelection(selection, error, stack);
    }
  }

  void setPlaying(bool playing) {
    if (_isPlaying != playing) {
      _isPlaying = playing;
      notifyListeners();
    }
  }

  void seekPreview(Duration pos) {
    if (!_isInitialized) return;
    if (_duration == Duration.zero) {
      return;
    }
    if (pos > _duration) pos = _duration;
    if (pos < Duration.zero) pos = Duration.zero;

    _position = pos;
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    if (!_isInitialized ||
        _isVideo ||
        _isLoading ||
        _duration == Duration.zero) {
      return;
    }
    if (pos > _duration) pos = _duration;
    if (pos < Duration.zero) pos = Duration.zero;
    final resumeAfterSeek = _resumeAfterLoad &&
        _player.playing &&
        _player.processingState != ProcessingState.completed;
    await _seekAudio(pos, resumeAfterSeek: resumeAfterSeek);
  }

  Future<void> _seekAudio(Duration position,
      {required bool resumeAfterSeek}) async {
    if (_needsReload || _player.processingState == ProcessingState.idle) {
      await _recoverAudio(position, resume: resumeAfterSeek);
      return;
    }
    final selection = _selection;
    final request = ++_seekRequest;
    bool isLatestSeek() =>
        _isCurrentSelection(selection) && request == _seekRequest;

    _isSeeking = true;
    _position = position;
    notifyListeners();
    try {
      await _runPlayerCommand(selection, () async {
        if (!isLatestSeek()) return;
        if (_player.processingState == ProcessingState.loading) {
          throw StateError('Audio source is loading during seek');
        }
        if (_player.processingState == ProcessingState.completed &&
            _player.playing) {
          await _audioHandler.pause();
        }
        if (!isLatestSeek()) return;
        await _player.seek(position);
        if (!isLatestSeek()) return;
        _confirmedPosition = _player.position;
        _position = _confirmedPosition;
        _seekTargetPosition = position;
        _seekCompletedAt = DateTime.now();
        _syncAudioState(PlayerState(_player.playing, _player.processingState));
        if (resumeAfterSeek && !_player.playing) _requestAudioPlay(selection);
      });
    } catch (error) {
      if (isLatestSeek()) {
        debugPrint('Audio seek failed: $error');
        await _recoverAudio(position,
            resume: resumeAfterSeek && _resumeAfterLoad);
      }
    } finally {
      if (isLatestSeek()) {
        _isSeeking = false;
        notifyListeners();
      }
    }
  }

  void toggleLoopMode() {
    switch (_loopMode) {
      case LoopMode.off:
        _loopMode = LoopMode.all;
        break;
      case LoopMode.all:
        _loopMode = LoopMode.one;
        break;
      case LoopMode.one:
        _loopMode = LoopMode.off;
        break;
    }
    _audioHandler.setRepeatMode(_toAudioServiceRepeatMode(_loopMode));
    notifyListeners();
  }

  void setLoopMode(LoopMode mode) {
    _loopMode = mode;
    _audioHandler.setRepeatMode(_toAudioServiceRepeatMode(mode));
    notifyListeners();
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    _audioHandler.setShuffleMode(
      _isShuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
    notifyListeners();
  }

  void setShuffle(bool enabled) {
    _isShuffle = enabled;
    _audioHandler.setShuffleMode(
      enabled ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
    notifyListeners();
  }

  void setPlaylist(List<PlaybackItem> items, {String? initialUrl}) {
    _playlist = List.from(items);
    for (final item in _playlist) {
      unawaited(_saveMetadata(_cacheMetadata(item)));
    }
    if (initialUrl != null) {
      _currentIndex = _playlist.indexWhere((item) => item.url == initialUrl);
    } else if (_playlist.isNotEmpty) {
      _currentIndex = 0;
    } else {
      _currentIndex = -1;
    }
    notifyListeners();
  }

  bool _samePlaylist(List<PlaybackItem> a, List<PlaybackItem> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index].url != b[index].url) return false;
    }
    return true;
  }

  Future<void> _applyPlaybackModes() async {
    await _audioHandler.setRepeatMode(_toAudioServiceRepeatMode(_loopMode));
    await _audioHandler.setShuffleMode(
      _isShuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
    );
  }

  Future<void> playFromPlaylist(
    List<PlaybackItem> items, {
    required String selectedUrl,
  }) async {
    final index = items.indexWhere((item) => item.url == selectedUrl);
    if (index < 0) return;

    if (_samePlaylist(_playlist, items)) {
      if (_currentAudioUrl == selectedUrl) {
        if (_isLoading) return;
        if (_isInitialized && !_isVideo) {
          _playerControlsDismissed = false;
          _togglePlay();
          return;
        }
      }
    } else {
      setPlaylist(items, initialUrl: selectedUrl);
    }
    await playItemAtIndex(index);
  }

  Future<void> playItemAtIndex(int index) async {
    final items = _playlist;
    if (index < 0 || index >= items.length) return;
    final item = items[index];
    if (_isLoading && _currentAudioUrl == item.url) return;
    final selection = _beginSelection(item, index: index);
    try {
      final reused = await _trySelectLoadedTrack(selection, items, index);
      if (reused || !_isCurrentSelection(selection)) return;

      await _loadPlaylistSelection(selection, items, index);
    } catch (error, stack) {
      _failSelection(selection, error, stack);
    }
  }

  Future<void> _loadPlaylistSelection(
    int selection,
    List<PlaybackItem> items,
    int index, {
    Duration position = Duration.zero,
  }) async {
    final metadata = items.map(_mediaItem).toList(growable: false);
    final sources = await Future.wait([
      for (var i = 0; i < items.length; i++)
        _createAudioSource(
          items[i],
          metadata[i],
          // Public sources stream on demand. Development servers with a
          // self-signed certificate still use the existing disk path.
          download: isConfiguredPrivateDevelopmentHost(
            Uri.tryParse(items[i].url)?.host ?? '',
          ),
        ),
    ]);
    await _runPlayerCommand(selection, () async {
      _loadedPlaylist = null;
      await _audioHandler.loadPlaylist(
        sources: sources,
        items: metadata,
        initialIndex: index,
      );
      if (!_isCurrentSelection(selection)) return;
      _loadedPlaylist = items;
      await _finishAudioLoad(selection, items[index], position);
    });
  }

  Future<bool> _trySelectLoadedTrack(
    int selection,
    List<PlaybackItem> items,
    int index,
  ) async {
    var reused = false;
    await _runPlayerCommand(selection, () async {
      final loaded = _loadedPlaylist;
      if (loaded == null || !_samePlaylist(loaded, items)) {
        await _audioHandler.pause();
        return;
      }
      await _player.seek(Duration.zero, index: index);
      if (!_isCurrentSelection(selection)) return;
      reused = true;
      _finishSelection(selection, items[index]);
    });
    return reused;
  }

  Future<void> playNext() async {
    if (_isLoading || _currentAudioUrl == null || _isVideo) return;
    if (_player.hasNext || _loopMode == LoopMode.all) {
      await _audioHandler.skipToNext();
    } else if (_playlist.length > 1) {
      if (_isShuffle) {
        final nextIndices = List<int>.generate(_playlist.length, (i) => i)
          ..remove(_currentIndex);
        nextIndices.shuffle();
        if (nextIndices.isNotEmpty) {
          await playItemAtIndex(nextIndices.first);
          return;
        }
      }
      if (_currentIndex < _playlist.length - 1) {
        await playItemAtIndex(_currentIndex + 1);
      } else if (_loopMode == LoopMode.all) {
        await playItemAtIndex(0);
      }
    }
  }

  Future<void> playPrevious() async {
    if (_isLoading || _currentAudioUrl == null || _isVideo) return;
    if (_position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }
    if (_player.hasPrevious || _loopMode == LoopMode.all) {
      await _audioHandler.skipToPrevious();
    } else if (_playlist.length > 1) {
      if (_currentIndex > 0) {
        await playItemAtIndex(_currentIndex - 1);
      } else if (_loopMode == LoopMode.all) {
        await playItemAtIndex(_playlist.length - 1);
      } else {
        await seek(Duration.zero);
      }
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> stop() async {
    final selection = ++_selection;
    _loadedPlaylist = null;
    _activeAudioItem = null;
    _needsReload = false;
    _clearBuffering();
    _currentIndex = -1;
    _currentAudioUrl = null;
    _title = '';
    _subtitle = '';
    _currentArtUri = null;
    _isPlaying = false;
    _isInitialized = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _isLoading = false;
    _isSeeking = false;
    _isVideo = false;
    _playerControlsDismissed = false;
    _seekTargetPosition = null;
    _seekCompletedAt = null;
    notifyListeners();
    await _runPlayerCommand(selection, _audioHandler.stop);
  }

  /// Скрывает встроенные панели, сохраняя текущий трек в media session.
  /// Если пользователь снова запустит его из системного уведомления или
  /// экрана блокировки, playerStateStream автоматически покажет панели.
  Future<void> dismissPlayerControls() async {
    if (_currentAudioUrl == null) return;
    if (_isVideo) {
      await stop();
      return;
    }

    _playerControlsDismissed = true;
    _resumeAfterLoad = false;
    _clearBuffering();
    _isPlaying = false;
    _isSeeking = false;
    notifyListeners();
    await _runPlayerCommand(_selection, _audioHandler.pause);
  }

  void next() {
    if (_queue.isNotEmpty && _queueIndex < _queue.length - 1) {
      _queueIndex++;
      final nextUrl = _queue[_queueIndex];
      play(nextUrl, 'Голосовое #${_queueIndex + 1}', _subtitle);
    }
  }

  void previous() {
    if (_queue.isNotEmpty && _queueIndex > 0) {
      _queueIndex--;
      final prevUrl = _queue[_queueIndex];
      play(prevUrl, 'Голосовое #${_queueIndex + 1}', _subtitle);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cachedTracksSub?.cancel();
    _bufferTimeout?.cancel();
    _playerErrorSub?.cancel();
    _playbackEventSub?.cancel();
    _playerStateSub?.cancel();
    _currentIndexSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _loopModeSub?.cancel();
    _shuffleModeSub?.cancel();
    _audioHandler.disposeHandler();
    super.dispose();
  }

  AudioServiceRepeatMode _toAudioServiceRepeatMode(LoopMode mode) =>
      switch (mode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      };
}
