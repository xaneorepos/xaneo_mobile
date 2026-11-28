import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/xb_subscription_localizations.dart';
import '../styles/app_styles.dart';
import 'common/base_custom_modal.dart';
import 'common/custom_toast.dart';
import 'common/inline_dropdown.dart';
import 'common/mobile_modal_style.dart';
import 'common/mobile_xb_subscription_modal.dart';
import 'xb_feature_modal.dart';
import 'xb_reaction_picker.dart';
import 'xb_subscription_design.dart' show XbLoadingMark;
import 'xb_display_name.dart';

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};

Uri _api(Dio dio, String path) =>
    Uri.parse(dio.options.baseUrl).resolve('/api/$path');

Map<String, dynamic> _successful(Response response) {
  if (response.statusCode != 200) {
    throw DioException.badResponse(
      statusCode: response.statusCode ?? 500,
      requestOptions: response.requestOptions,
      response: response,
    );
  }
  return _map(response.data);
}

String? xbPeerId(dynamic chatUser) {
  if (chatUser is! Map) return null;
  final id = (chatUser['id'] ?? chatUser['user_id'])?.toString();
  return id != null && RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(id) ? id : null;
}

Color? _color(dynamic value) =>
    value is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)
        ? Color(0xFF000000 | int.parse(value.substring(1), radix: 16))
        : null;

Uri? xbAppearanceMediaUri(Dio dio, Object? value) {
  if (value is! String) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.hasScheme ||
      uri.hasAuthority ||
      uri.hasFragment ||
      !RegExp(r'^/api/(?:v1/)?xb/chat-appearance/[1-9][0-9]{0,19}/(?:background|profile-cover)/$')
          .hasMatch(uri.path) ||
      uri.queryParameters.keys.any((key) => key != 'v')) return null;
  return Uri.parse(dio.options.baseUrl).resolveUri(uri);
}

const _showPeerKey = 'show_xb_peer_appearance';
final _showPeer = ValueNotifier<bool>(true);
bool _peerSettingReady = false;
final _loadPeerSetting = SharedPreferences.getInstance().then((prefs) {
  _peerSettingReady = true;
  _showPeer.value = prefs.getBool(_showPeerKey) ?? true;
});

Future<void> _setShowPeer(bool enabled) async {
  await _loadPeerSetting;
  _showPeer.value = enabled;
  await (await SharedPreferences.getInstance()).setBool(_showPeerKey, enabled);
}

class XbChatStyle {
  XbChatStyle(Map<String, dynamic> config)
      : _colors = _map(config['colors']),
        _texts = _map(config['texts']);

  final Map<String, dynamic> _colors;
  final Map<String, dynamic> _texts;

  Color? color(String name) => _color(_colors[name]);

  String? text(String name) {
    final value = _texts[name];
    return value is String && value.trim().isNotEmpty ? value : null;
  }
}

/// Shares the active chat's previously authorized appearance with its info panel.
class XbPeerAppearanceCache {
  (Dio, String, String, String?)? _key;
  int _generation = 0;
  Map<String, dynamic>? _config;
  DateTime? _checkedAt;
  Future<Map<String, dynamic>?>? _pending;
  final _bytes = <Uri, Uint8List>{};
  final _downloads = <Uri, Future<Uint8List?>>{};

  void select(Dio dio, String peer, String? viewer) {
    final key = (dio, dio.options.baseUrl, peer, viewer);
    if (_key == key) return;
    clear();
    _key = key;
  }

  void clear() {
    _generation++;
    _key = null;
    _config = null;
    _checkedAt = null;
    _pending = null;
    _bytes.clear();
    _downloads.clear();
  }

  Map<String, dynamic>? get recent {
    final checkedAt = _checkedAt;
    return checkedAt != null &&
            DateTime.now().difference(checkedAt) <= const Duration(minutes: 1)
        ? _config
        : null;
  }

