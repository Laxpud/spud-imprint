import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/models/style_editor_model.dart';
import 'package:flutter_test/flutter_test.dart';

const _sampleStyleJson = '''
{
  "meta": {"id": "gallery-bottom-bar", "name": "Gallery"},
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
  "photo": {
    "corner_radius": {"unit": "ratio", "value": 0.0},
    "shadow": {"enabled": false}
  },
  "elements": [
    {
      "id": "camera_info",
      "kind": "text",
      "zone": "bottom_bar",
      "anchor": "center_left",
      "offset": {
        "x": {"unit": "ratio", "value": 0.04},
        "y": {"unit": "px", "value": 10.0}
      },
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
      "offset": {
        "x": {"unit": "mm", "value": -10.0},
        "y": {"unit": "ratio", "value": 0.0}
      },
      "source": "auto_exif_make",
      "height": {"unit": "ratio", "value": 0.032},
      "fallback": "omit"
    }
  ]
}
''';

void main() {
  test('StyleEditorState mutates frame, background, and elements', () {
    final initial = StyleEditorState.fromJsonString(_sampleStyleJson);
    final updated = initial
        .withPadding('bottom', 0.2)
        .withBackgroundKind('blurred_photo')
        .withBlurRadius(0.06)
        .withCornerRadius(0.02)
        .withShadowEnabled(true)
        .updateTextElement(
          0,
          template: '{custom.title}',
          fontFamily: 'Microsoft YaHei',
          fontWeight: 700,
        )
        .updateLogoElement(1, source: 'C:/logos/sony.svg', tint: '#111111')
        .addTextElement();

    expect(updated.paddingValue('bottom'), 0.2);
    expect(updated.backgroundKind, 'blurred_photo');
    expect(updated.blurBackgroundRadius, 0.06);
    expect(updated.cornerRadiusValue, 0.02);
    expect(updated.shadowEnabled, isTrue);
    expect(updated.elements.length, 3);
    expect(updated.elementAt(0)!['template'], '{custom.title}');
    expect(updated.elementAt(0)!['font_family'], 'Microsoft YaHei');
    expect(updated.elementAt(0)!['font_weight'], 700);
    expect(updated.elementAt(1)!['source'], 'C:/logos/sony.svg');
    expect(updated.elementAt(1)!['tint'], '#111111');

    final symmetric = updated.withSymmetricPadding(0.08);
    expect(symmetric.paddingValue('top'), 0.08);
    expect(symmetric.paddingValue('left'), 0.08);
    expect(symmetric.paddingValue('right'), 0.08);
    expect(symmetric.paddingValue('bottom'), 0.2);

    final reset = symmetric.resetFrameAndBackgroundFrom(initial);
    expect(reset.paddingValue('top'), 0.04);
    expect(reset.paddingValue('bottom'), 0.14);
    expect(reset.backgroundKind, 'solid');
    expect(reset.shadowEnabled, isFalse);

    final removed = updated.removeElement(2);
    expect(removed.elements.length, 2);
  });

  test('applyElementDragDelta converts preview pixels into ratio, px, and mm', () {
    final layout = const LayoutInspectionDto(
      canvasWidth: 1800,
      canvasHeight: 1200,
      photoRect: LayoutRectDto(x: 48, y: 48, width: 1704, height: 984),
      topBar: LayoutRectDto(x: 0, y: 0, width: 1800, height: 48),
      rightBar: LayoutRectDto(x: 1752, y: 48, width: 48, height: 984),
      bottomBar: LayoutRectDto(x: 0, y: 1032, width: 1800, height: 168),
      leftBar: LayoutRectDto(x: 0, y: 48, width: 48, height: 984),
      targetDpi: 300.0,
      effectiveDpi: 300.0,
      warnings: [],
    );

    final initial = StyleEditorState.fromJsonString(_sampleStyleJson);

    // Preview is 900x600 (exact 0.5x scale of 1800x1200).
    // +30 preview px -> +60 full px -> ratio +60/1200 = +0.05; px +60.
    final draggedText = initial.applyElementDragDelta(
      index: 0,
      dxPreviewPx: 30,
      dyPreviewPx: 15,
      fullLayout: layout,
      previewWidth: 900,
      previewHeight: 600,
    );
    final textOffset = draggedText.elementAt(0)!['offset'] as Map<String, dynamic>;
    expect((textOffset['x'] as Map<String, dynamic>)['value'], 0.09);
    expect((textOffset['y'] as Map<String, dynamic>)['value'], 40.0);

    // For mm element @ 300 DPI: +150 full px -> +12.7 mm (-10.0 + 12.7 = 2.7 mm).
    final draggedLogo = initial.applyElementDragDelta(
      index: 1,
      dxPreviewPx: 75,
      dyPreviewPx: 0,
      fullLayout: layout,
      previewWidth: 900,
      previewHeight: 600,
    );
    final logoOffset = draggedLogo.elementAt(1)!['offset'] as Map<String, dynamic>;
    expect((logoOffset['x'] as Map<String, dynamic>)['value'], 2.7);
  });
}
