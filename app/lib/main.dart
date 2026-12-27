import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/bridge/colophon_bridge.dart';
import 'src/models/style_editor_model.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/file_picker_service.dart';
import 'src/utils/toml_commenter.dart';
import 'src/widgets/inspector_panel.dart';
import 'src/widgets/photo_list_sidebar.dart';
import 'src/widgets/preview_canvas.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const ColophonApp());
}

class ColophonApp extends StatelessWidget {
  const ColophonApp({
    super.key,
    this.bridge = const FrbColophonBridge(),
    this.filePicker = const FlutterFilePickerService(),
  });

  final ColophonBridge bridge;
  final FilePickerService filePicker;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Laxpud Colophon',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Microsoft YaHei UI',
        fontFamilyFallback: const [
          'Microsoft YaHei',
          'Segoe UI',
          'PingFang SC',
          'Noto Sans SC',
        ],
        colorScheme: .fromSeed(seedColor: const Color(0xFF2B5B84)),
      ),
      home: WorkbenchPage(bridge: bridge, filePicker: filePicker),
    );
  }
}

class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({
    super.key,
    required this.bridge,
    required this.filePicker,
  });

  final ColophonBridge bridge;
  final FilePickerService filePicker;

  @override
  State<WorkbenchPage> createState() => _WorkbenchPageState();
}

const _previewResolutionOptions = <(int, String, String)>[
  (1000, '流畅（1000 px）', '响应最快，适合快速粗调'),
  (1600, '高清（1600 px）', '兼顾渲染速度与细节清晰度'),
  (2000, '超清（2000 px，推荐）', '明信片打印近 1:1 清晰预览'),
  (4000, '原图级（4000 px）', '适合全屏放大检视细节，渲染略慢'),
];

class _WorkbenchPageState extends State<WorkbenchPage> {
  static const int _maxHistoryLength = 80;

  int _previewMaxEdgePx = 2000;

  late final List<PresetSummary> _styles;
  late final List<PresetSummary> _profiles;
  late final List<String> _systemFonts;

  late String _selectedStylePresetId;
  late String _selectedProfileId;
  late StyleEditorState _styleState;
  late StyleEditorState _presetBaseline;
  bool _styleDirty = false;
  final Set<String> _batchProfileIds = {};

  final List<StyleEditorState> _undoStack = [];
  final List<StyleEditorState> _redoStack = [];
  bool _transactionRecorded = false;

  final List<String> _photos = [];
  String? _selectedPhotoPath;
  int? _selectedElementIndex;

  final Map<String, String> _customVars = {};
  final List<String> _logoSearchDirs = [];

  PreviewResultDto? _preview;
  LayoutInspectionDto? _fallbackLayout;
  String? _previewError;
  bool _loadingPreview = false;
  int _renderToken = 0;
  Timer? _debounceTimer;

  String? _outputDir;
  String _filenameTemplate = '{stem}_{profile}';
  bool _overwrite = true;
  bool _isExporting = false;
  bool _isExportingSingle = false;
  String? _activeJobId;
  BatchProgressDto? _exportProgress;
  final List<BatchItemSummaryDto> _exportLog = [];
  StreamSubscription<BatchProgressDto>? _exportSub;