  Uri? media(Map<String, dynamic> config, {required bool cover}) {
    final key = _key;
    if (key == null) return null;
    final value =
        cover ? _map(config['profile'])['cover_url'] : config['background_url'];
    final uri = xbAppearanceMediaUri(key.$1, value);
    final kind = cover ? 'profile-cover' : 'background';
    return uri != null &&
            uri.path.endsWith('/$kind/') &&
            uri.pathSegments.contains(key.$3)
        ? uri
        : null;
  }

  Future<Map<String, dynamic>?> refresh({required bool force}) {
    final key = _key;
    if (key == null) return Future.value(null);
    final pending = _pending;
    if (pending != null) return pending;
    final checkedAt = _checkedAt;
    if (!force &&
        checkedAt != null &&
        DateTime.now().difference(checkedAt) < const Duration(seconds: 2)) {
      return Future.value(_config);
    }
    final generation = _generation;
    return _pending = _fetch(key, generation).whenComplete(() {
      if (_generation == generation) _pending = null;
    });
  }

  Future<Map<String, dynamic>?> _fetch(
    (Dio, String, String, String?) key,
    int generation,
  ) async {
    try {
      final response = await key.$1.getUri(
        _api(key.$1, 'xb/chat-appearance/' + key.$3 + '/'),
        options: Options(receiveTimeout: const Duration(seconds: 8)),
      );
      if (_generation != generation) return null;
      final config = _map(_successful(response)['appearance']);
      _config = config;
      _checkedAt = DateTime.now();
      final validUris = _enabledMedia(config);
      _bytes.removeWhere((uri, _) => !validUris.contains(uri));
      return config;
    } on DioException {
      if (_generation == generation) {
        _config = null;
        _checkedAt = null;
        _bytes.clear();
      }
      return null;
    }
  }

  Set<Uri?> _enabledMedia(Map<String, dynamic> config) => {
        if (config['enabled'] == true) media(config, cover: false),
        if (_map(config['profile'])['enabled'] == true)
          media(config, cover: true),
      };

  Uint8List? cachedImage(Uri? uri) => _bytes[uri];

  Future<Uint8List?> image(Uri uri) {
    final key = _key;
    if (key == null) return Future.value(null);
    final cached = _bytes[uri];
    if (cached != null) return Future.value(cached);
    final generation = _generation;
    return _downloads[uri] ??=
        _download(key.$1, uri, generation).whenComplete(() {
      if (_generation == generation) _downloads.remove(uri);
    });
  }

  Future<Uint8List?> _download(Dio dio, Uri uri, int generation) async {
    try {
      final reply = await dio.getUri<List<int>>(
        uri,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: false,
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      final bytes = reply.data;
      final config = _config;
      if (_generation != generation ||
          reply.statusCode != 200 ||
          bytes == null ||
          config == null ||
          !_enabledMedia(config).contains(uri)) return null;
      return _bytes[uri] = Uint8List.fromList(bytes);
    } on DioException {
      return null;
    }
  }
}

const _coverDecodeWidth = 1280;

typedef _PeerDecoration = ({
  List<Color> colors,
  Uint8List? image,
  String style,
});

class XbPeerDecoration extends StatefulWidget {
  const XbPeerDecoration({
    super.key,
    required this.dio,
    required this.userId,
    this.viewerId,
    this.cache,
    this.cover = false,
    this.onChatStyle,
  });

  final Dio dio;
  final String userId;
  final String? viewerId;
  final XbPeerAppearanceCache? cache;
  final bool cover;
  final ValueChanged<XbChatStyle?>? onChatStyle;

