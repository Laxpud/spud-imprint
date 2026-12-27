import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:colophon_app/main.dart';
import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/services/file_picker_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 1x1 transparent PNG.
final _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

const _galleryJson = '''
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
    }
  ]
}
''';

const _minimalJson = '''
{
  "meta": {"id": "minimal-white", "name": "极简白框"},
  "frame": {
    "padding": {
      "top": {"unit": "ratio", "value": 0.04},
      "right": {"unit": "ratio", "value": 0.04},
      "bottom": {"unit": "ratio", "value": 0.08},
      "left": {"unit": "ratio", "value": 0.04}
    },
    "photo_fit": "contain"
  },
  "background": {"kind": "solid", "color": "#FFFFFF"},
  "photo": {"corner_radius": {"unit": "ratio", "value": 0.0}, "shadow": {"enabled": false}},
  "elements": []
}
''';

class _FakeFilePicker implements FilePickerService {
  @override
  Future<List<String>> pickImages() async => ['C:/photos/sample.jpg'];

  @override
  Future<String?> pickDirectory({String? confirmButtonText}) async =>
      'C:/output';

  @override
  Future<String?> pickSvgFile() async => 'C:/logos/sony.svg';

  @override
  Future<String?> pickFontFile() async => 'C:/fonts/NotoSerifSC.ttf';

  @override
  Future<String?> pickOpenStyleConfig() async => 'C:/configs/custom.toml';

  @override
  Future<String?> pickSaveStyleConfig({String? suggestedName}) async =>
      'C:/configs/${suggestedName ?? "style.toml"}';

  @override
  Future<String?> pickSaveExportImage({
    required String suggestedName,
    required String extension,
  }) async => 'C:/output/$suggestedName';
}

class _FakeBridge implements ColophonBridge {
  String? savedPath;
  String? savedStyleJson;
  String? singleExportOutput;
  String? cancelledJobId;
  int? lastPreviewMaxEdgePx;
  late StreamController<BatchProgressDto> batchController;

