import 'package:colophon_app/src/bridge/colophon_bridge.dart';
import 'package:colophon_app/src/utils/warning_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatUserNotices converts DPI warning and merges EXIF/logo hints into Chinese', () {
    final notices = formatUserNotices(const [
      LayoutWarningDto(
        code: 'effective_dpi_below_threshold',
        message: 'effective print DPI (182.9) is below threshold (240.0)',
      ),
      LayoutWarningDto(
        code: 'missing_exif_fields',
        message: 'missing template field(s): make, model, lens',
      ),
      LayoutWarningDto(
        code: 'missing_exif_fields',
        message: 'missing template field(s): aperture, iso, make',
      ),
      LayoutWarningDto(
        code: 'logo_not_found',
        message: "logo SVG not found for source 'auto_exif_make'",
      ),
    ]);

    expect(notices.length, 3);
    expect(notices[0].severity, NoticeSeverity.warning);
    expect(notices[0].message, contains('182.9'));
    expect(notices[0].message, contains('240.0'));

    expect(notices[1].severity, NoticeSeverity.info);
    expect(notices[1].message, contains('品牌'));
    expect(notices[1].message, contains('型号'));
    expect(notices[1].message, contains('镜头'));
    expect(notices[1].message, isNot(contains('missing_exif_fields')));

    expect(notices[2].severity, NoticeSeverity.info);
    expect(notices[2].message, contains('未自动匹配到品牌 Logo'));
    expect(notices[2].message, isNot(contains('auto_exif_make')));
  });
}