  @override
  State<XbPeerDecoration> createState() => _XbPeerDecorationState();
}

class _XbPeerDecorationState extends State<XbPeerDecoration>
    with WidgetsBindingObserver {
  final _localCache = XbPeerAppearanceCache();
  XbPeerAppearanceCache get _cache => widget.cache ?? _localCache;
  _PeerDecoration? _data;
  Timer? _timer;
  bool _loading = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _showPeer.addListener(_preferenceChanged);
    if (_peerSettingReady && _showPeer.value) {
      _cache.select(widget.dio, widget.userId, widget.viewerId);
      _data = _decoration(_cache.recent);
    }
    _startTimer();
    unawaited(_load());
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(
      widget.cover ? const Duration(seconds: 10) : const Duration(minutes: 1),
      (_) {
        final state = WidgetsBinding.instance.lifecycleState;
        if (state == null || state == AppLifecycleState.resumed)
          unawaited(_load(force: true));
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load(force: true));
  }

  @override
  void didUpdateWidget(covariant XbPeerDecoration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.userId != oldWidget.userId ||
        widget.viewerId != oldWidget.viewerId ||
        widget.dio != oldWidget.dio ||
        widget.cache != oldWidget.cache ||
        widget.cover != oldWidget.cover) {
      _generation++;
      _loading = false;
      _data = null;
      if (widget.cover != oldWidget.cover) _startTimer();
      unawaited(_load());
    }
  }

