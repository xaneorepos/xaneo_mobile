import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../l10n/appearance_strings.dart';
import '../../models/xnx_theme.dart';
import 'xnx_import_tile.dart';
import 'custom_toast.dart';
import 'inline_dropdown.dart';

typedef XnxColorPicker = Future<Color?> Function(
    BuildContext context, Color initial, String title);

class XnxThemeEditor extends StatefulWidget {
  const XnxThemeEditor({
    super.key,
    required this.theme,
    required this.isDark,
    required this.onApply,
    this.onApplyToastColors,
    required this.onModeChanged,
    required this.onClear,
    required this.pickColor,
  });

  final XnxTheme? theme;
  final bool isDark;
  final Future<void> Function(String) onApply;
  final Future<void> Function(String)? onApplyToastColors;
  final void Function(bool) onModeChanged;
  final Future<void> Function() onClear;
  final XnxColorPicker pickColor;

  static const groups = <String, List<String>>{
    'interface': [
      'bg',
      'bg-secondary',
      'surface',
      'surface-hover',
      'border',
      'accent',
    ],
    'messageGroup': [
      'text',
      'text-secondary',
      'text-muted',
      'message-incoming-bg',
      'message-incoming-text',
      'message-outgoing-bg',
      'message-outgoing-text',
    ],
    'controls': [
      'btn-primary-bg',
      'btn-primary-text',
      'progress-bg',
      'progress-fill',
    ],
  };

  @override
  State<XnxThemeEditor> createState() => _XnxThemeEditorState();
}

class _XnxThemeEditorState extends State<XnxThemeEditor> {
  ToastType _selectedToast = ToastType.success;

  XnxTheme? get theme => widget.theme;
  bool get isDark => widget.isDark;

  XnxTheme get current => theme ?? XnxTheme.preset('Default').withMode(isDark);

