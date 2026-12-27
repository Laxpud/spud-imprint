import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'src/bridge/colophon_bridge.dart';
import 'src/models/style_editor_model.dart';
import 'src/rust/frb_generated.dart';
import 'src/services/file_picker_service.dart';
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

class _WorkbenchPageState extends State<WorkbenchPage> {
  static const int _previewMaxEdgePx = 1000;

  late final CoreInfo _coreInfo;
  late final List<PresetSummary> _styles;
  late final List<PresetSummary> _profiles;

  late String _selectedStylePresetId;
  late String _selectedProfileId;
  late StyleEditorState _styleState;
  bool _styleDirty = false;
  final Set<String> _batchProfileIds = {};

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
  String? _activeJobId;
  BatchProgressDto? _exportProgress;
  final List<BatchItemSummaryDto> _exportLog = [];
  StreamSubscription<BatchProgressDto>? _exportSub;

  @override
  void initState() {
    super.initState();
    _coreInfo = widget.bridge.getCoreInfo();
    _styles = widget.bridge.listStylePresets();
    _profiles = widget.bridge.listProfilePresets();
    _selectedStylePresetId = _styles.first.id;
    _selectedProfileId = _profiles.first.id;
    _batchProfileIds.add(_selectedProfileId);
    _styleState = StyleEditorState.fromJsonString(
      widget.bridge.getStylePresetJson(_selectedStylePresetId),
    );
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
      setState(() {
        _selectedStylePresetId = id;
        _styleState = nextState;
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

  void _updateStyle(StyleEditorState next, {bool immediate = false}) {
    setState(() {
      _styleState = next;
      _styleDirty = true;
    });
    _scheduleRender(immediate: immediate);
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
    _updateStyle(next, immediate: true);
  }

  Future<void> _importStyleConfig() async {
    try {
      final path = await widget.filePicker.pickOpenStyleConfig();
      if (path == null || !mounted) return;
      final json = widget.bridge.loadStyleConfig(path);
      final parsed = StyleEditorState.fromJsonString(json);
      setState(() {
        _styleState = parsed;
        _styleDirty = false;
        _selectedElementIndex = null;
      });
      _scheduleRender(immediate: true);
      _showSnack('已导入样式配置');
    } catch (err) {
      _showSnack('导入配置失败：$err', isError: true);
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
        _styleDirty = false;
      });
      _showSnack('已保存配置：$path');
    } catch (err) {
      _showSnack('保存配置失败：$err', isError: true);
    }
  }

  void _showTomlDialog() {
    try {
      final toml = widget.bridge.exportStyleToml(
        _styleState.toJsonString(pretty: true),
      );
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('当前 v2 样式配置（TOML）'),
          content: SizedBox(
            width: 640,
            height: 420,
            child: SingleChildScrollView(
              child: SelectableText(
                toml,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } catch (err) {
      _showSnack('生成 TOML 失败：$err', isError: true);
    }
  }

  Future<void> _pickSvgForLogo(int index) async {
    try {
      final svgPath = await widget.filePicker.pickSvgFile();
      if (svgPath == null || !mounted) return;
      _updateStyle(
        _styleState.updateLogoElement(index, source: svgPath),
        immediate: true,
      );
    } catch (err) {
      _showSnack('选择 SVG 失败：$err', isError: true);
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laxpud Colophon'),
        backgroundColor: colorScheme.surfaceContainerHighest,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                'Core v${_coreInfo.version} · Schema v${_coreInfo.schemaVersion}',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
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
                selectedStylePresetId: _selectedStylePresetId,
                selectedProfileId: _selectedProfileId,
                batchProfileIds: _batchProfileIds,
                styleState: _styleState,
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
                onStyleChanged: (next) => _updateStyle(next),
                onImportStyleConfig: _importStyleConfig,
                onSaveStyleConfig: _saveStyleConfig,
                onShowTomlDialog: _showTomlDialog,
                onSelectElement: (idx) =>
                    setState(() => _selectedElementIndex = idx),
                onAddTextElement: () {
                  final next = _styleState.addTextElement();
                  setState(() {
                    _styleState = next;
                    _styleDirty = true;
                    _selectedElementIndex = next.elements.length - 1;
                  });
                  _scheduleRender(immediate: true);
                },
                onAddLogoElement: () {
                  final next = _styleState.addLogoElement();
                  setState(() {
                    _styleState = next;
                    _styleDirty = true;
                    _selectedElementIndex = next.elements.length - 1;
                  });
                  _scheduleRender(immediate: true);
                },
                onRemoveElement: (idx) {
                  final next = _styleState.removeElement(idx);
                  setState(() {
                    _styleState = next;
                    _styleDirty = true;
                    _selectedElementIndex = null;
                  });
                  _scheduleRender(immediate: true);
                },
                onResetElementOffset: (idx) => _updateStyle(
                  _styleState.resetElementOffset(idx),
                  immediate: true,
                ),
                onPickSvgForLogo: _pickSvgForLogo,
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
    );
  }
}