  void _preferenceChanged() {
    _generation++;
    _loading = false;
    if (!_showPeer.value) {
      _cache.clear();
      setState(() => _data = null);
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _showPeer.removeListener(_preferenceChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  _PeerDecoration? _decoration(Map<String, dynamic>? config) {
    if (config == null) return null;
    final cover = widget.cover;
    final profile = _map(config['profile']);
    final colors = _map(config['colors']);
    if ((cover ? profile['enabled'] : config['enabled']) != true) return null;
    final from = _color(cover ? profile['banner_from'] : colors['background']);
    final to = _color(cover ? profile['banner_to'] : colors['background']);
    if (from == null || to == null) return null;
    return (
      colors: [from, to],
      image: _cache.cachedImage(_cache.media(config, cover: cover)),
      style: cover ? profile['style']?.toString() ?? 'aurora' : 'background',
    );
  }

  Future<void> _load({bool force = false}) async {
    if (_loading) return;
    final generation = _generation;
    _loading = true;
    bool current() => mounted && generation == _generation;
    try {
      await _loadPeerSetting;
      if (!current()) return;
      if (!_showPeer.value ||
          !RegExp(r'^[1-9][0-9]{0,19}$').hasMatch(widget.userId)) {
        widget.onChatStyle?.call(null);
        return;
      }
      final cache = _cache;
      cache.select(widget.dio, widget.userId, widget.viewerId);
      final config = await cache.refresh(force: force);
      if (!current()) return;
      final decoration = _decoration(config);
      setState(() => _data = decoration);
      if (!widget.cover) {
        widget.onChatStyle?.call(
          config?['enabled'] == true ? XbChatStyle(config!) : null,
        );
        if (widget.cache != null &&
            config != null &&
            _map(config['profile'])['enabled'] == true) {
          final uri = cache.media(config, cover: true);
          if (uri != null && cache.cachedImage(uri) == null) {
            unawaited(_warmCover(cache, uri, generation));
          }
        }
      }
      if (config == null || decoration == null || decoration.image != null)
        return;
      final uri = cache.media(config, cover: widget.cover);
      if (uri == null) return;
      final image = await cache.image(uri);
      if (current() && image != null) {
        final latest = cache.recent;
        if (latest != null && cache.media(latest, cover: widget.cover) == uri) {
          setState(() => _data = _decoration(latest));
        }
      }
    } finally {
      if (current()) _loading = false;
    }
  }

  Future<void> _warmCover(
      XbPeerAppearanceCache cache, Uri uri, int generation) async {
    final image = await cache.image(uri);
    if (!mounted || generation != _generation || image == null) return;
    await precacheImage(
      ResizeImage.resizeIfNeeded(_coverDecodeWidth, null, MemoryImage(image)),
      context,
      onError: (error, stackTrace) {},
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (!_showPeer.value || data == null) return const SizedBox.shrink();
    final background = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: data.colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: data.image == null
          ? const SizedBox.expand()
          : Image.memory(
              data.image!,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              cacheWidth: widget.cover ? _coverDecodeWidth : null,
              excludeFromSemantics: true,
              errorBuilder: (_, error, trace) => const SizedBox.expand(),
            ),
    );
    if (!widget.cover) return IgnorePointer(child: background);
    return SizedBox(
      width: double.infinity,
      height: data.style == 'minimal' && data.image == null ? 68 : 132,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: background,
      ),
    );
  }
}

Future<void> showXbNameEmojiEditor(
  BuildContext context,
  Dio dio, {
  void Function(String, List<String>)? onSaved,
}) async {
  try {
    final uri = _api(dio, 'expressions/name/');
    final selection = await showXbFeatureModal<List<String>>(
      context,
      builder: (_) => _XbNameEmojiPicker(dio: dio, uri: uri),
    );
    if (selection == null) return;
    final saved = await dio.postUri(uri, data: {'ids': selection});
    final result = _successful(saved);
    final userId = result['user_id']?.toString();
    if (userId != null) onSaved?.call(userId, xbNameEmojiValues(result['ids']));
    if (context.mounted) {
      CustomToast.show(
        context,
        'Эмодзи рядом с именем обновлён.',
        type: ToastType.success,
      );
    }
  } catch (_) {
    if (context.mounted) {
      CustomToast.show(
        context,
        'Не удалось изменить эмодзи рядом с именем.',
        type: ToastType.error,
      );
    }
  }
}

class _XbNameEmojiPicker extends StatefulWidget {
  const _XbNameEmojiPicker({required this.dio, required this.uri});

  final Dio dio;
  final Uri uri;

  @override
  State<_XbNameEmojiPicker> createState() => _XbNameEmojiPickerState();
}

class _XbNameEmojiPickerState extends State<_XbNameEmojiPicker> {
  final _cancel = CancelToken();
  late Future<Map<String, dynamic>> _profile = _loadProfile();

  Future<Map<String, dynamic>> _loadProfile() async =>
      _successful(await widget.dio.getUri(widget.uri, cancelToken: _cancel));

  void _retry() {
    setState(() {
      _profile = _loadProfile();
    });
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _profile,
      builder: (context, snapshot) {
        final profile = snapshot.data;
        final raw = profile?['free_emojis'];
        final free = raw is List ? raw.whereType<String>() : const <String>[];

        return XbFeatureContent(
          title: const Text('Эмодзи рядом с именем'),
          icon: Icons.emoji_emotions_outlined,
          content: SingleChildScrollView(
            child: switch (snapshot.connectionState) {
              ConnectionState.done when snapshot.hasError => Column(
                  children: [
                    const Text('Не удалось загрузить эмодзи.'),
                    TextButton(
                      onPressed: _retry,
                      child: const Text('Повторить'),
                    ),
                  ],
                ),
              ConnectionState.done => Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final emoji in free)
                      IconButton(
                        onPressed: () => Navigator.pop(context, [emoji]),
                        icon: Text(emoji, style: const TextStyle(fontSize: 22)),
                      ),
                  ],
                ),
              _ => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      XbLoadingMark(
                        color: Theme.of(context).colorScheme.onSurface,
                        animationsEnabled:
                            !MediaQuery.disableAnimationsOf(context),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Semantics(
                          liveRegion: true,
                          child: const Text('Загружаем эмодзи…'),
                        ),
                      ),
                    ],
                  ),
                ),
            },
          ),
          actions: [
            if (profile != null)
              TextButton(
                onPressed: () => Navigator.pop(context, <String>[]),
                child: const Text('Убрать эмодзи'),
              ),
            if (profile?['allowed'] == true)
              TextButton(
                onPressed: () async {
                  final token = await chooseXbEmoji(context, widget.dio);
                  final id = token == null
                      ? null
                      : xbEmojiPattern.firstMatch(token)?.group(1);
                  if (!context.mounted || id == null) return;
                  Navigator.pop(context, [id]);
                },
                child: const Text('Выбрать из наборов XB'),
              ),
          ],
        );
      },
    );
  }
}

Future<void> showXbAppearanceEditor(BuildContext context, Dio dio) =>
    BaseCustomModal.show<void>(
      context: context,
      child: _XbAppearanceEditor(dio: dio),
    );

class _XbAppearanceEditor extends BaseCustomModal {
  const _XbAppearanceEditor({required this.dio});

  final Dio dio;

