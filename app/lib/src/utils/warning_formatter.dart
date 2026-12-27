import '../bridge/colophon_bridge.dart';

enum NoticeSeverity { warning, info }

/// User-facing notice formatted in plain Chinese without internal error codes.
class UserNotice {
  const UserNotice({required this.severity, required this.message});

  final NoticeSeverity severity;
  final String message;
}

const _fieldLabels = <String, String>{
  'make': '品牌',
  'model': '型号',
  'lens': '镜头',
  'focal_length': '焦距',
  'focal_length_35mm': '等效焦距',
  'aperture': '光圈',
  'shutter_speed': '快门',
  'iso': 'ISO',
  'date': '拍摄日期',
  'datetime': '拍摄时间',
  'custom.title': '自定义标题',
  'custom.author': '自定义作者',
};

/// Convert raw Rust warning DTOs into deduplicated, severity-aware Chinese notices.
List<UserNotice> formatUserNotices(List<LayoutWarningDto> warnings) {
  final notices = <UserNotice>[];
  final missingFields = <String>{};
  var hasAutoLogoMiss = false;
  var hasCustomLogoMiss = false;

  for (final warning in warnings) {
    switch (warning.code) {
      case 'effective_dpi_below_threshold':
        final matches = RegExp(
          r'([0-9]+(?:\.[0-9]+)?)',
        ).allMatches(warning.message).map((m) => m.group(1)!).toList();
        if (matches.length >= 2) {
          notices.add(
            UserNotice(
              severity: NoticeSeverity.warning,
              message: '打印清晰度偏低：当前约 ${matches[0]} DPI，建议不低于 ${matches[1]} DPI',
            ),
          );
        } else {
          notices.add(
            const UserNotice(
              severity: NoticeSeverity.warning,
              message: '打印清晰度偏低，放大打印可能会发虚',
            ),
          );
        }
        break;

      case 'file_size_limit_exceeded':
        notices.add(
          const UserNotice(
            severity: NoticeSeverity.warning,
            message: '文件体积超出上限：已降至最低画质仍超过目标大小',
          ),
        );
        break;

      case 'missing_exif_fields':
        final colonIdx = warning.message.indexOf(':');
        if (colonIdx >= 0 && colonIdx + 1 < warning.message.length) {
          final rawFields = warning.message
              .substring(colonIdx + 1)
              .split(',')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty);
          for (final field in rawFields) {
            missingFields.add(_fieldLabels[field] ?? field);
          }
        } else {
          missingFields.add('拍摄参数');
        }
        break;

      case 'logo_not_found':
        if (warning.message.contains('auto_exif_make')) {
          hasAutoLogoMiss = true;
        } else {
          hasCustomLogoMiss = true;
        }
        break;

      default:
        notices.add(
          UserNotice(
            severity: NoticeSeverity.warning,
            message: warning.message,
          ),
        );
    }
  }

  if (missingFields.isNotEmpty) {
    final list = missingFields.toList();
    final preview = list.length > 4
        ? '${list.take(4).join('、')}等 ${list.length} 项'
        : list.join('、');
    notices.add(
      UserNotice(
        severity: NoticeSeverity.info,
        message: '照片缺少部分信息（$preview），对应文字已自动省略',
      ),
    );
  }

  if (hasAutoLogoMiss) {
    notices.add(
      const UserNotice(
        severity: NoticeSeverity.info,
        message: '未自动匹配到品牌 Logo，可在「文案与 Logo」中手动选择 SVG 或指定目录',
      ),
    );
  } else if (hasCustomLogoMiss) {
    notices.add(
      const UserNotice(
        severity: NoticeSeverity.info,
        message: '未找到指定的 Logo 文件，已自动跳过',
      ),
    );
  }

  return notices;
}
