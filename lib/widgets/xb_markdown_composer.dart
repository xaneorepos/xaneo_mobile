import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'common/mobile_modal_style.dart';
import '../styles/app_styles.dart';
import 'xb_feature_modal.dart';
import 'xb_markdown_text.dart';

typedef XbMarkdownResult = ({String text, bool send});

Future<XbMarkdownResult?> showXbMarkdownComposer(
  BuildContext context,
  String draft,
) =>
    showXbFeatureModal<XbMarkdownResult>(
      context,
      builder: (_) => _MarkdownComposer(draft: draft),
    );

class _MarkdownComposer extends StatefulWidget {
  const _MarkdownComposer({required this.draft});

  final String draft;

  @override
  State<_MarkdownComposer> createState() => _MarkdownComposerState();
}

class _MarkdownComposerState extends State<_MarkdownComposer> {
  static const _limit = 4096;
  static final _leadingHeading =
      RegExp(r'^# ([^\r\n]*\S[^\r\n]*)(\r?\n(?:\r?\n)?|$)');
  static const _quickActions = [
    ('Заголовок раздела', Icons.title, '\n## ', '\n', 'Заголовок'),
    ('Жирный', Icons.format_bold, '**', '**', 'текст'),
    ('Курсив', Icons.format_italic, '*', '*', 'текст'),
    ('Список', Icons.format_list_bulleted, '\n- ', '\n', 'Пункт'),
  ];
  static const _moreActions = [
    ('Цитата', Icons.format_quote, '\n> ', '\n', 'Цитата'),
    ('Нумерованный список', Icons.format_list_numbered, '\n1. ', '\n', 'Пункт'),
    ('Ссылка', Icons.link, '[', '](https://example.org)', 'ссылка'),
    ('Блок кода', Icons.code, '\n```\n', '\n```\n', 'code'),
    (
      'Таблица',
      Icons.table_chart_outlined,
      '\n',
      '\n',
      '| Столбец | Значение |\n| --- | --- |\n| Пункт | 1 |',
    ),
  ];

  late final _heading = _leadingHeading.firstMatch(widget.draft);
  late final _title = TextEditingController(text: _heading?.group(1));
  late final _body = TextEditingController(
    text: widget.draft.substring(_heading?.end ?? 0),
  );
  late final _content = Listenable.merge([_title, _body]);
  final _bodyFocus = FocusNode();
  bool _preview = false;

  String get _markdown {
    final title = _title.text;
    final body = _body.text;
    if (title.trim().isEmpty) return body;
    if (title == _heading?.group(1)) {
      final prefix = _heading!.group(0)!;
      if (body.isEmpty || _heading!.group(2)!.isNotEmpty) return '$prefix$body';
    }
    return body.isEmpty ? '# ${title.trim()}' : '# ${title.trim()}\n\n$body';
  }

  bool _valid(String text) => text.trim().isNotEmpty && text.length <= _limit;

  void _submit({required bool send}) {
    final text = _markdown;
    if (_valid(text)) Navigator.pop(context, (text: text, send: send));
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    super.dispose();
  }

  void _insert(String before, String after, String example) {
    final value = _body.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final start = selection.start.clamp(0, value.text.length);
    final end = selection.end.clamp(start, value.text.length);
    final selected = start == end ? example : value.text.substring(start, end);
    _body.value = TextEditingValue(
      text: value.text.replaceRange(start, end, '$before$selected$after'),
      selection: TextSelection(
        baseOffset: start + before.length,
        extentOffset: start + before.length + selected.length,
      ),
    );
    _bodyFocus.requestFocus();
  }

  void _togglePreview() {
    if (!_preview) FocusScope.of(context).unfocus();
    setState(() => _preview = !_preview);
  }

