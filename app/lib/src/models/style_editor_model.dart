import 'dart:convert';
import 'dart:math' as math;

import '../bridge/colophon_bridge.dart';

/// Immutable wrapper over a v2 `StyleBody` JSON map with typed editing helpers.
class StyleEditorState {
  StyleEditorState._(this._data);

  final Map<String, dynamic> _data;

  factory StyleEditorState.fromJsonString(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object for StyleBody');
    }
    return StyleEditorState._(_deepCopyMap(decoded));
  }

  String toJsonString({bool pretty = false}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(_data);
    }
    return jsonEncode(_data);
  }

  String? get metaId => (_data['meta'] as Map<String, dynamic>?)?['id'] as String?;

  // --- Frame & Padding ---

  double paddingValue(String side) {
    final frame = _asMap(_data['frame']);
    final padding = _asMap(frame['padding']);
    final len = _asMap(padding[side]);
    return (len['value'] as num?)?.toDouble() ?? 0.04;
  }

  String paddingUnit(String side) {
    final frame = _asMap(_data['frame']);
    final padding = _asMap(frame['padding']);
    final len = _asMap(padding[side]);
    return (len['unit'] as String?) ?? 'ratio';
  }

  StyleEditorState withPadding(String side, double value, {String? unit}) {
    final next = _deepCopyMap(_data);
    final frame = _ensureMap(next, 'frame');
    final padding = _ensureMap(frame, 'padding');
    final current = _asMap(padding[side]);
    final targetUnit = unit ?? (current['unit'] as String?) ?? 'ratio';
    padding[side] = {
      'unit': targetUnit,
      'value': _roundForUnit(value.clamp(0.0, targetUnit == 'ratio' ? 0.45 : 2000.0), targetUnit),
    };
    return StyleEditorState._(next);
  }

  /// Update top, left, and right padding together while preserving bottom bar height.
  StyleEditorState withSymmetricPadding(double value) {
    return withPadding('top', value)
        .withPadding('left', value)
        .withPadding('right', value);
  }

  /// Restore frame padding, background, and photo effects from a preset baseline.
  StyleEditorState resetFrameAndBackgroundFrom(StyleEditorState baseline) {
    final next = _deepCopyMap(_data);
    next['frame'] = _deepCopyMap(_asMap(baseline._data['frame']));
    next['background'] = _deepCopyMap(_asMap(baseline._data['background']));
    next['photo'] = _deepCopyMap(_asMap(baseline._data['photo']));
    return StyleEditorState._(next);
  }

  // --- Background ---

  String get backgroundKind {
    final bg = _asMap(_data['background']);
    return (bg['kind'] as String?) ?? 'solid';
  }

  String get solidBackgroundColor {
    final bg = _asMap(_data['background']);
    return (bg['color'] as String?) ?? '#FFFFFF';
  }

  double get blurBackgroundRadius {
    final bg = _asMap(_data['background']);
    final len = _asMap(bg['blur_radius']);
    return (len['value'] as num?)?.toDouble() ?? 0.04;
  }

  StyleEditorState withBackgroundKind(String kind) {
    final next = _deepCopyMap(_data);
    if (kind == 'blurred_photo') {
      next['background'] = {
        'kind': 'blurred_photo',
        'blur_radius': {'unit': 'ratio', 'value': 0.04},
        'extra_scale': 1.6,
        'fit_mode': 'cover',
        'opacity': 1.0,
        'fallback_color': '#12161E',
      };
    } else {
      next['background'] = {
        'kind': 'solid',
        'color': '#FFFFFF',
      };
    }
    return StyleEditorState._(next);
  }

  StyleEditorState withSolidBackgroundColor(String hex) {
    final next = _deepCopyMap(_data);
    next['background'] = {
      'kind': 'solid',
      'color': hex.trim(),
    };
    return StyleEditorState._(next);
  }

  StyleEditorState withBlurRadius(double ratioValue) {
    final next = _deepCopyMap(_data);
    final bg = _ensureMap(next, 'background');
    bg['kind'] = 'blurred_photo';
    bg['blur_radius'] = {
      'unit': 'ratio',
      'value': _roundForUnit(ratioValue.clamp(0.005, 0.15), 'ratio'),
    };
    return StyleEditorState._(next);
  }

  // --- Photo effects ---

  double get cornerRadiusValue {
    final photo = _asMap(_data['photo']);
    final len = _asMap(photo['corner_radius']);
    return (len['value'] as num?)?.toDouble() ?? 0.0;
  }

  bool get shadowEnabled {
    final photo = _asMap(_data['photo']);
    final shadow = _asMap(photo['shadow']);
    return (shadow['enabled'] as bool?) ?? false;
  }

  StyleEditorState withCornerRadius(double ratioValue) {
    final next = _deepCopyMap(_data);
    final photo = _ensureMap(next, 'photo');
    photo['corner_radius'] = {
      'unit': 'ratio',
      'value': _roundForUnit(ratioValue.clamp(0.0, 0.12), 'ratio'),
    };
    return StyleEditorState._(next);
  }

  StyleEditorState withShadowEnabled(bool enabled) {
    final next = _deepCopyMap(_data);
    final photo = _ensureMap(next, 'photo');
    final shadow = _ensureMap(photo, 'shadow');
    shadow['enabled'] = enabled;
    shadow.putIfAbsent('offset_x', () => {'unit': 'ratio', 'value': 0.005});
    shadow.putIfAbsent('offset_y', () => {'unit': 'ratio', 'value': 0.008});
    shadow.putIfAbsent('blur_radius', () => {'unit': 'ratio', 'value': 0.016});
    shadow.putIfAbsent('color', () => '#00000066');
    return StyleEditorState._(next);
  }

  // --- Elements ---

  List<Map<String, dynamic>> get elements {
    final raw = _data['elements'];
    if (raw is! List) return const [];
    return raw.whereType<Map<String, dynamic>>().toList();
  }

  Map<String, dynamic>? elementAt(int index) {
    final list = elements;
    if (index < 0 || index >= list.length) return null;
    return list[index];
  }

  StyleEditorState addTextElement() {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    list.add({
      'id': 'text_${list.length + 1}',
      'kind': 'text',
      'zone': 'bottom_bar',
      'anchor': 'center',
      'offset': {
        'x': {'unit': 'ratio', 'value': 0.0},
        'y': {'unit': 'ratio', 'value': 0.0},
      },
      'template': '{custom.title}',
      'missing_field_policy': 'omit',
      'placeholder': '',
      'font_family': 'sans-serif',
      'font_weight': 500,
      'font_size': {'unit': 'ratio', 'value': 0.022},
      'color': '#1F2329',
      'align': 'center',
      'line_height': 1.35,
      'letter_spacing': {'unit': 'px', 'value': 0.0},
      'auto_contrast': false,
    });
    return StyleEditorState._(next);
  }

  StyleEditorState addDateElement() {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    list.add({
      'id': 'date_overlay_${list.length + 1}',
      'kind': 'text',
      'zone': 'photo',
      'anchor': 'bottom_center',
      'offset': {
        'x': {'unit': 'ratio', 'value': 0.0},
        'y': {'unit': 'ratio', 'value': -0.050},
      },
      'template': '{date:%Y.%m.%d}',
      'missing_field_policy': 'omit',
      'placeholder': '',
      'font_family': 'assets/fonts/NotoSerifSC-VF.ttf',
      'font_weight': 400,
      'font_size': {'unit': 'ratio', 'value': 0.022},
      'color': '#FAF8F5E6',
      'align': 'center',
      'line_height': 1.3,
      'letter_spacing': {'unit': 'ratio', 'value': 0.0025},
      'stroke': {
        'width': {'unit': 'ratio', 'value': 0.0009},
        'blur_radius': {'unit': 'ratio', 'value': 0.0024},
        'color': '#000000A6',
      },
      'auto_contrast': false,
      'contrast_mode': 'off',
    });
    return StyleEditorState._(next);
  }

  StyleEditorState addCameraInfoElement() {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    list.add({
      'id': 'camera_info_${list.length + 1}',
      'kind': 'text',
      'zone': 'bottom_bar',
      'anchor': 'center',
      'offset': {
        'x': {'unit': 'ratio', 'value': 0.0},
        'y': {'unit': 'ratio', 'value': 0.0},
      },
      'template': '{model}  ·  {focal_length_35mm}  {aperture}  {shutter_speed}  ISO {iso}',
      'missing_field_policy': 'omit',
      'placeholder': '',
      'font_family': 'sans-serif',
      'font_weight': 400,
      'font_size': {'unit': 'ratio', 'value': 0.018},
      'color': '#57606A',
      'align': 'center',
      'line_height': 1.35,
      'letter_spacing': {'unit': 'ratio', 'value': 0.001},
      'auto_contrast': false,
    });
    return StyleEditorState._(next);
  }

  StyleEditorState addLogoElement({String source = 'auto_exif_make'}) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    list.add({
      'id': 'logo_${list.length + 1}',
      'kind': 'logo',
      'zone': 'bottom_bar',
      'anchor': 'center',
      'offset': {
        'x': {'unit': 'ratio', 'value': 0.0},
        'y': {'unit': 'ratio', 'value': 0.0},
      },
      'source': source,
      'height': {'unit': 'ratio', 'value': 0.032},
      'fallback': 'omit',
    });
    return StyleEditorState._(next);
  }

  StyleEditorState removeElement(int index) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    list.removeAt(index);
    return StyleEditorState._(next);
  }

  double elementFontSizeValue(int index, {double fallback = 0.022}) {
    final el = elementAt(index);
    final fs = el == null ? null : _asMap(el['font_size']);
    return (fs?['value'] as num?)?.toDouble() ?? fallback;
  }

  double elementLogoHeightValue(int index, {double fallback = 0.032}) {
    final el = elementAt(index);
    final h = el == null ? null : _asMap(el['height']);
    return (h?['value'] as num?)?.toDouble() ?? fallback;
  }

  double elementLetterSpacingValue(int index, {double fallback = 0.0}) {
    final el = elementAt(index);
    final ls = el == null ? null : _asMap(el['letter_spacing']);
    final unit = (ls?['unit'] as String?) ?? 'ratio';
    if (unit != 'ratio') return fallback;
    return (ls?['value'] as num?)?.toDouble() ?? fallback;
  }

  bool elementAutoContrast(int index) {
    return elementContrastMode(index) != 'off';
  }

  String elementContrastMode(int index) {
    final el = elementAt(index);
    final mode = el?['contrast_mode'] as String?;
    if (mode == 'block' || mode == 'per_char') return mode!;
    if ((el?['auto_contrast'] as bool?) ?? false) return 'block';
    return 'off';
  }

  String elementReadabilityStyle(int index) {
    final el = elementAt(index);
    if (el?['backdrop'] is Map<String, dynamic>) return 'scrim';
    final stroke = el?['stroke'];
    if (stroke is Map<String, dynamic>) {
      final blur = _asMap(stroke['blur_radius']);
      final blurVal = (blur['value'] as num?)?.toDouble() ?? 0.0;
      return blurVal > 0.001 ? 'soft' : 'outline';
    }
    if (el?['shadow'] is Map<String, dynamic>) return 'soft';
    return 'none';
  }

  String elementShadowPreset(int index) {
    final el = elementAt(index);
    final shadow = el?['shadow'];
    if (shadow is! Map<String, dynamic>) return 'none';
    final blur = _asMap(shadow['blur_radius']);
    final blurVal = (blur['value'] as num?)?.toDouble() ?? 0.0;
    final color = (shadow['color'] as String?)?.toUpperCase() ?? '';
    if (blurVal <= 0.003 || color.endsWith('B3') || color.endsWith('CC')) {
      return 'crisp';
    }
    return 'soft';
  }

  StyleEditorState updateTextElement(
    int index, {
    String? template,
    String? fontFamily,
    double? fontSizeValue,
    int? fontWeight,
    String? color,
    String? align,
    String? zone,
    String? anchor,
    double? letterSpacingValue,
    bool? autoContrast,
    String? contrastMode,
    String? readabilityStyle,
    String? shadowPreset,
    double? offsetX,
    double? offsetY,
  }) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    if (template != null) el['template'] = template;
    if (fontFamily != null && fontFamily.trim().isNotEmpty) {
      el['font_family'] = fontFamily.trim();
    }
    if (fontSizeValue != null) {
      final fs = _ensureMap(el, 'font_size');
      final unit = (fs['unit'] as String?) ?? 'ratio';
      fs['unit'] = unit;
      fs['value'] = _roundForUnit(fontSizeValue, unit);
    }
    if (letterSpacingValue != null) {
      el['letter_spacing'] = {
        'unit': 'ratio',
        'value': _roundForUnit(letterSpacingValue.clamp(0.0, 0.02), 'ratio'),
      };
    }
    if (fontWeight != null) el['font_weight'] = fontWeight;
    if (color != null) el['color'] = color.trim();
    if (align != null) el['align'] = align;
    if (zone != null) el['zone'] = zone;
    if (anchor != null) el['anchor'] = anchor;
    if (contrastMode != null) {
      el['contrast_mode'] = contrastMode;
      el['auto_contrast'] = false;
    } else if (autoContrast != null) {
      el['contrast_mode'] = autoContrast ? 'block' : 'off';
      el['auto_contrast'] = autoContrast;
    }
    if (readabilityStyle != null) {
      switch (readabilityStyle) {
        case 'none':
          el.remove('shadow');
          el.remove('backdrop');
          el.remove('stroke');
          break;
        case 'soft':
          el.remove('backdrop');
          el.remove('shadow');
          el['stroke'] = {
            'width': {'unit': 'ratio', 'value': 0.0009},
            'blur_radius': {'unit': 'ratio', 'value': 0.0024},
            'color': '#000000A6',
          };
          break;
        case 'scrim':
          el.remove('stroke');
          el['backdrop'] = {
            'padding_x': {'unit': 'ratio', 'value': 0.014},
            'padding_y': {'unit': 'ratio', 'value': 0.006},
            'blur_radius': {'unit': 'ratio', 'value': 0.014},
            'color': '#00000059',
          };
          el['shadow'] = {
            'offset_x': {'unit': 'ratio', 'value': 0.0},
            'offset_y': {'unit': 'ratio', 'value': 0.001},
            'blur_radius': {'unit': 'ratio', 'value': 0.003},
            'color': '#00000066',
          };
          break;
        case 'outline':
          el.remove('backdrop');
          el.remove('shadow');
          el['stroke'] = {
            'width': {'unit': 'ratio', 'value': 0.0009},
            'blur_radius': {'unit': 'ratio', 'value': 0.0004},
            'color': '#000000CC',
          };
          break;
      }
    }
    if (shadowPreset != null) {
      if (shadowPreset == 'none') {
        el.remove('shadow');
      } else if (shadowPreset == 'crisp') {
        el['shadow'] = {
          'offset_x': {'unit': 'ratio', 'value': 0.0},
          'offset_y': {'unit': 'ratio', 'value': 0.0015},
          'blur_radius': {'unit': 'ratio', 'value': 0.0025},
          'color': '#000000B3',
        };
      } else {
        el['shadow'] = {
          'offset_x': {'unit': 'ratio', 'value': 0.0},
          'offset_y': {'unit': 'ratio', 'value': 0.0015},
          'blur_radius': {'unit': 'ratio', 'value': 0.0045},
          'color': '#00000080',
        };
      }
    }
    if (offsetX != null || offsetY != null) {
      final offset = _ensureMap(el, 'offset');
      if (offsetX != null) {
        offset['x'] = {
          'unit': 'ratio',
          'value': _roundForUnit(offsetX, 'ratio'),
        };
      }
      if (offsetY != null) {
        offset['y'] = {
          'unit': 'ratio',
          'value': _roundForUnit(offsetY, 'ratio'),
        };
      }
    }
    return StyleEditorState._(next);
  }

  StyleEditorState applyDateFormat(int index, String dateToken) {
    final el = elementAt(index);
    if (el == null) return this;
    final raw = (el['template'] as String?) ?? '';
    final pattern = RegExp(r'\{date(?::[^}]*)?\}');
    final nextTemplate = pattern.hasMatch(raw)
        ? raw.replaceFirst(pattern, dateToken)
        : dateToken;
    return updateTextElement(index, template: nextTemplate);
  }

  StyleEditorState setElementZoneAndAnchor(
    int index, {
    required String kind,
    required String zone,
    required String anchor,
    bool smartOffset = true,
  }) {
    final align = anchor.endsWith('_left')
        ? 'left'
        : anchor.endsWith('_right')
        ? 'right'
        : 'center';

    double ox = 0.0;
    double oy = 0.0;
    if (smartOffset) {
      if (zone == 'photo') {
        ox = anchor.endsWith('_left')
            ? 0.045
            : anchor.endsWith('_right')
            ? -0.045
            : 0.0;
        oy = anchor.startsWith('top_')
            ? 0.045
            : anchor.startsWith('bottom_')
            ? -0.050
            : 0.0;
      } else if (zone == 'canvas') {
        ox = anchor.endsWith('_left')
            ? 0.04
            : anchor.endsWith('_right')
            ? -0.04
            : 0.0;
        oy = anchor.startsWith('top_')
            ? 0.04
            : anchor.startsWith('bottom_')
            ? -0.04
            : 0.0;
      } else {
        // Bar zones default vertically centered inside the bar.
        ox = anchor.endsWith('_left')
            ? 0.04
            : anchor.endsWith('_right')
            ? -0.04
            : 0.0;
        oy = 0.0;
      }
    }

    if (kind == 'text') {
      return updateTextElement(
        index,
        zone: zone,
        anchor: anchor,
        align: align,
        offsetX: smartOffset ? ox : null,
        offsetY: smartOffset ? oy : null,
      );
    }

    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    el['zone'] = zone;
    el['anchor'] = anchor;
    if (smartOffset) {
      el['offset'] = {
        'x': {'unit': 'ratio', 'value': _roundForUnit(ox, 'ratio')},
        'y': {'unit': 'ratio', 'value': _roundForUnit(oy, 'ratio')},
      };
    }
    return StyleEditorState._(next);
  }

  StyleEditorState applyQuickPosition(int index, String preset) {
    switch (preset) {
      case 'photo_bottom_right':
        return setElementZoneAndAnchor(
          index,
          kind: 'text',
          zone: 'photo',
          anchor: 'bottom_right',
        );
      case 'photo_bottom_left':
        return setElementZoneAndAnchor(
          index,
          kind: 'text',
          zone: 'photo',
          anchor: 'bottom_left',
        );
      case 'bottom_bar_center':
        return setElementZoneAndAnchor(
          index,
          kind: 'text',
          zone: 'bottom_bar',
          anchor: 'center',
        );
      case 'photo_bottom_center':
      default:
        return setElementZoneAndAnchor(
          index,
          kind: 'text',
          zone: 'photo',
          anchor: 'bottom_center',
        );
    }
  }

  StyleEditorState updateLogoElement(
    int index, {
    String? source,
    double? heightValue,
    String? tint,
    bool clearTint = false,
    String? fallback,
    String? zone,
    String? anchor,
  }) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    if (source != null) el['source'] = source;
    if (heightValue != null) {
      final h = _ensureMap(el, 'height');
      final unit = (h['unit'] as String?) ?? 'ratio';
      h['unit'] = unit;
      h['value'] = _roundForUnit(heightValue, unit);
    }
    if (clearTint) {
      el.remove('tint');
    } else if (tint != null) {
      final trimmed = tint.trim();
      if (trimmed.isEmpty) {
        el.remove('tint');
      } else {
        el['tint'] = trimmed;
      }
    }
    if (fallback != null) el['fallback'] = fallback;
    if (zone != null) el['zone'] = zone;
    if (anchor != null) el['anchor'] = anchor;
    return StyleEditorState._(next);
  }

  StyleEditorState updateDividerElement(
    int index, {
    String? orientation,
    double? lengthValue,
    double? thicknessValue,
    String? color,
    String? zone,
    String? anchor,
  }) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    if (orientation != null) el['orientation'] = orientation;
    if (lengthValue != null) {
      final len = _ensureMap(el, 'length');
      final unit = (len['unit'] as String?) ?? 'ratio';
      len['unit'] = unit;
      len['value'] = _roundForUnit(lengthValue, unit);
    }
    if (thicknessValue != null) {
      final thick = _ensureMap(el, 'thickness');
      final unit = (thick['unit'] as String?) ?? 'ratio';
      thick['unit'] = unit;
      thick['value'] = _roundForUnit(thicknessValue, unit);
    }
    if (color != null) el['color'] = color.trim();
    if (zone != null) el['zone'] = zone;
    if (anchor != null) el['anchor'] = anchor;
    return StyleEditorState._(next);
  }

  StyleEditorState resetElementOffset(int index) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    el['offset'] = {
      'x': {'unit': 'ratio', 'value': 0.0},
      'y': {'unit': 'ratio', 'value': 0.0},
    };
    return StyleEditorState._(next);
  }

  /// Apply a drag delta measured in preview PNG pixels back into the element's v2 `offset`.
  StyleEditorState applyElementDragDelta({
    required int index,
    required double dxPreviewPx,
    required double dyPreviewPx,
    required LayoutInspectionDto fullLayout,
    required int previewWidth,
    required int previewHeight,
  }) {
    final next = _deepCopyMap(_data);
    final list = _ensureElementList(next);
    if (index < 0 || index >= list.length) return this;
    final el = list[index] as Map<String, dynamic>;
    final offset = _ensureMap(el, 'offset');
    final ox = _ensureMap(offset, 'x');
    final oy = _ensureMap(offset, 'y');

    final safePreviewW = math.max(previewWidth, 1);
    final safePreviewH = math.max(previewHeight, 1);
    final fullShortEdge = math.max(
      math.min(fullLayout.canvasWidth, fullLayout.canvasHeight),
      1,
    );
    final dpi = fullLayout.targetDpi ?? 300.0;

    final dxFullPx = dxPreviewPx * (fullLayout.canvasWidth / safePreviewW);
    final dyFullPx = dyPreviewPx * (fullLayout.canvasHeight / safePreviewH);

    final ux = (ox['unit'] as String?) ?? 'ratio';
    final uy = (oy['unit'] as String?) ?? 'ratio';
    final curX = (ox['value'] as num?)?.toDouble() ?? 0.0;
    final curY = (oy['value'] as num?)?.toDouble() ?? 0.0;

    ox['unit'] = ux;
    oy['unit'] = uy;
    ox['value'] = _roundForUnit(
      curX + _pxDeltaToUnit(dxFullPx, ux, fullShortEdge.toDouble(), dpi),
      ux,
    );
    oy['value'] = _roundForUnit(
      curY + _pxDeltaToUnit(dyFullPx, uy, fullShortEdge.toDouble(), dpi),
      uy,
    );

    return StyleEditorState._(next);
  }

  static double _pxDeltaToUnit(
    double deltaPx,
    String unit,
    double shortEdgePx,
    double dpi,
  ) {
    switch (unit) {
      case 'ratio':
        return deltaPx / shortEdgePx;
      case 'mm':
        return deltaPx * 25.4 / dpi;
      case 'pt':
        return deltaPx * 72.0 / dpi;
      case 'px':
      default:
        return deltaPx;
    }
  }

  static double _roundForUnit(double value, String unit) {
    final factor = unit == 'ratio' ? 10000.0 : 100.0;
    return (value * factor).round() / factor;
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    return const {};
  }

  static Map<String, dynamic> _ensureMap(
    Map<String, dynamic> parent,
    String key,
  ) {
    final existing = parent[key];
    if (existing is Map<String, dynamic>) return existing;
    final created = <String, dynamic>{};
    parent[key] = created;
    return created;
  }

  static List<dynamic> _ensureElementList(Map<String, dynamic> root) {
    final existing = root['elements'];
    if (existing is List<dynamic>) return existing;
    final created = <dynamic>[];
    root['elements'] = created;
    return created;
  }

  static Map<String, dynamic> _deepCopyMap(Map<String, dynamic> source) {
    return jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
  }
}
