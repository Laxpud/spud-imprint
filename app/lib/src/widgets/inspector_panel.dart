import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../bridge/colophon_bridge.dart';
import '../models/style_editor_model.dart';
import '../services/media_storage_service.dart';

const _zoneLabels = <String, String>{
  'photo': '照片',
  'canvas': '画布',
  'bottom_bar': '底栏',
  'top_bar': '顶栏',
  'left_bar': '左栏',
  'right_bar': '右栏',
};

const _barZones = <(String, String)>[
  ('bottom_bar', '底栏'),
  ('top_bar', '顶栏'),
  ('left_bar', '左栏'),
  ('right_bar', '右栏'),
];

const _anchorGridOrder = <String>[
  'top_left',
  'top_center',
  'top_right',
  'center_left',
  'center',
  'center_right',
  'bottom_left',
  'bottom_center',
  'bottom_right',
];

const _anchorLabels = <String, String>{
  'top_left': '左上',
  'top_center': '中上',
  'top_right': '右上',
  'center_left': '左中',
  'center': '居中',
  'center_right': '右中',
  'bottom_left': '左下',
  'bottom_center': '中下',
  'bottom_right': '右下',
};

const _genericFonts = <(String, String)>[
  ('sans-serif', '默认无衬线'),
  ('serif', '默认衬线'),
  ('monospace', '等宽字体'),
];

const _bgSwatches = <String>[
  '#FFFFFF',
  '#F7F5F0',
  '#ECEFF4',
  '#1F2329',
  '#000000',
];

const _textSwatches = <String>[
  '#FAF8F5E6',
  '#1F2329',
  '#57606A',
  '#FFFFFF',
  '#000000',
  '#F4A261E6',
  '#8B7355',
];

const _dateFormatOptions = <(String, String)>[
  ('{date:%Y.%m.%d}', '点分 · 胶片明信片'),
  ('{date}', '标准横杠'),
  ('{date:%Y / %m / %d}', '极简斜杠'),
  ('{date:%b %d, %Y}', '欧美画廊'),
  ('{date:%^b %d, %Y}', '杂志大写'),
  ('{date:%Y 年 %m 月 %d 日}', '中文宋体'),
];

final _dateTokenPattern = RegExp(r'\{date(?::[^}]*)?\}');

String _formatDateSample(String token, String? exifDate) {
  const shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final raw = (exifDate != null && exifDate.isNotEmpty) ? exifDate : '2026-04-30';
  final parts = raw.split(RegExp(r'[-:]'));
  if (parts.length < 3) return token;
  final y = int.tryParse(parts[0]) ?? 2026;
  final m = (int.tryParse(parts[1]) ?? 4).clamp(1, 12);
  final d = (int.tryParse(parts[2]) ?? 30).clamp(1, 31);
  final yy = y.toString().padLeft(4, '0');
  final mm = m.toString().padLeft(2, '0');
  final dd = d.toString().padLeft(2, '0');
  final mon = shortMonths[m - 1];

  return switch (token) {
    '{date:%Y.%m.%d}' => '$yy.$mm.$dd',
    '{date}' => '$yy-$mm-$dd',
    '{date:%Y / %m / %d}' => '$yy / $mm / $dd',
    '{date:%b %d, %Y}' => '$mon $dd, $yy',
    '{date:%^b %d, %Y}' => '${mon.toUpperCase()} $dd, $yy',
    '{date:%Y 年 %m 月 %d 日}' => '$yy 年 $mm 月 $dd 日',
    _ => token,
  };
}

const _placeholderTokens = <(String, String)>[
  ('{make}', '品牌'),
  ('{model}', '型号'),
  ('{lens}', '镜头'),
  ('{focal_length_35mm}', '焦距'),
  ('{aperture}', '光圈'),
  ('{shutter_speed}', '快门'),
  ('{iso}', 'ISO'),
  ('{date}', '日期'),
  ('{custom.title}', '标题'),
  ('{custom.author}', '作者'),
];

final _hexColorPattern = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');

/// Parse `#RRGGBB` or CSS/Schema `#RRGGBBAA` into a Flutter [Color].
Color _parseHexColor(String hex, {Color fallback = const Color(0xFF1F2329)}) {
  final cleaned = hex.trim().replaceFirst('#', '');
  if (cleaned.length == 6) {
    final val = int.tryParse('FF$cleaned', radix: 16);
    if (val != null) return Color(val);
  } else if (cleaned.length == 8) {
    final rgb = cleaned.substring(0, 6);
    final alpha = cleaned.substring(6, 8);
    final val = int.tryParse('$alpha$rgb', radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

InputDecoration _filledDecoration(
  BuildContext context, {
  String? labelText,
  String? hintText,
  Widget? prefixIcon,
  Widget? suffixIcon,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: labelText,
    hintText: hintText,
    isDense: true,
    filled: true,
    fillColor: colorScheme.surface,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colorScheme.outlineVariant),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colorScheme.outlineVariant),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
    ),
  );
}

const _readabilityOptions = <(String, String)>[
  ('none', '无'),
  ('soft', '柔和阴影'),
  ('scrim', '羽化暗晕'),
  ('outline', '清晰描边'),
];

String _formatLengthValue(double value, String unit) {
  if (unit == 'ratio') {
    return '${(value * 100).toStringAsFixed(1)}%';
  }
  return '${value.toStringAsFixed(unit == 'px' ? 0 : 1)} $unit';
}

String _fontDisplayName(String value) {
  for (final pair in _genericFonts) {
    if (pair.$1 == value) return pair.$2;
  }
  if (value.contains('/') || value.contains('\\')) {
    return value.split(RegExp(r'[\\/]')).last;
  }
  return value;
}

