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
  BoxDecoration? containerDecoration(WidgetTester tester, Finder finder) {
    final container = tester.widget<AnimatedContainer>(finder);
    return container.decoration as BoxDecoration?;
  }

  group('PrecisionSlider wheel activation & inline editing', () {
    testWidgets(
      'inactive slider ignores mouse wheel and lets outer ListView scroll; clicking activates clean border highlight (no text badge) and blocks outer scroll',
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
        final containerFinder = find.byKey(PrecisionSlider.containerKey);

        // 1. Before activation: no text badge, transparent border, wheel scrolls outer ListView.
        expect(find.text('滚轮微调'), findsNothing);
        expect(
          containerDecoration(tester, containerFinder)?.border?.top.color,
          equals(Colors.transparent),
        );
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
        expect(find.text('滚轮微调'), findsNothing);
        expect(
          containerDecoration(tester, containerFinder)?.border?.top.color,
          isNot(equals(Colors.transparent)),
        );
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

        // 3. Click outside to deactivate -> border returns transparent, wheel resumes outer scrolling.
        await tester.tap(find.text('外部区域'));
        await tester.pumpAndSettle();
        expect(find.text('滚轮微调'), findsNothing);
        expect(
          containerDecoration(tester, containerFinder)?.border?.top.color,
          equals(Colors.transparent),
        );

        _sendPointerScroll(tester, sliderCenter, const Offset(0, 120));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.04, 1e-6));
        expect(scrollController.offset, greaterThan(0));

        // 4. Clicking directly on the Slider track also activates wheel fine-tuning without text badge.
        scrollController.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.tap(sliderFinder);
        await tester.pumpAndSettle();
        expect(find.text('滚轮微调'), findsNothing);
        expect(
          containerDecoration(tester, containerFinder)?.border?.top.color,
          isNot(equals(Colors.transparent)),
        );
        final afterTrackTap = currentValue;
        _sendPointerScroll(tester, sliderCenter, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(afterTrackTap + 0.001, 1e-6));
        expect(scrollController.offset, equals(0.0));
      },
    );

    testWidgets(
      'double-tapping circular slider thumb resets to defaultValue while double-tapping empty track does not reset',
      (WidgetTester tester) async {
        const min = 0.008;
        const max = 0.08;
        const defaultVal = 0.04;
        var currentValue = 0.068;
        double? lastChangeEndValue;
        var resetViaCallbackCount = 0;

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
                        PrecisionSlider(
                          key: const ValueKey<String>('default-value-slider'),
                          label: '字号',
                          value: currentValue,
                          min: min,
                          max: max,
                          defaultValue: defaultVal,
                          valueLabel:
                              '${(currentValue * 100).toStringAsFixed(1)}%',
                          onChanged: (v) => setState(() => currentValue = v),
                          onChangeEnd: (v) => lastChangeEndValue = v,
                        ),
                        PrecisionSlider(
                          key: const ValueKey<String>('on-reset-slider'),
                          label: '模糊半径',
                          value: currentValue,
                          min: min,
                          max: max,
                          valueLabel:
                              '${(currentValue * 100).toStringAsFixed(1)}%',
                          onChanged: (v) => setState(() => currentValue = v),
                          onReset: () {
                            resetViaCallbackCount++;
                            setState(() => currentValue = defaultVal);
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

        final firstSlider = find.descendant(
          of: find.byKey(const ValueKey<String>('default-value-slider')),
          matching: find.byType(Slider),
        );
        final sliderTopLeft = tester.getTopLeft(firstSlider);
        final sliderSize = tester.getSize(firstSlider);

        Offset thumbOffsetFor(double v) {
          final dx = PrecisionSlider.computeThumbCenterX(
            sliderWidth: sliderSize.width,
            value: v,
            min: min,
            max: max,
          );
          return Offset(sliderTopLeft.dx + dx, sliderTopLeft.dy + sliderSize.height / 2);
        }

        // 1. Double-tap directly on circular thumb -> resets to defaultValue and triggers onChangeEnd.
        final thumbPos = thumbOffsetFor(currentValue);
        await tester.tapAt(thumbPos);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tapAt(thumbPos);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(defaultVal, 1e-6));
        expect(lastChangeEndValue, closeTo(defaultVal, 1e-6));

        // 2. Single tap on empty track jumps normally (not broken by double-tap detection).
        final rightTrackPos = thumbOffsetFor(0.072);
        await tester.tapAt(rightTrackPos);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.072, 0.004));

        // 3. Double-tap on empty track far from the thumb -> jumps there, must NOT reset to defaultValue.
        final farLeftTrackPos = thumbOffsetFor(0.014);
        await tester.tapAt(farLeftTrackPos);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tapAt(farLeftTrackPos);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.014, 0.004));
        expect((currentValue - defaultVal).abs(), greaterThan(0.015));

        // 4. Slow two taps (> 350ms apart) on thumb do NOT trigger reset.
        final slowThumbPos = thumbOffsetFor(currentValue);
        await tester.tapAt(slowThumbPos);
        await tester.pump(const Duration(milliseconds: 420));
        await tester.tapAt(slowThumbPos);
        await tester.pumpAndSettle();
        expect((currentValue - defaultVal).abs(), greaterThan(0.015));

        // 5. Dragging the thumb smoothly still works normally.
        final dragStart = thumbOffsetFor(currentValue);
        await tester.dragFrom(dragStart, const Offset(120, 0));
        await tester.pumpAndSettle();
        expect(currentValue, greaterThan(0.045));

        // 6. Double-tapping thumb also triggers onReset callback when provided.
        final secondSlider = find.descendant(
          of: find.byKey(const ValueKey<String>('on-reset-slider')),
          matching: find.byType(Slider),
        );
        final secondTopLeft = tester.getTopLeft(secondSlider);
        final secondSize = tester.getSize(secondSlider);
        final secondThumbDx = PrecisionSlider.computeThumbCenterX(
          sliderWidth: secondSize.width,
          value: currentValue,
          min: min,
          max: max,
        );
        final secondThumbPos = Offset(
          secondTopLeft.dx + secondThumbDx,
          secondTopLeft.dy + secondSize.height / 2,
        );
        await tester.tapAt(secondThumbPos);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tapAt(secondThumbPos);
        await tester.pumpAndSettle();
        expect(resetViaCallbackCount, equals(1));
        expect(currentValue, closeTo(defaultVal, 1e-6));
      },
    );

    testWidgets(
      'top-right numeric box keeps identical outer geometry across resting and edit modes, with auto-select, clamping, Esc cancel, blur commit, and invalid rollback',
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

        final valueBoxFinder = find.byKey(PrecisionSlider.valueBoxKey);
        final restingRect = tester.getRect(valueBoxFinder);
        final restingSize = tester.getSize(valueBoxFinder);
        final restingRadius = containerDecoration(
          tester,
          valueBoxFinder,
        )?.borderRadius;

        // Enter edit mode by tapping the value label; outer box geometry must stay identical.
        await tester.tap(find.text('4.0%'));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);

        final editingRect = tester.getRect(valueBoxFinder);
        final editingSize = tester.getSize(valueBoxFinder);
        final editingRadius = containerDecoration(
          tester,
          valueBoxFinder,
        )?.borderRadius;
        expect(editingRect, equals(restingRect));
        expect(editingSize, equals(restingSize));
        expect(editingRadius, equals(restingRadius));

        // Text should be auto-selected on entry.
        final editField = tester.widget<TextField>(find.byType(TextField));
        expect(editField.controller?.text, equals('4.0'));
        expect(editField.controller?.selection.baseOffset, equals(0));
        expect(editField.controller?.selection.extentOffset, equals(3));

        // Submit plain number without '%' via Enter.
        await tester.enterText(find.byType(TextField), '5.5');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(currentValue, closeTo(0.055, 1e-6));
        expect(find.text('5.5%'), findsOneWidget);
        expect(commitCount, equals(1));
        expect(tester.getRect(valueBoxFinder), equals(restingRect));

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

    testWidgets(
      'Lightroom-style - and + stepper buttons step value, trigger onChangeEnd, clamp and disable at bounds, and fit compact sidebar widths cleanly',
      (WidgetTester tester) async {
        var currentValue = 0.01;
        double? lastChangeEnd;
        var changeEndCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: applyColophonInputTheme(
              buildColophonTheme(platform: TargetPlatform.windows),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 300,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return ListView(
                      padding: const EdgeInsets.all(14),
                      children: [
                        PrecisionSlider(
                          key: const ValueKey<String>('stepper-target'),
                          label: '模糊半径',
                          value: currentValue,
                          min: 0.008,
                          max: 0.012,
                          step: 0.001,
                          valueLabel:
                              '${(currentValue * 100).toStringAsFixed(1)}%',
                          onChanged: (v) => setState(() => currentValue = v),
                          onChangeEnd: (v) {
                            lastChangeEnd = v;
                            changeEndCount++;
                          },
                        ),
                        // Verify common long labels fit cleanly at 300px without overflow.
                        for (final label in const [
                          '字号',
                          '字距',
                          'Logo 高度',
                          '白边宽度',
                          '三边边距（上/左/右）',
                        ])
                          PrecisionSlider(
                            label: label,
                            value: 0.04,
                            min: 0.0,
                            max: 0.35,
                            valueLabel: '4.0%',
                            onChanged: (_) {},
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
        expect(tester.takeException(), isNull);

        final target = find.byKey(const ValueKey<String>('stepper-target'));
        final decFinder = find.descendant(
          of: target,
          matching: find.byKey(PrecisionSlider.decrementButtonKey),
        );
        final valFinder = find.descendant(
          of: target,
          matching: find.byKey(PrecisionSlider.valueBoxKey),
        );
        final incFinder = find.descendant(
          of: target,
          matching: find.byKey(PrecisionSlider.incrementButtonKey),
        );

        // Stepper buttons and value box share identical height and vertical alignment.
        expect(
          tester.getSize(decFinder).height,
          equals(tester.getSize(valFinder).height),
        );
        expect(
          tester.getSize(incFinder).height,
          equals(tester.getSize(valFinder).height),
        );
        expect(
          tester.getCenter(decFinder).dy,
          closeTo(tester.getCenter(valFinder).dy, 0.5),
        );
        expect(
          tester.getCenter(incFinder).dy,
          closeTo(tester.getCenter(valFinder).dy, 0.5),
        );

        bool buttonSemanticsEnabled(Finder buttonFinder) {
          final semantics = tester.widget<Semantics>(
            find.descendant(of: buttonFinder, matching: find.byType(Semantics)).first,
          );
          return semantics.properties.enabled ?? false;
        }

        // Click + twice to reach max (0.010 -> 0.011 -> 0.012).
        expect(buttonSemanticsEnabled(decFinder), isTrue);
        expect(buttonSemanticsEnabled(incFinder), isTrue);

        await tester.tap(incFinder);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.011, 1e-6));
        expect(lastChangeEnd, closeTo(0.011, 1e-6));
        expect(changeEndCount, equals(1));

        // Clicking + also activates focus so mouse wheel works right away.
        final sliderCenter = tester.getCenter(
          find.descendant(of: target, matching: find.byType(Slider)),
        );
        _sendPointerScroll(tester, sliderCenter, const Offset(0, -100));
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.012, 1e-6));

        // At max: + button is disabled and tapping it does nothing.
        expect(buttonSemanticsEnabled(incFinder), isFalse);
        expect(buttonSemanticsEnabled(decFinder), isTrue);
        final endCountAtMax = changeEndCount;
        await tester.tap(incFinder);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.012, 1e-6));
        expect(changeEndCount, equals(endCountAtMax));

        // Click - 4 times to reach min (0.012 -> 0.011 -> 0.010 -> 0.009 -> 0.008).
        for (var i = 0; i < 4; i++) {
          await tester.tap(decFinder);
          await tester.pumpAndSettle();
        }
        expect(currentValue, closeTo(0.008, 1e-6));
        expect(lastChangeEnd, closeTo(0.008, 1e-6));

        // At min: - button is disabled and tapping it does nothing.
        expect(buttonSemanticsEnabled(decFinder), isFalse);
        expect(buttonSemanticsEnabled(incFinder), isTrue);
        final endCountAtMin = changeEndCount;
        await tester.tap(decFinder);
        await tester.pumpAndSettle();
        expect(currentValue, closeTo(0.008, 1e-6));
        expect(changeEndCount, equals(endCountAtMin));

        // Clicking + while in inline edit mode commits typed text, exits edit mode, and steps.
        await tester.tap(valFinder);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        await tester.enterText(find.byType(TextField), '1.0');
        await tester.tap(incFinder);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(currentValue, closeTo(0.011, 1e-6));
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

  group('Windows selection & editing typography stability', () {
    testWidgets(
      'PrecisionSlider title, value box (resting vs editing), InspectorSegmentedControl, and InspectorChoiceButton keep constant fontWeight, fontSize, letterSpacing, and fontFamily across selection/activation',
      (WidgetTester tester) async {
        var sliderValue = 0.04;
        var selectedSegment = 'shadow';
        var selectedShortcut = 'bottom_center';

        await tester.pumpWidget(
          MaterialApp(
            theme: applyColophonInputTheme(
              buildColophonTheme(platform: TargetPlatform.windows),
            ),
            home: Scaffold(
              body: SizedBox(
                width: 340,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        const Text('外部失焦区'),
                        const SizedBox(height: 8),
                        PrecisionSlider(
                          label: '字号',
                          value: sliderValue,
                          min: 0.008,
                          max: 0.08,
                          valueLabel:
                              '${(sliderValue * 100).toStringAsFixed(1)}%',
                          onChanged: (v) => setState(() => sliderValue = v),
                        ),
                        const SizedBox(height: 12),
                        InspectorSegmentedControl<String>(
                          segments: const [
                            InspectorSegment(value: 'off', label: '关闭'),
                            InspectorSegment(value: 'shadow', label: '柔和阴影'),
                            InspectorSegment(value: 'scrim', label: '羽化暗晕'),
                          ],
                          value: selectedSegment,
                          onChanged: (v) => setState(() => selectedSegment = v),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            InspectorChoiceButton(
                              label: '左下',
                              selected: selectedShortcut == 'bottom_left',
                              onTap: () => setState(
                                () => selectedShortcut = 'bottom_left',
                              ),
                            ),
                            const SizedBox(width: 6),
                            InspectorChoiceButton(
                              label: '中下',
                              selected: selectedShortcut == 'bottom_center',
                              onTap: () => setState(
                                () => selectedShortcut = 'bottom_center',
                              ),
                            ),
                          ],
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

        // 1. PrecisionSlider title stays FontWeight.w400 before and after activation.
        final inactiveTitleStyle = tester.widget<Text>(find.text('字号')).style!;
        expect(inactiveTitleStyle.fontWeight, equals(FontWeight.w400));
        expect(inactiveTitleStyle.fontFamily, equals('Microsoft YaHei UI'));

        // Capture resting value box typography and vertical center before editing.
        final restingValueFinder = find.text('4.0%');
        final restingValueText = tester.widget<Text>(restingValueFinder);
        final restingValueCenterY = tester.getCenter(restingValueFinder).dy;
        final restingValueStyle = restingValueText.style!;
        expect(restingValueStyle.fontWeight, equals(FontWeight.w400));
        expect(restingValueStyle.fontSize, equals(12.0));
        expect(restingValueStyle.letterSpacing, equals(0.0));
        expect(restingValueStyle.height, equals(1.2));
        expect(restingValueStyle.fontFamily, equals('Microsoft YaHei UI'));
        expect(restingValueText.strutStyle?.fontSize, equals(12.0));
        expect(restingValueText.strutStyle?.height, equals(1.2));
        expect(restingValueText.strutStyle?.forceStrutHeight, isTrue);

        // Activate slider by tapping title.
        await tester.tap(find.text('字号'));
        await tester.pumpAndSettle();
        final activeTitleStyle = tester.widget<Text>(find.text('字号')).style!;
        expect(activeTitleStyle.fontWeight, equals(FontWeight.w400));
        expect(activeTitleStyle.fontWeight, equals(inactiveTitleStyle.fontWeight));
        expect(activeTitleStyle.fontFamily, equals(inactiveTitleStyle.fontFamily));
        expect(activeTitleStyle.fontSize, equals(inactiveTitleStyle.fontSize));

        // Enter inline editing mode on value box and compare style, strutStyle, and vertical alignment with resting mode.
        await tester.tap(find.text('4.0%'));
        await tester.pumpAndSettle();
        final editingFieldFinder = find.byType(TextField);
        final editingField = tester.widget<TextField>(editingFieldFinder);
        final editingValueStyle = editingField.style!;
        expect(editingValueStyle.fontWeight, equals(restingValueStyle.fontWeight));
        expect(editingValueStyle.fontSize, equals(restingValueStyle.fontSize));
        expect(
          editingValueStyle.letterSpacing,
          equals(restingValueStyle.letterSpacing),
        );
        expect(editingValueStyle.height, equals(restingValueStyle.height));
        expect(editingValueStyle.fontFamily, equals(restingValueStyle.fontFamily));
        expect(editingField.strutStyle, equals(restingValueText.strutStyle));
        expect(editingField.decoration?.isCollapsed, isTrue);
        expect(editingField.decoration?.contentPadding, equals(EdgeInsets.zero));

        final editableTextCenterY = tester
            .getCenter(find.byType(EditableText))
            .dy;
        final suffixPercentFinder = find.text('%');
        final suffixPercentCenterY = tester.getCenter(suffixPercentFinder).dy;
        expect(editableTextCenterY, closeTo(suffixPercentCenterY, 0.5));
        expect(editableTextCenterY, closeTo(restingValueCenterY, 0.5));

        final suffixPercent = tester.widget<Text>(suffixPercentFinder);
        expect(suffixPercent.style?.fontWeight, equals(restingValueStyle.fontWeight));
        expect(suffixPercent.style?.fontSize, equals(restingValueStyle.fontSize));
        expect(
          suffixPercent.style?.letterSpacing,
          equals(restingValueStyle.letterSpacing),
        );
        expect(suffixPercent.style?.fontFamily, equals(restingValueStyle.fontFamily));
        expect(suffixPercent.strutStyle, equals(restingValueText.strutStyle));

        // Exit edit mode before testing segmented & choice buttons.
        await tester.tap(find.text('外部失焦区'));
        await tester.pumpAndSettle();

        // 2. InspectorSegmentedControl keeps FontWeight.w400 and bodySmall fontFamily across selection toggle.
        final shadowBefore = tester.widget<Text>(find.text('柔和阴影')).style!;
        final scrimBefore = tester.widget<Text>(find.text('羽化暗晕')).style!;
        expect(shadowBefore.fontWeight, equals(FontWeight.w400));
        expect(scrimBefore.fontWeight, equals(FontWeight.w400));
        expect(shadowBefore.fontFamily, equals('Microsoft YaHei UI'));
        expect(scrimBefore.fontFamily, equals('Microsoft YaHei UI'));

        await tester.tap(find.text('羽化暗晕'));
        await tester.pumpAndSettle();
        final shadowAfter = tester.widget<Text>(find.text('柔和阴影')).style!;
        final scrimAfter = tester.widget<Text>(find.text('羽化暗晕')).style!;
        expect(shadowAfter.fontWeight, equals(FontWeight.w400));
        expect(scrimAfter.fontWeight, equals(FontWeight.w400));
        expect(shadowAfter.fontFamily, equals(shadowBefore.fontFamily));
        expect(scrimAfter.fontFamily, equals(scrimBefore.fontFamily));

        // 3. InspectorChoiceButton keeps FontWeight.w400 and bodySmall fontFamily across selection toggle.
        final leftBefore = tester.widget<Text>(find.text('左下')).style!;
        final midBefore = tester.widget<Text>(find.text('中下')).style!;
        expect(leftBefore.fontWeight, equals(FontWeight.w400));
        expect(midBefore.fontWeight, equals(FontWeight.w400));
        expect(leftBefore.fontFamily, equals('Microsoft YaHei UI'));
        expect(midBefore.fontFamily, equals('Microsoft YaHei UI'));

        await tester.tap(find.text('左下'));
        await tester.pumpAndSettle();
        final leftAfter = tester.widget<Text>(find.text('左下')).style!;
        final midAfter = tester.widget<Text>(find.text('中下')).style!;
        expect(leftAfter.fontWeight, equals(FontWeight.w400));
        expect(midAfter.fontWeight, equals(FontWeight.w400));
        expect(leftAfter.fontFamily, equals(leftBefore.fontFamily));
        expect(midAfter.fontFamily, equals(midBefore.fontFamily));
      },
    );
  });
}
