import 'package:colophon_app/main.dart';
import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeBridge implements ColophonBridge {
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
  String getStylePresetJson(String id) => '{}';

  @override
  String getProfilePresetJson(String id) => '{}';

  @override
  Future<LayoutInspectionDto> inspectLayout({
    required int sourceWidth,
    required int sourceHeight,
    required String styleIdOrJson,
    required String profileIdOrJson,
  }) async {
    final isVideo = profileIdOrJson == 'video-4k-16x9';
    final isLowRes = sourceWidth < 2000 && !isVideo;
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
      effectiveDpi: isVideo ? null : (isLowRes ? 180.0 : 900.0),
      warnings: isLowRes
          ? const [
              LayoutWarningDto(
                code: 'effective_dpi_below_threshold',
                message: 'effective print DPI (180.0) is below threshold (240.0)',
              ),
            ]
          : const [],
    );
  }
}

void main() {
  testWidgets('Workbench loads presets, switches profile, and shows warnings', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ColophonApp(bridge: _FakeBridge()));
    await tester.pumpAndSettle();

    expect(find.text('Laxpud Colophon'), findsOneWidget);
    expect(find.textContaining('Schema v2'), findsWidgets);
    expect(find.text('1800 × 1200 px'), findsOneWidget);
    expect(find.text('无布局或 DPI 告警'), findsOneWidget);

    await tester.tap(find.text('1200 × 800 (低分辨率测试)'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('effective_dpi_below_threshold'),
      findsOneWidget,
    );

    await tester.tap(find.text('4K 视频帧 16:9'));
    await tester.pumpAndSettle();
    expect(find.text('3840 × 2160 px'), findsOneWidget);
    expect(find.text('无布局或 DPI 告警'), findsOneWidget);
  });
}
