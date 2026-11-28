import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../config/app_config.dart';
import '../utils/local_proxy.dart';

/// Persistent avatar cache shared by every AvatarWidget in the application.
class AvatarCacheService {
  AvatarCacheService({required BaseCacheManager cache}) : _cache = cache;

  static final AvatarCacheService instance = AvatarCacheService(
    cache: CacheManager(
      Config(
        'xaneo_avatar_cache_v1',
        stalePeriod: const Duration(days: 7),
        maxNrOfCacheObjects: 500,
      ),
    ),
  );

  final BaseCacheManager _cache;
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final Map<String, int> _imageRevisions = {};

  static String cacheKeyFor(String sourceUrl) {
    final uri = Uri.tryParse(sourceUrl);
    if (uri == null || !uri.hasScheme) return sourceUrl;
    final query = Map<String, String>.from(uri.queryParameters)
      ..remove('token');
    return uri
        .replace(queryParameters: query.isEmpty ? null : query)
        .toString();
  }

  ImageProvider imageFor(String sourceUrl) {
    final formatted = AppConfig.formatImageUrl(sourceUrl) ?? sourceUrl;
    final cacheKey = cacheKeyFor(formatted);

    // Resolve the key before touching disk so the header, Hero shuttle and
    // profile can attach to the same decoded image.
    return _AvatarImageProvider(
      (cache: _cache, url: cacheKey, revision: _imageRevisions[cacheKey] ?? 0),
      () => _cache.getSingleFile(
        _authenticatedImageUrl(formatted),
        key: cacheKey,
      ),
    );
  }

  /// Removes the cached file and decoded image when an avatar is replaced at
  /// the same URL.
  Future<void> invalidate(String? sourceUrl) async {
    if (sourceUrl == null || sourceUrl.trim().isEmpty) return;
    final formatted = AppConfig.formatImageUrl(sourceUrl) ?? sourceUrl;
    final key = cacheKeyFor(formatted);
    final oldImage = imageFor(formatted);
    await _cache.removeFile(key);
    await oldImage.evict();
    _imageRevisions.update(key, (value) => value + 1, ifAbsent: () => 1);
    revision.value++;
  }

  String _authenticatedImageUrl(String url) {
    try {
      final target = Uri.parse(url);
      final api = Uri.parse(AppConfig.apiBaseUrl);
      if (target.host == api.host) return LocalProxy.getProxyUrl(url);
    } catch (_) {}
    return url;
  }
}

typedef _AvatarImageKey = ({BaseCacheManager cache, String url, int revision});

class _AvatarImageProvider extends ImageProvider<_AvatarImageKey> {
  const _AvatarImageProvider(this._key, this._file);

  final _AvatarImageKey _key;
  final Future<File> Function() _file;

  @override
  Future<_AvatarImageKey> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(_key);

  @override
  ImageStreamCompleter loadImage(
    _AvatarImageKey key,
    ImageDecoderCallback decode,
  ) =>
      MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final file = await _file();
    return decode(await ui.ImmutableBuffer.fromFilePath(file.path));
  }

  @override
  bool operator ==(Object other) =>
      other is _AvatarImageProvider && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}
