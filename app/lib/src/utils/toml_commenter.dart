import 'dart:math' as math;

import '../bridge/colophon_bridge.dart';
import '../models/style_editor_model.dart';

/// Annotate exported style configuration text with readable Chinese `#` comments.
///
/// The returned text remains valid TOML because only comment lines are added.
String annotateStyleToml({
  required String rawToml,
  required StyleEditorState style,
  PresetSummary? activeProfile,
  LayoutInspectionDto? layout,
}) {
  final header = <String>[
    '# Laxpud Colophon 样式配置',
  ];
  if (activeProfile != null) {
    header.add('# 当前预览规格：${activeProfile.name} (${activeProfile.id})');
  }
  if (layout != null) {
    final sizeInfo = '${layout.canvasWidth} × ${layout.canvasHeight} px';
    final dpi = layout.targetDpi;
    if (dpi != null && dpi > 0) {
      final wMm = (layout.canvasWidth * 25.4 / dpi).toStringAsFixed(1);
      final hMm = (layout.canvasHeight * 25.4 / dpi).toStringAsFixed(1);
      header.add('# 换算输出尺寸：$sizeInfo（约 $wMm × $hMm mm @ ${dpi.toStringAsFixed(0)} DPI）');
    } else {
      header.add('# 换算输出尺寸：$sizeInfo');
    }
  }
  header.add('# 说明：以 "#" 开头的均为注释，复制保存后可直接导入使用。');

  final out = <String>[...header, ''];
  final lines = rawToml.split('\n');
  var elementIndex = -1;

  for (final rawLine in lines) {
    final trimmed = rawLine.trim();

    if (trimmed == '[frame.padding]') {
      out.addAll(_buildPaddingComments(style, layout));
    } else if (trimmed == '[background]') {
      out.add('# 背景层：solid 为纯色画框；blurred_photo 为原图毛玻璃底');
    } else if (trimmed == '[photo]') {
      out.add('# 照片主体样式：圆角与投影效果（单位 ratio 均相对画布短边）');
    } else if (trimmed == '[[elements]]') {
      elementIndex += 1;
      out.addAll(_buildElementComments(style, elementIndex));
    }

    out.add(rawLine);
  }

  return out.join('\n');
}

List<String> _buildPaddingComments(
  StyleEditorState style,
  LayoutInspectionDto? layout,
) {
  final comments = <String>[
    '# 四边留白：unit = "ratio" 表示相对于最终画布短边 min(宽, 高) 的比例',
  ];

  final dpi = layout?.targetDpi;
  if (layout != null && dpi != null && dpi > 0) {
    final shortEdgePx = math.min(layout.canvasWidth, layout.canvasHeight);
    final shortEdgeMm = shortEdgePx * 25.4 / dpi;
    final top = style.paddingValue('top');
    final right = style.paddingValue('right');
    final bottom = style.paddingValue('bottom');
    final left = style.paddingValue('left');
    final allRatio = style.paddingUnit('top') == 'ratio' &&
        style.paddingUnit('right') == 'ratio' &&
        style.paddingUnit('bottom') == 'ratio' &&
        style.paddingUnit('left') == 'ratio';

    if (allRatio) {
      final uniform = (top - right).abs() < 1e-4 &&
          (top - bottom).abs() < 1e-4 &&
          (top - left).abs() < 1e-4;
      if (uniform) {
        final mm = (top * shortEdgeMm).toStringAsFixed(1);
        comments.add(
          '# 当前短边约 ${shortEdgeMm.toStringAsFixed(1)} mm：四边 ratio = $top ≈ $mm mm',
        );
        if ((shortEdgeMm - 100.0).abs() < 0.8 && (top - 0.065).abs() < 1e-3) {
          comments.add(
            '# KP-108IN 无边距打印会硬件放大裁切约 1.5 mm，留 6.5 mm 成品实物约 5 mm 白边',
          );
        }
      } else {
        final tMm = (top * shortEdgeMm).toStringAsFixed(1);
        final rMm = (right * shortEdgeMm).toStringAsFixed(1);
        final bMm = (bottom * shortEdgeMm).toStringAsFixed(1);
        final lMm = (left * shortEdgeMm).toStringAsFixed(1);
        comments.add(
          '# 当前短边约 ${shortEdgeMm.toStringAsFixed(1)} mm：上 $tMm / 右 $rMm / 下 $bMm / 左 $lMm mm',
        );
      }
    }
  }

  return comments;
}

List<String> _buildElementComments(StyleEditorState style, int index) {
  final el = style.elementAt(index);
  if (el == null) return const [];
  final kind = el['kind'] as String?;
  if (kind == 'text') {
    final comments = <String>[
      '# 文字可读性：stroke+blur_radius = 轮廓暗晕；backdrop = 胶囊羽化暗晕；stroke = 清晰描边',
      '# 自动反色：contrast_mode 支持 "off"（关）、"block"（整段）、"per_char"（逐字）',
    ];
    final template = (el['template'] as String?) ?? '';
    if (template.contains('{date')) {
      comments.add(
        '# 日期模板示例：{date:%Y.%m.%d} | {date:%b %d, %Y} | {date:%Y / %m / %d} | {date:%Y 年 %m 月 %d 日}',
      );
    }
    return comments;
  }
  if (kind == 'logo') {
    return const [
      '# 品牌 Logo：source = "auto_exif_make" 时按拍摄品牌自动匹配内置/指定目录 SVG',
    ];
  }
  if (kind == 'divider') {
    return const ['# 分割线元素：用于底栏信息分组'];
  }
  return const [];
}