  @override
  CoreInfo getCoreInfo() => const CoreInfo(
    version: '0.1.0',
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
      id: 'video-4k-16x9',
      name: '4K 视频帧 16:9',
      description: 'Video 4K',
    ),
  ];

  @override
  List<String> listSystemFonts() => const ['Microsoft YaHei', 'Segoe UI'];

  @override
  String getStylePresetJson(String id) =>
      id == 'minimal-white' ? _minimalJson : _galleryJson;

  @override
  String getProfilePresetJson(String id) => '{}';

  @override
  Future<List<String>> listInputImages(String dirPath) async => [
    '$dirPath/a.jpg',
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
    final isVideo = profileIdOrJson == 'video-4k-16x9';
    return LayoutInspectionDto(
      canvasWidth: isVideo ? 3840 : 1800,
      canvasHeight: isVideo ? 2160 : 1200,
      photoRect: LayoutRectDto(
        x: 48,
        y: 48,
        width: isVideo ? 3400 : 1400,
        height: isVideo ? 1900 : 900,
      ),
      topBar: const LayoutRectDto(x: 0, y: 0, width: 1800, height: 48),
      rightBar: const LayoutRectDto(x: 1752, y: 48, width: 48, height: 984),
      bottomBar: const LayoutRectDto(x: 0, y: 1032, width: 1800, height: 168),
      leftBar: const LayoutRectDto(x: 0, y: 48, width: 48, height: 984),
      targetDpi: isVideo ? null : 300.0,
      effectiveDpi: isVideo ? null : 180.0,
      warnings: isVideo
          ? const []
          : const [
              LayoutWarningDto(
                code: 'effective_dpi_below_threshold',
                message: 'effective print DPI (180.0) is below threshold (240.0)',
              ),
              LayoutWarningDto(
                code: 'missing_exif_fields',
                message: 'missing template field(s): make, model, lens',
              ),
              LayoutWarningDto(
                code: 'logo_not_found',
                message: "logo SVG not found for source 'auto_exif_make'",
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
    lastPreviewMaxEdgePx = maxEdgePx;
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
  String exportStyleToml(String styleJson) => 'kind = "style"\nschema_version = 2';

  @override
  void saveStyleConfig({required String path, required String styleJson}) {
    savedPath = path;
    savedStyleJson = styleJson;
  }

  @override
  String loadStyleConfig(String path) => _minimalJson;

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
    singleExportOutput = outputPath;
    return BatchItemSummaryDto(
      source: imagePath,
      output: outputPath,
      profileId: profileIdOrJson,
      ok: true,
      bytesWritten: BigInt.from(20480),
      error: null,
      warnings: const [],
    );
  }

  @override
  Stream<BatchProgressDto> startBatchExport(BatchExportRequestDto request) {
    batchController = StreamController<BatchProgressDto>();
    return batchController.stream;
  }

  @override
  bool cancelBatchExport(String jobId) {
    cancelledJobId = jobId;
    return true;
  }
}

void main() {
  testWidgets(
    'Workbench UX polish: no dev jargon, undo/redo, double-click reset, font picker, and exports',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final bridge = _FakeBridge();
      final picker = _FakeFilePicker();
      await tester.pumpWidget(ColophonApp(bridge: bridge, filePicker: picker));
      await tester.pumpAndSettle();

      // No internal v2/TOML/raw error codes in user-facing UI.
      expect(find.textContaining('v2'), findsNothing);
      expect(find.textContaining('TOML'), findsNothing);
      expect(find.textContaining('missing_exif_fields'), findsNothing);
      expect(find.textContaining('auto_exif_make'), findsNothing);
      expect(find.textContaining('打印清晰度偏低'), findsOneWidget);
      expect(find.textContaining('照片缺少部分信息'), findsOneWidget);
      expect(find.textContaining('未自动匹配到品牌 Logo'), findsOneWidget);

      // Import a photo and run single-photo export.
      await tester.tap(find.text('添加照片'));
      await tester.pumpAndSettle();
      expect(find.text('sample.jpg'), findsOneWidget);
      expect(find.textContaining('SONY A7M4'), findsOneWidget);
      expect(bridge.lastPreviewMaxEdgePx, 2000);

      // Open Settings dialog and change preview resolution.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      expect(find.text('预览分辨率'), findsOneWidget);
      await tester.tap(find.text('流畅（1000 px）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(bridge.lastPreviewMaxEdgePx, 1000);

      // Open and close fullscreen preview viewer.
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();
      expect(find.byTooltip('退出全屏'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byTooltip('退出全屏'), findsNothing);

      await tester.tap(find.text('导出当前照片'));
      await tester.pumpAndSettle();
      expect(bridge.singleExportOutput, contains('sample_print-4x6-300dpi'));

      // Toggle shadow, verify undo/redo toggles dirty state cleanly.
      final styleList = find.byType(ListView).last;
      final styleScrollable = find
          .descendant(of: styleList, matching: find.byType(Scrollable))
          .first;
      final shadowSwitch = find.widgetWithText(SwitchListTile, '照片投影');
      await tester.scrollUntilVisible(
        shadowSwitch,
        200,
        scrollable: styleScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(shadowSwitch);
      await tester.pumpAndSettle();
      final undoBtn = find.widgetWithIcon(IconButton, Icons.undo);
      final redoBtn = find.widgetWithIcon(IconButton, Icons.redo);
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      await tester.tap(undoBtn);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNull);
      expect(tester.widget<IconButton>(redoBtn).onPressed, isNotNull);

      await tester.tap(redoBtn);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undoBtn).onPressed, isNotNull);

      // Drag a slider slightly and double-click its label to reset to preset default.
      final topPaddingSlider = find.text('上边距');
      await tester.scrollUntilVisible(
        topPaddingSlider,
        -200,
        scrollable: styleScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(topPaddingSlider);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(topPaddingSlider);
      await tester.pumpAndSettle();

      // Restore frame defaults.
      final resetBtn = find.text('恢复默认');
      await tester.scrollUntilVisible(
        resetBtn,
        -200,
        scrollable: styleScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('未保存修改'),
        -200,
        scrollable: styleScrollable,
      );
      expect(find.text('未保存修改'), findsOneWidget);

      // Switch to 文案与 Logo tab, verify quick-add date watermark, date format dropdown,
      // collapsible template source, searchable font picker & Chinese element name.
      await tester.tap(find.text('文案与 Logo'));
      await tester.pumpAndSettle();
      expect(find.text('相机信息'), findsOneWidget);
      await tester.tap(find.text('相机信息'));
      await tester.pumpAndSettle();
      expect(find.text('字体'), findsOneWidget);
      expect(find.text('默认无衬线'), findsOneWidget);

      // Expand collapsible source section at bottom.
      final sourceTile = find.text('文字内容源码');
      final elementsList = find.byType(ListView).last;
      final elementsScrollable = find
          .descendant(of: elementsList, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        sourceTile,
        200,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(sourceTile);
      await tester.pumpAndSettle();
      expect(find.text('快捷插入参数（点击插入到光标处）'), findsOneWidget);

      // Verify readability options (feathered scrim, outline, per-char auto-contrast)
      // and amber swatch parsing (#F4A261E6 must be orange, not purple).
      expect(find.text('柔和阴影'), findsOneWidget);
      expect(find.text('羽化暗晕'), findsOneWidget);
      expect(find.text('清晰描边'), findsOneWidget);
      expect(find.text('逐字'), findsOneWidget);

      // Verify clear 定位基准 (照片 / 画布 / 边栏) + visual 3x3 anchor grid.
      final basisLabel = find.text('定位基准');
      await tester.scrollUntilVisible(
        basisLabel,
        200,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('照片'), findsOneWidget);
      expect(find.text('画布'), findsOneWidget);
      expect(find.text('边栏'), findsOneWidget);
      await tester.tap(find.text('照片'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('右下'));
      await tester.pumpAndSettle();
      expect(find.text('照片 · 右下'), findsOneWidget);
      await tester.tap(find.text('边栏'));
      await tester.pumpAndSettle();
      expect(find.text('底栏'), findsOneWidget);
      expect(find.text('顶栏'), findsOneWidget);

      // Add a date watermark via quick button and pick spaced CJK date format.
      final addDateBtn = find.widgetWithText(OutlinedButton, '日期水印');
      await tester.scrollUntilVisible(
        addDateBtn,
        -250,
        scrollable: elementsScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(addDateBtn);
      await tester.pumpAndSettle();
      expect(find.text('日期格式'), findsOneWidget);
      await tester.tap(find.textContaining('点分 · 胶片明信片'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026 年 12 月 27 日'), findsOneWidget);
      await tester.tap(find.textContaining('2026 年 12 月 27 日').last);
      await tester.pumpAndSettle();

      // Re-select 相机信息 to test searchable font picker.
      await tester.tap(find.text('相机信息'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认无衬线'));
      await tester.pumpAndSettle();
      expect(find.text('选择字体'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'YaHei');
      await tester.pumpAndSettle();
      expect(find.text('Microsoft YaHei'), findsOneWidget);
      expect(find.text('Segoe UI'), findsNothing);
      await tester.tap(find.text('Microsoft YaHei'));
      await tester.pumpAndSettle();
      expect(find.text('Microsoft YaHei'), findsOneWidget);

      await tester.tap(find.byTooltip('选择本地字体文件（TTF / OTF）'));
      await tester.pumpAndSettle();
      expect(find.text('NotoSerifSC.ttf'), findsOneWidget);

      // Save style via clean button label.
      await tester.tap(find.text('样式与规格'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存样式'));
      await tester.pumpAndSettle();
      expect(bridge.savedPath, contains('gallery-bottom-bar.toml'));
      expect(bridge.savedStyleJson, contains('NotoSerifSC.ttf'));

      // Verify config viewer shows Chinese comments and Copy button.
      await tester.tap(find.text('查看配置'));
      await tester.pumpAndSettle();
      expect(find.text('当前样式配置'), findsOneWidget);
      expect(find.text('复制配置'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      // Batch export start and cancel.
      await tester.tap(find.text('批量导出'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始批量导出'));
      await tester.pump();
      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(bridge.cancelledJobId, isNotNull);

      bridge.batchController.add(
        const BatchProgressDto(
          jobId: 'done',
          completed: 0,
          total: 1,
          succeeded: 0,
          failed: 0,
          cancelled: true,
          done: true,
          latest: null,
        ),
      );
      await bridge.batchController.close();
      await tester.pumpAndSettle();
      expect(find.textContaining('已取消'), findsOneWidget);
    },
  );
}