/// Right-hand tabbed inspector for styles/profiles, text/logo editing, and batch export.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.styles,
    required this.profiles,
    required this.systemFonts,
    required this.selectedStylePresetId,
    required this.selectedProfileId,
    required this.batchProfileIds,
    required this.styleState,
    required this.presetBaseline,
    required this.styleDirty,
    required this.selectedElementIndex,
    required this.customVars,
    required this.logoSearchDirs,
    required this.photoCount,
    required this.outputDir,
    required this.filenameTemplate,
    required this.overwrite,
    required this.isExporting,
    required this.exportProgress,
    required this.exportLog,
    required this.onSelectStylePreset,
    required this.onSelectPreviewProfile,
    required this.onToggleBatchProfile,
    required this.onStyleEditStart,
    required this.onStyleChanged,
    required this.onStyleChangedCoalesced,
    required this.onResetFrameAndBackground,
    required this.onImportStyleConfig,
    required this.onSaveStyleConfig,
    required this.onShowTomlDialog,
    required this.onSelectElement,
    required this.onAddDateElement,
    required this.onAddCameraInfoElement,
    required this.onAddTextElement,
    required this.onAddLogoElement,
    required this.onRemoveElement,
    required this.onResetElementOffset,
    required this.onPickSvgForLogo,
    required this.onPickFontForText,
    required this.onAddLogoSearchDir,
    required this.onCustomVarChanged,
    required this.onPickOutputDir,
    required this.onFilenameTemplateChanged,
    required this.onOverwriteChanged,
    required this.onStartBatchExport,
    required this.onCancelBatchExport,
    this.photoMetadata,
    this.storageCapabilities = const StorageCapabilities.desktop(),
    this.compact = false,
    this.activeTabIndex,
    this.showCardChrome = true,
  });

  final List<PresetSummary> styles;
  final List<PresetSummary> profiles;
  final List<String> systemFonts;
  final String selectedStylePresetId;
  final String selectedProfileId;
  final Set<String> batchProfileIds;
  final StyleEditorState styleState;
  final StyleEditorState presetBaseline;
  final bool styleDirty;
  final int? selectedElementIndex;
  final Map<String, String> customVars;
  final List<String> logoSearchDirs;
  final int photoCount;
  final String? outputDir;
  final String filenameTemplate;
  final bool overwrite;
  final bool isExporting;
  final BatchProgressDto? exportProgress;
  final List<BatchItemSummaryDto> exportLog;
  final PhotoMetadataDto? photoMetadata;
  final StorageCapabilities storageCapabilities;
  final bool compact;
  final int? activeTabIndex;
  final bool showCardChrome;

  final ValueChanged<String> onSelectStylePreset;
  final ValueChanged<String> onSelectPreviewProfile;
  final void Function(String profileId, bool enabled) onToggleBatchProfile;
  final VoidCallback onStyleEditStart;
  final ValueChanged<StyleEditorState> onStyleChanged;
  final ValueChanged<StyleEditorState> onStyleChangedCoalesced;
  final VoidCallback onResetFrameAndBackground;
  final VoidCallback onImportStyleConfig;
  final VoidCallback onSaveStyleConfig;
  final VoidCallback onShowTomlDialog;
  final ValueChanged<int?> onSelectElement;
  final VoidCallback onAddDateElement;
  final VoidCallback onAddCameraInfoElement;
  final VoidCallback onAddTextElement;
  final VoidCallback onAddLogoElement;
  final ValueChanged<int> onRemoveElement;
  final ValueChanged<int> onResetElementOffset;
  final ValueChanged<int> onPickSvgForLogo;
  final ValueChanged<int> onPickFontForText;
  final VoidCallback onAddLogoSearchDir;
  final void Function(String key, String value) onCustomVarChanged;
  final VoidCallback onPickOutputDir;
  final ValueChanged<String> onFilenameTemplateChanged;
  final ValueChanged<bool> onOverwriteChanged;
  final VoidCallback onStartBatchExport;
  final VoidCallback onCancelBatchExport;

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends State<InspectorPanel> {
  final TextEditingController _bgHexController = TextEditingController();
  final TextEditingController _templateController = TextEditingController();
  final TextEditingController _colorController = TextEditingController();
  final TextEditingController _tintController = TextEditingController();
  final TextEditingController _customTitleController = TextEditingController();
  final TextEditingController _customAuthorController = TextEditingController();
  final TextEditingController _filenameController = TextEditingController();

  bool _linkTopSides = false;
  int? _syncedElementIndex;
  String _syncedStyleKey = '';

  @override
  void initState() {
    super.initState();
    _syncControllers(force: true);
  }

  @override
  void didUpdateWidget(covariant InspectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final styleChanged =
        oldWidget.styleState.toJsonString() !=
        widget.styleState.toJsonString();
    _syncControllers(
      force:
          oldWidget.selectedElementIndex != widget.selectedElementIndex ||
          oldWidget.selectedStylePresetId != widget.selectedStylePresetId ||
          styleChanged,
    );
  }

  void _syncControllers({bool force = false}) {
    final bgHex = widget.styleState.solidBackgroundColor;
    if (force && _bgHexController.text.toUpperCase() != bgHex.toUpperCase()) {
      _bgHexController.text = bgHex;
    }
    if (_filenameController.text != widget.filenameTemplate) {
      _filenameController.text = widget.filenameTemplate;
    }
    final title = widget.customVars['title'] ?? '';
    if (force && _customTitleController.text != title) {
      _customTitleController.text = title;
    }
    final author = widget.customVars['author'] ?? '';
    if (force && _customAuthorController.text != author) {
      _customAuthorController.text = author;
    }

    final idx = widget.selectedElementIndex;
    final styleKey =
        '${widget.selectedStylePresetId}:${widget.styleState.elements.length}';
    final el = idx == null ? null : widget.styleState.elementAt(idx);
    if (idx != _syncedElementIndex || styleKey != _syncedStyleKey) {
      _syncedElementIndex = idx;
      _syncedStyleKey = styleKey;
      if (el != null) {
        final kind = el['kind'] as String?;
        if (kind == 'text') {
          _templateController.text = (el['template'] as String?) ?? '';
          _colorController.text = (el['color'] as String?) ?? '#1F2329';
        } else if (kind == 'logo') {
          _tintController.text = (el['tint'] as String?) ?? '';
        } else if (kind == 'divider') {
          _colorController.text = (el['color'] as String?) ?? '#D0D7DE';
        }
      }
    } else if (force && el != null) {
      final kind = el['kind'] as String?;
      if (kind == 'text') {
        final tpl = (el['template'] as String?) ?? '';
        if (_templateController.text != tpl) {
          _templateController.text = tpl;
        }
        final col = (el['color'] as String?) ?? '#1F2329';
        if (_colorController.text.toUpperCase() != col.toUpperCase()) {
          _colorController.text = col;
        }
      } else if (kind == 'divider') {
        final col = (el['color'] as String?) ?? '#D0D7DE';
        if (_colorController.text.toUpperCase() != col.toUpperCase()) {
          _colorController.text = col;
        }
      }
    }
  }

  @override
  void dispose() {
    _bgHexController.dispose();
    _templateController.dispose();
    _colorController.dispose();
    _tintController.dispose();
    _customTitleController.dispose();
    _customAuthorController.dispose();
    _filenameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (widget.activeTabIndex != null) {
      body = switch (widget.activeTabIndex!.clamp(0, 2)) {
        0 => _buildStyleAndProfileTab(context),
        1 => _buildElementsTab(context),
        _ => _buildBatchExportTab(context),
      };
    } else {
      body = DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: '样式与规格'),
                Tab(text: '文案与 Logo'),
                Tab(text: '批量导出'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildStyleAndProfileTab(context),
                  _buildElementsTab(context),
                  _buildBatchExportTab(context),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (!widget.showCardChrome) {
      return body;
    }

    return Card(
      margin: EdgeInsets.zero,
      child: body,
    );
  }

  Widget _buildStyleAndProfileTab(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final st = widget.styleState;
    final baseline = widget.presetBaseline;

    return ListView(
      key: const ValueKey<String>('inspector-tab-style'),
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Text('视觉样式预设', style: textTheme.titleSmall),
            const Spacer(),
            if (widget.styleDirty)
              Text(
                '未保存修改',
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.primary,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        RadioGroup<String>(
          groupValue: widget.selectedStylePresetId,
          onChanged: (value) {
            if (value != null) widget.onSelectStylePreset(value);
          },
          child: Column(
            children: [
              for (final style in widget.styles)
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(style.name),
                  value: style.id,
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.storageCapabilities.supportsStyleConfigFiles) ...[
              OutlinedButton.icon(
                onPressed: widget.onImportStyleConfig,
                icon: const Icon(Icons.file_open_outlined, size: 16),
                label: const Text('导入样式'),
              ),
              OutlinedButton.icon(
                onPressed: widget.onSaveStyleConfig,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('保存样式'),
              ),
            ],
            TextButton.icon(
              onPressed: widget.onShowTomlDialog,
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('查看配置'),
            ),
          ],
        ),
        const Divider(height: 24),
        Text('当前预览输出规格', style: textTheme.titleSmall),
        const SizedBox(height: 6),
        RadioGroup<String>(
          groupValue: widget.selectedProfileId,
          onChanged: (value) {
            if (value != null) widget.onSelectPreviewProfile(value);
          },
          child: Column(
            children: [
              for (final profile in widget.profiles)
                RadioListTile<String>(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(profile.name),
                  value: profile.id,
                ),
            ],
          ),
        ),
        const Divider(height: 24),
        Row(
          children: [
            Text('画框与背景', style: textTheme.titleSmall),
            const Spacer(),
            TextButton.icon(
              onPressed: widget.onResetFrameAndBackground,
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('恢复默认'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'solid', label: Text('纯色背景')),
            ButtonSegment(value: 'blurred_photo', label: Text('模糊背景')),
          ],
          selected: {st.backgroundKind},
          onSelectionChanged: (sel) {
            if (sel.isNotEmpty) {
              widget.onStyleChanged(st.withBackgroundKind(sel.first));
            }
          },
        ),
        const SizedBox(height: 10),
        if (st.backgroundKind == 'solid') ...[
          TextField(
            controller: _bgHexController,
            decoration: const InputDecoration(
              labelText: '背景颜色',
              hintText: '#FFFFFF',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (val) {
              if (_hexColorPattern.hasMatch(val.trim())) {
                widget.onStyleChangedCoalesced(st.withSolidBackgroundColor(val));
              }
            },
            onSubmitted: (val) {
              if (_hexColorPattern.hasMatch(val.trim())) {
                widget.onStyleChanged(st.withSolidBackgroundColor(val));
              }
            },
          ),
          const SizedBox(height: 6),
          _ColorSwatches(
            colors: _bgSwatches,
            selectedHex: st.solidBackgroundColor,
            onPick: (hex) {
              _bgHexController.text = hex;
              widget.onStyleChanged(st.withSolidBackgroundColor(hex));
            },
          ),
        ] else
          _LabeledSlider(
            label: '模糊半径',
            value: st.blurBackgroundRadius.clamp(0.005, 0.15),
            min: 0.005,
            max: 0.15,
            valueLabel: _formatLengthValue(st.blurBackgroundRadius, 'ratio'),
            onChangeStart: widget.onStyleEditStart,
            onChanged: (v) => widget.onStyleChangedCoalesced(st.withBlurRadius(v)),
            onReset: () => widget.onStyleChanged(
              st.withBlurRadius(baseline.blurBackgroundRadius),
            ),
          ),
        const SizedBox(height: 8),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('上 / 左 / 右三边等距'),
          value: _linkTopSides,
          onChanged: (v) => setState(() => _linkTopSides = v),
        ),
        if (_linkTopSides)
          _LabeledSlider(
            label: '三边边距（上/左/右）',
            value: st.paddingValue('top').clamp(0.0, 0.35),
            min: 0.0,
            max: 0.35,
            valueLabel: _formatLengthValue(
              st.paddingValue('top'),
              st.paddingUnit('top'),
            ),
            onChangeStart: widget.onStyleEditStart,
            onChanged: (v) =>
                widget.onStyleChangedCoalesced(st.withSymmetricPadding(v)),
            onReset: () => widget.onStyleChanged(
              st.withSymmetricPadding(baseline.paddingValue('top')),
            ),
          )
        else
          for (final side in const [
            ('top', '上边距'),
            ('right', '右边距'),
            ('left', '左边距'),
          ])
            _LabeledSlider(
              label: side.$2,
              value: st.paddingValue(side.$1).clamp(0.0, 0.35),
              min: 0.0,
              max: 0.35,
              valueLabel: _formatLengthValue(
                st.paddingValue(side.$1),
                st.paddingUnit(side.$1),
              ),
              onChangeStart: widget.onStyleEditStart,
              onChanged: (v) =>
                  widget.onStyleChangedCoalesced(st.withPadding(side.$1, v)),
              onReset: () => widget.onStyleChanged(
                st.withPadding(
                  side.$1,
                  baseline.paddingValue(side.$1),
                  unit: baseline.paddingUnit(side.$1),
                ),
              ),
            ),
        _LabeledSlider(
          label: '下底栏',
          value: st.paddingValue('bottom').clamp(0.0, 0.35),
          min: 0.0,
          max: 0.35,
          valueLabel: _formatLengthValue(
            st.paddingValue('bottom'),
            st.paddingUnit('bottom'),
          ),
          onChangeStart: widget.onStyleEditStart,
          onChanged: (v) =>
              widget.onStyleChangedCoalesced(st.withPadding('bottom', v)),
          onReset: () => widget.onStyleChanged(
            st.withPadding(
              'bottom',
              baseline.paddingValue('bottom'),
              unit: baseline.paddingUnit('bottom'),
            ),
          ),
        ),
        _LabeledSlider(
          label: '照片圆角',
          value: st.cornerRadiusValue.clamp(0.0, 0.1),
          min: 0.0,
          max: 0.1,
          valueLabel: _formatLengthValue(st.cornerRadiusValue, 'ratio'),
          onChangeStart: widget.onStyleEditStart,
          onChanged: (v) =>
              widget.onStyleChangedCoalesced(st.withCornerRadius(v)),
          onReset: () =>
              widget.onStyleChanged(st.withCornerRadius(baseline.cornerRadiusValue)),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('照片投影'),
          value: st.shadowEnabled,
          onChanged: (v) => widget.onStyleChanged(st.withShadowEnabled(v)),
        ),
      ],
    );
  }

  Widget _buildElementsTab(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final st = widget.styleState;
    final elements = st.elements;
    final idx = widget.selectedElementIndex;
    final selected = idx == null ? null : st.elementAt(idx);

    return ListView(
      key: const ValueKey<String>('inspector-tab-elements'),
      padding: const EdgeInsets.all(14),
      children: [
        Text('自定义文字变量', style: textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _customTitleController,
          decoration: const InputDecoration(
            labelText: '自定义标题',
            hintText: '可在下方插入「标题」引用',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => widget.onCustomVarChanged('title', v),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _customAuthorController,
          decoration: const InputDecoration(
            labelText: '摄影师 / 作者',
            hintText: '可在下方插入「作者」引用',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => widget.onCustomVarChanged('author', v),
        ),
        const Divider(height: 24),
        Text(
          '添加元素',
          style: textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: widget.onAddDateElement,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('日期水印'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: widget.onAddCameraInfoElement,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('拍摄参数'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: widget.onAddTextElement,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('文字'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              onPressed: widget.onAddLogoElement,
              icon: const Icon(Icons.add, size: 15),
              label: const Text('Logo'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '当前画框元素（${elements.length}）',
          style: textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        if (elements.isEmpty)
          Text(
            '当前样式暂无元素，可点击上方按钮添加。',
            style: textTheme.bodySmall,
          )
        else
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < elements.length; i++)
                  ChoiceChip(
                    avatar: Icon(_elementIcon(elements[i]), size: 15),
                    label: Text(_elementDisplayName(elements[i], i)),
                    selected: idx == i,
                    onSelected: (_) => widget.onSelectElement(i),
                  ),
              ],
            ),
          ),
        if (selected != null && idx != null) ...[
          const Divider(height: 24),
          _buildSelectedElementEditor(context, idx, selected),
        ] else if (elements.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '点击预览图或上方标签选中元素，支持直接拖拽微调位置。',
            style: textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  IconData _elementIcon(Map<String, dynamic> el) {
    final id = el['id'] as String?;
    final kind = el['kind'] as String?;
    if (id != null && id.startsWith('date_')) {
      return Icons.calendar_today_outlined;
    }
    return switch (kind) {
      'logo' => Icons.verified_outlined,
      'divider' => Icons.horizontal_rule,
      _ => Icons.text_fields,
    };
  }

  String _elementDisplayName(Map<String, dynamic> el, int index) {
    final id = el['id'] as String?;
    switch (id) {
      case 'camera_info':
        return '相机信息';
      case 'exposure_info':
        return '拍摄参数';
      case 'brand_logo':
        return '品牌 Logo';
      case 'bar_divider':
        return '分割线';
      case 'date_caption':
        return '日期文字';
      case 'date_overlay':
        return '日期水印';
      case 'poster_caption':
        return '底部文字';
    }
    if (id != null && id.isNotEmpty) {
      final dateMatch = RegExp(r'^date_overlay_(\d+)$').firstMatch(id);
      if (dateMatch != null) return '日期水印 ${dateMatch.group(1)}';
      final camMatch = RegExp(r'^camera_info_(\d+)$').firstMatch(id);
      if (camMatch != null) return '拍摄参数 ${camMatch.group(1)}';
      final textMatch = RegExp(r'^text_(\d+)$').firstMatch(id);
      if (textMatch != null) return '自定义文字 ${textMatch.group(1)}';
      final logoMatch = RegExp(r'^logo_(\d+)$').firstMatch(id);
      if (logoMatch != null) return '自定义 Logo ${logoMatch.group(1)}';
      return id;
    }
    final kind = el['kind'] as String?;
    final kindLabel = switch (kind) {
      'text' => '文字',
      'logo' => 'Logo',
      'divider' => '分割线',
      _ => '元素',
    };
    return '$kindLabel ${index + 1}';
  }

  Widget _buildSelectedElementEditor(
    BuildContext context,
    int index,
    Map<String, dynamic> el,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final st = widget.styleState;
    final baseline = widget.presetBaseline;
    final kind = (el['kind'] as String?) ?? 'text';
    final zone = (el['zone'] as String?) ?? 'bottom_bar';
    final anchor = (el['anchor'] as String?) ?? 'center';
    final offset = el['offset'] as Map<String, dynamic>?;
    final ox = offset?['x'] as Map<String, dynamic>?;
    final oy = offset?['y'] as Map<String, dynamic>?;
    final oxVal = (ox?['value'] as num?)?.toDouble() ?? 0.0;
    final oyVal = (oy?['value'] as num?)?.toDouble() ?? 0.0;
    final oxUnit = (ox?['unit'] as String?) ?? 'ratio';
    final oyUnit = (oy?['unit'] as String?) ?? 'ratio';
    final offsetLabel =
        'X ${_formatLengthValue(oxVal, oxUnit)} · Y ${_formatLengthValue(oyVal, oyUnit)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '编辑元素：${_elementDisplayName(el, index)}',
                style: textTheme.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: '删除元素',
              iconSize: 18,
              onPressed: () => widget.onRemoveElement(index),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (kind == 'text') ...[
          _buildTextElementControls(
            context,
            index,
            el,
            st,
            baseline,
            zone,
            anchor,
            offsetLabel,
          ),
        ] else ...[
          _PositionCard(
            zone: zone,
            anchor: anchor,
            offsetLabel: offsetLabel,
            onSelectZoneAndAnchor: (nextZone, nextAnchor) =>
                widget.onStyleChanged(
                  st.setElementZoneAndAnchor(
                    index,
                    kind: kind,
                    zone: nextZone,
                    anchor: nextAnchor,
                  ),
                ),
            onResetOffset: () => widget.onResetElementOffset(index),
          ),
          const SizedBox(height: 10),
          if (kind == 'logo') ...[
            _EditorSectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    el['source'] == 'auto_exif_make'
                        ? '来源：按照片品牌自动匹配'
                        : '来源：${el['source']}',
                    style: textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => widget.onStyleChanged(
                          st.updateLogoElement(index, source: 'auto_exif_make'),
                        ),
                        icon: const Icon(Icons.auto_awesome, size: 16),
                        label: const Text('自动匹配品牌'),
                      ),
                      if (widget.storageCapabilities.supportsLocalAssetFiles)
                        OutlinedButton.icon(
                          onPressed: () => widget.onPickSvgForLogo(index),
                          icon: const Icon(Icons.upload_file, size: 16),
                          label: const Text('选择 SVG'),
                        ),
                      if (widget.storageCapabilities.supportsDirectoryImport)
                        TextButton.icon(
                          onPressed: widget.onAddLogoSearchDir,
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 16,
                          ),
                          label: const Text('Logo 目录'),
                        ),
                    ],
                  ),
                  if (widget.logoSearchDirs.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '搜索目录：${widget.logoSearchDirs.join("；")}',
                      style: textTheme.labelSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _LabeledSlider(
                    label: 'Logo 高度',
                    value: st.elementLogoHeightValue(index).clamp(0.01, 0.12),
                    min: 0.01,
                    max: 0.12,
                    valueLabel: _formatLengthValue(
                      st.elementLogoHeightValue(index),
                      'ratio',
                    ),
                    onChangeStart: widget.onStyleEditStart,
                    onChanged: (v) => widget.onStyleChangedCoalesced(
                      st.updateLogoElement(index, heightValue: v),
                    ),
                    onReset: () => widget.onStyleChanged(
                      st.updateLogoElement(
                        index,
                        heightValue: baseline.elementLogoHeightValue(index),
                      ),
                    ),
                  ),
                  _FieldGroup(
                    label: '单色着色（留空保留原色）',
                    child: TextField(
                      controller: _tintController,
                      decoration: _filledDecoration(
                        context,
                        hintText: '#1F2329',
                      ),
                      onChanged: (v) {
                        final trimmed = v.trim();
                        if (trimmed.isEmpty ||
                            _hexColorPattern.hasMatch(trimmed)) {
                          widget.onStyleChangedCoalesced(
                            st.updateLogoElement(index, tint: trimmed),
                          );
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            _EditorSectionCard(
              child: _FieldGroup(
                label: '分割线颜色',
                child: TextField(
                  controller: _colorController,
                  decoration: _filledDecoration(
                    context,
                    hintText: '#D0D7DE',
                  ),
                  onChanged: (v) {
                    if (_hexColorPattern.hasMatch(v.trim())) {
                      widget.onStyleChangedCoalesced(
                        st.updateDividerElement(index, color: v),
                      );
                    }
                  },
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  void _insertPlaceholderAtCursor(
    int index,
    String token,
    StyleEditorState st,
  ) {
    final text = _templateController.text;
    final selection = _templateController.selection;
    final String next;
    final int nextCursor;
    if (selection.isValid && selection.start >= 0 && selection.end <= text.length) {
      next = text.replaceRange(selection.start, selection.end, token);
      nextCursor = selection.start + token.length;
    } else if (text.isEmpty) {
      next = token;
      nextCursor = next.length;
    } else {
      next = '$text $token';
      nextCursor = next.length;
    }
    _templateController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: nextCursor),
    );
    widget.onStyleChanged(st.updateTextElement(index, template: next));
  }

  Future<void> _openFontPickerDialog(
    BuildContext context,
    int index,
    String currentFont,
    List<String> uniqueFonts,
    StyleEditorState st,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => _FontPickerDialog(
        fonts: uniqueFonts,
        currentFont: currentFont,
        allowLocalFile: widget.storageCapabilities.supportsLocalAssetFiles,
        onPickLocalFile: () => Navigator.of(context).pop('__PICK_LOCAL_FONT__'),
      ),
    );
    if (!mounted || result == null) return;
    if (result == '__PICK_LOCAL_FONT__') {
      widget.onPickFontForText(index);
      return;
    }
    widget.onStyleChanged(st.updateTextElement(index, fontFamily: result));
  }

  Widget _buildTextElementControls(
    BuildContext context,
    int index,
    Map<String, dynamic> el,
    StyleEditorState st,
    StyleEditorState baseline,
    String zone,
    String anchor,
    String offsetLabel,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final currentFont = (el['font_family'] as String?) ?? 'sans-serif';
    final fontOptions = <String>[
      for (final pair in _genericFonts) pair.$1,
      ...widget.systemFonts,
    ];
    if (!fontOptions.contains(currentFont)) {
      fontOptions.insert(0, currentFont);
    }
    final uniqueFonts = fontOptions.toSet().toList();
    final align = (el['align'] as String?) ?? 'left';
    final rawTemplate = (el['template'] as String?) ?? '';
    final dateMatch = _dateTokenPattern.firstMatch(rawTemplate);
    final currentDateToken = dateMatch?.group(0);
    final currentColorHex = (el['color'] as String?) ?? '#1F2329';
    final currentColor = _parseHexColor(currentColorHex);
    final readabilityStyle = st.elementReadabilityStyle(index);
    final contrastMode = st.elementContrastMode(index);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (currentDateToken != null) ...[
          _EditorSectionCard(
            child: _FieldGroup(
              label: '日期格式',
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue:
                    _dateFormatOptions.any((o) => o.$1 == currentDateToken)
                    ? currentDateToken
                    : '__custom__',
                decoration: _filledDecoration(context),
                items: [
                  for (final opt in _dateFormatOptions)
                    DropdownMenuItem(
                      value: opt.$1,
                      child: Text(
                        '${_formatDateSample(opt.$1, widget.photoMetadata?.date)}  (${opt.$2})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (!_dateFormatOptions.any((o) => o.$1 == currentDateToken))
                    DropdownMenuItem(
                      value: '__custom__',
                      child: Text(
                        '自定义 ($currentDateToken)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v == null || v == '__custom__') return;
                  final next = st.applyDateFormat(index, v);
                  final nextTemplate =
                      (next.elementAt(index)?['template'] as String?) ?? v;
                  _templateController.value = TextEditingValue(
                    text: nextTemplate,
                    selection: TextSelection.collapsed(
                      offset: nextTemplate.length,
                    ),
                  );
                  widget.onStyleChanged(next);
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        _EditorSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FieldGroup(
                label: '字体',
                child: Row(
                  children: [
                    Expanded(
                    child: SizedBox(
                      height: 40,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _openFontPickerDialog(
                          context,
                          index,
                          currentFont,
                          uniqueFonts,
                          st,
                        ),
                        child: InputDecorator(
                          decoration: _filledDecoration(
                            context,
                            suffixIcon: const Icon(Icons.search, size: 18),
                          ).copyWith(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 0,
                            ),
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _fontDisplayName(currentFont),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                    if (widget.storageCapabilities.supportsLocalAssetFiles) ...[
                      const SizedBox(width: 8),
                      Tooltip(
                        message: '选择本地字体文件（TTF / OTF）',
                        child: Material(
                          color: colorScheme.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: BorderSide(color: colorScheme.outlineVariant),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => widget.onPickFontForText(index),
                            child: const SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                Icons.font_download_outlined,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _FieldGroup(
                      label: '字重',
                      child: SizedBox(
                        height: 40,
                        child: DropdownButtonFormField<int>(
                          isExpanded: true,
                          initialValue:
                              const [300, 400, 500, 600, 700].contains(
                                el['font_weight'],
                              )
                              ? el['font_weight'] as int
                              : 400,
                          decoration: _filledDecoration(context),
                          items: const [
                            DropdownMenuItem(value: 300, child: Text('细体 (300)')),
                            DropdownMenuItem(value: 400, child: Text('常规 (400)')),
                            DropdownMenuItem(value: 500, child: Text('中等 (500)')),
                            DropdownMenuItem(value: 600, child: Text('半粗 (600)')),
                            DropdownMenuItem(value: 700, child: Text('粗体 (700)')),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              widget.onStyleChanged(
                                st.updateTextElement(index, fontWeight: v),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _FieldGroup(
                    label: '对齐',
                    child: _AlignmentToggle(
                      value: const ['left', 'center', 'right'].contains(align)
                          ? align
                          : 'left',
                      onChanged: (val) => widget.onStyleChanged(
                        st.updateTextElement(index, align: val),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _LabeledSlider(
                label: '字号',
                value: st.elementFontSizeValue(index).clamp(0.008, 0.08),
                min: 0.008,
                max: 0.08,
                valueLabel: _formatLengthValue(
                  st.elementFontSizeValue(index),
                  'ratio',
                ),
                onChangeStart: widget.onStyleEditStart,
                onChanged: (v) => widget.onStyleChangedCoalesced(
                  st.updateTextElement(index, fontSizeValue: v),
                ),
                onReset: () => widget.onStyleChanged(
                  st.updateTextElement(
                    index,
                    fontSizeValue: baseline.elementFontSizeValue(index),
                  ),
                ),
              ),
              _LabeledSlider(
                label: '字距',
                value: st.elementLetterSpacingValue(index).clamp(0.0, 0.015),
                min: 0.0,
                max: 0.015,
                valueLabel: _formatLengthValue(
                  st.elementLetterSpacingValue(index),
                  'ratio',
                ),
                onChangeStart: widget.onStyleEditStart,
                onChanged: (v) => widget.onStyleChangedCoalesced(
                  st.updateTextElement(index, letterSpacingValue: v),
                ),
                onReset: () => widget.onStyleChanged(
                  st.updateTextElement(
                    index,
                    letterSpacingValue: baseline.elementLetterSpacingValue(
                      index,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _EditorSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _FieldGroup(
                label: '文字颜色',
                child: TextField(
                  controller: _colorController,
                  decoration: _filledDecoration(
                    context,
                    hintText: '#FAF8F5E6',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: currentColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: colorScheme.outlineVariant),
                        ),
                      ),
                    ),
                  ),
                  onChanged: (v) {
                    if (_hexColorPattern.hasMatch(v.trim())) {
                      widget.onStyleChangedCoalesced(
                        st.updateTextElement(index, color: v),
                      );
                    }
                  },
                ),
              ),
              const SizedBox(height: 8),
              _ColorSwatches(
                colors: _textSwatches,
                selectedHex: currentColorHex,
                onPick: (hex) {
                  _colorController.text = hex;
                  widget.onStyleChanged(st.updateTextElement(index, color: hex));
                },
              ),
              const SizedBox(height: 14),
              _FieldGroup(
                label: '可读性保护',
                child: _OptionBar(
                  options: _readabilityOptions,
                  value: readabilityStyle,
                  onChanged: (next) => widget.onStyleChanged(
                    st.updateTextElement(index, readabilityStyle: next),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _FieldGroup(
                label: '亮暗自动反色',
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      shape: WidgetStateProperty.all(
                        RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(value: 'off', label: Text('关闭')),
                      ButtonSegment(value: 'block', label: Text('整段')),
                      ButtonSegment(value: 'per_char', label: Text('逐字')),
                    ],
                    selected: {contrastMode},
                    onSelectionChanged: (sel) {
                      if (sel.isNotEmpty) {
                        widget.onStyleChanged(
                          st.updateTextElement(index, contrastMode: sel.first),
                        );
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _PositionCard(
          zone: zone,
          anchor: anchor,
          offsetLabel: offsetLabel,
          onSelectZoneAndAnchor: (nextZone, nextAnchor) =>
              widget.onStyleChanged(
                st.setElementZoneAndAnchor(
                  index,
                  kind: 'text',
                  zone: nextZone,
                  anchor: nextAnchor,
                ),
              ),
          onResetOffset: () => widget.onResetElementOffset(index),
        ),
        const SizedBox(height: 6),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
          initiallyExpanded: false,
          title: const Text('文字内容源码'),
          subtitle: Text(
            rawTemplate.replaceAll('\n', ' / '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          children: [
            TextField(
              controller: _templateController,
              maxLines: 3,
              decoration: _filledDecoration(
                context,
                hintText: '输入文字或参数占位符，如 {date:%Y.%m.%d}',
              ),
              onChanged: (v) => widget.onStyleChangedCoalesced(
                st.updateTextElement(index, template: v),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '快捷插入参数（点击插入到光标处）',
                style: textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final item in _placeholderTokens)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(item.$2, style: const TextStyle(fontSize: 11)),
                      onPressed: () =>
                          _insertPlaceholderAtCursor(index, item.$1, st),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBatchExportTab(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final totalTasks = widget.photoCount * widget.batchProfileIds.length;
    final progress = widget.exportProgress;
    final ratio = (progress != null && progress.total > 0)
        ? progress.completed / progress.total
        : 0.0;
    final supportsCustomDir =
        widget.storageCapabilities.supportsCustomOutputDirectory;
    final canStartExport =
        !widget.isExporting &&
        totalTasks > 0 &&
        (!supportsCustomDir || widget.outputDir != null);

    return ListView(
      key: const ValueKey<String>('inspector-tab-export'),
      padding: EdgeInsets.all(widget.compact ? 12 : 14),
      children: [
        Text('导出规格（可多选）', style: textTheme.titleSmall),
        for (final profile in widget.profiles)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(profile.name),
            value: widget.batchProfileIds.contains(profile.id),
            onChanged: widget.isExporting
                ? null
                : (v) => widget.onToggleBatchProfile(profile.id, v ?? false),
          ),
        const Divider(height: 16),
        if (supportsCustomDir)
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.outputDir ?? '尚未选择输出目录',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: widget.outputDir == null
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: widget.isExporting ? null : widget.onPickOutputDir,
                child: const Text('选择目录'),
              ),
            ],
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  widget.storageCapabilities.savesExportToGallery
                      ? Icons.photo_library_outlined
                      : Icons.folder_outlined,
                  size: 16,
                  color: colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.storageCapabilities.savesExportToGallery
                        ? '输出位置：系统相册（导出后自动保存）'
                        : '输出位置：默认导出目录',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _filenameController,
          enabled: !widget.isExporting,
          decoration: const InputDecoration(
            labelText: '文件名格式（支持 {stem}、{profile}）',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: widget.onFilenameTemplateChanged,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('覆盖同名文件'),
          value: widget.overwrite,
          onChanged: widget.isExporting ? null : widget.onOverwriteChanged,
        ),
        Text(
          '待处理：${widget.photoCount} 张 × ${widget.batchProfileIds.length} 规格 = $totalTasks 项',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: canStartExport ? widget.onStartBatchExport : null,
                icon: const Icon(Icons.play_arrow),
                label: const Text('开始批量导出'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: widget.isExporting ? widget.onCancelBatchExport : null,
              icon: const Icon(Icons.stop),
              label: const Text('取消'),
            ),
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: ratio),
          const SizedBox(height: 6),
          Text(
            '${progress.completed}/${progress.total} · '
            '成功 ${progress.succeeded} · 失败 ${progress.failed}'
            '${progress.cancelled ? " · 已取消" : (progress.done ? " · 已完成" : "")}',
            style: textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          height: widget.compact ? 140 : 200,
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: widget.exportLog.isEmpty
                ? Center(
                    child: Text(
                      '导出记录将在这里实时显示',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: widget.exportLog.length,
                    itemBuilder: (context, i) {
                      final item = widget.exportLog[i];
                      final name = item.source.split(RegExp(r'[\\/]')).last;
                      final kb = (item.bytesWritten.toInt() / 1024).ceil();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              item.ok
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              size: 15,
                              color: item.ok
                                  ? colorScheme.primary
                                  : colorScheme.error,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                item.ok
                                    ? '$name [${item.profileId}] ($kb KB)'
                                    : '$name [${item.profileId}]: ${item.error}',
                                style: textTheme.labelSmall,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _ColorSwatches extends StatelessWidget {
  const _ColorSwatches({
    required this.colors,
    required this.selectedHex,
    required this.onPick,
  });

  final List<String> colors;
  final String selectedHex;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final normalized = selectedHex.toUpperCase();

    return Wrap(
      spacing: 6,
      children: [
        for (final hex in colors)
          Tooltip(
            message: hex,
            child: InkWell(
              onTap: () => onPick(hex),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: _parseHexColor(hex),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: normalized == hex.toUpperCase()
                        ? colorScheme.primary
                        : colorScheme.outlineVariant,
                    width: normalized == hex.toUpperCase() ? 2.2 : 1.0,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FontPickerDialog extends StatefulWidget {
  const _FontPickerDialog({
    required this.fonts,
    required this.currentFont,
    required this.onPickLocalFile,
    this.allowLocalFile = true,
  });

  final List<String> fonts;
  final String currentFont;
  final VoidCallback onPickLocalFile;
  final bool allowLocalFile;

  @override
  State<_FontPickerDialog> createState() => _FontPickerDialogState();
}

class _FontPickerDialogState extends State<_FontPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _isGenericOrPath(String font) {
    if (font.contains('/') || font.contains('\\')) return true;
    return _genericFonts.any((pair) => pair.$1 == font);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final normalized = _query.trim().toLowerCase();
    final filtered = widget.fonts.where((font) {
      if (normalized.isEmpty) return true;
      final label = _fontDisplayName(font).toLowerCase();
      return label.contains(normalized) || font.toLowerCase().contains(normalized);
    }).toList();

    final screenSize = MediaQuery.sizeOf(context);
    final dialogW = math.min(440.0, math.max(240.0, screenSize.width - 64.0));
    final dialogH = math.min(460.0, math.max(260.0, screenSize.height * 0.62));

    return AlertDialog(
      title: const Text('选择字体'),
      content: SizedBox(
        width: dialogW,
        height: dialogH,
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '搜索字体名称...',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        '未找到匹配的字体',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final font = filtered[i];
                        final selected = font == widget.currentFont;
                        final display = _fontDisplayName(font);
                        return ListTile(
                          dense: true,
                          selected: selected,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          leading: selected
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: colorScheme.primary,
                                )
                              : const SizedBox(width: 18),
                          title: Text(
                            display,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            'Aa 摄影',
                            style: TextStyle(
                              fontSize: 13,
                              fontFamily: _isGenericOrPath(font) ? null : font,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(font),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.allowLocalFile)
          TextButton.icon(
            onPressed: widget.onPickLocalFile,
            icon: const Icon(Icons.font_download_outlined, size: 16),
            label: const Text('选择本地字体文件...'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class _FieldGroup extends StatelessWidget {
  const _FieldGroup({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
  }
}

class _PositionCard extends StatelessWidget {
  const _PositionCard({
    required this.zone,
    required this.anchor,
    required this.offsetLabel,
    required this.onSelectZoneAndAnchor,
    required this.onResetOffset,
  });

  final String zone;
  final String anchor;
  final String offsetLabel;
  final void Function(String zone, String anchor) onSelectZoneAndAnchor;
  final VoidCallback onResetOffset;

  bool get _isBarZone =>
      zone == 'bottom_bar' ||
      zone == 'top_bar' ||
      zone == 'left_bar' ||
      zone == 'right_bar';

  String get _basis => zone == 'photo'
      ? 'photo'
      : zone == 'canvas'
      ? 'canvas'
      : 'bar';

  List<(String, String)> get _contextualShortcuts {
    if (_basis == 'photo') {
      return const [
        ('bottom_center', '中下'),
        ('bottom_right', '右下'),
        ('bottom_left', '左下'),
      ];
    }
    if (_basis == 'canvas') {
      return const [
        ('bottom_center', '中下'),
        ('bottom_right', '右下'),
        ('center', '居中'),
      ];
    }
    return const [
      ('center', '居中'),
      ('center_left', '靠左'),
      ('center_right', '靠右'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final zoneLabel = _zoneLabels[zone] ?? '底栏';
    final anchorLabel = _anchorLabels[anchor] ?? '居中';

    return _EditorSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldGroup(
            label: '定位基准',
            child: _BasisToggle(
              value: _basis,
              onChanged: (nextBasis) {
                if (nextBasis == _basis) return;
                if (nextBasis == 'photo') {
                  onSelectZoneAndAnchor('photo', 'bottom_center');
                } else if (nextBasis == 'canvas') {
                  onSelectZoneAndAnchor('canvas', 'bottom_center');
                } else {
                  final nextBar = _isBarZone ? zone : 'bottom_bar';
                  onSelectZoneAndAnchor(nextBar, 'center');
                }
              },
            ),
          ),
          if (_isBarZone) ...[
            const SizedBox(height: 8),
            _BarZoneSelector(
              value: zone,
              onChanged: (nextBar) => onSelectZoneAndAnchor(nextBar, anchor),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FieldGroup(
                label: '对齐位置',
                child: _AnchorGridPicker(
                  selectedAnchor: _anchorLabels.containsKey(anchor)
                      ? anchor
                      : 'center',
                  onSelect: (nextAnchor) =>
                      onSelectZoneAndAnchor(zone, nextAnchor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$zoneLabel · $anchorLabel',
                            style: textTheme.labelMedium?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: onResetOffset,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.center_focus_strong,
                                  size: 13,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '归零',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sc in _contextualShortcuts)
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              sc.$2,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: anchor == sc.$1,
                            onSelected: (_) =>
                                onSelectZoneAndAnchor(zone, sc.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '偏移 $offsetLabel',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '可在预览图直接拖拽微调',
                      style: textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.78,
                        ),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BasisToggle extends StatelessWidget {
  const _BasisToggle({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const options = <(String, String, IconData)>[
      ('photo', '照片', Icons.crop_original),
      ('canvas', '画布', Icons.fullscreen),
      ('bar', '边栏', Icons.border_bottom),
    ];

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant,
              ),
            Expanded(
              child: InkWell(
                onTap: () => onChanged(options[i].$1),
                child: Container(
                  height: 36,
                  color: value == options[i].$1
                      ? colorScheme.secondaryContainer
                      : Colors.transparent,
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        options[i].$3,
                        size: 14,
                        color: value == options[i].$1
                            ? colorScheme.onSecondaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        options[i].$2,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: value == options[i].$1
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: value == options[i].$1
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BarZoneSelector extends StatelessWidget {
  const _BarZoneSelector({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (var i = 0; i < _barZones.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant,
              ),
            Expanded(
              child: InkWell(
                onTap: () => onChanged(_barZones[i].$1),
                child: Container(
                  height: 32,
                  color: value == _barZones[i].$1
                      ? colorScheme.primaryContainer
                      : Colors.transparent,
                  alignment: Alignment.center,
                  child: Text(
                    _barZones[i].$2,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: value == _barZones[i].$1
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: value == _barZones[i].$1
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AnchorGridPicker extends StatelessWidget {
  const _AnchorGridPicker({
    required this.selectedAnchor,
    required this.onSelect,
  });

  final String selectedAnchor;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 90,
      height: 90,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          for (var row = 0; row < 3; row++)
            Expanded(
              child: Row(
                children: [
                  for (var col = 0; col < 3; col++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final key = _anchorGridOrder[row * 3 + col];
                          final active = key == selectedAnchor;
                          return Tooltip(
                            message: _anchorLabels[key] ?? key,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => onSelect(key),
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  width: active ? 13 : 8,
                                  height: active ? 13 : 8,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? colorScheme.primary
                                        : colorScheme.outlineVariant,
                                    shape: BoxShape.circle,
                                    boxShadow: active
                                        ? [
                                            BoxShadow(
                                              color: colorScheme.primary
                                                  .withValues(alpha: 0.28),
                                              blurRadius: 0,
                                              spreadRadius: 3,
                                            ),
                                          ]
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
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

class _OptionBar extends StatelessWidget {
  const _OptionBar({
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(String, String)> options;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant,
              ),
            Expanded(
              flex: options[i].$2.length <= 1 ? 3 : 5,
              child: InkWell(
                onTap: () => onChanged(options[i].$1),
                child: Container(
                  height: 36,
                  color: value == options[i].$1
                      ? colorScheme.secondaryContainer
                      : Colors.transparent,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    options[i].$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: value == options[i].$1
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: value == options[i].$1
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlignmentToggle extends StatelessWidget {
  const _AlignmentToggle({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const options = <(String, String, IconData)>[
      ('left', '左对齐', Icons.format_align_left),
      ('center', '居中', Icons.format_align_center),
      ('right', '右对齐', Icons.format_align_right),
    ];

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant,
              ),
            Tooltip(
              message: options[i].$2,
              child: InkWell(
                onTap: () => onChanged(options[i].$1),
                child: Container(
                  width: 38,
                  height: 40,
                  color: value == options[i].$1
                      ? colorScheme.secondaryContainer
                      : Colors.transparent,
                  alignment: Alignment.center,
                  child: Icon(
                    options[i].$3,
                    size: 16,
                    color: value == options[i].$1
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EditorSectionCard extends StatelessWidget {
  const _EditorSectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: child,
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
    this.onChangeStart,
    this.onReset,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final VoidCallback? onChangeStart;
  final ValueChanged<double> onChanged;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Tooltip(
      message: onReset != null ? '双击恢复默认值' : '',
      waitDuration: const Duration(milliseconds: 500),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: onReset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(label, style: textTheme.bodySmall),
                const Spacer(),
                Text(valueLabel, style: textTheme.labelSmall),
              ],
            ),
            Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChangeStart: onChangeStart == null
                  ? null
                  : (_) => onChangeStart!(),
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}