  InputDecoration _canvasInput(String hint, TextStyle style) => InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        hintText: hint,
        hintStyle: style.copyWith(color: context.xaneoTextMuted),
      );

  Widget _menuItem(IconData icon, String label) => Row(
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 12),
          Flexible(child: Text(label)),
        ],
      );

  Widget _toolbar(BuildContext context, bool canSend) {
    return Row(
      children: [
        Expanded(
          child: _preview
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final action in _quickActions)
                        IconButton(
                          tooltip: action.$1,
                          icon: Icon(action.$2, size: 20),
                          color: context.xaneoTextSecondary,
                          onPressed: () =>
                              _insert(action.$3, action.$4, action.$5),
                        ),
                    ],
                  ),
                ),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: 'Другие инструменты',
          icon:
              Icon(Icons.more_horiz_rounded, color: context.xaneoTextSecondary),
          onSelected: (run) => run(),
          itemBuilder: (context) => [
            if (!_preview)
              for (final action in _moreActions)
                PopupMenuItem(
                  value: () => _insert(action.$3, action.$4, action.$5),
                  child: _menuItem(action.$2, action.$1),
                ),
            if (!_preview) const PopupMenuDivider(),
            PopupMenuItem(
              enabled: canSend,
              value: () => _submit(send: false),
              child: _menuItem(Icons.save_outlined, 'Вставить в черновик'),
            ),
          ],
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          tooltip: 'Отправить',
          style: IconButton.styleFrom(
            fixedSize: const Size.square(48),
            shape: const CircleBorder(),
            backgroundColor: Theme.of(context)
                .filledButtonTheme
                .style
                ?.backgroundColor
                ?.resolve(const {}),
            foregroundColor: Theme.of(context)
                .filledButtonTheme
                .style
                ?.foregroundColor
                ?.resolve(const {}),
            disabledBackgroundColor: context.xaneoOverlay(.08),
            disabledForegroundColor: context.xaneoTextMuted,
          ),
          onPressed: canSend ? () => _submit(send: true) : null,
          icon: const Icon(Icons.send_rounded, size: 20),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.headlineSmall!.copyWith(
      color: context.xaneoTextPrimary,
      fontWeight: FontWeight.w600,
    );
    final bodyStyle = theme.textTheme.bodyLarge!.copyWith(
      color: context.xaneoTextPrimary,
      height: 1.45,
    );
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .53,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
              _submit(send: true),
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
              _submit(send: true),
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _preview
                      ? Semantics(
                          header: true,
                          child: Text('Предпросмотр', style: titleStyle),
                        )
                      : TextField(
                          controller: _title,
                          style: titleStyle,
                          decoration: _canvasInput('Заголовок', titleStyle),
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) => _bodyFocus.requestFocus(),
                        ),
                ),
                IconButton(
                  tooltip: _preview ? 'Редактировать' : 'Предпросмотр',
                  onPressed: _togglePreview,
                  color: context.xaneoTextSecondary,
                  icon: Icon(
                    _preview ? Icons.edit_outlined : Icons.visibility_outlined,
                    size: 20,
                  ),
                ),
                const MobileModalCloseButton(),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _preview
                    ? SingleChildScrollView(
                        child: _markdown.trim().isEmpty
                            ? Text(
                                'Здесь появится ваше сообщение.',
                                style: bodyStyle.copyWith(
                                  color: context.xaneoTextMuted,
                                ),
                              )
                            : XbMarkdownText(
                                text: _markdown,
                                style: bodyStyle,
                              ),
                      )
                    : TextField(
                        controller: _body,
                        focusNode: _bodyFocus,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        textCapitalization: TextCapitalization.sentences,
                        style: bodyStyle,
                        decoration: _canvasInput('Ваш текст…', bodyStyle),
                      ),
              ),
            ),
            ListenableBuilder(
              listenable: _content,
              builder: (context, _) {
                final text = _markdown;
                final length = text.length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (length >= _limit - 256)
                      Text(
                        '$length / $_limit',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: length > _limit
                              ? theme.colorScheme.error
                              : context.xaneoTextMuted,
                        ),
                      ),
                    Divider(height: 13, color: context.xaneoDivider),
                    _toolbar(context, _valid(text)),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
