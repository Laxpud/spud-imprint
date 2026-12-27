import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/models/style_editor_model.dart';
import 'package:colophon_app/src/utils/toml_commenter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('annotateStyleToml adds KP-108IN bleed comment and preserves lines', () {
    final style = StyleEditorState.fromJsonString('''
{
  "meta": {"id": "postcard-date-overlay", "name": "明信片白边日期印"},
  "frame": {
    "padding": {
      "top": {"unit": "ratio", "value": 0.065},
      "right": {"unit": "ratio", "value": 0.065},
      "bottom": {"unit": "ratio", "value": 0.065},
      "left": {"unit": "ratio", "value": 0.065}
    },
    "photo_fit": "contain"
  },
  "background": {"kind": "solid", "color": "#FFFFFF"},
  "photo": {"corner_radius": {"unit": "px", "value": 0}},
  "elements": [
    {
      "id": "date_overlay",
      "kind": "text",
      "template": "{date:%Y.%m.%d}",
      "auto_contrast": true
    }
  ]
}
''');

    const rawToml = '''schema_version = 2
kind = "style"

[frame.padding]
top = { unit = "ratio", value = 0.065 }

[background]
kind = "solid"
color = "#FFFFFF"

[photo]

[[elements]]
kind = "text"
template = "{date:%Y.%m.%d}"
auto_contrast = true''';

    const profile = PresetSummary(
      id: 'print-canon-kp108in-300dpi',
      name: '佳能 KP-108IN 明信片 300 DPI',
      description: 'KP-108IN',
    );
    const layout = LayoutInspectionDto(
      canvasWidth: 1748,
      canvasHeight: 1181,
      photoRect: LayoutRectDto(x: 77, y: 77, width: 1594, height: 1027),
      topBar: LayoutRectDto(x: 0, y: 0, width: 1748, height: 77),
      rightBar: LayoutRectDto(x: 1671, y: 77, width: 77, height: 1027),
      bottomBar: LayoutRectDto(x: 0, y: 1104, width: 1748, height: 77),
      leftBar: LayoutRectDto(x: 0, y: 77, width: 77, height: 1027),
      targetDpi: 300.0,
      effectiveDpi: 300.0,
      warnings: [],
    );

    final annotated = annotateStyleToml(
      rawToml: rawToml,
      style: style,
      activeProfile: profile,
      layout: layout,
    );

    expect(annotated, contains('# 当前预览规格：佳能 KP-108IN 明信片 300 DPI'));
    expect(annotated, contains('6.5 mm'));
    expect(annotated, contains('约 5 mm 白边'));
    expect(annotated, contains('{date:%Y 年 %m 月 %d 日}'));
    expect(annotated, contains('per_char'));
    expect(annotated, contains('backdrop'));
    expect(annotated, contains('auto_contrast = true'));
    for (final line in rawToml.split('\n')) {
      expect(annotated, contains(line));
    }
  });
}
