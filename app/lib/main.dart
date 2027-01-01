import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/bridge/colophon_bridge.dart';
import 'src/models/style_editor_model.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/file_picker_service.dart';
import 'src/utils/platform_ux.dart';
import 'src/utils/toml_commenter.dart';
import 'src/widgets/inspector_panel.dart';
import 'src/widgets/photo_list_sidebar.dart';
import 'src/widgets/preview_canvas.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const ColophonApp());
}

/// Applies softened hint/placeholder and resting label styles onto [base] so
/// empty input hints remain clearly lighter than actual user-entered text in
/// both light and dark color schemes.
ThemeData applyColophonInputTheme(ThemeData base) {
  final colorScheme = base.colorScheme;
  return base.copyWith(
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      hintStyle: TextStyle(
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
      ),
      labelStyle: TextStyle(
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.68),
      ),
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        if (states.contains(WidgetState.error)) {
          return TextStyle(color: colorScheme.error);
        }
        if (states.contains(WidgetState.focused)) {
          return TextStyle(color: colorScheme.primary);
        }
        return TextStyle(
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.82),
        );
      }),
    ),
  );
}

class ColophonApp extends StatelessWidget {
  const ColophonApp({
    super.key,
    this.bridge = const FrbColophonBridge(),
    this.filePicker = const FlutterFilePickerService(),
    this.mediaStorage,
    this.targetPlatform,
  });

  final ColophonBridge bridge;
  final FilePickerService filePicker;
  final MediaStorageService? mediaStorage;
  final TargetPlatform? targetPlatform;

  @override
  Widget build(BuildContext context) {
    final platform = targetPlatform ?? defaultTargetPlatform;
    final resolvedStorage =
        mediaStorage ?? FilePickerMediaStorageAdapter(filePicker);
    final lightTheme = applyColophonInputTheme(
      buildColophonTheme(platform: platform),
    );
    final darkTheme = applyColophonInputTheme(
      buildColophonTheme(platform: platform).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2B5B84),
          brightness: Brightness.dark,
        ),
        brightness: Brightness.dark,
      ),
    );

    return MaterialApp(
      title: 'Laxpud Colophon',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.light,
      home: WorkbenchPage(
        bridge: bridge,
        filePicker: filePicker,
        mediaStorage: resolvedStorage,
        targetPlatform: platform,
      ),
    );
  }
}