  @override
  State<_XbAppearanceEditor> createState() => _XbAppearanceEditorState();
}

class _XbAppearanceEditorState
    extends BaseCustomModalState<_XbAppearanceEditor> {
  @override
  double get initialExtent => .75;

  @override
  double get minExtent => .50;

  static const _texts = {
    'empty_title': ('Приветствие', 100),
    'empty_description': ('Описание', 300),
    'input_placeholder': ('Подсказка для сообщения', 100),
    'status_online': ('В сети', 80),
    'status_offline': ('Не в сети', 80),
    'typing': ('Печатает', 80),
    'recording_voice': ('Записывает голосовое', 80),
    'sending_photo': ('Отправляет фото', 80),
    'sending_video': ('Отправляет видео', 80),
    'sending_file': ('Отправляет файл', 80),
  };
  static const _colors = {
    'background': 'Фон',
    'surface': 'Панели',
    'text': 'Текст',
    'muted': 'Подписи',
    'incoming_bg': 'Фон входящих',
    'incoming_text': 'Текст входящих',
    'outgoing_bg': 'Фон исходящих',
    'outgoing_text': 'Текст исходящих',
    'accent': 'Акцент',
    'banner_from': 'Начало градиента обложки',
    'banner_to': 'Конец градиента обложки',
  };

  Map<String, dynamic>? _config;
  final _formKey = GlobalKey<FormState>();
  final _chatColorsSection = ExpansibleController();
  final _profileStyleSection = ExpansibleController();
  bool _canEdit = false;
  bool _busy = true;
  String? _message;
  bool _hasError = false;
  String _avatarGradient = '';
  Map<String, dynamic> _textsDraft = {};
  Map<String, dynamic> _colorsDraft = {};
  Map<String, dynamic> _profileDraft = {};

  Uri get _url => _api(widget.dio, 'xb/chat-appearance/');

  @override
  void initState() {
    super.initState();
    unawaited(_loadPeerSetting.onError((_, __) {}));
    _loadAppearance();
  }

  @override
  void dispose() {
    _chatColorsSection.dispose();
    _profileStyleSection.dispose();
    super.dispose();
  }

  Future<void> _loadAppearance() => _run(() async {
        final response = _successful(await widget.dio.getUri(_url));
        if (!mounted) return;
        _config = _map(response['appearance']);
        _canEdit = response['can_edit'] == true;
        _textsDraft = _map(_config!['texts']);
        _colorsDraft = _map(_config!['colors']);
        _profileDraft = _map(_config!['profile'])..remove('cover_url');
        _avatarGradient = _config!['avatar_gradient']?.toString() ?? '';
      });

  Future<void> _openSubscription() async {
    await MobileXbSubscriptionModal.show(context);
    if (mounted) await _loadAppearance();
  }

  Future<void> _run(Future<void> Function() execute) async {
    if (mounted)
      setState(() {
        _busy = true;
        _message = null;
        _hasError = false;
      });
    try {
      await execute();
    } catch (error) {
      _hasError = true;
      final description =
          error is DioException ? _map(error.response?.data)['error'] : null;
      _message = description is String
          ? description
          : 'Не удалось обновить оформление XB.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    if (_formKey.currentState?.validate() != true) {
      if (_colorsDraft.entries.any((entry) =>
          _colors.containsKey(entry.key) && _color(entry.value) == null)) {
        _chatColorsSection.expand();
      }
      if (_profileDraft.entries.any((entry) =>
              _colors.containsKey(entry.key) && _color(entry.value) == null) ||
          !_validGradient(_avatarGradient)) {
        _profileStyleSection.expand();
      }
      return;
    }
    _run(() async {
      _successful(await widget.dio.putUri(_url, data: {
        'enabled': _config?['enabled'] == true,
        'texts': _textsDraft,
        'colors': _colorsDraft,
        'profile': _profileDraft,
        if (_avatarGradient.isNotEmpty) 'avatar_gradient': _avatarGradient,
      }));
      if (mounted) Navigator.pop(context);
    });
  }

  void _image({required bool cover, required bool remove}) {
    _run(() async {
      final uri = _api(widget.dio,
          'xb/chat-appearance/${cover ? 'profile-cover' : 'background'}/');
      final Response response;
      if (remove) {
        response = await widget.dio.deleteUri(uri);
      } else {
        final result = await FilePicker.pickFiles(
            type: FileType.custom,
            allowedExtensions: ['jpg', 'jpeg', 'png', 'webp']);
        final file = result?.files.single;
        if (file?.path == null) return;
        if (file!.size > 8 * 1024 * 1024) {
          _hasError = true;
          _message = 'Размер изображения не должен превышать 8 МиБ.';
          return;
        }
        response = await widget.dio.postUri(uri,
            data: FormData.fromMap({
              cover ? 'cover' : 'background':
                  await MultipartFile.fromFile(file.path!, filename: file.name),
            }));
      }
      final updated = _map(_successful(response)['appearance']);
      final cfg = _config!;
      cfg['background_url'] = updated['background_url'];
      cfg['profile'] = _map(updated['profile']);
      _message = remove ? 'Изображение удалено.' : 'Изображение сохранено.';
    });
  }

  bool get _editable => _canEdit && !_busy;

  Widget _labelledField(String label, Widget field) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            field,
          ],
        ),
      );

  Widget _colorField(String name, Map<String, dynamic> values) =>
      _labelledField(
        _colors[name]!,
        TextFormField(
          initialValue: values[name]?.toString(),
          enabled: _editable,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: '#RRGGBB',
            prefixIcon: Center(
              widthFactor: 1.8,
              heightFactor: 1,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: _color(values[name]),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: context.xaneoOverlay(.2)),
                ),
              ),
            ),
          ),
          validator: (value) =>
              _color(value?.trim()) == null ? 'Формат #RRGGBB' : null,
          onChanged: (value) => setState(() => values[name] = value.trim()),
        ),
      );

  Widget _imageRow({required bool cover}) {
    final uri = cover
        ? _map(_config?['profile'])['cover_url']
        : _config?['background_url'];
    final title = cover ? 'Обложка профиля' : 'Фон чата';
    final replaceLabel = cover ? 'Заменить обложку' : 'Заменить фон';
    final removeLabel = cover ? 'Удалить обложку' : 'Удалить фон';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.image_outlined, size: 21),
      title: Text(title),
      onTap: _editable ? () => _image(cover: cover, remove: false) : null,
      trailing: uri == null
          ? const Icon(Icons.chevron_right, size: 20)
          : PopupMenuButton<bool>(
              tooltip: title,
              icon: const Icon(Icons.chevron_right, size: 20),
              enabled: _editable,
              onSelected: (remove) => _image(cover: cover, remove: remove),
              itemBuilder: (context) => [
                PopupMenuItem(value: false, child: Text(replaceLabel)),
                PopupMenuItem(value: true, child: Text(removeLabel)),
              ],
            ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: context.xaneoTextSecondary,
                fontWeight: FontWeight.w600,
              ),
        ),
      );

  Widget _options(
    String title,
    List<Widget> fields, {
    ExpansibleController? controller,
  }) =>
      ExpansionTile(
        controller: controller,
        maintainState: true,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(title),
        children: fields,
      );

  Widget _loading() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final width in [132.0, 200.0, 165.0])
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: width,
                height: 12,
                margin: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: context.xaneoOverlay(.08),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
        ],
      );

  Widget _notice(String message, {bool error = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Semantics(
          liveRegion: true,
          child: Text(
            message,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: error
                      ? Theme.of(context).colorScheme.error
                      : context.xaneoTextSecondary,
                ),
          ),
        ),
      );

  @override
  Widget buildContent(BuildContext context, ScrollController scrollController) {
    final cfg = _config;
    final l10n = XbSubscriptionLocalizations.of(context);
    final Widget? action;
    if (cfg == null) {
      action = _busy
          ? null
          : FilledButton(
              onPressed: _loadAppearance,
              child: const Text('Повторить'),
            );
    } else if (_canEdit) {
      action = FilledButton(
        onPressed: _busy ? null : _save,
        child: _busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Сохранить'),
      );
    } else {
      action = FilledButton(
        onPressed: _busy ? null : _openSubscription,
        child: Text(l10n.text('messenger.premium.menuTitle')),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MobileModalHeader(
          title: const Text('Чат и профиль'),
          trailing: MobileModalCloseButton(enabled: !_busy || cfg == null),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            controller: scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: cfg == null
                ? (_busy
                    ? _loading()
                    : _notice(_message ?? 'Оформление недоступно.',
                        error: true))
                : Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_canEdit)
                          _notice(l10n.text(
                              'messenger.premium.appearanceRequiresSubscription')),
                        _sectionTitle('Чат'),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Оформление чата'),
                          value: cfg['enabled'] == true,
                          onChanged: _editable
                              ? (value) =>
                                  setState(() => cfg['enabled'] = value)
                              : null,
                        ),
                        const Divider(height: 1),
                        _imageRow(cover: false),
                        const Divider(height: 1),
                        _options(
                          'Цвета и тексты',
                          [
                            for (final key in _colorsDraft.keys)
                              if (_colors.containsKey(key))
                                _colorField(key, _colorsDraft),
                            for (final text in _texts.entries)
                              _labelledField(
                                text.value.$1,
                                TextFormField(
                                  initialValue:
                                      _textsDraft[text.key]?.toString(),
                                  enabled: _editable,
                                  maxLength: text.value.$2,
                                  maxLines:
                                      text.key == 'empty_description' ? 3 : 1,
                                  decoration:
                                      const InputDecoration(counterText: ''),
                                  onChanged: (value) =>
                                      _textsDraft[text.key] = value.trim(),
                                ),
                              ),
                          ],
                          controller: _chatColorsSection,
                        ),
                        const Divider(height: 1),
                        _sectionTitle('Профиль'),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Оформление профиля'),
                          value: _profileDraft['enabled'] == true,
                          onChanged: _editable
                              ? (value) => setState(
                                  () => _profileDraft['enabled'] = value)
                              : null,
                        ),
                        const Divider(height: 1),
                        _imageRow(cover: true),
                        const Divider(height: 1),
                        _options(
                          'Стиль и цвета профиля',
                          [
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: InlineDropdown<String>(
                                label: 'Стиль обложки',
                                value: _profileDraft['style']?.toString() ?? 'aurora',
                                hint: 'Градиент',
                                options: const [
                                  InlineDropdownOption('aurora', 'Градиент'),
                                  InlineDropdownOption('grid', 'Сетка'),
                                  InlineDropdownOption('minimal', 'Минимализм'),
                                ],
                                onChanged: _editable
                                    ? (style) => setState(() => _profileDraft['style'] = style)
                                    : null,
                              ),
                            ),
                            for (final key in _profileDraft.keys)
                              if (_colors.containsKey(key))
                                _colorField(key, _profileDraft),
                            _labelledField(
                              'Градиент аватара',
                              TextFormField(
                                initialValue: _avatarGradient,
                                enabled: _editable,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: const InputDecoration(
                                  hintText: '#RRGGBB|#RRGGBB',
                                ),
                                validator: (value) =>
                                    _validGradient(value?.trim() ?? '')
                                        ? null
                                        : 'Формат #RRGGBB|#RRGGBB',
                                onChanged: (value) =>
                                    _avatarGradient = value.trim(),
                              ),
                            ),
                          ],
                          controller: _profileStyleSection,
                        ),
                        const Divider(height: 1),
                        ValueListenableBuilder<bool>(
                          valueListenable: _showPeer,
                          builder: (context, value, child) =>
                              SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Оформление собеседников'),
                            value: value,
                            onChanged: _setShowPeer,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
          ),
        ),
        if (cfg != null && _message != null)
          _notice(_message!, error: _hasError),
        if (action != null) MobileModalFooter(child: action),
      ],
    );
  }

  bool _validGradient(String value) =>
      value.isEmpty ||
      RegExp(r'^#[0-9a-fA-F]{6}\|#[0-9a-fA-F]{6}$').hasMatch(value);
}