  Future<void> _apply(
    BuildContext context,
    XnxTheme updated, {
    bool toastColors = false,
  }) async {
    try {
      final save = toastColors
          ? widget.onApplyToastColors ?? widget.onApply
          : widget.onApply;
      await save(updated.toSource());
    } catch (error) {
      if (context.mounted) {
        CustomToast.show(
          context,
          AppearanceStrings.of(context).get('applyError', error),
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _export(BuildContext context) async {
    try {
      final source = current.toSource();
      final safeName = current.name
          .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-')
          .replaceAll(RegExp(r'\s+'), '-');
      final name = safeName.isEmpty
          ? 'xaneo-theme'
          : (safeName.length > 72 ? safeName.substring(0, 72) : safeName);
      final path = await FilePicker.saveFile(
        dialogTitle: AppearanceStrings.of(context).get('exportDialog'),
        fileName: '$name.xnx',
        type: FileType.custom,
        allowedExtensions: ['xnx'],
        bytes: Uint8List.fromList(utf8.encode(source)),
      );
      if (path != null && context.mounted) {
        CustomToast.show(
          context,
          AppearanceStrings.of(context).get('exportSuccess'),
          type: ToastType.success,
        );
      }
    } catch (error) {
      if (context.mounted) {
        CustomToast.show(
          context,
          AppearanceStrings.of(context).get('exportError', error),
          type: ToastType.error,
        );
      }
    }
  }

  Color _color(String key) {
    final active = current;
    final fallback = XnxTheme.preset('Default');
    if (key.startsWith('message-')) {
      final outgoing = key.contains('outgoing');
      final text = key.endsWith('-text');
      return active.messageColor(
              outgoing: outgoing, text: text, dark: isDark) ??
          fallback.messageColor(outgoing: outgoing, text: text, dark: isDark) ??
          Colors.grey;
    }
    return active.color(key, isDark) ??
        fallback.color(key, isDark) ??
        Colors.grey;
  }

  String _hex(Color color, {required bool includeAlpha}) {
    final argb =
        color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();
    final alpha = argb.substring(0, 2);
    return '#${argb.substring(2)}${includeAlpha && alpha != 'FF' ? alpha : ''}';
  }

  Future<void> _editColor(
      BuildContext context, String key, String label, Color initial) async {
    final chosen = await widget.pickColor(context, initial, label);
    if (chosen != null && context.mounted) {
      await _applyColor(context, key, chosen);
    }
  }

  Future<void> _applyColor(BuildContext context, String key, Color color) {
    final isToast = key.startsWith('toast-');
    final active = isToast && theme == null
        ? XnxTheme('', {
            'meta': <String, Object>{'name': 'Xaneo'},
            'default-mode': isDark ? 'dark' : 'light',
          })
        : current;
    return _apply(
      context,
      active.withColor(key, color, isDark, cssHexAlpha: isToast),
      toastColors: isToast,
    );
  }

  void _editHex(BuildContext context, String key, String raw) {
    final value = raw.trim();
    final digits = value.startsWith('#') ? value.substring(1) : value;
    final isToast = key.startsWith('toast-');
    final pattern =
        isToast ? r'^[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$' : r'^[0-9a-fA-F]{6}$';
    if (!RegExp(pattern).hasMatch(digits)) {
      CustomToast.show(
        context,
        AppearanceStrings.of(context)
            .get(isToast ? 'invalidToastHex' : 'invalidHex'),
        type: ToastType.warning,
      );
      return;
    }
    final rgb = digits.substring(0, 6);
    final alpha = digits.length == 8 ? digits.substring(6) : 'FF';
    final color = Color(int.parse('$alpha$rgb', radix: 16));
    _applyColor(context, key, color);
  }

  Widget _bubble(Color bg, Color fg, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: TextStyle(color: fg, fontSize: 12)),
      );

  Widget _preview(BuildContext context) {
    final strings = AppearanceStrings.of(context);
    final bg = _color('bg');
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(current.radius.toDouble()),
        border: Border.all(color: _color('border')),
      ),
      child: Row(children: [
        Container(
          width: 62,
          decoration: BoxDecoration(
            color: _color('bg-secondary'),
            borderRadius: BorderRadius.horizontal(
              left: Radius.circular(current.radius.toDouble() - 1),
            ),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 30,
                height: 8,
                margin: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: i == 0 ? _color('accent') : _color('surface'),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
          ]),
        ),
        Expanded(
            child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(strings.get('preview'),
                style: TextStyle(color: _color('text'))),
            const Spacer(),
            Align(
                alignment: Alignment.centerLeft,
                child: _bubble(
                    _color('message-incoming-bg'),
                    _color('message-incoming-text'),
                    strings.get('previewIncoming'))),
            const SizedBox(height: 8),
            Align(
                alignment: Alignment.centerRight,
                child: _bubble(
                    _color('message-outgoing-bg'),
                    _color('message-outgoing-text'),
                    strings.get('previewOutgoing'))),
            const Spacer(),
            Container(
                height: 12,
                decoration: BoxDecoration(
                    color: _color('surface'),
                    borderRadius: BorderRadius.circular(8))),
          ]),
        )),
      ]),
    );
  }

  Widget _colorRow(BuildContext context, String key, String label,
      {Color? toastColor}) {
    final color = toastColor ?? _color(key);
    final isToast = toastColor != null;
    final hex = _hex(color, includeAlpha: isToast);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: SizedBox(
        width: 110,
        child: TextFormField(
          key: ValueKey('$key-$hex-$isDark'),
          initialValue: hex,
          maxLength: isToast ? 9 : 7,
          decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: isToast ? '#RRGGBBAA' : '#RRGGBB'),
          onFieldSubmitted: (value) => _editHex(context, key, value),
        ),
      ),
      trailing: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(9),
              border:
                  Border.all(color: Theme.of(context).colorScheme.outline))),
      onTap: () => _editColor(context, key, label, color),
    );
  }

  Widget _toastColors(BuildContext context) {
    final strings = AppearanceStrings.of(context);
    final palette = ToastPalette(_selectedToast, theme: theme, dark: isDark);
    String typeLabel(ToastType type) => strings.get('toast-${type.name}');
    return ExpansionTile(
      key: const ValueKey('xnx-toast-colors'),
      title: Text(strings.get('toastColors')),
      tilePadding: EdgeInsets.zero,
      maintainState: true,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final type in ToastType.values)
                ChoiceChip(
                  label: Text(typeLabel(type)),
                  selected: _selectedToast == type,
                  onSelected: (_) => setState(() => _selectedToast = type),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ToastSurface(
          type: _selectedToast,
          palette: palette,
          child: Text(strings.get('toastPreview')),
        ),
        const SizedBox(height: 8),
        for (final field in ToastColor.values)
          _colorRow(
            context,
            _selectedToast.colorKey(field),
            strings.get('toast-${field.name}'),
            toastColor: palette[field],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppearanceStrings.of(context);
    final active = current;
    var previewBlur = active.blurPercent.toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(strings.get('createTheme'),
          style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(strings.get('autosave')),
      const SizedBox(height: 18),
      Text(strings.get('presets'),
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final name in ['Graphite', 'Gruvbox', 'Paper'])
          ActionChip(
              label: Text(name),
              onPressed: () =>
                  _apply(context, XnxTheme.preset(name).withMode(isDark))),
      ]),
      const SizedBox(height: 16),
      _preview(context),
      const SizedBox(height: 16),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(strings.get('light'))),
          ButtonSegment(value: true, label: Text(strings.get('dark'))),
        ],
        selected: {isDark},
        onSelectionChanged: (selection) {
          final dark = selection.first;
          if (theme == null) {
            widget.onModeChanged(dark);
          } else {
            _apply(context, theme!.withMode(dark));
          }
        },
      ),
      const SizedBox(height: 14),
      TextFormField(
        key: ValueKey(active.name),
        initialValue: active.name,
        maxLength: 72,
        decoration: InputDecoration(labelText: strings.get('themeName')),
        onFieldSubmitted: (value) => _apply(context, active.withName(value)),
      ),
      for (final group in XnxThemeEditor.groups.entries) ...[
        const SizedBox(height: 14),
        Text(strings.get(group.key),
            style: Theme.of(context).textTheme.titleMedium),
        for (final key in group.value)
          _colorRow(context, key, strings.get(key)),
      ],
      _toastColors(context),
      const SizedBox(height: 12),
      Text(strings.get('radius', active.radius)),
      Slider(
          value: active.radius.toDouble(),
          min: 8,
          max: 24,
          divisions: 16,
          onChanged: (_) {},
          onChangeEnd: (value) =>
              _apply(context, active.withRadius(value.round()))),
      StatefulBuilder(
          builder: (context, setSliderState) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(strings.get('blur', previewBlur.round())),
                  Slider(
                    value: previewBlur,
                    min: 0,
                    max: 100,
                    divisions: 100,
                    label: '${previewBlur.round()}%',
                    onChanged: (value) =>
                        setSliderState(() => previewBlur = value),
                    onChangeEnd: (value) =>
                        _apply(context, active.withBlurPercent(value.round())),
                  ),
                ],
              )),
      InlineDropdown<String>(
        label: strings.get('font'),
        value: active.fontFamily,
        hint: active.fontFamily,
        options: [
          const InlineDropdownOption('Inter', 'Inter'),
          const InlineDropdownOption('Onest', 'Onest'),
          const InlineDropdownOption('Geist', 'Geist'),
          InlineDropdownOption('Segoe UI', strings.get('systemFont')),
        ],
        onChanged: (value) => _apply(context, current.withFontFamily(value)),
      ),
      const SizedBox(height: 12),
      XnxImportTile(
          themeName: theme?.name,
          onImport: widget.onApply,
          onClear: widget.onClear,
          showReset: false),
      const SizedBox(height: 14),
      FilledButton.icon(
          onPressed: () => _export(context),
          icon: const Icon(Icons.file_download_outlined),
          label: Text(strings.get('export'))),
      const SizedBox(height: 8),
      if (theme != null)
        OutlinedButton.icon(
            onPressed: widget.onClear,
            icon: const Icon(Icons.restore),
            label: Text(strings.get('restore'))),
    ]);
  }
}
