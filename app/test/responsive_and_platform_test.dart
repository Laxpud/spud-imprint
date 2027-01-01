import 'dart:async';
import 'dart:convert';

import 'package:colophon_app/main.dart';
import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/services/media_storage_service.dart';
import 'package:colophon_app/src/utils/platform_ux.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 1x1 PNG pixel for fast deterministic preview rendering in widget tests.
final _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const _galleryWithLogoJson = '''
{
  "meta": {"id": "gallery-bottom-bar", "name": "画廊白底栏"},
  "frame": {
    "padding": {
      "top": {"unit": "ratio", "value": 0.04},
      "right": {"unit": "ratio", "value": 0.04},
      "bottom": {"unit": "ratio", "value": 0.14},
      "left": {"unit": "ratio", "value": 0.04}
    },
    "photo_fit": "contain"
  },
  "background": {"kind": "solid", "color": "#FFFFFF"},
  "photo": {"corner_radius": {"unit": "ratio", "value": 0.0}, "shadow": {"enabled": false}},
  "elements": [
    {
      "id": "camera_info",
      "kind": "text",
      "zone": "bottom_bar",
      "anchor": "center_left",
      "offset": {"x": {"unit": "ratio", "value": 0.04}, "y": {"unit": "px", "value": 0.0}},
      "template": "{make} {model}",
      "font_family": "sans-serif",
      "font_weight": 600,
      "font_size": {"unit": "ratio", "value": 0.022},
      "color": "#1F2329"
    },
    {
      "id": "brand_logo",
      "kind": "logo",
      "zone": "bottom_bar",
      "anchor": "center_right",
      "offset": {"x": {"unit": "ratio", "value": -0.04}, "y": {"unit": "px", "value": 0.0}},
      "source": "auto_exif_make",
      "height": {"unit": "ratio", "value": 0.04},
      "tint": ""
    }
  ]
}
''';

class _RichFakeBridge implements ColophonBridge {
  String? lastSingleExportPath;
  String? lastBatchOutputDir;
  late StreamController<BatchProgressDto> batchController;

  @override
  CoreInfo getCoreInfo() => const CoreInfo(
    version: '0.2.0',
    schemaVersion: 2,
    supportedExtensions: ['jpg', 'png'],
  );

  @override
  List<PresetSummary> listStylePresets() => const [
    PresetSummary(
      id: 'gallery-bottom-bar',
      name: '画廊白底栏',
      description: 'Gallery mat',
    ),
    PresetSummary(
      id: 'minimal-white',
      name: '极简白框',
      description: 'Minimal white',
    ),
  ];

  @override
  List<PresetSummary> listProfilePresets() => const [
    PresetSummary(
      id: 'print-4x6-300dpi',
      name: '6寸相纸 300 DPI',
      description: 'Print 4x6',
    ),
    PresetSummary(
      id: 'print-canon-kp108in-300dpi',
      name: '佳能 KP-108IN 明信片',
      description: 'Canon SELPHY',
    ),
    PresetSummary(
      id: 'social-2048-srgb',
      name: '社交媒体 2048px',
      description: 'Social',
    ),
    PresetSummary(
      id: 'video-4k-16x9',
      name: '4K 视频帧 16:9',
      description: 'Video 4K',
    ),
    PresetSummary(
      id: 'archive-lossless',
      name: '原图无损归档',
      description: 'Archive',
    ),
  ];

  @override
  List<String> listSystemFonts() => const ['PingFang SC', 'Noto Sans CJK SC'];

  @override
  String getStylePresetJson(String id) => _galleryWithLogoJson;

  @override
  String getProfilePresetJson(String id) => '{}';

  @override
  Future<List<String>> listInputImages(String dirPath) async => [
    '$dirPath/a.jpg',
    '$dirPath/b.jpg',
  ];

  @override
  Future<PhotoInfoDto> readPhotoInfo(String path) async => PhotoInfoDto(
    path: path,
    width: 1800,
    height: 1200,
    hasIcc: true,
    metadata: const PhotoMetadataDto(
      make: 'SONY',
      model: 'A7M4',
      orientation: 1,
      hasExif: true,
    ),
  );

