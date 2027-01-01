import 'package:colophon_app/main.dart';
import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/models/style_editor_model.dart';
import 'package:colophon_app/src/utils/platform_ux.dart';
import 'package:colophon_app/src/widgets/inspector_controls.dart';
import 'package:colophon_app/src/widgets/inspector_panel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _dateWatermarkStyleJson = '''
{
  "meta": {"id": "postcard-date-overlay", "name": "明信片白边日期印"},
  "frame": {
    "padding": {
      "top": {"unit": "ratio", "value": 0.04},
      "right": {"unit": "ratio", "value": 0.04},
      "bottom": {"unit": "ratio", "value": 0.04},
      "left": {"unit": "ratio", "value": 0.04}
    },
    "photo_fit": "contain"
  },
  "background": {"kind": "solid", "color": "#FFFFFF"},
  "photo": {"corner_radius": {"unit": "ratio", "value": 0.0}, "shadow": {"enabled": false}},
  "elements": [
    {
      "id": "date_overlay",
      "kind": "text",
      "zone": "photo",
      "anchor": "bottom_center",
      "offset": {"x": {"unit": "ratio", "value": 0.0}, "y": {"unit": "ratio", "value": -0.05}},
      "template": "{date:%b %d, %Y}",
      "font_family": "assets/fonts/NotoSerifSC-VF.ttf",
      "font_weight": 500,
      "font_size": {"unit": "ratio", "value": 0.04},
      "letter_spacing": {"unit": "ratio", "value": 0.003},
      "color": "#FAF8F5E6",
      "align": "center",
      "stroke": {
        "width": {"unit": "ratio", "value": 0.0009},
        "blur_radius": {"unit": "ratio", "value": 0.0024},
        "color": "#000000A6"
      },
      "contrast_mode": "off"
    }
  ]
}
''';

void _sendPointerScroll(
  WidgetTester tester,
  Offset position,
  Offset scrollDelta,
) {
  final event = PointerScrollEvent(
    position: position,
    scrollDelta: scrollDelta,
  );
  tester.binding.handlePointerEvent(event);
}

void main() {
  group('PrecisionSlider wheel activation & inline editing', () {
    testWidgets(
      'inactive slider ignores mouse wheel and lets outer ListView scroll; clicking activates wheel fine-tuning and blocks outer scroll',
      (WidgetTester tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        var currentValue = 0.04;
        var changeStartCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: applyColophonInputTheme(
              buildColophonTheme(platform: TargetPlatform.windows),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 300,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.all(12),
                      children: [
                        const Text('外部区域'),
                        const SizedBox(height: 16),
                        PrecisionSlider(
                          label: '字号',
                          value: currentValue,
                          min: 0.008,
                          max: 0.08,
                          valueLabel:
                              '${(currentValue * 100).toStringAsFixed(1)}%',
                          onChangeStart: () => changeStartCount++,
                          onChanged: (v) => setState(() => currentValue = v),
                        ),
                        const SizedBox(height: 600),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sliderFinder = find.byType(Slider);
        final sliderCenter = tester.getCenter(sliderFinder);

        // 1. Before activation: scrolling does not alter slider value and scrolls ListView.
        expect(find.text('滚轮微调'), findsNothing);
        _sendPointerScroll(tester, sliderCenter, const Offset(0, 120));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.04, 1e-6));
        expect(scrollController.offset, greaterThan(0));

        // Reset scroll position to top.
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();

        // 2. Click slider label to activate without jumping the value.
        await tester.tap(find.text('字号'));
        await tester.pumpAndSettle();
        expect(find.text('滚轮微调'), findsOneWidget);
        expect(currentValue, closeTo(0.04, 1e-6));
        final activeStartOffset = scrollController.offset;

        // Vertical wheel up -> increases value; outer ListView stays put.
        _sendPointerScroll(tester, sliderCenter, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.041, 1e-6));
        expect(scrollController.offset, equals(activeStartOffset));

        // Vertical wheel down -> decreases value; outer ListView stays put.
        _sendPointerScroll(tester, sliderCenter, const Offset(0, 100));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.04, 1e-6));
        expect(scrollController.offset, equals(activeStartOffset));

        // Horizontal wheel right -> increases; horizontal wheel left -> decreases.
        _sendPointerScroll(tester, sliderCenter, const Offset(100, 0));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.041, 1e-6));

        _sendPointerScroll(tester, sliderCenter, const Offset(-100, 0));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.04, 1e-6));
        expect(changeStartCount, equals(1));

        // 3. Click outside to deactivate -> wheel no longer changes value and resumes outer scrolling.
        await tester.tap(find.text('外部区域'));
        await tester.pumpAndSettle();
        expect(find.text('滚轮微调'), findsNothing);

        _sendPointerScroll(tester, sliderCenter, const Offset(0, 120));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.04, 1e-6));
        expect(scrollController.offset, greaterThan(0));

        // 4. Clicking directly on the Slider track also activates wheel fine-tuning.
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(sliderFinder);
        await tester.pumpAndSettle();
        expect(find.text('滚轮微调'), findsOneWidget);
        final afterTrackTap = currentValue;
        _sendPointerScroll(tester, sliderCenter, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(afterTrackTap + 0.001, 1e-6));
        expect(scrollController.offset, equals(0.0));
      },
    );

    testWidgets(
      'top-right numeric badge supports click-to-edit, clamping, Esc cancel, blur commit, and invalid rollback',
      (WidgetTester tester) async {
        var currentValue = 0.04;
        var commitCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: applyColophonInputTheme(
              buildColophonTheme(platform: TargetPlatform.windows),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text('空白区域'),
                        ),
                        PrecisionSlider(
                          label: '字号',
                          value: currentValue,
                          min: 0.008,
                          max: 0.08,
                          valueLabel:
                              '${(currentValue * 100).toStringAsFixed(1)}%',
                          onChanged: (v) => setState(() => currentValue = v),
                          onCommitted: (v) {
                            commitCount++;
                            setState(() => currentValue = v);
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter edit mode by tapping the value label.
        await tester.tap(find.text('4.0%'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);

        // Submit plain number without '%' via Enter.
        await tester.enterText(find.byType(TextField), '5.5');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(currentValue, closeTo(0.055, 1e-6));
        expect(find.text('5.5%'), findsOneWidget);
        expect(commitCount, equals(1));

        // Submit value with '%' by tapping outside (blur commit).
        await tester.tap(find.text('5.5%'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '6.2%');
        await tester.tap(find.text('空白区域'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(currentValue, closeTo(0.062, 1e-6));
        expect(find.text('6.2%'), findsOneWidget);
        expect(commitCount, equals(2));

        // Upper-bound clamping (> 8.0% -> 8.0%).
        await tester.tap(find.text('6.2%'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '25%');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.08, 1e-6));
        expect(find.text('8.0%'), findsOneWidget);

        // Lower-bound clamping (< 0.8% -> 0.8%).
        await tester.tap(find.text('8.0%'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '0.1');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.008, 1e-6));
        expect(find.text('0.8%'), findsOneWidget);

        // Invalid input reverts without mutating value or triggering commit.
        final commitsBeforeInvalid = commitCount;
        await tester.tap(find.text('0.8%'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'abc');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.008, 1e-6));
        expect(find.text('0.8%'), findsOneWidget);
        expect(commitCount, equals(commitsBeforeInvalid));

        // Escape cancels without applying changes.
        await tester.tap(find.text('0.8%'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '3.5');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(currentValue, closeTo(0.008, 1e-6));
        expect(find.text('0.8%'), findsOneWidget);
        expect(commitCount, equals(commitsBeforeInvalid));
      },
    );
  });

  group('InspectorPanel unified segmented buttons & controls', () {
    testWidgets(
      'readability, contrast mode, position basis, alignment, and shortcuts share unified style and switch cleanly',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 960));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        var styleState = StyleEditorState.fromJsonString(
          _dateWatermarkStyleJson,
        );
        final baseline = styleState;

        await tester.pumpWidget(
          MaterialApp(
            theme: applyColophonInputTheme(
              buildColophonTheme(platform: TargetPlatform.windows),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return InspectorPanel(
                      styles: const [
                        PresetSummary(
                          id: 'postcard-date-overlay',
                          name: '明信片白边日期印',
                          description: 'Postcard date overlay',
                        ),
                      ],
                      profiles: const [
                        PresetSummary(
                          id: 'print-4x6-300dpi',
                          name: '6寸相纸 300 DPI',
                          description: 'Print',
                        ),
                      ],
                      systemFonts: const ['Noto Serif SC'],
                      selectedStylePresetId: 'postcard-date-overlay',
                      selectedProfileId: 'print-4x6-300dpi',
                      batchProfileIds: const {'print-4x6-300dpi'},
                      styleState: styleState,
                      presetBaseline: baseline,
                      styleDirty: false,
                      selectedElementIndex: 0,
                      customVars: const {},
                      logoSearchDirs: const [],
                      photoCount: 1,
                      outputDir: null,
                      filenameTemplate: '{stem}_{profile}',
                      overwrite: true,
                      isExporting: false,
                      exportProgress: null,
                      exportLog: const [],
                      activeTabIndex: 1,
                      onSelectStylePreset: (_) {},
                      onSelectPreviewProfile: (_) {},
                      onToggleBatchProfile: (_, _) {},
                      onStyleEditStart: () {},
                      onStyleChanged: (next) =>
                          setState(() => styleState = next),
                      onStyleChangedCoalesced: (next) =>
                          setState(() => styleState = next),
                      onResetFrameAndBackground: () {},
                      onImportStyleConfig: () {},
                      onSaveStyleConfig: () {},
                      onShowTomlDialog: () {},
                      onSelectElement: (_) {},
                      onAddDateElement: () {},
                      onAddCameraInfoElement: () {},
                      onAddTextElement: () {},
                      onAddLogoElement: () {},
                      onRemoveElement: (_) {},
                      onResetElementOffset: (_) {},
                      onPickSvgForLogo: (_) {},
                      onPickFontForText: (_) {},
                      onAddLogoSearchDir: () {},
                      onCustomVarChanged: (_, _) {},
                      onPickOutputDir: () {},
                      onFilenameTemplateChanged: (_) {},
                      onOverwriteChanged: (_) {},
                      onStartBatchExport: () {},
                      onCancelBatchExport: () {},
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final listScrollable = find.byType(Scrollable).first;

        // No mismatched Material SegmentedButton remains in the inspector.
        expect(find.byType(SegmentedButton<String>), findsNothing);

        // Scroll to the readability + auto-contrast + positioning cards.
        await tester.scrollUntilVisible(
          find.text('亮暗自动反色'),
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('定位基准'),
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();

        // Verify all three primary option bars share identical 36px height and 12px text.
        final readabilityBar = find.ancestor(
          of: find.text('柔和阴影'),
          matching: find.byType(InspectorSegmentedControl<String>),
        );
        final contrastBar = find.ancestor(
          of: find.text('整段'),
          matching: find.byType(InspectorSegmentedControl<String>),
        );
        final basisBar = find.ancestor(
          of: find.text('照片'),
          matching: find.byType(InspectorSegmentedControl<String>),
        );
        expect(tester.getSize(readabilityBar).height, equals(36.0));
        expect(tester.getSize(contrastBar).height, equals(36.0));
        expect(tester.getSize(basisBar).height, equals(36.0));

        expect(tester.widget<Text>(find.text('柔和阴影')).style?.fontSize, 12.0);
        expect(tester.widget<Text>(find.text('整段')).style?.fontSize, 12.0);
        expect(tester.widget<Text>(find.text('照片')).style?.fontSize, 12.0);

        // Toggle readability style -> scrim ('羽化暗晕').
        await tester.tap(find.text('羽化暗晕'));
        await tester.pumpAndSettle();
        expect(styleState.elementReadabilityStyle(0), equals('scrim'));

        // Toggle auto-contrast -> per_char ('逐字').
        await tester.tap(find.text('逐字'));
        await tester.pumpAndSettle();
        expect(styleState.elementContrastMode(0), equals('per_char'));

        // Verify shortcut buttons use unified InspectorChoiceButton on a single horizontal row and switch anchor.
        final shortcutMid = find.widgetWithText(InspectorChoiceButton, '中下');
        final shortcutRight = find.widgetWithText(InspectorChoiceButton, '右下');
        final shortcutLeft = find.widgetWithText(InspectorChoiceButton, '左下');
        await tester.scrollUntilVisible(
          shortcutRight,
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(shortcutRight).dy,
          closeTo(tester.getTopLeft(shortcutMid).dy, 0.5),
        );
        expect(
          tester.getTopLeft(shortcutLeft).dy,
          closeTo(tester.getTopLeft(shortcutMid).dy, 0.5),
        );
        await tester.tap(shortcutRight);
        await tester.pumpAndSettle();
        expect(styleState.elementAt(0)?['anchor'], equals('bottom_right'));

        // Switch position basis to '边栏' -> shows unified bar-zone selector.
        await tester.tap(find.text('边栏'));
        await tester.pumpAndSettle();
        expect(styleState.elementAt(0)?['zone'], equals('bottom_bar'));
        await tester.tap(find.text('顶栏'));
        await tester.pumpAndSettle();
        expect(styleState.elementAt(0)?['zone'], equals('top_bar'));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Theme InputDecorationTheme hintStyle & labelStyle contrast', () {
    testWidgets(
      'hintStyle is noticeably lighter than body input text in both light and dark themes and applies to custom var fields',
      (WidgetTester tester) async {
        final lightTheme = applyColophonInputTheme(
          buildColophonTheme(platform: TargetPlatform.windows),
        );
        final darkTheme = applyColophonInputTheme(
          buildColophonTheme(platform: TargetPlatform.windows).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF2B5B84),
              brightness: Brightness.dark,
            ),
            brightness: Brightness.dark,
          ),
        );

        for (final theme in [lightTheme, darkTheme]) {
          final hintColor = theme.inputDecorationTheme.hintStyle?.color;
          final labelColor = theme.inputDecorationTheme.labelStyle?.color;
          final bodyColor = theme.colorScheme.onSurface;

          expect(hintColor, isNotNull);
          expect(labelColor, isNotNull);
          // Hint text must be clearly translucent/lighter than full-opacity body text.
          expect(hintColor!.a, lessThanOrEqualTo(0.50));
          expect(hintColor.a, lessThan(bodyColor.a));
          // Unfocused label should sit cleanly between hint and full body text.
          expect(labelColor!.a, greaterThan(hintColor.a));
          expect(labelColor.a, lessThan(bodyColor.a));
        }

        // Verify custom variable TextFields in InspectorPanel inherit the lightened hintStyle.
        final styleState = StyleEditorState.fromJsonString(
          _dateWatermarkStyleJson,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: InspectorPanel(
                  styles: const [],
                  profiles: const [],
                  systemFonts: const [],
                  selectedStylePresetId: 'postcard-date-overlay',
                  selectedProfileId: 'print-4x6-300dpi',
                  batchProfileIds: const {},
                  styleState: styleState,
                  presetBaseline: styleState,
                  styleDirty: false,
                  selectedElementIndex: 0,
                  customVars: const {},
                  logoSearchDirs: const [],
                  photoCount: 0,
                  outputDir: null,
                  filenameTemplate: '{stem}_{profile}',
                  overwrite: true,
                  isExporting: false,
                  exportProgress: null,
                  exportLog: const [],
                  activeTabIndex: 1,
                  onSelectStylePreset: (_) {},
                  onSelectPreviewProfile: (_) {},
                  onToggleBatchProfile: (_, _) {},
                  onStyleEditStart: () {},
                  onStyleChanged: (_) {},
                  onStyleChangedCoalesced: (_) {},
                  onResetFrameAndBackground: () {},
                  onImportStyleConfig: () {},
                  onSaveStyleConfig: () {},
                  onShowTomlDialog: () {},
                  onSelectElement: (_) {},
                  onAddDateElement: () {},
                  onAddCameraInfoElement: () {},
                  onAddTextElement: () {},
                  onAddLogoElement: () {},
                  onRemoveElement: (_) {},
                  onResetElementOffset: (_) {},
                  onPickSvgForLogo: (_) {},
                  onPickFontForText: (_) {},
                  onAddLogoSearchDir: () {},
                  onCustomVarChanged: (_, _) {},
                  onPickOutputDir: () {},
                  onFilenameTemplateChanged: (_) {},
                  onOverwriteChanged: (_) {},
                  onStartBatchExport: () {},
                  onCancelBatchExport: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final titleField = tester.widget<TextField>(
          find.widgetWithText(TextField, '自定义标题'),
        );
        final authorField = tester.widget<TextField>(
          find.widgetWithText(TextField, '摄影师 / 作者'),
        );
        expect(titleField.decoration?.hintStyle, isNull);
        expect(authorField.decoration?.hintStyle, isNull);

        final resolvedTheme = Theme.of(
          tester.element(find.widgetWithText(TextField, '自定义标题')),
        );
        expect(
          resolvedTheme.inputDecorationTheme.hintStyle?.color?.a,
          closeTo(0.45, 0.02),
        );
      },
    );
  });
}
