import 'package:material_ui/material_ui.dart';

import '../bridge/colophon_bridge.dart';
import '../models/style_editor_model.dart';

const _anchorOptions = <String>[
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

const _zoneOptions = <String>[
  'bottom_bar',
  'top_bar',
  'left_bar',
  'right_bar',
  'canvas',
];

const _placeholderTokens = <String>[
  '{make}',
  '{model}',
  '{lens}',
  '{focal_length_35mm}',
  '{aperture}',
  '{shutter_speed}',
  '{iso}',
  '{date}',
  '{custom.title}',
  '{custom.author}',
];

/// Right-hand tabbed inspector for styles/profiles, text/logo editing, and batch export.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.styles,
    required this.profiles,
    required this.selectedStylePresetId,
    required this.selectedProfileId,
    required this.batchProfileIds,
    required this.styleState,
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
    required this.onStyleChanged,
    required this.onImportStyleConfig,
    required this.onSaveStyleConfig,
    required this.onShowTomlDialog,
    required this.onSelectElement,
    required this.onAddTextElement,
    required this.onAddLogoElement,
    required this.onRemoveElement,
    required this.onResetElementOffset,
    required this.onPickSvgForLogo,
    required this.onAddLogoSearchDir,
    required this.onCustomVarChanged,
    required this.onPickOutputDir,
    required this.onFilenameTemplateChanged,
    required this.onOverwriteChanged,
    required this.onStartBatchExport,
    required this.onCancelBatchExport,
  });

  final List<PresetSummary> styles;
  final List<PresetSummary> profiles;
  final String selectedStylePresetId;
  final String selectedProfileId;
  final Set<String> batchProfileIds;
  final StyleEditorState styleState;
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

  final ValueChanged<String> onSelectStylePreset;
  final ValueChanged<String> onSelectPreviewProfile;
  final void Function(String profileId, bool enabled) onToggleBatchProfile;
  final ValueChanged<StyleEditorState> onStyleChanged;
  final VoidCallback onImportStyleConfig;
  final VoidCallback onSaveStyleConfig;
  final VoidCallback onShowTomlDialog;
  final ValueChanged<int?> onSelectElement;
  final VoidCallback onAddTextElement;
  final VoidCallback onAddLogoElement;
  final ValueChanged<int> onRemoveElement;
  final ValueChanged<int> onResetElementOffset;
  final ValueChanged<int> onPickSvgForLogo;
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
    _syncControllers(
      force:
          oldWidget.selectedElementIndex != widget.selectedElementIndex ||
          oldWidget.selectedStylePresetId != widget.selectedStylePresetId ||
          oldWidget.styleState.toJsonString() !=
              widget.styleState.toJsonString(),
    );
  }

  void _syncControllers({bool force = false}) {
    final bgHex = widget.styleState.solidBackgroundColor;
    if (force && _bgHexController.text != bgHex) {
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
    final styleKey = '${widget.selectedStylePresetId}:${widget.styleState.elements.length}';
    if (idx != _syncedElementIndex || styleKey != _syncedStyleKey) {
      _syncedElementIndex = idx;
      _syncedStyleKey = styleKey;
      final el = idx == null ? null : widget.styleState.elementAt(idx);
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
    return Card(
      margin: EdgeInsets.zero,
      child: DefaultTabController(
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
      ),
    );
  }

  Widget _buildStyleAndProfileTab(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final st = widget.styleState;

    return ListView(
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
                  subtitle: Text(style.id, style: textTheme.labelSmall),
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
            OutlinedButton.icon(
              onPressed: widget.onImportStyleConfig,
              icon: const Icon(Icons.file_open_outlined, size: 16),
              label: const Text('导入 v2 配置'),
            ),
            OutlinedButton.icon(
              onPressed: widget.onSaveStyleConfig,
              icon: const Icon(Icons.save_outlined, size: 16),
              label: const Text('保存 v2 配置'),
            ),
            TextButton.icon(
              onPressed: widget.onShowTomlDialog,
              icon: const Icon(Icons.code, size: 16),
              label: const Text('查看 TOML'),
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
                  subtitle: Text(profile.id, style: textTheme.labelSmall),
                  value: profile.id,
                ),
            ],
          ),
        ),
        const Divider(height: 24),
        Text('画框与背景', style: textTheme.titleSmall),
        const SizedBox(height: 8),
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
        if (st.backgroundKind == 'solid')
          TextField(
            controller: _bgHexController,
            decoration: const InputDecoration(
              labelText: '背景颜色 (#RRGGBB)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onSubmitted: (val) =>
                widget.onStyleChanged(st.withSolidBackgroundColor(val)),
          )
        else
          _LabeledSlider(
            label: '模糊半径',
            value: st.blurBackgroundRadius.clamp(0.005, 0.15),
            min: 0.005,
            max: 0.15,
            valueLabel: st.blurBackgroundRadius.toStringAsFixed(3),
            onChanged: (v) => widget.onStyleChanged(st.withBlurRadius(v)),
          ),
        const SizedBox(height: 8),
        for (final side in const [
          ('top', '上边距'),
          ('right', '右边距'),
          ('bottom', '下底栏'),
          ('left', '左边距'),
        ])
          _LabeledSlider(
            label: side.$2,
            value: st.paddingValue(side.$1).clamp(0.0, 0.35),
            min: 0.0,
            max: 0.35,
            valueLabel:
                '${st.paddingValue(side.$1).toStringAsFixed(3)} ${st.paddingUnit(side.$1)}',
            onChanged: (v) =>
                widget.onStyleChanged(st.withPadding(side.$1, v)),
          ),
        _LabeledSlider(
          label: '照片圆角',
          value: st.cornerRadiusValue.clamp(0.0, 0.1),
          min: 0.0,
          max: 0.1,
          valueLabel: st.cornerRadiusValue.toStringAsFixed(3),
          onChanged: (v) => widget.onStyleChanged(st.withCornerRadius(v)),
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
      padding: const EdgeInsets.all(14),
      children: [
        Text('自定义模板变量', style: textTheme.titleSmall),
        const SizedBox(height: 8),
        TextField(
          controller: _customTitleController,
          decoration: const InputDecoration(
            labelText: '{custom.title}',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => widget.onCustomVarChanged('title', v),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _customAuthorController,
          decoration: const InputDecoration(
            labelText: '{custom.author}',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => widget.onCustomVarChanged('author', v),
        ),
        const Divider(height: 24),
        Row(
          children: [
            Text('画框元素', style: textTheme.titleSmall),
            const Spacer(),
            TextButton.icon(
              onPressed: widget.onAddTextElement,
              icon: const Icon(Icons.title, size: 16),
              label: const Text('文字'),
            ),
            TextButton.icon(
              onPressed: widget.onAddLogoElement,
              icon: const Icon(Icons.verified_outlined, size: 16),
              label: const Text('Logo'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (elements.isEmpty)
          Text(
            '当前样式暂无元素，可点击上方按钮新增文字或 Logo。',
            style: textTheme.bodySmall,
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < elements.length; i++)
                ChoiceChip(
                  label: Text(
                    (elements[i]['id'] as String?) ??
                        '${elements[i]['kind']}_${i + 1}',
                  ),
                  selected: idx == i,
                  onSelected: (_) => widget.onSelectElement(i),
                ),
            ],
          ),
        if (selected != null && idx != null) ...[
          const Divider(height: 24),
          _buildSelectedElementEditor(context, idx, selected),
        ] else if (elements.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '点击预览图或上方标签选中元素，支持在预览图上直接拖拽微调偏移。',
            style: textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _buildSelectedElementEditor(
    BuildContext context,
    int index,
    Map<String, dynamic> el,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final st = widget.styleState;
    final kind = (el['kind'] as String?) ?? 'text';
    final zone = (el['zone'] as String?) ?? 'bottom_bar';
    final anchor = (el['anchor'] as String?) ?? 'center';
    final offset = el['offset'] as Map<String, dynamic>?;
    final ox = offset?['x'] as Map<String, dynamic>?;
    final oy = offset?['y'] as Map<String, dynamic>?;
    final offsetLabel =
        'x: ${(ox?['value'] as num?)?.toStringAsFixed(4) ?? '0'} ${ox?['unit'] ?? 'ratio'} · '
        'y: ${(oy?['value'] as num?)?.toStringAsFixed(4) ?? '0'} ${oy?['unit'] ?? 'ratio'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('编辑元素：${el['id'] ?? kind}', style: textTheme.titleSmall),
            const Spacer(),
            IconButton(
              tooltip: '重置偏移',
              iconSize: 18,
              onPressed: () => widget.onResetElementOffset(index),
              icon: const Icon(Icons.center_focus_strong),
            ),
            IconButton(
              tooltip: '删除元素',
              iconSize: 18,
              onPressed: () => widget.onRemoveElement(index),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        Text(
          '当前偏移：$offsetLabel（可在预览图上直接拖拽）',
          style: textTheme.labelSmall,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _zoneOptions.contains(zone) ? zone : 'bottom_bar',
                decoration: const InputDecoration(
                  labelText: '区域',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final z in _zoneOptions)
                    DropdownMenuItem(
                      value: z,
                      child: Text(z, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  if (kind == 'text') {
                    widget.onStyleChanged(st.updateTextElement(index, zone: v));
                  } else if (kind == 'logo') {
                    widget.onStyleChanged(st.updateLogoElement(index, zone: v));
                  } else {
                    widget.onStyleChanged(
                      st.updateDividerElement(index, zone: v),
                    );
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _anchorOptions.contains(anchor)
                    ? anchor
                    : 'center',
                decoration: const InputDecoration(
                  labelText: '锚点',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final a in _anchorOptions)
                    DropdownMenuItem(
                      value: a,
                      child: Text(a, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  if (kind == 'text') {
                    widget.onStyleChanged(
                      st.updateTextElement(index, anchor: v),
                    );
                  } else if (kind == 'logo') {
                    widget.onStyleChanged(
                      st.updateLogoElement(index, anchor: v),
                    );
                  } else {
                    widget.onStyleChanged(
                      st.updateDividerElement(index, anchor: v),
                    );
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (kind == 'text') ...[
          TextField(
            controller: _templateController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '文字模板',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (v) =>
                widget.onStyleChanged(st.updateTextElement(index, template: v)),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final token in _placeholderTokens)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(token, style: const TextStyle(fontSize: 11)),
                  onPressed: () {
                    final next = _templateController.text.isEmpty
                        ? token
                        : '${_templateController.text} $token';
                    _templateController.text = next;
                    widget.onStyleChanged(
                      st.updateTextElement(index, template: next),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          _LabeledSlider(
            label: '字号',
            value:
                ((el['font_size'] as Map<String, dynamic>?)?['value'] as num?)
                    ?.toDouble()
                    .clamp(0.008, 0.08) ??
                0.02,
            min: 0.008,
            max: 0.08,
            valueLabel:
                (((el['font_size'] as Map<String, dynamic>?)?['value'] as num?)
                        ?.toDouble() ??
                    0.02)
                    .toStringAsFixed(3),
            onChanged: (v) => widget.onStyleChanged(
              st.updateTextElement(index, fontSizeValue: v),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue:
                      const [300, 400, 500, 600, 700].contains(el['font_weight'])
                      ? el['font_weight'] as int
                      : 400,
                  decoration: const InputDecoration(
                    labelText: '字重',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 300, child: Text('300')),
                    DropdownMenuItem(value: 400, child: Text('400')),
                    DropdownMenuItem(value: 500, child: Text('500')),
                    DropdownMenuItem(value: 600, child: Text('600')),
                    DropdownMenuItem(value: 700, child: Text('700')),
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
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _colorController,
                  decoration: const InputDecoration(
                    labelText: '颜色 (#RRGGBB)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (v) => widget.onStyleChanged(
                    st.updateTextElement(index, color: v),
                  ),
                ),
              ),
            ],
          ),
        ] else if (kind == 'logo') ...[
          Text('来源：${el['source']}', style: textTheme.bodySmall),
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
                label: const Text('按 EXIF 品牌'),
              ),
              OutlinedButton.icon(
                onPressed: () => widget.onPickSvgForLogo(index),
                icon: const Icon(Icons.upload_file, size: 16),
                label: const Text('选择 SVG'),
              ),
              TextButton.icon(
                onPressed: widget.onAddLogoSearchDir,
                icon: const Icon(Icons.create_new_folder_outlined, size: 16),
                label: const Text('Logo 目录'),
              ),
            ],
          ),
          if (widget.logoSearchDirs.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '搜索目录：${widget.logoSearchDirs.join("; ")}',
              style: textTheme.labelSmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          _LabeledSlider(
            label: 'Logo 高度',
            value: ((el['height'] as Map<String, dynamic>?)?['value'] as num?)
                ?.toDouble()
                .clamp(0.01, 0.12) ??
                0.032,
            min: 0.01,
            max: 0.12,
            valueLabel:
                (((el['height'] as Map<String, dynamic>?)?['value'] as num?)
                        ?.toDouble() ??
                    0.032)
                    .toStringAsFixed(3),
            onChanged: (v) => widget.onStyleChanged(
              st.updateLogoElement(index, heightValue: v),
            ),
          ),
          TextField(
            controller: _tintController,
            decoration: const InputDecoration(
              labelText: '着色 tint (留空保留原色)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) =>
                widget.onStyleChanged(st.updateLogoElement(index, tint: v)),
          ),
        ] else ...[
          TextField(
            controller: _colorController,
            decoration: const InputDecoration(
              labelText: '分割线颜色 (#RRGGBB)',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => widget.onStyleChanged(
              st.updateDividerElement(index, color: v),
            ),
          ),
        ],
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

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('导出规格（可多选）', style: textTheme.titleSmall),
          for (final profile in widget.profiles)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(profile.name),
              subtitle: Text(profile.id, style: textTheme.labelSmall),
              value: widget.batchProfileIds.contains(profile.id),
              onChanged: widget.isExporting
                  ? null
                  : (v) => widget.onToggleBatchProfile(profile.id, v ?? false),
            ),
          const Divider(height: 16),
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
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _filenameController,
            enabled: !widget.isExporting,
            decoration: const InputDecoration(
              labelText: '文件名模板 ({stem}, {profile}, {ext})',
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
                  onPressed:
                      widget.isExporting ||
                          totalTasks == 0 ||
                          widget.outputDir == null
                      ? null
                      : widget.onStartBatchExport,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('开始批量导出'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: widget.isExporting
                    ? widget.onCancelBatchExport
                    : null,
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
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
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
      ),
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
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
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
          onChanged: onChanged,
        ),
      ],
    );
  }
}