  @override
  Future<LayoutInspectionDto> inspectLayout({
    required int sourceWidth,
    required int sourceHeight,
    required String styleIdOrJson,
    required String profileIdOrJson,
  }) async {
    return const LayoutInspectionDto(
      canvasWidth: 1800,
      canvasHeight: 1200,
      photoRect: LayoutRectDto(x: 48, y: 48, width: 1400, height: 900),
      topBar: LayoutRectDto(x: 0, y: 0, width: 1800, height: 48),
      rightBar: LayoutRectDto(x: 1752, y: 48, width: 48, height: 984),
      bottomBar: LayoutRectDto(x: 0, y: 1032, width: 1800, height: 168),
      leftBar: LayoutRectDto(x: 0, y: 48, width: 48, height: 984),
      targetDpi: 300.0,
      effectiveDpi: 180.0,
      warnings: [
        LayoutWarningDto(
          code: 'effective_dpi_below_threshold',
          message: 'effective print DPI (180.0) is below threshold (240.0)',
        ),
        LayoutWarningDto(
          code: 'missing_exif_fields',
          message: 'missing template field(s): lens',
        ),
      ],
    );
  }

  @override
  Future<PreviewResultDto> renderPreview({
    required String imagePath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required int maxEdgePx,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  }) async {
    final layout = await inspectLayout(
      sourceWidth: 1800,
      sourceHeight: 1200,
      styleIdOrJson: styleIdOrJson,
      profileIdOrJson: profileIdOrJson,
    );
    return PreviewResultDto(
      pngBytes: Uint8List.fromList(_tinyPng),
      previewWidth: 600,
      previewHeight: 400,
      fullLayout: layout,
      previewLayout: layout,
      elementBoxes: const [
        PreviewElementBoxDto(
          index: 0,
          id: 'camera_info',
          kind: 'text',
          zone: 'bottom_bar',
          rect: LayoutRectDto(x: 24, y: 350, width: 160, height: 32),
          zoneRect: LayoutRectDto(x: 0, y: 344, width: 600, height: 56),
        ),
      ],
      metadata: const PhotoMetadataDto(
        make: 'SONY',
        model: 'A7M4',
        focalLength35Mm: '50mm',
        aperture: 'f/2',
        shutterSpeed: '1/250s',
        iso: '100',
        date: '2026-12-27',
        orientation: 1,
        hasExif: true,
      ),
      warnings: layout.warnings,
    );
  }

  @override
  String exportStyleToml(String styleJson) =>
      'kind = "style"\nschema_version = 2';

  @override
  void saveStyleConfig({required String path, required String styleJson}) {}

  @override
  String loadStyleConfig(String path) => _galleryWithLogoJson;

  @override
  Future<BatchItemSummaryDto> exportSinglePhoto({
    required String imagePath,
    required String outputPath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required bool overwrite,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  }) async {
    lastSingleExportPath = outputPath;
    return BatchItemSummaryDto(
      source: imagePath,
      output: outputPath,
      profileId: profileIdOrJson,
      ok: true,
      bytesWritten: BigInt.from(32768),
      error: null,
      warnings: const [],
    );
  }

  @override
  Stream<BatchProgressDto> startBatchExport(BatchExportRequestDto request) {
    lastBatchOutputDir = request.outputDir;
    batchController = StreamController<BatchProgressDto>();
    return batchController.stream;
  }

  @override
  bool cancelBatchExport(String jobId) => true;
}

class _FakeMobileGalleryStorage implements MediaStorageService {
  _FakeMobileGalleryStorage({
    this.capabilities = const StorageCapabilities.mobileGallery(),
  });

  static const _images = ['/gallery/IMG_001.jpg', '/gallery/IMG_002.jpg'];
  final List<ExportSaveTarget> finalizedSingles = [];
  final List<List<String>> finalizedBatches = [];

  @override
  final StorageCapabilities capabilities;

  @override
  Future<List<String>> pickImages() async => _images;

  @override
  Future<String?> pickDirectory({String? confirmButtonText}) async => null;

  @override
  Future<String?> pickSvgFile() async => null;

  @override
  Future<String?> pickFontFile() async => null;

  @override
  Future<String?> pickOpenStyleConfig() async => '/tmp/imported.toml';

  @override
  Future<String?> pickSaveStyleConfig({String? suggestedName}) async =>
      '/tmp/${suggestedName ?? "style.toml"}';

  @override
  Future<ExportSaveTarget?> resolveSingleExportTarget({
    required String suggestedName,
    required String extension,
  }) async {
    return ExportSaveTarget(
      outputPath: '/tmp/staging/$suggestedName',
      saveToGallery: true,
      displayLabel: '系统相册',
    );
  }

  @override
  Future<void> finalizeExportedImage(ExportSaveTarget target) async {
    finalizedSingles.add(target);
  }

  @override
  Future<String?> resolveBatchOutputDirectory({
    String? selectedOutputDir,
  }) async {
    return '/tmp/staging/batch';
  }

  @override
  Future<void> finalizeBatchExport(List<String> outputPaths) async {
    finalizedBatches.add(outputPaths);
  }
}