  @override
  void initState() {
    super.initState();
    _styles = widget.bridge.listStylePresets();
    _profiles = widget.bridge.listProfilePresets();
    _systemFonts = widget.bridge.listSystemFonts();
    _selectedStylePresetId = _styles.first.id;
    _selectedProfileId = _profiles.first.id;
    _batchProfileIds.add(_selectedProfileId);
    final initial = StyleEditorState.fromJsonString(
      widget.bridge.getStylePresetJson(_selectedStylePresetId),
    );
    _styleState = initial;
    _presetBaseline = initial;
    _scheduleRender(immediate: true);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _exportSub?.cancel();
    if (_activeJobId != null) {
      widget.bridge.cancelBatchExport(_activeJobId!);
    }
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  void _pushUndo(StyleEditorState snapshot) {
    _undoStack.add(snapshot);
    if (_undoStack.length > _maxHistoryLength) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  void _beginStyleTransaction() {
    _transactionRecorded = false;
  }

  void _applyStyle(
    StyleEditorState next, {
    bool immediate = false,
    bool coalesce = false,
  }) {
    if (next.toJsonString() == _styleState.toJsonString()) return;
    if (!coalesce || !_transactionRecorded) {
      _pushUndo(_styleState);
      _transactionRecorded = true;
    }
    setState(() {
      _styleState = next;
      _styleDirty = true;
    });
    _scheduleRender(immediate: immediate);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final previous = _undoStack.removeLast();
    _redoStack.add(_styleState);
    setState(() {
      _styleState = previous;
      _styleDirty =
          _styleState.toJsonString() != _presetBaseline.toJsonString();
      if (_selectedElementIndex != null &&
          _selectedElementIndex! >= _styleState.elements.length) {
        _selectedElementIndex = null;
      }
    });
    _scheduleRender(immediate: true);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    final next = _redoStack.removeLast();
    _undoStack.add(_styleState);
    setState(() {
      _styleState = next;
      _styleDirty =
          _styleState.toJsonString() != _presetBaseline.toJsonString();
      if (_selectedElementIndex != null &&
          _selectedElementIndex! >= _styleState.elements.length) {
        _selectedElementIndex = null;
      }
    });
    _scheduleRender(immediate: true);
  }

  void _resetFrameAndBackground() {
    _applyStyle(
      _styleState.resetFrameAndBackgroundFrom(_presetBaseline),
      immediate: true,
    );
    _showSnack('已恢复当前预设的画框与背景默认值');
  }

  void _scheduleRender({bool immediate = false}) {
    _debounceTimer?.cancel();
    if (immediate) {
      _refreshPreview();
      return;
    }
    _debounceTimer = Timer(const Duration(milliseconds: 120), _refreshPreview);
  }

  Future<void> _refreshPreview() async {
    final token = ++_renderToken;
    final photoPath = _selectedPhotoPath;
    final styleJson = _styleState.toJsonString();
    final profileId = _selectedProfileId;

    setState(() {
      _loadingPreview = true;
      _previewError = null;
    });

    try {
      if (photoPath == null) {
        final layout = await widget.bridge.inspectLayout(
          sourceWidth: 6000,
          sourceHeight: 4000,
          styleIdOrJson: styleJson,
          profileIdOrJson: profileId,
        );
        if (!mounted || token != _renderToken) return;
        setState(() {
          _preview = null;
          _fallbackLayout = layout;
          _loadingPreview = false;
        });
      } else {
        final preview = await widget.bridge.renderPreview(
          imagePath: photoPath,
          styleIdOrJson: styleJson,
          profileIdOrJson: profileId,
          maxEdgePx: _previewMaxEdgePx,
          customVars: Map<String, String>.from(_customVars),
          logoSearchDirs: List<String>.from(_logoSearchDirs),
        );
        if (!mounted || token != _renderToken) return;
        setState(() {
          _preview = preview;
          _fallbackLayout = preview.fullLayout;
          _loadingPreview = false;
        });
      }
    } catch (err) {
      if (!mounted || token != _renderToken) return;
      setState(() {
        _previewError = err.toString();
        _loadingPreview = false;
      });
    }
  }

  Future<void> _addImages() async {
    try {
      final paths = await widget.filePicker.pickImages();
      if (paths.isEmpty || !mounted) return;
      _appendPhotos(paths);
    } catch (err) {
      _showSnack('选择照片失败：$err', isError: true);
    }
  }

  Future<void> _addDirectory() async {
    try {
      final dir = await widget.filePicker.pickDirectory(
        confirmButtonText: '导入目录',
      );
      if (dir == null || !mounted) return;
      final paths = await widget.bridge.listInputImages(dir);
      if (!mounted) return;
      if (paths.isEmpty) {
        _showSnack('目录中未找到支持的图片文件');
        return;
      }
      _appendPhotos(paths);
    } catch (err) {
      _showSnack('导入目录失败：$err', isError: true);
    }
  }

  void _appendPhotos(List<String> incoming) {
    final existing = _photos.toSet();
    final added = incoming.where((p) => existing.add(p)).toList();
    if (added.isEmpty) return;
    setState(() {
      _photos.addAll(added);
      _selectedPhotoPath ??= added.first;
    });
    _scheduleRender(immediate: true);
  }

  void _clearPhotos() {
    setState(() {
      _photos.clear();
      _selectedPhotoPath = null;
      _preview = null;
    });
    _scheduleRender(immediate: true);
  }

  void _selectPhoto(String path) {
    if (_selectedPhotoPath == path) return;
    setState(() {
      _selectedPhotoPath = path;
    });
    _scheduleRender(immediate: true);
  }

  void _selectStylePreset(String id) {
    try {
      final nextState = StyleEditorState.fromJsonString(
        widget.bridge.getStylePresetJson(id),
      );
      _pushUndo(_styleState);
      setState(() {
        _selectedStylePresetId = id;
        _styleState = nextState;
        _presetBaseline = nextState;
        _styleDirty = false;
        _selectedElementIndex = null;
      });
      _scheduleRender(immediate: true);
    } catch (err) {
      _showSnack('加载样式失败：$err', isError: true);
    }
  }

  void _selectPreviewProfile(String id) {
    if (_selectedProfileId == id) return;
    setState(() {
      _selectedProfileId = id;
    });
    _scheduleRender(immediate: true);
  }

  void _handleDragElementEnd(int index, double dxPreviewPx, double dyPreviewPx) {
    final preview = _preview;
    if (preview == null) return;
    final next = _styleState.applyElementDragDelta(
      index: index,
      dxPreviewPx: dxPreviewPx,
      dyPreviewPx: dyPreviewPx,
      fullLayout: preview.fullLayout,
      previewWidth: preview.previewWidth,
      previewHeight: preview.previewHeight,
    );
    _applyStyle(next, immediate: true);
  }

  Future<void> _importStyleConfig() async {
    try {
      final path = await widget.filePicker.pickOpenStyleConfig();
      if (path == null || !mounted) return;
      final json = widget.bridge.loadStyleConfig(path);
      final parsed = StyleEditorState.fromJsonString(json);
      _pushUndo(_styleState);
      setState(() {
        _styleState = parsed;
        _presetBaseline = parsed;
        _styleDirty = false;
        _selectedElementIndex = null;
      });
      _scheduleRender(immediate: true);
      _showSnack('已导入样式配置');
    } catch (err) {
      _showSnack('导入样式失败：$err', isError: true);
    }
  }

  Future<void> _saveStyleConfig() async {
    try {
      final path = await widget.filePicker.pickSaveStyleConfig(
        suggestedName: '$_selectedStylePresetId.toml',
      );
      if (path == null || !mounted) return;
      widget.bridge.saveStyleConfig(
        path: path,
        styleJson: _styleState.toJsonString(pretty: true),
      );
      setState(() {
        _presetBaseline = _styleState;
        _styleDirty = false;
      });
      _showSnack('已保存样式：$path');
    } catch (err) {
      _showSnack('保存样式失败：$err', isError: true);
    }
  }

  void _showTomlDialog() {
    try {
      final raw = widget.bridge.exportStyleToml(
        _styleState.toJsonString(pretty: true),
      );
      PresetSummary? activeProfile;
      for (final p in _profiles) {
        if (p.id == _selectedProfileId) {
          activeProfile = p;
          break;
        }
      }
      final content = annotateStyleToml(
        rawToml: raw,
        style: _styleState,
        activeProfile: activeProfile,
        layout: _preview?.fullLayout ?? _fallbackLayout,
      );
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('当前样式配置'),
          content: SizedBox(
            width: 680,
            height: 460,
            child: SingleChildScrollView(
              child: SelectableText(
                content,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: content));
                if (context.mounted) {
                  _showSnack('已复制配置到剪贴板');
                }
              },
              icon: const Icon(Icons.copy_outlined, size: 16),
              label: const Text('复制配置'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (err) {
      _showSnack('生成配置预览失败：$err', isError: true);
    }
  }

  Future<void> _exportCurrentPhoto() async {
    final photoPath = _selectedPhotoPath;
    if (photoPath == null || _isExportingSingle) return;
    final stem = photoPath
        .split(RegExp(r'[\\/]'))
        .last
        .replaceFirst(RegExp(r'\.[^.]+$'), '');
    final ext = _selectedProfileId.startsWith('video') ? 'png' : 'jpeg';
    try {
      final outPath = await widget.filePicker.pickSaveExportImage(
        suggestedName: '${stem}_$_selectedProfileId.$ext',
        extension: ext,
      );
      if (outPath == null || !mounted) return;
      setState(() => _isExportingSingle = true);
      final result = await widget.bridge.exportSinglePhoto(
        imagePath: photoPath,
        outputPath: outPath,
        styleIdOrJson: _styleState.toJsonString(),
        profileIdOrJson: _selectedProfileId,
        overwrite: true,
        customVars: Map<String, String>.from(_customVars),
        logoSearchDirs: List<String>.from(_logoSearchDirs),
      );
      if (!mounted) return;
      final kb = (result.bytesWritten.toInt() / 1024).ceil();
      _showSnack('已导出：${result.output}（$kb KB）');
    } catch (err) {
      _showSnack('导出失败：$err', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isExportingSingle = false);
      }
    }
  }

  Future<void> _pickSvgForLogo(int index) async {
    try {
      final svgPath = await widget.filePicker.pickSvgFile();
      if (svgPath == null || !mounted) return;
      _applyStyle(
        _styleState.updateLogoElement(index, source: svgPath),
        immediate: true,
      );
    } catch (err) {
      _showSnack('选择 SVG 失败：$err', isError: true);
    }
  }

  Future<void> _pickFontForText(int index) async {
    try {
      final fontPath = await widget.filePicker.pickFontFile();
      if (fontPath == null || !mounted) return;
      _applyStyle(
        _styleState.updateTextElement(index, fontFamily: fontPath),
        immediate: true,
      );
    } catch (err) {
      _showSnack('选择字体文件失败：$err', isError: true);
    }
  }

  Future<void> _addLogoSearchDir() async {
    try {
      final dir = await widget.filePicker.pickDirectory(
        confirmButtonText: '添加 Logo 目录',
      );
      if (dir == null || !mounted) return;
      if (!_logoSearchDirs.contains(dir)) {
        setState(() {
          _logoSearchDirs.add(dir);
        });
        _scheduleRender(immediate: true);
      }
    } catch (err) {
      _showSnack('选择 Logo 目录失败：$err', isError: true);
    }
  }

  Future<void> _pickOutputDir() async {
    try {
      final dir = await widget.filePicker.pickDirectory(
        confirmButtonText: '选择输出目录',
      );
      if (dir == null || !mounted) return;
      setState(() {
        _outputDir = dir;
      });
    } catch (err) {
      _showSnack('选择输出目录失败：$err', isError: true);
    }
  }

  void _startBatchExport() {
    final outputDir = _outputDir;
    if (outputDir == null || _photos.isEmpty || _batchProfileIds.isEmpty) {
      return;
    }

    final jobId = 'batch-${DateTime.now().microsecondsSinceEpoch}';
    final request = BatchExportRequestDto(
      jobId: jobId,
      inputPaths: List<String>.from(_photos),
      outputDir: outputDir,
      styleIdOrJson: _styleState.toJsonString(),
      profileIdsOrJson: _batchProfileIds.toList(),
      filenameTemplate: _filenameTemplate.trim().isEmpty
          ? '{stem}_{profile}'
          : _filenameTemplate.trim(),
      overwrite: _overwrite,
      customVars: Map<String, String>.from(_customVars),
      logoSearchDirs: List<String>.from(_logoSearchDirs),
    );

    _exportSub?.cancel();
    setState(() {
      _isExporting = true;
      _activeJobId = jobId;
      _exportLog.clear();
      _exportProgress = BatchProgressDto(
        jobId: jobId,
        completed: 0,
        total: _photos.length * _batchProfileIds.length,
        succeeded: 0,
        failed: 0,
        cancelled: false,
        done: false,
        latest: null,
      );
    });

    _exportSub = widget.bridge
        .startBatchExport(request)
        .listen(
          (event) {
            if (!mounted) return;
            setState(() {
              _exportProgress = event;
              if (event.latest != null) {
                _exportLog.insert(0, event.latest!);
              }
              if (event.done) {
                _isExporting = false;
                _activeJobId = null;
              }
            });
          },
          onError: (Object err) {
            if (!mounted) return;
            setState(() {
              _isExporting = false;
              _activeJobId = null;
            });
            _showSnack('批量导出失败：$err', isError: true);
          },
          onDone: () {
            if (!mounted) return;
            if (_isExporting) {
              setState(() {
                _isExporting = false;
                _activeJobId = null;
              });
            }
          },
        );
  }

  void _cancelBatchExport() {
    final jobId = _activeJobId;
    if (jobId == null) return;
    widget.bridge.cancelBatchExport(jobId);
  }

  Future<void> _openSettingsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final colorScheme = Theme.of(context).colorScheme;
            final textTheme = Theme.of(context).textTheme;
            return AlertDialog(
              title: const Text('设置'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('预览分辨率', style: textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      '仅影响工作台预览清晰度，不影响最终导出画质',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final option in _previewResolutionOptions)
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        leading: Icon(
                          _previewMaxEdgePx == option.$1
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: _previewMaxEdgePx == option.$1
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        title: Text(option.$2),
                        subtitle: Text(option.$3),
                        onTap: () {
                          if (_previewMaxEdgePx == option.$1) return;
                          setDialogState(() {
                            _previewMaxEdgePx = option.$1;
                          });
                          setState(() {
                            _previewMaxEdgePx = option.$1;
                          });
                          _scheduleRender(immediate: true);
                        },
                      ),
                  ],
                ),
              ),
              actions: [
                FilledButton.tonal(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('完成'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): _redo,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Laxpud Colophon'),
            backgroundColor: colorScheme.surfaceContainerHighest,
            actions: [
              IconButton(
                tooltip: '撤销 (Ctrl+Z)',
                onPressed: _undoStack.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: '重做 (Ctrl+Y)',
                onPressed: _redoStack.isEmpty ? null : _redo,
                icon: const Icon(Icons.redo),
              ),
              IconButton(
                tooltip: '设置',
                onPressed: _openSettingsDialog,
                icon: const Icon(Icons.settings_outlined),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.tonalIcon(
                  onPressed:
                      _selectedPhotoPath == null || _isExportingSingle
                      ? null
                      : _exportCurrentPhoto,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: Text(_isExportingSingle ? '导出中...' : '导出当前照片'),
                ),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 230,
                  child: PhotoListSidebar(
                    photos: _photos,
                    selectedPath: _selectedPhotoPath,
                    onAddImages: _addImages,
                    onAddDirectory: _addDirectory,
                    onClear: _clearPhotos,
                    onSelectPhoto: _selectPhoto,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: PreviewCanvas(
                    preview: _preview,
                    fallbackLayout: _fallbackLayout,
                    error: _previewError,
                    loading: _loadingPreview,
                    selectedPhotoPath: _selectedPhotoPath,
                    selectedElementIndex: _selectedElementIndex,
                    onSelectElement: (idx) =>
                        setState(() => _selectedElementIndex = idx),
                    onDragElementEnd: _handleDragElementEnd,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 360,
                  child: InspectorPanel(
                    styles: _styles,
                    profiles: _profiles,
                    systemFonts: _systemFonts,
                    selectedStylePresetId: _selectedStylePresetId,
                    selectedProfileId: _selectedProfileId,
                    batchProfileIds: _batchProfileIds,
                    styleState: _styleState,
                    presetBaseline: _presetBaseline,
                    styleDirty: _styleDirty,
                    selectedElementIndex: _selectedElementIndex,
                    customVars: _customVars,
                    logoSearchDirs: _logoSearchDirs,
                    photoCount: _photos.length,
                    outputDir: _outputDir,
                    filenameTemplate: _filenameTemplate,
                    overwrite: _overwrite,
                    isExporting: _isExporting,
                    exportProgress: _exportProgress,
                    exportLog: _exportLog,
                    onSelectStylePreset: _selectStylePreset,
                    onSelectPreviewProfile: _selectPreviewProfile,
                    onToggleBatchProfile: (id, enabled) {
                      setState(() {
                        if (enabled) {
                          _batchProfileIds.add(id);
                        } else {
                          _batchProfileIds.remove(id);
                        }
                      });
                    },
                    onStyleEditStart: _beginStyleTransaction,
                    onStyleChanged: (next) => _applyStyle(next),
                    onStyleChangedCoalesced: (next) =>
                        _applyStyle(next, coalesce: true),
                    onResetFrameAndBackground: _resetFrameAndBackground,
                    onImportStyleConfig: _importStyleConfig,
                    onSaveStyleConfig: _saveStyleConfig,
                    onShowTomlDialog: _showTomlDialog,
                    onSelectElement: (idx) =>
                        setState(() => _selectedElementIndex = idx),
                    photoMetadata: _preview?.metadata,
                    onAddDateElement: () {
                      final next = _styleState.addDateElement();
                      _pushUndo(_styleState);
                      setState(() {
                        _styleState = next;
                        _styleDirty = true;
                        _selectedElementIndex = next.elements.length - 1;
                      });
                      _scheduleRender(immediate: true);
                    },
                    onAddCameraInfoElement: () {
                      final next = _styleState.addCameraInfoElement();
                      _pushUndo(_styleState);
                      setState(() {
                        _styleState = next;
                        _styleDirty = true;
                        _selectedElementIndex = next.elements.length - 1;
                      });
                      _scheduleRender(immediate: true);
                    },
                    onAddTextElement: () {
                      final next = _styleState.addTextElement();
                      _pushUndo(_styleState);
                      setState(() {
                        _styleState = next;
                        _styleDirty = true;
                        _selectedElementIndex = next.elements.length - 1;
                      });
                      _scheduleRender(immediate: true);
                    },
                    onAddLogoElement: () {
                      final next = _styleState.addLogoElement();
                      _pushUndo(_styleState);
                      setState(() {
                        _styleState = next;
                        _styleDirty = true;
                        _selectedElementIndex = next.elements.length - 1;
                      });
                      _scheduleRender(immediate: true);
                    },
                    onRemoveElement: (idx) {
                      final next = _styleState.removeElement(idx);
                      _pushUndo(_styleState);
                      setState(() {
                        _styleState = next;
                        _styleDirty = true;
                        _selectedElementIndex = null;
                      });
                      _scheduleRender(immediate: true);
                    },
                    onResetElementOffset: (idx) => _applyStyle(
                      _styleState.resetElementOffset(idx),
                      immediate: true,
                    ),
                    onPickSvgForLogo: _pickSvgForLogo,
                    onPickFontForText: _pickFontForText,
                    onAddLogoSearchDir: _addLogoSearchDir,
                    onCustomVarChanged: (key, value) {
                      if (value.trim().isEmpty) {
                        _customVars.remove(key);
                      } else {
                        _customVars[key] = value;
                      }
                      _scheduleRender();
                    },
                    onPickOutputDir: _pickOutputDir,
                    onFilenameTemplateChanged: (v) => _filenameTemplate = v,
                    onOverwriteChanged: (v) => setState(() => _overwrite = v),
                    onStartBatchExport: _startBatchExport,
                    onCancelBatchExport: _cancelBatchExport,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
