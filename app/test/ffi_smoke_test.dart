import 'dart:io';

import 'package:colophon_app/src/rust/api/core.dart';
import 'package:colophon_app/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dllPath =
      Platform.environment['COLOPHON_FFI_DLL'] ??
      '../target/debug/colophon_ffi.dll';
  final dllFile = File(dllPath);

  test(
    'Live Rust FFI bridge returns core info, presets, and low-DPI warning',
    () async {
      await RustLib.init(
        externalLibrary: ExternalLibrary.open(dllFile.absolute.path),
      );
      addTearDown(RustLib.dispose);

      final info = getCoreInfo();
      expect(info.schemaVersion, 2);
      expect(info.supportedExtensions, contains('jpg'));

      final styles = listStylePresets();
      final profiles = listProfilePresets();
      expect(styles.length, 3);
      expect(profiles.length, 4);

      final upscaleProfileJson = getProfilePresetJson(
        id: 'print-4x6-300dpi',
      ).replaceFirst('"allow_upscale": false', '"allow_upscale": true');
      final layout = await inspectLayout(
        sourceWidth: 900,
        sourceHeight: 600,
        styleIdOrJson: 'gallery-bottom-bar',
        profileIdOrJson: upscaleProfileJson,
      );
      expect(layout.canvasWidth, 1800);
      expect(layout.canvasHeight, 1200);
      expect(layout.targetDpi, 300.0);
      expect(
        layout.warnings.any((w) => w.code == 'effective_dpi_below_threshold'),
        isTrue,
      );
    },
    skip: dllFile.existsSync()
        ? false
        : 'colophon_ffi.dll not found at ${dllFile.path}',
  );
}