class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({
    super.key,
    required this.bridge,
    this.filePicker = const FlutterFilePickerService(),
    this.mediaStorage,
    this.targetPlatform,
  });

  final ColophonBridge bridge;
  final FilePickerService filePicker;
  final MediaStorageService? mediaStorage;
  final TargetPlatform? targetPlatform;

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

  static const _compactTabTitles = <String>[
    '样式与规格',
    '文案与 Logo',
    '批量导出',
  ];

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int _previewMaxEdgePx = 2000;
  int _compactTabIndex = 0;
  bool _compactInspectorExpanded = true;

  MediaStorageService get _storage =>
      widget.mediaStorage ?? FilePickerMediaStorageAdapter(widget.filePicker);

  TargetPlatform get _platform =>
      widget.targetPlatform ?? Theme.of(context).platform;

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
      final paths = await _storage.pickImages();
      if (paths.isEmpty || !mounted) return;
      _appendPhotos(paths);
    } catch (err) {
      _showSnack('选择照片失败：$err', isError: true);
    }
  }

  Future<void> _addDirectory() async {
    if (!_storage.capabilities.supportsDirectoryImport) return;
    try {
      final dir = await _storage.pickDirectory(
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

  void _selectAdjacentPhoto(int delta) {
    if (_photos.length < 2) return;
    final currentIdx = _selectedPhotoPath == null
        ? 0
        : _photos.indexOf(_selectedPhotoPath!);
    final nextIdx =
        ((currentIdx < 0 ? 0 : currentIdx) + delta) % _photos.length;
    final normalized = nextIdx < 0 ? nextIdx + _photos.length : nextIdx;
    _selectPhoto(_photos[normalized]);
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
    if (!_storage.capabilities.supportsStyleConfigFiles) return;
    try {
      final path = await _storage.pickOpenStyleConfig();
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
    if (!_storage.capabilities.supportsStyleConfigFiles) return;
    try {
      final path = await _storage.pickSaveStyleConfig(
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
      final typography = resolvePlatformTypography(_platform);
      final screenSize = MediaQuery.sizeOf(context);
      final dialogW = math.min(680.0, math.max(240.0, screenSize.width - 64.0));
      final dialogH = math.min(460.0, math.max(220.0, screenSize.height * 0.6));

      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('当前样式配置'),
          content: SizedBox(
            width: dialogW,
            height: dialogH,
            child: SingleChildScrollView(
              child: SelectableText(
                content,
                style: TextStyle(
                  fontFamily: typography.monospaceFontFamily,
                  fontFamilyFallback: typography.monospaceFontFamilyFallback,
                  fontSize: 12,
                ),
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
      final target = await _storage.resolveSingleExportTarget(
        suggestedName: '${stem}_$_selectedProfileId.$ext',
        extension: ext,
      );
      if (target == null || !mounted) return;
      setState(() => _isExportingSingle = true);
      final result = await widget.bridge.exportSinglePhoto(
        imagePath: photoPath,
        outputPath: target.outputPath,
        styleIdOrJson: _styleState.toJsonString(),
        profileIdOrJson: _selectedProfileId,
        overwrite: true,
        customVars: Map<String, String>.from(_customVars),
        logoSearchDirs: List<String>.from(_logoSearchDirs),
      );
      await _storage.finalizeExportedImage(target);
      if (!mounted) return;
      final kb = (result.bytesWritten.toInt() / 1024).ceil();
      final destination = target.displayLabel ?? result.output;
      _showSnack('已导出：$destination（$kb KB）');
    } catch (err) {
      _showSnack('导出失败：$err', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isExportingSingle = false);
      }
    }
  }

  Future<void> _pickSvgForLogo(int index) async {
    if (!_storage.capabilities.supportsLocalAssetFiles) return;
    try {
      final svgPath = await _storage.pickSvgFile();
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
    if (!_storage.capabilities.supportsLocalAssetFiles) return;
    try {
      final fontPath = await _storage.pickFontFile();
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
    if (!_storage.capabilities.supportsDirectoryImport) return;
    try {
      final dir = await _storage.pickDirectory(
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
    if (!_storage.capabilities.supportsCustomOutputDirectory) return;
    try {
      final dir = await _storage.pickDirectory(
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

  Future<void> _startBatchExport() async {
    if (_photos.isEmpty || _batchProfileIds.isEmpty) {
      return;
    }
    final String? outputDir;
    try {
      outputDir = await _storage.resolveBatchOutputDirectory(
        selectedOutputDir: _outputDir,
      );
    } catch (err) {
      _showSnack('准备输出目录失败：$err', isError: true);
      return;
    }
    if (outputDir == null || !mounted) {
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

    final completedOutputs = <String>[];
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
            final latest = event.latest;
            if (latest != null && latest.ok) {
              completedOutputs.add(latest.output);
            }
            setState(() {
              _exportProgress = event;
              if (latest != null) {
                _exportLog.insert(0, latest);
              }
              if (event.done) {
                _isExporting = false;
                _activeJobId = null;
              }
            });
            if (event.done && !event.cancelled && completedOutputs.isNotEmpty) {
              unawaited(
                _storage.finalizeBatchExport(List<String>.from(completedOutputs)),
              );
            }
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
            final dialogW = math.min(
              400.0,
              math.max(240.0, MediaQuery.sizeOf(context).width - 64.0),
            );
            return AlertDialog(
              title: const Text('设置'),
              content: SizedBox(
                width: dialogW,
                child: SingleChildScrollView(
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

  Widget _buildInspectorPanel({
    required bool compact,
    int? activeTabIndex,
    bool showCardChrome = true,
  }) {
    return InspectorPanel(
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
      storageCapabilities: _storage.capabilities,
      compact: compact,
      activeTabIndex: activeTabIndex,
      showCardChrome: showCardChrome,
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
      onStyleChangedCoalesced: (next) => _applyStyle(next, coalesce: true),
      onResetFrameAndBackground: _resetFrameAndBackground,
      onImportStyleConfig: _importStyleConfig,
      onSaveStyleConfig: _saveStyleConfig,
      onShowTomlDialog: _showTomlDialog,
      onSelectElement: (idx) => setState(() => _selectedElementIndex = idx),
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
    );
  }

  Widget _buildWideScaffold(BuildContext context, TargetPlatform platform) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Laxpud Colophon'),
        backgroundColor: colorScheme.surfaceContainerHighest,
        actions: [
          IconButton(
            tooltip: undoTooltipForPlatform(platform),
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: redoTooltipForPlatform(platform),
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
              onPressed: _selectedPhotoPath == null || _isExportingSingle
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
                supportsDirectoryImport:
                    _storage.capabilities.supportsDirectoryImport,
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
              child: _buildInspectorPanel(compact: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactScaffold(
    BuildContext context,
    BoxConstraints constraints,
    TargetPlatform platform,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final showExportLabel =
        constraints.maxWidth >= kCompactAppBarExportLabelBreakpoint;
    final drawerWidth = math.min(320.0, constraints.maxWidth * 0.85);

    return Scaffold(
      key: _scaffoldKey,
      drawer: Drawer(
        width: drawerWidth,
        child: SafeArea(
          child: PhotoListSidebar(
            photos: _photos,
            selectedPath: _selectedPhotoPath,
            supportsDirectoryImport:
                _storage.capabilities.supportsDirectoryImport,
            showCardChrome: false,
            onCloseDrawer: () => Navigator.of(context).pop(),
            onAddImages: _addImages,
            onAddDirectory: _addDirectory,
            onClear: _clearPhotos,
            onSelectPhoto: (path) {
              _selectPhoto(path);
              Navigator.of(context).pop();
            },
          ),
        ),
      ),
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainerHighest,
        titleSpacing: 0,
        leading: IconButton(
          tooltip: '照片队列',
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          icon: Badge.count(
            count: _photos.length,
            isLabelVisible: _photos.isNotEmpty,
            child: const Icon(Icons.photo_library_outlined),
          ),
        ),
        title: Text(
          'Laxpud Colophon',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: showExportLabel
              ? null
              : Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
        ),
        actions: [
          IconButton(
            tooltip: undoTooltipForPlatform(platform),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: showExportLabel
                ? null
                : const BoxConstraints.tightFor(width: 36, height: 36),
            onPressed: _undoStack.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo, size: 20),
          ),
          IconButton(
            tooltip: redoTooltipForPlatform(platform),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: showExportLabel
                ? null
                : const BoxConstraints.tightFor(width: 36, height: 36),
            onPressed: _redoStack.isEmpty ? null : _redo,
            icon: const Icon(Icons.redo, size: 20),
          ),
          IconButton(
            tooltip: '设置',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: showExportLabel
                ? null
                : const BoxConstraints.tightFor(width: 36, height: 36),
            onPressed: _openSettingsDialog,
            icon: const Icon(Icons.settings_outlined, size: 20),
          ),
          if (showExportLabel)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 12),
              child: FilledButton.tonalIcon(
                onPressed: _selectedPhotoPath == null || _isExportingSingle
                    ? null
                    : _exportCurrentPhoto,
                icon: const Icon(Icons.download_outlined, size: 18),
                label: Text(_isExportingSingle ? '导出中...' : '导出当前照片'),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 2, right: 8),
              child: IconButton.filledTonal(
                tooltip: '导出当前照片',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                onPressed: _selectedPhotoPath == null || _isExportingSingle
                    ? null
                    : _exportCurrentPhoto,
                icon: _isExportingSingle
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_outlined, size: 18),
              ),
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CompactPhotoBar(
              photos: _photos,
              selectedPath: _selectedPhotoPath,
              onOpenQueue: () => _scaffoldKey.currentState?.openDrawer(),
              onAddImages: _addImages,
              onPrevious: _photos.length > 1
                  ? () => _selectAdjacentPhoto(-1)
                  : null,
              onNext: _photos.length > 1 ? () => _selectAdjacentPhoto(1) : null,
            ),
            const SizedBox(height: 8),
            Expanded(
              flex: _compactInspectorExpanded ? 46 : 1,
              child: PreviewCanvas(
                preview: _preview,
                fallbackLayout: _fallbackLayout,
                error: _previewError,
                loading: _loadingPreview,
                selectedPhotoPath: _selectedPhotoPath,
                selectedElementIndex: _selectedElementIndex,
                compact: true,
                onSelectElement: (idx) =>
                    setState(() => _selectedElementIndex = idx),
                onDragElementEnd: _handleDragElementEnd,
              ),
            ),
            const SizedBox(height: 8),
            if (_compactInspectorExpanded)
              Expanded(
                flex: 54,
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CompactInspectorHeader(
                        title: _compactTabTitles[_compactTabIndex],
                        styleDirty: _styleDirty && _compactTabIndex == 0,
                        expanded: true,
                        onToggle: () => setState(
                          () => _compactInspectorExpanded = false,
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: _buildInspectorPanel(
                          compact: true,
                          activeTabIndex: _compactTabIndex,
                          showCardChrome: false,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: _CompactInspectorHeader(
                  title: _compactTabTitles[_compactTabIndex],
                  styleDirty: _styleDirty && _compactTabIndex == 0,
                  expanded: false,
                  onToggle: () =>
                      setState(() => _compactInspectorExpanded = true),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 62,
        selectedIndex: _compactTabIndex,
        onDestinationSelected: (index) {
          setState(() {
            _compactTabIndex = index;
            _compactInspectorExpanded = true;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: '样式与规格',
          ),
          NavigationDestination(
            icon: Icon(Icons.text_fields_outlined),
            selectedIcon: Icon(Icons.text_fields),
            label: '文案与 Logo',
          ),
          NavigationDestination(
            icon: Icon(Icons.ios_share_outlined),
            selectedIcon: Icon(Icons.ios_share),
            label: '批量导出',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final platform = _platform;

    return CallbackShortcuts(
      bindings: buildWorkbenchShortcuts(
        platform: platform,
        onUndo: _undo,
        onRedo: _redo,
      ),
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= kWideLayoutBreakpoint) {
              return _buildWideScaffold(context, platform);
            }
            return _buildCompactScaffold(context, constraints, platform);
          },
        ),
      ),
    );
  }
}

class _CompactPhotoBar extends StatelessWidget {
  const _CompactPhotoBar({
    required this.photos,
    required this.selectedPath,
    required this.onOpenQueue,
    required this.onAddImages,
    this.onPrevious,
    this.onNext,
  });

  final List<String> photos;
  final String? selectedPath;
  final VoidCallback onOpenQueue;
  final VoidCallback onAddImages;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final currentIndex = selectedPath == null
        ? -1
        : photos.indexOf(selectedPath!);
    final activeName = selectedPath == null
        ? '未选择照片（点击查看队列）'
        : selectedPath!.split(RegExp(r'[\\/]')).last;
    final countText = photos.isEmpty
        ? '0 张'
        : '${currentIndex >= 0 ? currentIndex + 1 : 1}/${photos.length}';

    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onOpenQueue,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.image_outlined,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          activeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            fontWeight: selectedPath != null
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selectedPath != null
                                ? colorScheme.onSurface
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          countText,
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (onPrevious != null && onNext != null) ...[
              IconButton(
                tooltip: '上一张',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 36,
                ),
                onPressed: onPrevious,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: '下一张',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 36,
                ),
                onPressed: onNext,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 6),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                ),
                onPressed: onAddImages,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                label: const Text('添加'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactInspectorHeader extends StatelessWidget {
  const _CompactInspectorHeader({
    required this.title,
    required this.styleDirty,
    required this.expanded,
    required this.onToggle,
  });

  final String title;
  final bool styleDirty;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 4,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              title,
              style: textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (styleDirty) ...[
              const SizedBox(width: 6),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ],
            const Spacer(),
            Tooltip(
              message: expanded ? '收起面板' : '展开面板',
              child: Icon(
                expanded
                    ? Icons.keyboard_arrow_down
                    : Icons.keyboard_arrow_up,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