void main() {
  test('Platform typography resolves OS-appropriate UI and monospace fonts', () {
    final mac = resolvePlatformTypography(TargetPlatform.macOS);
    expect(mac.fontFamily, 'PingFang SC');
    expect(mac.fontFamilyFallback, contains('.SF NS Text'));
    expect(mac.monospaceFontFamily, 'SF Mono');

    final linux = resolvePlatformTypography(TargetPlatform.linux);
    expect(linux.fontFamily, 'Noto Sans CJK SC');
    expect(linux.fontFamilyFallback, contains('Noto Sans'));
    expect(linux.monospaceFontFamily, 'DejaVu Sans Mono');

    final win = resolvePlatformTypography(TargetPlatform.windows);
    expect(win.fontFamily, 'Microsoft YaHei UI');
    expect(win.monospaceFontFamily, 'Consolas');

    expect(usesMetaShortcutModifier(TargetPlatform.macOS), isTrue);
    expect(usesMetaShortcutModifier(TargetPlatform.windows), isFalse);
    expect(usesMetaShortcutModifier(TargetPlatform.linux), isFalse);
  });

  testWidgets(
    'Wide desktop layout (>= 960px) renders 3-column workbench without bottom NavigationBar',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bridge = _RichFakeBridge();
      final storage = _FakeMobileGalleryStorage(
        capabilities: const StorageCapabilities.desktop(),
      );
      await tester.pumpWidget(
        ColophonApp(
          bridge: bridge,
          mediaStorage: storage,
          targetPlatform: TargetPlatform.windows,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.text('照片队列'), findsOneWidget);
      expect(find.text('添加目录'), findsOneWidget);
      expect(find.text('导出当前照片'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Narrow portrait layout (420x844 and 390x844) switches tabs, drawer, and inspector collapse with zero overflow',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bridge = _RichFakeBridge();
      final storage = _FakeMobileGalleryStorage(
        capabilities: const StorageCapabilities.desktop(),
      );
      await tester.pumpWidget(
        ColophonApp(
          bridge: bridge,
          mediaStorage: storage,
          targetPlatform: TargetPlatform.windows,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(tester.takeException(), isNull);

      // Import photos from compact photo bar and verify switcher arrows appear.
      await tester.tap(find.text('添加'));
      await tester.pumpAndSettle();
      expect(find.text('IMG_001.jpg'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Next photo button switches active photo.
      await tester.tap(find.byTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(find.text('IMG_002.jpg'), findsOneWidget);
      expect(find.text('2/2'), findsOneWidget);

      // Open photo queue Drawer, verify list items, and select first photo to close Drawer.
      await tester.tap(find.byTooltip('照片队列'));
      await tester.pumpAndSettle();
      expect(find.text('照片队列'), findsOneWidget);
      expect(find.text('添加目录'), findsOneWidget);
      await tester.tap(find.text('IMG_001.jpg'));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Collapse and expand compact inspector panel.
      await tester.tap(find.byTooltip('收起面板'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('展开面板'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tapping a bottom NavigationBar destination auto-expands inspector & switches tab.
      await tester.tap(find.text('文案与 Logo'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('收起面板'), findsOneWidget);
      final elementsScrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('相机信息'),
        150,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('相机信息'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('字体'),
        150,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('字体'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to Batch Export tab with 5 profiles at 390x844 phone width: zero overflow.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      await tester.tap(find.text('批量导出'));
      await tester.pumpAndSettle();
      expect(find.text('导出规格（可多选）'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open Settings dialog and Config viewer dialog at narrow width: zero overflow.
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.text('预览分辨率'), findsOneWidget);
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('样式与规格'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看配置'));
      await tester.pumpAndSettle();
      expect(find.text('当前样式配置'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Tablet layout (720x1024) shows labeled export button and compact responsive split without overflow',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(720, 1024));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bridge = _RichFakeBridge();
      final storage = _FakeMobileGalleryStorage(
        capabilities: const StorageCapabilities.desktop(),
      );
      await tester.pumpWidget(
        ColophonApp(
          bridge: bridge,
          mediaStorage: storage,
          targetPlatform: TargetPlatform.linux,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('导出当前照片'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Platform shortcut modifiers: macOS uses Meta+Z/Shift+Meta+Z while Windows/Linux use Ctrl+Z/Ctrl+Y',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // --- macOS ---
      await tester.pumpWidget(
        ColophonApp(
          bridge: _RichFakeBridge(),
          mediaStorage: _FakeMobileGalleryStorage(
            capabilities: const StorageCapabilities.desktop(),
          ),
          targetPlatform: TargetPlatform.macOS,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('撤销 (⌘Z)'), findsOneWidget);
      expect(find.byTooltip('重做 (⇧⌘Z)'), findsOneWidget);

      // Make an edit by switching background kind to blurred_photo.
      await tester.tap(find.text('模糊背景'));
      await tester.pumpAndSettle();
      final undoBtn = find.widgetWithIcon(IconButton, Icons.undo);
      final redoBtn = find.widgetWithIcon(IconButton, Icons.redo);
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // Ctrl+Z should NOT undo on macOS.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // Meta+Z triggers Undo on macOS.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNull);
      expect(tester.widget<IconButton>(redoBtn).onPressed, isNotNull);

      // Shift+Meta+Z triggers Redo on macOS.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // --- Linux (Control modifier) ---
      await tester.pumpWidget(
        ColophonApp(
          bridge: _RichFakeBridge(),
          mediaStorage: _FakeMobileGalleryStorage(
            capabilities: const StorageCapabilities.desktop(),
          ),
          targetPlatform: TargetPlatform.linux,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('撤销 (Ctrl+Z)'), findsOneWidget);
      expect(find.byTooltip('重做 (Ctrl+Y)'), findsOneWidget);

      await tester.tap(find.text('模糊背景'));
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // Meta+Z should NOT undo on Linux.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // Ctrl+Z triggers Undo on Linux.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNull);
      expect(tester.widget<IconButton>(redoBtn).onPressed, isNotNull);
    },
  );

  testWidgets(
    'Mobile gallery storage capabilities hide directory/local-file controls and finalize gallery exports',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bridge = _RichFakeBridge();
      final storage = _FakeMobileGalleryStorage(
        capabilities: const StorageCapabilities.mobileGallery(),
      );
      await tester.pumpWidget(
        ColophonApp(
          bridge: bridge,
          mediaStorage: storage,
          targetPlatform: TargetPlatform.iOS,
        ),
      );
      await tester.pumpAndSettle();

      // Drawer hides directory import button when supportsDirectoryImport == false.
      await tester.tap(find.byTooltip('照片队列'));
      await tester.pumpAndSettle();
      expect(find.text('添加照片'), findsOneWidget);
      expect(find.text('添加目录'), findsNothing);
      await tester.tap(find.text('添加照片'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭队列'));
      await tester.pumpAndSettle();

      // Single export uses resolveSingleExportTarget + finalizeExportedImage.
      await tester.tap(find.byTooltip('导出当前照片'));
      await tester.pumpAndSettle();
      expect(bridge.lastSingleExportPath, contains('/tmp/staging/IMG_001'));
      expect(storage.finalizedSingles, hasLength(1));
      expect(storage.finalizedSingles.single.saveToGallery, isTrue);
      expect(find.textContaining('已导出：系统相册'), findsOneWidget);

      // Logo editor hides SVG file & Logo dir controls when unsupported.
      await tester.tap(find.text('文案与 Logo'));
      await tester.pumpAndSettle();
      final elementsScrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('品牌 Logo'),
        150,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('品牌 Logo'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('自动匹配品牌'),
        150,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('自动匹配品牌'), findsOneWidget);
      expect(find.text('选择 SVG'), findsNothing);
      expect(find.text('Logo 目录'), findsNothing);

      // Batch export hides custom output directory picker and allows direct export to gallery.
      await tester.tap(find.text('批量导出'));
      await tester.pumpAndSettle();
      expect(find.text('选择目录'), findsNothing);
      expect(find.text('输出位置：系统相册（导出后自动保存）'), findsOneWidget);

      final startBtn = find.text('开始批量导出');
      final batchScrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        startBtn,
        200,
        scrollable: batchScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(startBtn);
      await tester.pump();
      expect(bridge.lastBatchOutputDir, '/tmp/staging/batch');

      bridge.batchController.add(
        BatchProgressDto(
          jobId: 'job',
          completed: 1,
          total: 1,
          succeeded: 1,
          failed: 0,
          cancelled: false,
          done: true,
          latest: BatchItemSummaryDto(
            source: '/gallery/IMG_001.jpg',
            output: '/tmp/staging/batch/IMG_001_print-4x6-300dpi.jpeg',
            profileId: 'print-4x6-300dpi',
            ok: true,
            bytesWritten: BigInt.from(16384),
            error: null,
            warnings: const [],
          ),
        ),
      );
      await bridge.batchController.close();
      await tester.pumpAndSettle();

      expect(storage.finalizedBatches, hasLength(1));
      expect(
        storage.finalizedBatches.single,
        contains('/tmp/staging/batch/IMG_001_print-4x6-300dpi.jpeg'),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
